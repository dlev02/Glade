import Foundation

/// Made-up security readings for screenshots and sample data, the same on any Mac.
/// They go through the same parsers and judgements as real ones, so the wording matches.
public enum SecuritySample {
  public enum Scene: String, Sendable {
    /// Everything on, nothing found.
    case healthy
    /// A protection off and a startup item that looks wrong.
    case attention
  }

  public struct Readings: Sendable {
    public var posture: SecurityPosture
    public var persistence: PersistenceAudit
    public var permissions: AppPermissionsAudit
    public var report: MalwareScanner.Report
    public var scanners: [LocalScanner]
  }

  public static func readings(_ scene: Scene, now: Date = Date()) -> Readings {
    let attention = scene == .attention
    let day: TimeInterval = 86_400
    var log = XProtectStatus.LogSummary()
    log.entries = 18_240
    log.from = now.addingTimeInterval(-6 * day)
    log.to = now.addingTimeInterval(-240)
    log.filesChecked = 4_312
    log.backgroundScans = 27
    log.lastBackgroundScan = now.addingTimeInterval(-5 * 3600)
    log.lastUpdateCheck = now.addingTimeInterval(-9 * 3600)
    log.updateResult = "Already up to date"
    let xprotect = XProtectStatus(
      version: "5377", installed: now.addingTimeInterval(-12 * day), bundleVersion: "5377",
      launchScans: true, backgroundScans: true, log: log
    )
    var quick = xprotect
    quick.log = nil
    let posture = SecurityPosture(
      read: now,
      checks: [
        SecurityPosture.fileVault("FileVault is On."),
        SecurityPosture.gatekeeper(attention ? "assessments disabled" : "assessments enabled"),
        SecurityPosture.integrity("System Integrity Protection status: enabled."),
        SecurityPosture.xprotect(quick),
        SecurityPosture.updates([:]),
        SecurityPosture.firewall("Firewall is disabled. (State = 0)"),
        SecurityPosture.stealth("Firewall stealth mode is off"),
      ],
      xprotect: quick
    )

    let persistence = PersistenceAudit(read: now, items: startupItems(attention: attention), loginItemsRead: true, skippedProtected: 0)
    var findings = persistence.items.filter { $0.risk > .clean }.map(MalwareScanner.finding(for:))
    findings.append(MalwareScanner.Finding(
      id: "download:sample-installer", kind: .download, risk: .review, title: "install-fonts.command",
      detail: "A script downloaded from the internet. Run it only if you were expecting it.",
      path: "/Users/Shared/Sample/Downloads/install-fonts.command", actions: [.reveal], mayTrash: true
    ))
    if attention {
      findings.append(MalwareScanner.Finding(
        id: "download:sample-disguised", kind: .download, risk: .suspicious, title: "Invoice 2041.pdf.app",
        detail: "Its name makes it look like a document, but it is a program. It was downloaded from the internet and no known developer signed it.",
        path: "/Users/Shared/Sample/Downloads/Invoice 2041.pdf.app", actions: [.reveal], mayTrash: true
      ))
    }
    findings.sort { ($0.risk, $1.title.lowercased()) > ($1.risk, $0.title.lowercased()) }
    let scanners = [
      LocalScanner(id: "yr", title: "YARA-X", path: nil, readsAppleRules: true),
      LocalScanner(id: "yara", title: "YARA", path: nil, readsAppleRules: true),
      LocalScanner(id: "clamscan", title: "ClamAV", path: nil, readsAppleRules: false),
    ]
    let report = MalwareScanner.Report(
      started: now.addingTimeInterval(-1_800), finished: now.addingTimeInterval(-1_772), findings: findings,
      checked: .init(apps: 86, downloads: 214, otherFiles: 37, startupItems: persistence.items.count, skippedProtected: 3),
      xprotect: xprotect, persistence: persistence, scanners: scanners, unsignedApps: ["Hex Viewer", "Menu Weather"]
    )
    return Readings(posture: posture, persistence: persistence, permissions: permissions(now: now), report: report, scanners: scanners)
  }

  private static func startupItems(attention: Bool) -> [PersistenceAudit.Item] {
    func signed(_ name: String, team: String) -> CodeSigning {
      .developerSigned(teamID: team, authority: "Developer ID Application: \(name) (\(team))")
    }
    func item(
      _ source: PersistenceAudit.Source, _ name: String, developer: String? = nil, path: String?, executable: String?,
      arguments: [String] = [], signing: CodeSigning?, enabled: Bool? = nil, settings: SettingsPane? = nil
    ) -> PersistenceAudit.Item {
      let assessment = PersistenceRisk.assess(name: name, executable: executable, arguments: arguments, signing: signing)
      return PersistenceAudit.Item(
        id: "\(source.rawValue):\(name)", source: source, name: name, developer: developer, path: path, executable: executable,
        arguments: arguments, signing: signing, enabled: enabled, risk: assessment.risk, reasons: assessment.reasons, settings: settings
      )
    }
    var items = [
      item(.launchDaemon, "com.docker.vmnetd", developer: "Docker Inc", path: "/Library/LaunchDaemons/com.docker.vmnetd.plist",
           executable: "/Library/PrivilegedHelperTools/com.docker.vmnetd", signing: signed("Docker Inc", team: "9BNSXJN65R"), enabled: true),
      item(.launchDaemon, "com.microsoft.autoupdate.helper", developer: "Microsoft Corporation",
           path: "/Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist",
           executable: "/Library/PrivilegedHelperTools/com.microsoft.autoupdate.helper",
           signing: signed("Microsoft Corporation", team: "UBF8T346G9"), enabled: true),
      item(.launchAgent, "us.zoom.updater.login.check", developer: "Zoom Video Communications, Inc.",
           path: "/Library/LaunchAgents/us.zoom.updater.login.check.plist",
           executable: "/Applications/zoom.us.app/Contents/Library/LaunchServices/us.zoom.ZoomDaemon",
           signing: signed("Zoom Video Communications, Inc.", team: "BJ4HAAB9B3"), enabled: true),
      item(.loginItem, "Raycast", developer: "Raycast Technologies Inc.", path: "/Applications/Raycast.app",
           executable: "/Applications/Raycast.app", signing: signed("Raycast Technologies Inc.", team: "SY64MV22J9"),
           enabled: true, settings: .loginItems),
      item(.loginItem, "Rectangle", developer: "Ryan Hanson", path: "/Applications/Rectangle.app",
           executable: "/Applications/Rectangle.app", signing: signed("Ryan Hanson", team: "XSYZ3E4B7D"),
           enabled: false, settings: .loginItems),
      item(.launchAgent, "com.example.printhelper", path: "/Library/LaunchAgents/com.example.printhelper.plist",
           executable: "/Library/Application Support/Example Print/PrintHelper", signing: .missingBinary, enabled: true),
    ]
    items += PersistenceAudit.parseSystemExtensions(
      "*\t*\tMLZF7K7B5R\tat.obdev.littlesnitch.networkextension (6.0/6400)\tLittle Snitch Network Extension\t[activated enabled]"
    )
    items += PersistenceAudit.parseProfiles("sample[1] attribute: profileIdentifier: com.apple.ManagedSettings.macOS.sample")
    if attention {
      items.append(item(
        .launchDaemon, "com.example.softwareupdate.agent", path: "/Library/LaunchDaemons/com.example.softwareupdate.agent.plist",
        executable: "/Users/Shared/.cache/updater", arguments: ["--silent"], signing: .unsigned, enabled: true
      ))
      items += PersistenceAudit.parseProfiles("sample[2] attribute: profileIdentifier: com.example.browser.settings")
    }
    return items.sorted { ($0.risk, $1.name.lowercased()) > ($1.risk, $0.name.lowercased()) }
  }

  private static func permissions(now: Date) -> AppPermissionsAudit {
    let month: Int64 = 30 * 86_400
    let stamp = Int64(now.timeIntervalSince1970)
    let apps: [String: (name: String, path: String)] = [
      "com.apple.Terminal": ("Terminal", "/System/Applications/Utilities/Terminal.app"),
      "com.raycast.macos": ("Raycast", "/Applications/Raycast.app"),
      "com.knollsoft.Rectangle": ("Rectangle", "/Applications/Rectangle.app"),
      "us.zoom.xos": ("zoom.us", "/Applications/zoom.us.app"),
      "com.tinyspeck.slackmacgap": ("Slack", "/Applications/Slack.app"),
      "com.docker.docker": ("Docker", "/Applications/Docker.app"),
    ]
    func row(_ service: String, _ client: String, limited: Bool = false, months: Int64) -> AppPermissionsAudit.Row {
      AppPermissionsAudit.Row(
        service: service, client: client, clientType: 0, authValue: limited ? 3 : 2, target: nil, modified: stamp - months * month
      )
    }
    let rows = [
      row("kTCCServiceSystemPolicyAllFiles", "com.apple.Terminal", months: 9),
      row("kTCCServiceSystemPolicyAllFiles", "com.docker.docker", months: 5),
      row("kTCCServiceScreenCapture", "us.zoom.xos", months: 7),
      row("kTCCServiceScreenCapture", "com.tinyspeck.slackmacgap", limited: true, months: 3),
      row("kTCCServiceAccessibility", "com.raycast.macos", months: 11),
      row("kTCCServiceAccessibility", "com.knollsoft.Rectangle", months: 14),
      row("kTCCServiceListenEvent", "com.raycast.macos", months: 11),
    ]
    return AppPermissionsAudit(
      read: now, needsFullDiskAccess: false, groups: AppPermissionsAudit.groups(from: rows) { apps[$0] },
      fullDiskAccessURL: FullDiskAccess.settingsURL.absoluteString
    )
  }
}
