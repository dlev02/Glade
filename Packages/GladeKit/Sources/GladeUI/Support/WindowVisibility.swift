import AppKit
import SwiftUI

extension EnvironmentValues {
  /// Whether any part of the main window can be seen: false while it is minimised,
  /// fully covered, on another Space or in a background Stage Manager set. Pages treat
  /// a hidden window like a hidden section and stop their live readings, so a window
  /// left on Network doesn’t keep pinging and running `nettop` nobody is looking at.
  @Entry var isWindowVisible = true
}

/// Reports whether its window can be seen. Becoming visible is passed on at once;
/// becoming hidden waits a moment, so Mission Control or a passing full-screen
/// window doesn’t stop and restart every live reading.
///
/// A window in Stage Manager’s strip still counts as visible to occlusion, since the
/// strip shows a live thumbnail; the window server draws it a fraction of its size
/// there, so a window drawn under half its width is treated as hidden too.
struct WindowVisibility: NSViewRepresentable {
  @Binding var isVisible: Bool

  func makeNSView(context: Context) -> WatcherView {
    let view = WatcherView()
    view.onChange = { visible in
      if isVisible != visible { isVisible = visible }
    }
    return view
  }

  func updateNSView(_ view: WatcherView, context: Context) {
    view.onChange = { visible in
      if isVisible != visible { isVisible = visible }
    }
  }

  final class WatcherView: NSView {
    var onChange: ((Bool) -> Void)?
    private var pending: DispatchWorkItem?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
      super.viewWillMove(toWindow: newWindow)
      // Selector observers are removed by the system when this view goes.
      let center = NotificationCenter.default
      center.removeObserver(self)
      guard let newWindow else { return }
      center.addObserver(self, selector: #selector(changed), name: NSWindow.didChangeOcclusionStateNotification, object: newWindow)
      // Moving to or from Stage Manager’s strip comes with the app activating or not.
      center.addObserver(self, selector: #selector(changed), name: NSApplication.didBecomeActiveNotification, object: nil)
      center.addObserver(self, selector: #selector(changed), name: NSApplication.didResignActiveNotification, object: nil)
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      report()
    }

    @objc private func changed(_ note: Notification) {
      report()
    }

    private static func canBeSeen(_ window: NSWindow) -> Bool {
      guard window.occlusionState.contains(.visible) else { return false }
      guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]])?.first,
        let bounds = info[kCGWindowBounds as String] as? [String: Any],
        let width = bounds["Width"] as? CGFloat
      else { return true }
      return width >= window.frame.width * 0.5
    }

    /// Shows at once; says hidden only if it still is a moment later, which also
    /// catches the window shrinking into the strip after the app stops being active.
    private func report() {
      guard let window else { return }
      pending?.cancel()
      if Self.canBeSeen(window) {
        // Never change SwiftUI state in the middle of its own update.
        DispatchQueue.main.async { [weak self] in self?.onChange?(true) }
      }
      let work = DispatchWorkItem { [weak self] in
        guard let self, let window = self.window else { return }
        self.onChange?(Self.canBeSeen(window))
      }
      pending = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
