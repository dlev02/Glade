import ArgumentParser
import Foundation
import GladeKit

/// Security: macOS’s own protections, what starts by itself, a malware check and app
/// permissions. Every command here only reads.
struct SecurityCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "security",
    abstract: "Check macOS’s protections, what starts by itself, signs of malware and app permissions. Changes nothing.",
    discussion: """
      Everything is read on this Mac with tools that ship with macOS; nothing is sent \
      anywhere, removed or switched. \(MalwareScanner.limits)
      """,
    subcommands: [SecurityStatus.self, SecurityScan.self, SecurityPersistence.self, SecurityPermissions.self],
    defaultSubcommand: SecurityStatus.self
  )
}

enum SecurityText {
  static func mark(_ status: SecurityCheck.Status) -> String {
    switch status {
    case .enabled: "on  "
    case .disabled: "off "
    case .warning: "look"
    case .unknown: "?   "
    }
  }

  static func mark(_ risk: PersistenceRisk) -> String {
    switch risk {
    case .clean: "ok        "
    case .review: "look      "
    case .suspicious: "suspicious"
    }
  }

  static func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text.padding(toLength: width, withPad: " ", startingAt: 0)
  }

  static func xprotect(_ status: XProtectStatus) -> [String] {
    var lines: [String] = []
    if let version = status.version ?? status.bundleVersion {
      let installed = status.installed.map { ", installed \(Format.age($0))" } ?? ""
      lines.append("XProtect definitions \(version)\(installed)")
    }
    if let log = status.log {
      var parts = ["\(log.filesChecked) files checked as they opened", "\(log.backgroundScans) background scans"]
      if let result = log.updateResult { parts.append("last update check: \(result.lowercased())") }
      lines.append("XProtect’s recent log: " + parts.joined(separator: ", "))
      lines.append(log.detections.isEmpty ? "No detections in XProtect’s log." : "\(log.detections.count) lines in XProtect’s log read like a detection:")
      for detection in log.detections.prefix(10) { lines.append("  • \(detection.text)") }
    }
    return lines
  }

  static func scanners(_ scanners: [LocalScanner]) -> String {
    let installed = scanners.filter(\.installed).map(\.title)
    return installed.isEmpty
      ? "No extra scanner installed (YARA-X, YARA or ClamAV). None is needed."
      : "Installed scanners: \(installed.joined(separator: ", "))"
  }
}

struct SecurityStatus: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "status",
    abstract: "Show which of macOS’s protections are on (the default)."
  )

  @OptionGroup var output: OutputOptions

  @Flag(name: .long, help: "Also summarise XProtect’s recent log. Takes ten seconds or so.")
  var logs = false

  struct Report: Encodable {
    var summary: String
    var checks: [SecurityCheck]
    var xprotect: XProtectStatus
    var scanners: [LocalScanner]
  }

  func run() async throws {
    let posture = await SecurityPosture.current(includeLog: logs)
    let report = Report(summary: posture.sentence, checks: posture.checks, xprotect: posture.xprotect, scanners: LocalScanner.detect())
    emit(report, json: output.json) {
      print(report.summary)
      print("")
      for check in report.checks {
        print("  \(SecurityText.mark(check.status))  \(SecurityText.pad(check.title, 28)) \(check.summary)")
      }
      print("")
      for line in SecurityText.xprotect(report.xprotect) { print(line) }
      print(SecurityText.scanners(report.scanners))
      print("\nFor a malware check: \(Brand.cli) security scan")
    }
  }
}

struct SecurityScan: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "scan",
    abstract: "Check for signs of malware: XProtect, startup items, unsigned apps and suspicious downloads. Read only.",
    discussion: """
      Takes about half a minute. It looks at apps’ signatures, your Downloads folder, the \
      temporary and Shared folders and everything set to start by itself, and never at \
      protected areas. Nothing is removed. \(MalwareScanner.limits)
      """
  )

  @OptionGroup var output: OutputOptions

  @Flag(name: .long, help: "Also run Apple’s XProtect rules over Downloads and startup programs with YARA-X or YARA, if you installed one. Glade never installs it.")
  var deep = false

  @Flag(name: .customLong("login-items"), help: "Also read macOS’s list of login and background items. macOS asks for an administrator’s password, so use it only at the Mac.")
  var loginItems = false

  @Flag(name: .long, help: "Skip XProtect’s log, which takes the longest to read.")
  var quick = false

  struct Output: Encodable {
    var summary: String
    var limits: String
    var report: MalwareScanner.Report
  }

  func run() async throws {
    let report = await MalwareScanner.run(options: .init(deep: deep, askForLoginItems: loginItems, readLog: !quick))
    emit(Output(summary: report.sentence, limits: MalwareScanner.limits, report: report), json: output.json) {
      print(report.sentence)
      print("")
      let checked = report.checked
      print("Looked at \(checked.apps) apps, \(checked.downloads) items in Downloads, \(checked.otherFiles) in the temporary and Shared folders and \(checked.startupItems) startup items.")
      if !report.persistence.loginItemsRead {
        print("Login items you added yourself weren’t listed: macOS asks for a password first (--login-items).")
      }
      for line in SecurityText.xprotect(report.xprotect) { print(line) }
      if let deep = report.deep {
        if let problem = deep.problem {
          print("Deeper check: \(problem)")
        } else {
          print("Deeper check with \(deep.scanner): \(deep.filesScanned) files against Apple’s XProtect rules, \(deep.matches) matches.")
        }
      } else {
        print(SecurityText.scanners(report.scanners))
      }
      if !report.findings.isEmpty { print("") }
      for finding in report.findings {
        print("\(SecurityText.mark(finding.risk))  \(finding.title)")
        print("            \(finding.detail)")
        if let path = finding.path { print("            \(Redactor.tilde(path))") }
      }
      if !report.unsignedApps.isEmpty {
        let names = report.unsignedApps
        print("\n\(names.count) \(names.count == 1 ? "app isn’t" : "apps aren’t") signed by a known developer and \(names.count == 1 ? "wasn’t" : "weren’t") downloaded, as shortcuts and apps made on this Mac are:")
        print("  \(names.joined(separator: ", "))")
      }
      print("\n\(MalwareScanner.limits)")
    }
  }
}

struct SecurityPersistence: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "persistence",
    abstract: "List everything set to start by itself, who signed it and what stands out. Read only.",
    discussion: """
      Covers launch agents and daemons, helper tools, system extensions and configuration \
      profiles for the whole Mac. Your own login items come from macOS’s list, which needs \
      --login-items; Glade never looks inside your LaunchAgents folder.
      """
  )

  @OptionGroup var output: OutputOptions

  @Flag(name: .customLong("login-items"), help: "Also read macOS’s list of login and background items. macOS asks for an administrator’s password, so use it only at the Mac.")
  var loginItems = false

  @Flag(name: .long, help: "List every item, not only those worth a look.")
  var all = false

  struct Output: Encodable {
    var summary: String
    var loginItemsRead: Bool
    var skippedProtected: Int
    var items: [PersistenceAudit.Item]
  }

  func run() async throws {
    let audit = await PersistenceAudit.run(options: .init(askForLoginItems: loginItems))
    let report = Output(summary: audit.sentence, loginItemsRead: audit.loginItemsRead, skippedProtected: audit.skippedProtected, items: audit.items)
    emit(report, json: output.json) {
      print(audit.sentence)
      if !audit.loginItemsRead {
        print("Login items you added yourself aren’t listed: macOS asks for a password first (--login-items).")
      }
      let shown = all ? audit.items : audit.items.filter { $0.risk > .clean }
      if !shown.isEmpty { print("") }
      for item in shown {
        let signer = item.signing?.title ?? item.developer ?? ""
        print("\(SecurityText.mark(item.risk))  \(SecurityText.pad(item.source.title, 17)) \(item.name)\(signer.isEmpty ? "" : "  ·  \(signer)")")
        for reason in item.reasons { print("            \(reason)") }
        if all || item.risk > .clean, let executable = item.executable { print("            \(Redactor.tilde(executable))") }
      }
      if !all, audit.items.count > shown.count {
        print("\n\(audit.items.count - shown.count) more with nothing to note (--all lists them).")
      }
    }
  }
}

struct SecurityPermissions: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "permissions",
    abstract: "Show which apps have privacy permissions such as Full Disk Access and Screen Recording. Read only.",
    discussion: """
      Reads the Mac-wide privacy database, which needs Full Disk Access for \(Brand.name). \
      Camera, microphone, folder and automation choices are kept in your own privacy \
      database, which Glade never opens; see those in System Settings › Privacy & Security.
      """
  )

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let audit = AppPermissionsAudit.current()
    emit(audit, json: output.json) {
      guard !audit.needsFullDiskAccess else {
        print("Glade needs Full Disk Access to read which apps have privacy permissions.")
        print("Turn it on in System Settings › Privacy & Security › Full Disk Access, then run this again.")
        return
      }
      for group in audit.groups {
        if group.grants.isEmpty, group.keptPerUser {
          print("\(group.title): see System Settings (kept in your own privacy settings, which Glade doesn’t open)")
          continue
        }
        print("\(group.title) (\(group.grants.count))")
        for grant in group.grants {
          let extra = [grant.access == .limited ? "limited" : nil, grant.detail].compactMap { $0 }.joined(separator: ", ")
          print("  \(grant.name)\(extra.isEmpty ? "" : "  ·  \(extra)")")
        }
      }
    }
  }
}
