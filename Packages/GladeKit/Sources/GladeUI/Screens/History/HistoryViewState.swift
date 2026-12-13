import Foundation
import Observation

/// What the History screen is showing: the selected receipt and whether the narrow
/// inspector pane is open. Kept in `RootView` so the root chrome owns the inspector
/// and never renders a permanently disabled toolbar button.
@Observable
final class HistoryViewState {
  var selection: String?
  var showsReceipt: Bool

  init(selection: String? = nil) {
    self.selection = selection
    self.showsReceipt = selection != nil
  }
}
