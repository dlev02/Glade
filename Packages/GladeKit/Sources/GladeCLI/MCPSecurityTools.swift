import Foundation
import GladeKit

/// The security tools offered to agents. All read only. Paths have the home folder
/// shortened, profile lines carry no account name, and nothing that needs a person at
/// the Mac (macOS’s password prompt for login items) is ever started from here.
extension MCPTools {
  static let security: [MCPTool] = [
    MCPTool(
      name: "glade_security",
      description: "macOS's own protections on this Mac: FileVault, Gatekeeper, System Integrity Protection, the firewall and stealth mode, XProtect (Apple's malware protection) and automatic security updates. Each says enabled, disabled (an ordinary choice), warning (off and worth a look) or unknown, with the System Settings link where it is changed. Set scan to true for a malware check as well (about 30 seconds): XProtect's recent log, startup items, unsigned or altered apps, suspicious downloads and hidden programs in the temporary and Shared folders. Read only: nothing is removed or switched, nothing leaves the Mac, and protected areas are never looked at. It is not an antivirus and cannot promise a Mac is clean; say so. To fix something, tell the person which System Settings pane to open.",
      schema: #"{"type":"object","properties":{"scan":{"type":"boolean","description":"Also run the malware check (about 30 seconds)."},"deep":{"type":"boolean","description":"With scan: also run Apple's XProtect rules using YARA-X or YARA, only if the person already installed one."}},"additionalProperties":false}"#,
      readOnly: true
    ) { arguments in
      struct Finding: Encodable {
        var kind: String
        var risk: String
        var title: String
        var detail: String
        var location: String?
        var whatThePersonCanDo: [String]
      }
      struct Scan: Encodable {
        var summary: String
        var checked: MalwareScanner.Checked
        var findings: [Finding]
        var appsNotSignedByADeveloperAndNotDownloaded: [String]
        var deep: MalwareScanner.DeepScan?
        var loginItemsRead: Bool
        var limits: String
      }
      struct Report: Encodable {
        var summary: String
        var checks: [SecurityCheck]
        var xprotect: XProtectStatus
        var installedScanners: [String]
        var scan: Scan?
      }
      guard arguments["scan"]?.bool == true else {
        let posture = await SecurityPosture.current()
        return JSONFiles.string(Report(
          summary: posture.sentence, checks: posture.checks, xprotect: posture.xprotect,
          installedScanners: LocalScanner.detect().filter(\.installed).map(\.title), scan: nil
        ))
      }
      async let reading = SecurityPosture.current()
      let report = await MalwareScanner.run(options: .init(deep: arguments["deep"]?.bool ?? false))
      let posture = await reading
      let findings = report.findings.map { finding in
        Finding(
          kind: finding.kind.rawValue, risk: finding.risk.rawValue, title: finding.title, detail: finding.detail,
          location: finding.path.map(Redactor.tilde),
          whatThePersonCanDo: finding.actions.map { action in
            switch action {
            case .reveal: "Look at it in Finder"
            case .loginItems: "System Settings › General › Login Items & Extensions"
            case .profiles: "System Settings › General › Device Management"
            case .softwareUpdate: "System Settings › General › Software Update"
            }
          }
        )
      }
      return JSONFiles.string(Report(
        summary: posture.sentence, checks: posture.checks, xprotect: report.xprotect,
        installedScanners: report.scanners.filter(\.installed).map(\.title),
        scan: Scan(
          summary: report.sentence, checked: report.checked, findings: findings,
          appsNotSignedByADeveloperAndNotDownloaded: report.unsignedApps, deep: report.deep,
          loginItemsRead: report.persistence.loginItemsRead, limits: MalwareScanner.limits
        )
      ))
    },
    MCPTool(
      name: "glade_persistence",
      description: "Everything set to start by itself for the whole Mac: launch agents and daemons, privileged helper tools, system extensions and configuration profiles, with who signed each program (Apple, a named developer, nobody) and a risk of clean, review or suspicious with plain reasons (unsigned or altered program, program missing, runs from a temporary, Shared or hidden folder, downloads and runs a script). Read only; nothing is disabled or removed. The person's own login items are not included: macOS asks for a password to list them, so they must run `glade security persistence --login-items` themselves. Suspicious is a sign, not proof. To switch an item off, point the person to System Settings › General › Login Items & Extensions.",
      schema: #"{"type":"object","properties":{"all":{"type":"boolean","description":"Include items with nothing to note (default: only review and suspicious)."}},"additionalProperties":false}"#,
      readOnly: true
    ) { arguments in
      struct Item: Encodable {
        var kind: String
        var name: String
        var developer: String?
        var signedBy: String?
        var program: String?
        var enabled: Bool?
        var risk: String
        var reasons: [String]
      }
      struct Report: Encodable {
        var summary: String
        var total: Int
        var suspicious: Int
        var review: Int
        var loginItemsRead: Bool
        var passedOverAsProtected: Int
        var items: [Item]
      }
      let audit = await PersistenceAudit.run()
      let shown = arguments["all"]?.bool == true ? audit.items : audit.items.filter { $0.risk > .clean }
      return JSONFiles.string(Report(
        summary: audit.sentence, total: audit.items.count, suspicious: audit.suspicious.count, review: audit.review.count,
        loginItemsRead: audit.loginItemsRead, passedOverAsProtected: audit.skippedProtected,
        items: shown.map { item in
          Item(
            kind: item.source.title, name: item.name, developer: item.developer, signedBy: item.signing?.title,
            program: item.executable.map(Redactor.tilde), enabled: item.enabled, risk: item.risk.rawValue, reasons: item.reasons
          )
        }
      ))
    },
    MCPTool(
      name: "glade_permissions",
      description: "Which apps hold Mac-wide privacy permissions: Full Disk Access, Screen Recording, Accessibility and Input Monitoring, each allowed or limited, with the System Settings link for the group. Read only, from the Mac-wide privacy database, which needs Full Disk Access for Glade; without it needsFullDiskAccess is true and the person must turn it on in System Settings. Groups marked keptPerUser (Camera, Microphone, Files & Folders, Automation) live in the person's own privacy database, which Glade never opens, so an empty list there does not mean no app has the permission: send the person to System Settings › Privacy & Security. Glade cannot grant or revoke anything.",
      schema: #"{"type":"object","properties":{},"additionalProperties":false}"#, readOnly: true
    ) { _ in
      struct Grant: Encodable {
        var app: String
        var bundleID: String?
        var access: String
        var detail: String?
      }
      struct Group: Encodable {
        var permission: String
        var whatItAllows: String
        var settingsURL: String
        var keptPerUser: Bool
        var apps: [Grant]
      }
      struct Report: Encodable {
        var needsFullDiskAccess: Bool
        var fullDiskAccessURL: String
        var groups: [Group]
      }
      let audit = AppPermissionsAudit.current()
      return JSONFiles.string(Report(
        needsFullDiskAccess: audit.needsFullDiskAccess, fullDiskAccessURL: audit.fullDiskAccessURL,
        groups: audit.groups.map { group in
          Group(
            permission: group.title, whatItAllows: group.detail, settingsURL: group.settingsURL, keptPerUser: group.keptPerUser,
            apps: group.grants.map { Grant(app: $0.name, bundleID: $0.bundleID, access: $0.access.rawValue, detail: $0.detail) }
          )
        }
      ))
    },
  ]
}
