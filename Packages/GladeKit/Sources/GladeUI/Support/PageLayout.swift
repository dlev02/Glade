import SwiftUI

/// Responsive width buckets measured once on the detail column so every screen adapts
/// cleanly from a 900pt laptop window to a 32-inch display without giant side voids.
nonisolated enum PageWidthClass: Equatable, Sendable {
  case compact
  case regular
  case wide

  init(width: CGFloat) {
    switch width {
    case ..<760: self = .compact
    case 760..<1280: self = .regular
    default: self = .wide
    }
  }

  /// Maximum reading width for scrolling dashboard pages.
  @MainActor var maxContentWidth: CGFloat {
    switch self {
    case .compact, .regular: Metrics.contentWidth
    case .wide: Metrics.wideWidth
    }
  }
}

/// Discrete layout breakpoints measured once on the detail column. Passing breakpoints
/// instead of a raw pixel width prevents `RootView`, the toolbar and every section from
/// rebuilding on each animation frame while the sidebar toggles or the window resizes.
nonisolated struct PageLayout: Equatable, Sendable {
  var widthClass: PageWidthClass
  /// Detail pane is wide enough to place Awake and Sleep side by side.
  var splitsBatteryLists: Bool
  /// Detail pane is wide enough to fold Storage’s inspector and Assistant’s Sent log inline.
  var showsInlineInspector: Bool
  /// Detail pane is wide enough to show History’s receipt beside the list.
  var showsInlineHistory: Bool

  init(width: CGFloat) {
    widthClass = PageWidthClass(width: width)
    splitsBatteryLists = width >= 820
    showsInlineInspector = width >= 900
    showsInlineHistory = width >= 1100
  }

  static let defaultLayout = PageLayout(width: 1000)
}

extension EnvironmentValues {
  /// Discrete layout breakpoints for the detail column, measured once in `RootView`.
  @Entry var pageLayout = PageLayout.defaultLayout
}

/// Shared scrolling page wrapper: centres content up to the responsive cap and uses a
/// consistent top scroll-edge effect so hovering near the titlebar never paints a grey strip.
struct Page<Content: View>: View {
  @Environment(\.pageLayout) private var pageLayout
  var maxWidth: CGFloat?
  var padding: CGFloat = Metrics.xl
  @ViewBuilder var content: Content

  var body: some View {
    let cap = maxWidth ?? pageLayout.widthClass.maxContentWidth
    ScrollView {
      content
        .frame(maxWidth: cap, alignment: .leading)
        .padding(padding)
        .frame(maxWidth: .infinity)
    }
    .scrollEdgeEffectHidden(true, for: .top)
  }
}
