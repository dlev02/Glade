import Foundation

/// macOS’s own protections on this Mac: what is on, what is off and where each is
/// changed. Every reading comes from a tool that ships with macOS, run without
/// administrator rights, and nothing here changes a setting.
public struct SecurityPosture: Codable, Sendable {
  public var read: Date
  public var checks: [SecurityCheck]
  public var xprotect: XProtectStatus

  public init(read: Date, checks: [SecurityCheck], xprotect: XProtectStatus) {
    self.read = read
    self.checks = checks
    self.xprotect = xprotect
  }

  /// The protections that are off or partly off and worth a look.
  public var attention: [SecurityCheck] { checks.filter { $0.status == .warning } }

  /// One line for the top of the section.
  public var sentence: String {
    let worth = attention
    if worth.isEmpty {
      return checks.contains { $0.status == .unknown } ? "macOS’s protections look fine; a few couldn’t be checked." : "macOS’s protections are on."
    }
    if worth.count == 1 { return "\(worth[0].title) is worth a look." }
    return "\(worth.count) protections are worth a look."
  }

  /// - Parameter includeLog: Also read XProtect’s recent log, which takes ten seconds or so.
  public static func current(includeLog: Bool = false, now: Date = Date()) async -> SecurityPosture {
    async let fileVaultOutput = output("/usr/bin/fdesetup", ["status"])
    async let gatekeeperOutput = output("/usr/sbin/spctl", ["--status"])
    async let integrityOutput = output("/usr/bin/csrutil", ["status"])
    async let firewallOutput = output("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])
    async let stealthOutput = output("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getstealthmode"])
    async let updatesOutput = output("/usr/bin/defaults", ["export", "/Library/Preferences/com.apple.SoftwareUpdate", "-"], errors: false)
    async let xprotectStatus = XProtectStatus.current(includeLog: includeLog)

    let xprotect = await xprotectStatus
    let preferences = await updatesOutput.flatMap {
      try? PropertyListSerialization.propertyList(from: Data($0.utf8), format: nil) as? [String: Any]
    }
    let checks = [
      fileVault(await fileVaultOutput),
      gatekeeper(await gatekeeperOutput),
      integrity(await integrityOutput),
      self.xprotect(xprotect),
      updates(preferences),
      firewall(await firewallOutput),
      stealth(await stealthOutput),
    ]
    let unknown = checks.filter { $0.status == .unknown }.map(\.id)
    if !unknown.isEmpty { Log.info(.security, "Couldn’t read \(unknown.joined(separator: ", "))") }
    return SecurityPosture(read: now, checks: checks, xprotect: xprotect)
  }

  /// A tool’s output, or nothing when it is missing, failed to start or ran out of time.
  /// Several of these report through their exit status too, so that isn’t checked.
  private static func output(_ tool: String, _ arguments: [String], errors: Bool = true) async -> String? {
    guard let result = try? await Shell.run(tool, arguments, timeout: 8, quiet: true), !result.timedOut else { return nil }
    let text = (errors ? result.stdout + "\n" + result.stderr : result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
  }

  // MARK: Parsing

  static let couldNotCheck = "Couldn’t check"

  /// `fdesetup status`: "FileVault is On.", "FileVault is Off.", or encryption under way.
  static func fileVault(_ output: String?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "filevault", title: "FileVault", status: .unknown, summary: couldNotCheck,
      detail: "Encrypts everything on this Mac’s disk, so nobody can read it without your password.",
      settingsURL: SettingsPane.fileVault.url
    )
    guard let lower = output?.lowercased() else { return check }
    if lower.contains("encryption in progress") {
      check.status = .warning
      check.summary = percent(in: lower).map { "Turning on (\($0)%)" } ?? "Turning on"
    } else if lower.contains("decryption in progress") {
      check.status = .warning
      check.summary = "Turning off"
    } else if lower.contains("filevault is on") {
      check.status = .enabled
      check.summary = "On"
    } else if lower.contains("filevault is off") {
      check.status = .warning
      check.summary = "Off"
    }
    return check
  }

  /// `spctl --status`: "assessments enabled" or "assessments disabled".
  static func gatekeeper(_ output: String?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "gatekeeper", title: "Gatekeeper", status: .unknown, summary: couldNotCheck,
      detail: "Checks that an app comes from the App Store or a developer Apple knows before it opens.",
      settingsURL: SettingsPane.gatekeeper.url
    )
    guard let lower = output?.lowercased() else { return check }
    if lower.contains("assessments enabled") {
      check.status = .enabled
      check.summary = "On"
    } else if lower.contains("assessments disabled") {
      check.status = .warning
      check.summary = "Off"
    }
    return check
  }

  /// `csrutil status`: "System Integrity Protection status: enabled." A custom
  /// configuration reports "unknown" or lists parts that are off.
  static func integrity(_ output: String?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "sip", title: "System Integrity Protection", status: .unknown, summary: couldNotCheck,
      detail: "Stops anything, even an administrator, from changing macOS itself."
    )
    guard let lower = output?.lowercased(), let range = lower.range(of: "status:") else { return check }
    let state = lower[range.upperBound...].trimmingCharacters(in: .whitespaces)
    if state.hasPrefix("enabled"), !lower.contains("custom configuration") {
      check.status = .enabled
      check.summary = "On"
    } else if state.hasPrefix("disabled") {
      check.status = .warning
      check.summary = "Off"
      check.detail += " It is switched back on from macOS Recovery."
    } else {
      check.status = .warning
      check.summary = "Partly on"
      check.detail += " It is switched back on from macOS Recovery."
    }
    return check
  }

  /// `socketfilterfw --getglobalstate`: "Firewall is enabled. (State = 1)". State 2
  /// blocks every incoming connection.
  static func firewall(_ output: String?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "firewall", title: "Firewall", status: .unknown, summary: couldNotCheck,
      detail: "Blocks incoming connections from other computers that you haven’t allowed.",
      settingsURL: SettingsPane.firewall.url
    )
    guard let lower = output?.lowercased() else { return check }
    if lower.contains("state = 2") || lower.contains("block all") {
      check.status = .enabled
      check.summary = "On, blocking all incoming connections"
    } else if lower.contains("state = 1") || lower.contains("firewall is enabled") {
      check.status = .enabled
      check.summary = "On"
    } else if lower.contains("state = 0") || lower.contains("firewall is disabled") {
      check.status = .disabled
      check.summary = "Off"
    }
    return check
  }

  /// `socketfilterfw --getstealthmode`: "Firewall stealth mode is on", or the older
  /// "Stealth mode enabled".
  static func stealth(_ output: String?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "stealth", title: "Stealth Mode", status: .unknown, summary: couldNotCheck,
      detail: "Stops this Mac answering probes from other computers, so it is harder to find on a network.",
      settingsURL: SettingsPane.firewall.url
    )
    guard let lower = output?.lowercased(), lower.contains("stealth") else { return check }
    if lower.contains("mode is on") || lower.contains("mode enabled") {
      check.status = .enabled
      check.summary = "On"
    } else if lower.contains("mode is off") || lower.contains("mode disabled") {
      check.status = .disabled
      check.summary = "Off"
    }
    return check
  }

  static func xprotect(_ status: XProtectStatus) -> SecurityCheck {
    var check = SecurityCheck(
      id: "xprotect", title: "XProtect", status: .unknown, summary: couldNotCheck,
      detail: "Apple’s built-in malware protection. It checks apps as they open and scans this Mac in the background.",
      settingsURL: SettingsPane.softwareUpdate.url
    )
    let version = status.version ?? status.bundleVersion
    let definitions = version.map { "definitions \($0)" }
    switch (status.launchScans, status.backgroundScans) {
    case (true?, true?):
      check.status = .enabled
      check.summary = ["On", definitions].compactMap { $0 }.joined(separator: " · ")
    case (false?, false?):
      check.status = .warning
      check.summary = "Off"
    case (false?, _):
      check.status = .warning
      check.summary = "Not checking apps as they open"
    case (_, false?):
      check.status = .warning
      check.summary = "Background scans are off"
    default:
      // Older systems have no `xprotect status`; the definitions being there is all that can be said.
      if let definitions { check.summary = definitions.prefix(1).uppercased() + definitions.dropFirst() }
    }
    return check
  }

  /// The software update preferences. A missing key means macOS’s default, which is on.
  static func updates(_ preferences: [String: Any]?) -> SecurityCheck {
    var check = SecurityCheck(
      id: "updates", title: "Security Updates", status: .unknown, summary: couldNotCheck,
      detail: "Installs Apple’s security fixes and new XProtect definitions without waiting for you.",
      settingsURL: SettingsPane.softwareUpdate.url
    )
    guard let preferences else { return check }
    func isOn(_ key: String) -> Bool {
      if let value = preferences[key] as? Bool { return value }
      if let value = preferences[key] as? Int { return value != 0 }
      return true
    }
    var off: [String] = []
    if !isOn("AutomaticCheckEnabled") { off.append("checking for updates") }
    if !isOn("ConfigDataInstall") { off.append("XProtect definitions") }
    if !isOn("CriticalUpdateInstall") { off.append("security fixes") }
    if off.isEmpty {
      check.status = .enabled
      check.summary = "Automatic"
    } else {
      check.status = .warning
      check.summary = "Off for \(ListFormatter.localizedString(byJoining: off))"
    }
    return check
  }

  private static func percent(in text: String) -> Int? {
    guard let range = text.range(of: #"percent completed\s*=\s*([0-9]+)"#, options: .regularExpression) else { return nil }
    return Int(text[range].filter(\.isNumber))
  }
}
