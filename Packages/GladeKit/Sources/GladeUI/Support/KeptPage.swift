import AppKit
import SwiftUI

extension EnvironmentValues {
  /// Whether this section is the one on screen. Visited sections stay built behind
  /// the active one so switching back is instant; while hidden they freeze their
  /// layout size and stop following live readings.
  @Entry var isPageShowing = true
}

/// Keeps a section built, frozen at its last shown size, and out of sight, hearing
/// and reach while another one shows. Freezing the hidden size prevents sidebar
/// collapse and window resize animations from re-laying out hidden pages.
///
/// The page sits in an overlay of a clear, flexible placeholder, so a page never
/// decides the detail column's size: the column always takes exactly the space the
/// window gives it. The size frozen is the placeholder's, which respects the
/// toolbar's safe area; a page's own scroll view reaches under the toolbar, and
/// freezing that taller size made the whole window's content grow by the toolbar's
/// height on every switch, sliding the sidebar under the traffic lights.
struct KeptPage: ViewModifier {
  /// Holds the latest shown size without triggering SwiftUI state invalidation on every
  /// animation frame while the sidebar toggles or the window resizes.
  private final class SizeBox {
    var size: CGSize?
  }

  var isShowing: Bool
  @Environment(\.isWindowVisible) private var isWindowVisible
  @State private var liveSize = SizeBox()
  @State private var frozenSize: CGSize?

  func body(content: Content) -> some View {
    Color.clear
      .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
        if isShowing, size.width > 0, size.height > 0 { liveSize.size = size }
      }
      .overlay(alignment: .topLeading) {
        content
          .frame(
            width: isShowing ? nil : frozenSize?.width,
            height: isShowing ? nil : frozenSize?.height,
            alignment: .topLeading
          )
      }
      // A section in a window nobody can see stops its live readings too.
      .environment(\.isPageShowing, isShowing && isWindowVisible)
      .opacity(isShowing ? 1 : 0)
      .allowsHitTesting(isShowing)
      .accessibilityHidden(!isShowing)
      .zIndex(isShowing ? 1 : 0)
      .onChange(of: isShowing) {
        if !isShowing {
          frozenSize = liveSize.size
          Self.releaseFocus()
        }
      }
  }

  /// A hidden list would otherwise keep the keyboard: Space or the arrow keys would
  /// change rows nobody can see. The sidebar keeps focus, so arrowing through
  /// sections still works.
  private static func releaseFocus() {
    guard let window = NSApp.keyWindow, let focused = window.firstResponder as? NSView else { return }
    var inFirstPane = false
    var view: NSView? = focused
    while let current = view {
      if let split = current.superview as? NSSplitView { inFirstPane = split.arrangedSubviews.first === current }
      view = current.superview
    }
    if !inFirstPane { window.makeFirstResponder(nil) }
  }
}

extension View {
  func keptPage(showing: Bool) -> some View {
    modifier(KeptPage(isShowing: showing))
  }
}
