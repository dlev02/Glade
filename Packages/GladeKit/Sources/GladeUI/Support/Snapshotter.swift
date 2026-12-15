import AppKit
import GladeKit
import SwiftUI
import WebKit

/// Draws the same bundled page and sample model as a running window.
public enum Snapshotter {
  /// Every screen that can be drawn, by name.
  public static let screens: [String] = [
    "assistant", "assistant-advice", "assistant-empty", "assistant-littlesnitch",
    "assistant-min", "assistant-noai", "assistant-problem", "assistant-proposal",
    "assistant-proposal-confirm", "assistant-proposal-done", "assistant-proposal-noreview",
    "assistant-thinking",
    "battery", "battery-none", "battery-on-battery", "battery-technical", "battery-week",
    "history", "history-empty", "history-min", "history-selected",
    "menubar", "menubar-calm",
    "network", "network-uploading", "network-weak",
    "overview", "overview-battery", "overview-storage", "overview-usage",
    "performance", "performance-empty", "performance-everything", "performance-maintenance", "performance-pressure",
    "performance-relief", "performance-selected", "performance-suggestions",
    "popover-battery", "popover-suggestion",
    "quickopen", "quickopen-search",
    "security", "security-attention", "security-attention-malware", "security-malware", "security-permissions",
    "settings", "settings-advanced", "settings-alerts", "settings-assistant",
    "settings-general", "settings-network", "settings-protection", "settings-report",
    "settings-search", "setup", "setup-done",
    "storage", "storage-advice", "storage-apps", "storage-bursts", "storage-confirm",
    "storage-duplicates", "storage-empty", "storage-everything", "storage-extensions",
    "storage-inspector", "storage-leftovers", "storage-map", "storage-map-grew",
    "storage-map-unused", "storage-minimum", "storage-photos", "storage-photos-library",
    "storage-review", "storage-scanning", "storage-screenshots", "storage-updates",
    "window", "window-battery", "window-network", "window-security",
  ]

  /// The Storage tab, and the part of it, that a screen opens on.
  static let storageTabs: [String: String] = [
    "storage-map": "map", "storage-map-grew": "map:grew", "storage-map-unused": "map:unused",
    "storage-duplicates": "photos:duplicates", "storage-photos": "photos:similar",
    "storage-bursts": "photos:bursts", "storage-screenshots": "photos:screenshots",
    "storage-photos-library": "photos:library",
    "storage-apps": "apps:apps", "storage-updates": "apps:updates", "storage-leftovers": "apps:leftovers",
    "storage-extensions": "apps:extensions",
  ]

  public enum SnapshotError: Error, LocalizedError {
    case unknownScreen(String)
    case couldNotDraw

    public var errorDescription: String? {
      switch self {
      case .unknownScreen(let name): "Unknown screen “\(name)”. Run `snapshot list` for the names."
      case .couldNotDraw: "The screen couldn’t be drawn."
      }
    }
  }

  /// - Parameters:
  ///   - screen: One of `screens`. `window` is the whole main window showing `section`.
  ///   - live: Use this Mac’s real last scan and a real network reading instead of made-up ones.
  public static func render(
    screen: String, section: AppModel.Section = .overview, size: CGSize, dark: Bool, live: Bool, to url: URL
  ) async throws {
    guard screens.contains(screen) else { throw SnapshotError.unknownScreen(screen) }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    application.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

    let model = AppModel(live: false)
    var sample = await SampleData.capture(demoOnly: !live)
    if live, let scan = ScanEngine.loadLast() { sample.scan = scan }
    if screen == "performance-suggestions" || (screen == "performance-relief" && sample.suggestions.isEmpty) {
      sample.suggestions = SampleData.sampleSuggestions(apps: sample.apps)
    }
    if screen == "history-empty" { sample.receipts = [] }
    if screen == "assistant-noai" {
      sample.providers = sample.providers.map { status in
        var copy = status
        if copy.state == .ready {
          copy.state = copy.isLocal ? .unavailable(reason: "Apple Intelligence is turned off in System Settings.") : .notInstalled
        }
        return copy
      }
    }
    // loadSample sets isDemo after populating the model. Defer the conversation
    // until then so its didSet never persists sample messages.
    let messages = sample.messages
    sample.messages = []
    model.loadSample(sample)
    if live {
      if let savedUsage = DiskUsageMeter.loadLast() {
        model.usage = savedUsage
      } else {
        let volumes = await DiskUsageMeter.systemVolumes()
        let total = volumes.reduce(Int64(0)) { $0 + $1.bytes }
        if total > 0 { model.systemVolumesBytes = total }
      }
    } else if screen == "overview" {
      model.usage = AppModel.sampleUsage(volume: model.snapshot?.disk ?? .current())
    }
    model.messages = messages
    model.loadNetworkSample(live ? await SampleData.liveNetwork() : SampleData.sampleNetwork(.healthy))
    model.section = screen.split(separator: "-").compactMap { AppModel.Section(rawValue: String($0)) }.first ?? section
    if screen == "window-battery" { model.section = .battery }
    if screen == "window-network" { model.section = .network }
    if screen == "window-security" { model.section = .security }
    if live, model.section == .security {
      model.loadSecuritySample(await SampleData.liveSecurity())
    } else {
      model.loadSecuritySample(SampleData.sampleSecurity(screen.hasPrefix("security-attention") ? .attention : .healthy))
    }
    model.loadBatterySample(SampleData.sampleBattery(.charging))

    // The native menu bar preview never needs a WebContent process.
    if screen.hasPrefix("menubar") || screen.hasPrefix("popover") {
      let overrides = menuOverrides(for: screen, model: model)
      let content = MenuBarView()
        .environment(model)
        .environment(\.screenOverrides, overrides)
        .accent(model.tint)
        .environment(\.colorScheme, dark ? .dark : .light)
        .frame(width: size.width, height: size.height)
      let host = NSHostingView(rootView: content)
      host.frame = CGRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw SnapshotError.couldNotDraw }
      host.cacheDisplay(in: host.bounds, to: bitmap)
      guard let data = bitmap.representation(using: .png, properties: [:]) else { throw SnapshotError.couldNotDraw }
      try data.write(to: url, options: .atomic)
      return
    }

    switch screen {
    case "overview-usage":
      model.usage = AppModel.sampleUsage(volume: model.snapshot?.disk ?? .current())
    case "performance-relief":
      model.openRelief()
    case "network", "window-network":
      model.networkSetupAsked = true
    case "network-uploading":
      model.loadNetworkSample(SampleData.sampleNetwork(.uploading))
      model.networkSetupAsked = true
    case "network-weak":
      model.loadNetworkSample(SampleData.sampleNetwork(.weakWiFi))
      model.networkSetupAsked = true
    case "battery-none":
      model.loadBatterySample(SampleData.sampleBattery(.noBattery))
    case "battery-technical", "battery-on-battery", "overview-battery", "popover-battery":
      model.loadBatterySample(SampleData.sampleBattery(.onBattery))
      if screen == "battery-technical" { model.config.battery.detail = .technical }
    case "setup", "setup-done":
      model.showsSetup = true
    case "storage-empty":
      model.scan = nil
    case "storage-map", "storage-map-grew", "storage-map-unused":
      model.usage = AppModel.sampleUsage(volume: model.snapshot?.disk ?? .current())
    case "storage-photos-library":
      model.scanPhotoLibrary()
    case "storage-updates":
      model.checkAppUpdates()
    case "assistant-empty":
      model.messages = []
    case "assistant-thinking":
      model.messages.append(.init(role: .person, text: "What’s using my memory?"))
      model.assistantState = .thinking("Thinking…")
    case "assistant-problem":
      model.messages.append(contentsOf: [
        .init(role: .person, text: "Why is my Mac slow right now?"),
        .init(role: .problem, text: "Claude Code didn’t answer within 180 seconds."),
      ])
    case _ where screen.hasPrefix("assistant-proposal"):
      if let scan = model.scan {
        let card = ProposalState(SampleData.sampleProposal(scan: scan, reviewed: screen != "assistant-proposal-noreview"))
        let message = AppModel.Message(role: .assistant, text: card.proposal.answer, proposal: card)
        model.messages = [.init(role: .person, text: card.proposal.request), message]
        if screen == "assistant-proposal-confirm" { _ = model.reviewRemoval(in: message.id) }
      }
    default: break
    }

    let frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    let bridge = GladeBridge(model: model, updater: UpdaterHooks(), snapshot: screen)
    let view = bridge.makeView(frame: frame, dark: dark)
    window.contentView = view
    window.appearance = application.appearance
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderBack(nil)
    defer {
      bridge.stop()
      window.orderOut(nil)
    }

    let deadline = ContinuousClock.now + .seconds(3)
    while ContinuousClock.now < deadline {
      let ready = (try? await view.evaluateJavaScript(
        "window.__gladeReady === true && Array.from(document.images).every(i => i.complete)"
      )) as? Bool == true
      if ready {
        try await Task.sleep(for: .milliseconds(150))
        try await WebWindowHost.writePNG(view, to: url)
        return
      }
      try await Task.sleep(for: .milliseconds(40))
    }
    throw SnapshotError.couldNotDraw
  }

  private static func menuOverrides(for screen: String, model: AppModel) -> ScreenOverrides {
    switch screen {
    case "menubar":
      if let app = model.apps.filter({ $0.kind == .app }).max(by: { $0.memoryBytes < $1.memoryBytes }) {
        let json: [String: Any] = [
          "id": "quitIdleApp:\(app.id)", "kind": "quitIdleApp", "appID": app.id, "appName": app.name,
          "title": "Quit \(app.name)",
          "reason": "Not used for 3 hours and holding \(Format.bytes(app.memoryBytes)) of memory.",
          "facts": "Idle 3 h · \(Format.bytes(app.memoryBytes))",
          "frees": ["memoryBytes": app.memoryBytes, "cpuPercent": 0.4],
          "confidence": "high", "actionable": true,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: json),
           let suggestion = try? JSONDecoder().decode(PerformanceSuggestion.self, from: data) {
          return ScreenOverrides(suggestions: [suggestion])
        }
      }
      return ScreenOverrides(suggestions: [])
    case "popover-suggestion":
      return ScreenOverrides(suggestions: SampleData.sampleSuggestions(apps: model.apps))
    case "popover-battery":
      model.loadBatterySample(SampleData.sampleBattery(.onBattery))
      return ScreenOverrides(suggestions: [])
    default:
      return ScreenOverrides(suggestions: [])
    }
  }
}
