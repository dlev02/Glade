import GladeKit
import SwiftUI

/// Fixed states for drawing menu bar suggestions so a snapshot can show a state this
/// Mac isn’t in. Empty in the running app, where every value is read live.
struct ScreenOverrides {
  var suggestions: [PerformanceSuggestion]?
}

extension EnvironmentValues {
  @Entry var screenOverrides = ScreenOverrides()
}
