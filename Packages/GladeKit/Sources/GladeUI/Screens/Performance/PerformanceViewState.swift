import Foundation
import GladeKit
import Observation

/// What the Performance screen is showing: its filter, search, selected row and
/// search focus trigger. Kept in `RootView` so the shared toolbar and screen stay
/// in sync with zero toolbar leaks.
@Observable
final class PerformanceViewState {
  var filter: AppFilter
  var search = ""
  var selection: AppUsage.ID?
  var searchFocus = 0

  init(filter: AppFilter? = nil) {
    self.filter = filter ?? AppsTableMemory.filter
  }
}
