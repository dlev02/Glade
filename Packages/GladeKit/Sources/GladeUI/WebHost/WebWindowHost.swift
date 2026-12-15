import GladeKit
import SwiftUI
import WebKit

public struct WebWindowHost: NSViewRepresentable {
  let model: AppModel
  let updater: UpdaterHooks
  private static weak var active: WKWebView?

  public final class Coordinator {
    let bridge: GladeBridge
    init(_ host: WebWindowHost) {
      bridge = GladeBridge(model: host.model, updater: host.updater)
    }
  }

  public func makeCoordinator() -> Coordinator { Coordinator(self) }

  public func makeNSView(context: Context) -> WKWebView {
    let view = context.coordinator.bridge.makeView(frame: .zero, dark: false)
    Self.active = view
    return view
  }

  public func updateNSView(_ view: WKWebView, context: Context) {
    _ = model.appearance
    context.coordinator.bridge.syncAppearance()
    context.coordinator.bridge.updateWatchers()
  }

  public static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
    coordinator.bridge.stop()
    if active === view { active = nil }
  }

  public static func snapshotActiveWindow(to path: String) async {
    guard let active else { return }
    do { try await writePNG(active, to: URL(fileURLWithPath: path)) }
    catch { Log.warning(.app, "Couldn’t draw the sample window (\((error as NSError).code))") }
  }

  static func writePNG(_ view: WKWebView, to url: URL) async throws {
    let config = WKSnapshotConfiguration()
    config.afterScreenUpdates = true
    let image = try await view.takeSnapshot(configuration: config)
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
          let data = bitmap.representation(using: .png, properties: [:]) else { throw Snapshotter.SnapshotError.couldNotDraw }
    try data.write(to: url, options: .atomic)
  }
}

final class GladeWebView: WKWebView {
  weak var bridge: GladeBridge?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let bridge, bridge.snapshotName == nil else { return }
    let centre = NotificationCenter.default
    for name in Self.visibilityChanges { centre.removeObserver(self, name: name, object: nil) }
    guard let window else { bridge.setVisible(false); return }
    window.styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    if window.toolbar == nil {
      window.toolbar = NSToolbar(identifier: "glade.titlebar")
    }
    window.toolbarStyle = .unifiedCompact
    window.titlebarSeparatorStyle = .none
    window.isMovableByWindowBackground = false
    bridge.syncAppearance()
    for name in Self.visibilityChanges {
      centre.addObserver(self, selector: #selector(visibilityChanged), name: name, object: window)
    }
    visibilityChanged()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    guard let bridge, bridge.snapshotName == nil else { return }
    bridge.syncAppearance()
  }

  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    super.willOpenMenu(menu, with: event)
    let suppressed: Set<String> = {
      var ids: Set<String> = [
        "WKMenuItemIdentifierReload",
        "WKMenuItemIdentifierGoBack",
        "WKMenuItemIdentifierGoForward",
        "WKMenuItemIdentifierOpenLinkInNewWindow",
        "WKMenuItemIdentifierDownloadLinkedFile",
        "WKMenuItemIdentifierDownloadImage",
      ]
      #if !DEBUG
      ids.insert("WKMenuItemIdentifierInspectElement")
      #endif
      return ids
    }()
    menu.items.removeAll { item in
      guard let raw = item.identifier?.rawValue else { return false }
      return suppressed.contains(raw)
    }
    while menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
    while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
    var index = menu.items.count - 1
    while index > 0 {
      if menu.items[index].isSeparatorItem && menu.items[index - 1].isSeparatorItem {
        menu.removeItem(at: index)
      }
      index -= 1
    }
  }

  private static let visibilityChanges = [
    NSWindow.didMiniaturizeNotification,
    NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
  ]

  @objc private func visibilityChanged(_ note: Notification? = nil) {
    let shown = window?.occlusionState.contains(.visible) == true && window?.isMiniaturized == false
    bridge?.setVisible(shown && note?.name != NSWindow.willCloseNotification)
  }

  // The click lands in WebKit's content subview. Retain its original event
  // until the asynchronous drag request arrives or the button is released.
  private var mouseMonitor: Any?

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    if let mouseMonitor {
      NSEvent.removeMonitor(mouseMonitor)
      self.mouseMonitor = nil
    }
    guard newWindow != nil, bridge?.snapshotName == nil else { return }
    mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
      guard let self else { return event }
      self.bridge?.dragEvent = event.type == .leftMouseDown && event.window === self.window ? event : nil
      return event
    }
  }
}

extension WebWindowHost {
  /// Opening a closed window creates its representable on the next layout pass.
  static func sendWhenOpen(_ command: Notification.Name) {
    Task {
      for _ in 0..<60 where active == nil {
        try? await Task.sleep(for: .milliseconds(16))
      }
      NotificationCenter.default.post(name: command, object: nil)
    }
  }
}
