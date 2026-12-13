import Foundation
import GladeKit
import Observation

/// What the Assistant screen’s chrome needs: whether the Details inspector is open,
/// the recorded runs it displays, the full run sheet, the composer’s draft/edit state,
/// and a focus trigger for ⌘L.
@Observable
final class AssistantViewState {
  var showsDetails: Bool
  var runs: [AssistantRun]?
  var shownRun: AssistantRun?
  var composerFocus = 0
  var draftText = ""
  var editingMessageID: UUID?

  init(showsDetails: Bool = false, runs: [AssistantRun]? = nil) {
    self.showsDetails = showsDetails || DemoState.value("demoDetails") != nil
    self.runs = runs
  }

  func beginEditing(_ message: AppModel.Message) {
    guard message.role == .person else { return }
    editingMessageID = message.id
    draftText = message.text
    composerFocus += 1
  }

  func cancelEditing() {
    if editingMessageID != nil {
      editingMessageID = nil
      draftText = ""
    }
  }

  func loadRuns(model: AppModel) async {
    if model.isDemo {
      runs = AssistantSnapshots.sampleRuns()
      return
    }
    runs = await Task.detached { Assistant.runs() }.value
  }
}
