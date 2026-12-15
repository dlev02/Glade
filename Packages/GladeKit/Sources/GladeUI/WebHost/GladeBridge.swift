import AppKit
import GladeKit
import Observation
import WebKit

/// One bridge per window. WebKit retains its message handler, so all references
/// from here back into the view hierarchy are weak.
final class GladeBridge: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
  let model: AppModel
  let updater: UpdaterHooks
  let snapshotName: String?
  weak var webView: WKWebView?
  var dragEvent: NSEvent?
  private(set) var dark = false
  private var watching: AppModel.Section?
  private var visible = false
  private var ready = false
  private var pending: Task<Void, Never>?
  private var observation = 0
  private var sent = SentState()
  private var queuedCommands = [Fields]()
  private static let commands: [Notification.Name: String] = [
    .gladeQuickOpen: "quickOpen", .gladeFind: "find", .gladeNewConversation: "newConversation",
    .gladeFocusComposer: "focusComposer", .gladeNavigateBack: "navigateBack", .gladeNavigateForward: "navigateForward",
    .gladeOpenSettings: "openSettings", .gladeReportProblem: "openReport", .gladeRevealFinding: "revealFinding",
    .gladeToggleInspector: "toggleInspector", .gladeToggleSidebar: "toggleSidebar",
  ]
  private static let immediateFlushMethods: Set<String> = [
    "nav.setSection",
    "copies.choose", "storage.setSelected", "storage.setLevel", "storage.resetSelection", "storage.focusClean", "storage.endCleanFocus",
    "relief.open", "relief.setChosen", "relief.dismiss",
    "maintenance.refresh", "maintenance.run",
    "settings.updateAppearance", "settings.updateConfig", "settings.addNote", "settings.removeNote", "settings.finishSetup",
    "assistant.clearConversation", "assistant.openConversation", "assistant.renameConversation",
    "assistant.setPinned", "assistant.setUnread", "assistant.deleteConversation", "assistant.deleteConversations",
    "assistant.setProposalTicked", "assistant.declineAction",
    "network.dismissSetup",
    "security.scan",
  ]

  init(model: AppModel, updater: UpdaterHooks, snapshot: String? = nil) {
    self.model = model
    self.updater = updater
    snapshotName = snapshot
    super.init()
    guard snapshot == nil else { return }
    for name in Self.commands.keys {
      NotificationCenter.default.addObserver(self, selector: #selector(command), name: name, object: nil)
    }
  }

  func makeView(frame: CGRect, dark: Bool) -> WKWebView {
    let resolved = snapshotName == nil ? resolvedDark() : dark
    if snapshotName == nil {
      NSApp.appearance = model.appearance.nsAppearance
    }
    let configuration = WKWebViewConfiguration()
    let themeScript = WKUserScript(
      source: "document.documentElement.dataset.theme='\(resolved ? "dark" : "light")';",
      injectionTime: .atDocumentStart, forMainFrameOnly: true
    )
    configuration.userContentController.addUserScript(themeScript)
    if snapshotName != nil {
      // A completely transparent window never receives animation frames. Give
      // the offscreen page a clock for hydration and layout without showing it.
      configuration.preferences.inactiveSchedulingPolicy = .none
      let clock = WKUserScript(source: """
        if (document.hidden) {
          window.requestAnimationFrame = callback => setTimeout(() => callback(performance.now()), 16)
          window.cancelAnimationFrame = id => clearTimeout(id)
        }
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
      configuration.userContentController.addUserScript(clock)
    }
    configuration.websiteDataStore = .nonPersistent()
    configuration.setURLSchemeHandler(AssetSchemeHandler(model: model), forURLScheme: AssetSchemeHandler.scheme)
    configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "glade")
    let view = GladeWebView(frame: frame, configuration: configuration)
    webView = view
    view.bridge = self
    if snapshotName == nil {
      // Use the same Stage Manager thumbnail check as native screens.
      let watcher = WindowVisibility.WatcherView()
      watcher.onChange = { [weak self] visible in
        guard let self, let window = self.webView?.window else { return }
        self.setVisible(visible && window.isVisible && !window.isMiniaturized)
      }
      view.addSubview(watcher)
    }
    view.navigationDelegate = self
    view.uiDelegate = self
    view.setValue(false, forKey: "drawsBackground")
    matchBackground(resolved)
    var url = URLComponents(string: "glade-app://ui/")!
    if let snapshotName { url.queryItems = [URLQueryItem(name: "snapshot", value: snapshotName)] }
    view.load(URLRequest(url: url.url!))
    return view
  }

  func syncAppearance() {
    guard snapshotName == nil else { return }
    let appearance = model.appearance.nsAppearance
    if NSApp.appearance !== appearance { NSApp.appearance = appearance }
    if let window = webView?.window, window.appearance !== appearance {
      window.appearance = appearance
    }
    matchBackground(resolvedDark())
  }

  private func resolvedDark() -> Bool {
    switch model.appearance {
    case .dark: true
    case .light: false
    case .system:
      NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
  }

  func matchBackground(_ dark: Bool) {
    let changed = self.dark != dark
    self.dark = dark
    let colour = dark
      ? NSColor(srgbRed: 17/255, green: 17/255, blue: 18/255, alpha: 1)
      : NSColor(srgbRed: 247/255, green: 247/255, blue: 245/255, alpha: 1)
    webView?.underPageBackgroundColor = colour
    webView?.window?.backgroundColor = colour
    if changed { schedule() }
  }

  func stop() {
    setVisible(false)
    ready = false
    pending?.cancel()
    observation += 1
    NotificationCenter.default.removeObserver(self)
    webView?.configuration.userContentController.removeScriptMessageHandler(forName: "glade", contentWorld: .page)
  }

  func setVisible(_ shown: Bool) {
    guard snapshotName == nil, visible != shown else { return }
    visible = shown
    updateWatchers()
    if shown { schedule() }
  }

  func applyConfig(_ config: GladeConfig) {
    let restart = watching == .network && model.config.network != config.network
    if restart { model.networkDisappeared() }
    model.config = config
    if restart { model.networkAppeared() }
  }

  func updateWatchers() {
    let next = visible && model.isLive ? model.section : nil
    guard next != watching else { return }
    switch watching {
    case .overview: model.surfaceDisappeared(detail: true)
    case .performance:
      model.trafficDisappeared()
      model.surfaceDisappeared(detail: true)
    case .battery: model.batteryDisappeared()
    case .network: model.networkDisappeared()
    default: break
    }
    watching = next
    switch next {
    case .overview: model.surfaceAppeared(detail: true)
    case .performance:
      model.surfaceAppeared(detail: true)
      model.trafficAppeared()
    case .battery: model.batteryAppeared()
    case .network: model.networkAppeared()
    case .security: model.securityAppeared()
    default: break
    }
  }

  private func initialState() -> AppStateSnapshot {
    observation += 1
    let generation = observation
    var initial = SentState()
    let value = withObservationTracking {
      model.webState(dark: dark, screen: snapshotName, recordingInto: &initial)
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self, self.observation == generation else { return }
        self.schedule()
      }
    }
    sent = initial
    return value
  }

  private func nextPatch(into candidate: inout SentState) -> Fields {
    observation += 1
    let generation = observation
    return withObservationTracking {
      model.webPatch(dark: dark, screen: snapshotName, sent: &candidate)
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self, self.observation == generation else { return }
        self.schedule()
      }
    }
  }

  // Background demo windows still receive drive commands in Stage Manager.
  // They use fixture data, so keeping them in sync starts no live watchers.
  private var receivesUpdates: Bool { visible || (snapshotName == nil && model.isDemo) }

  func schedule() {
    guard ready, receivesUpdates, pending == nil else { return }
    pending = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(100))
      guard let self else { return }
      self.pending = nil
      guard !Task.isCancelled else { return }
      self.flushNow()
    }
  }

  func flushNow() {
    pending?.cancel()
    pending = nil
    guard ready, receivesUpdates else { return }
    updateWatchers()
    var nextSent = sent
    let patch = nextPatch(into: &nextSent)
    let generation = observation
    guard !patch.isEmpty else {
      sent = nextSent
      return
    }
    let event: Fields = ["type": "patch", "payload": patch]
    Task { [weak self] in
      do {
        let raw = try await Task.detached(priority: .userInitiated) { try Self.encodeJSON(event) }.value
        guard let self else { return }
        guard self.observation == generation, self.receivesUpdates, self.ready else {
          if self.receivesUpdates, self.ready, self.observation != generation { self.schedule() }
          return
        }
        self.sent = nextSent
        self.sendJSON(raw)
      } catch {
        Log.warning(.app, "Window state encoding failed (\((error as NSError).code))")
      }
    }
  }

  @objc private func command(_ note: Notification) {
    guard let name = Self.commands[note.name] else { return }
    var payload: Fields = [:]
    if note.name == .gladeRevealFinding { payload = ["id": StorageReveal.take()] }
    if let tab = note.object as? String { payload = ["tab": tab] }
    let event: Fields = note.name == .gladeOpenSettings || note.name == .gladeRevealFinding
      ? ["type": "command", "name": name, "payload": payload]
      : ["type": "command", "name": name]
    if ready { dispatch(event) } else { queuedCommands.append(event) }
  }

  private func dispatch(_ event: Fields) {
    do { sendJSON(try Self.encodeJSON(event)) }
    catch { Log.warning(.app, "Window command encoding failed (\((error as NSError).code))") }
  }

  private func sendJSON(_ raw: String) {
    webView?.callAsyncJavaScript(
      "window.__gladeDispatch && window.__gladeDispatch(JSON.parse(raw))",
      arguments: ["raw": raw],
      in: nil,
      in: .page
    ) { result in
      if case .failure(let error) = result {
        Log.warning(.app, "Window update failed (\((error as NSError).code))")
      }
    }
  }

  nonisolated private static func encodeJSON(_ value: any WireValue) throws -> String {
    String(decoding: try encode(value), as: UTF8.self)
  }

  nonisolated private static func encode(_ value: any WireValue) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return try encoder.encode(value)
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                             replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
    guard message.frameInfo.isMainFrame, message.webView === webView,
          let url = message.frameInfo.request.url, url.scheme == AssetSchemeHandler.scheme, url.host == "ui",
          let body = message.body as? [String: Any], let method = body["method"] as? String else {
      replyHandler(["ok": false, "error": "Invalid window request."], nil)
      return
    }
    let params = Parameters(body["params"] as? [String: Any] ?? [:])
    Task {
      do {
        let data: any WireValue
        if method == "app.ready" {
          data = initialState()
        } else {
          data = try await run(method, params)
        }
        let raw = try await Task.detached(priority: .userInitiated) { try Self.encodeJSON(data) }.value
        replyHandler(["ok": true, "raw": raw], nil)
        if method == "app.ready" {
          ready = true
          if model.isDemo { schedule() }
          if snapshotName == "settings-report" { dispatch(["type": "command", "name": "openReport"]) }
          for event in queuedCommands { dispatch(event) }
          queuedCommands.removeAll()
        } else if Self.immediateFlushMethods.contains(method) {
          flushNow()
        }
      } catch {
        Log.warning(.app, "Window request failed (\((error as NSError).code))")
        replyHandler(["ok": false, "error": error.localizedDescription], nil)
      }
    }
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
    guard let url = action.request.url else { decisionHandler(.cancel); return }
    if url.scheme == AssetSchemeHandler.scheme, url.host == "ui", action.targetFrame?.isMainFrame == true {
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
    if ["http", "https"].contains(url.scheme) { NSWorkspace.shared.open(url) }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    sent = SentState()
    Log.warning(.app, "The window stopped responding. Reloading its contents.")
    webView.reload()
  }
}
