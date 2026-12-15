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
  private var queuedCommands = [Fields]()
  private static let commands: [Notification.Name: String] = [
    .gladeQuickOpen: "quickOpen", .gladeFind: "find", .gladeNewConversation: "newConversation",
    .gladeFocusComposer: "focusComposer", .gladeNavigateBack: "navigateBack", .gladeNavigateForward: "navigateForward",
    .gladeOpenSettings: "openSettings", .gladeReportProblem: "openReport", .gladeRevealFinding: "revealFinding",
    .gladeToggleInspector: "toggleInspector", .gladeToggleSidebar: "toggleSidebar",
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
    let configuration = WKWebViewConfiguration()
    let themeScript = WKUserScript(
      source: "document.documentElement.dataset.theme='\(dark ? "dark" : "light")';",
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
    configuration.setURLSchemeHandler(AssetSchemeHandler(), forURLScheme: AssetSchemeHandler.scheme)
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
    matchBackground(dark)
    var url = URLComponents(string: "glade-app://ui/")!
    if let snapshotName { url.queryItems = [URLQueryItem(name: "snapshot", value: snapshotName)] }
    view.load(URLRequest(url: url.url!))
    return view
  }

  func matchBackground(_ dark: Bool) {
    let changed = self.dark != dark
    self.dark = dark
    let colour = dark
      ? NSColor(srgbRed: 17/255, green: 17/255, blue: 19/255, alpha: 1)
      : NSColor(srgbRed: 248/255, green: 248/255, blue: 247/255, alpha: 1)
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
    default: break
    }
  }

  private func state() -> AppStateSnapshot {
    observation += 1
    let generation = observation
    return withObservationTracking {
      model.webState(dark: dark, screen: snapshotName)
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
      try? await Task.sleep(for: .milliseconds(60))
      guard let self else { return }
      self.pending = nil
      guard !Task.isCancelled, self.receivesUpdates, self.ready else { return }
      self.updateWatchers()
      let event: Fields = ["type": "state", "payload": self.state()]
      let generation = self.observation
      do {
        let script = try await Task.detached(priority: .userInitiated) { try Self.script(for: event) }.value
        guard self.observation == generation, self.receivesUpdates, self.ready else { return }
        self.send(script)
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
    do { send(try Self.script(for: event)) }
    catch { Log.warning(.app, "Window command encoding failed (\((error as NSError).code))") }
  }

  private func send(_ script: String) {
    webView?.evaluateJavaScript(script) { _, error in
      if let error { Log.warning(.app, "Window update failed (\((error as NSError).code))") }
    }
  }

  nonisolated private static func script(for event: Fields) throws -> String {
    let data = try encode(event)
    // Parse a quoted JSON string, so a field such as __proto__ stays data.
    let quoted = try encode(String(decoding: data, as: UTF8.self))
    let json = String(decoding: quoted, as: UTF8.self)
    return "window.__gladeDispatch && window.__gladeDispatch(JSON.parse(\(json)))"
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
          data = state()
        } else {
          data = try await run(method, params)
        }
        let result = try JSONSerialization.jsonObject(with: Self.encode(data))
        replyHandler(["ok": true, "data": result], nil)
        if method == "app.ready" {
          ready = true
          if model.isDemo { schedule() }
          if snapshotName == "settings-report" { dispatch(["type": "command", "name": "openReport"]) }
          for event in queuedCommands { dispatch(event) }
          queuedCommands.removeAll()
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
    Log.warning(.app, "The window stopped responding. Reloading its contents.")
    webView.reload()
  }
}
