import GladeKit
import SwiftUI

/// The single inspector pane for the entire window, mounted once on `RootView`.
struct SectionInspector: View {
  @Environment(AppModel.self) private var model
  @Bindable var storage: StorageViewState
  @Bindable var assistant: AssistantViewState
  @Bindable var history: HistoryViewState

  var body: some View {
    Group {
      switch model.section {
      case .storage:
        if model.isScanning {
          EmptyState("Scanning", symbol: Symbols.scan)
        } else {
          FindingInspector(
            finding: storage.highlightedFinding,
            highlightedFindings: highlightedFindings
          )
        }

      case .assistant:
        RunsInspector(runs: assistant.runs) { assistant.shownRun = $0 }

      case .history:
        if let receipt = selectedReceipt {
          ReceiptDetail(receipt: receipt)
            .id(receipt.id)
        } else {
          EmptyView()
        }

      default:
        EmptyView()
      }
    }
    .inspectorBackground()
    .inspectorColumnWidth(
      min: model.section == .assistant ? 260 : 300,
      ideal: idealWidth,
      max: model.section == .history ? 440 : 420
    )
  }

  private var idealWidth: CGFloat {
    if model.section == .assistant, let override = DemoState.value("demoInspectorWidth").flatMap(Double.init) {
      return CGFloat(override)
    }
    return model.section == .assistant ? 300 : 320
  }

  private var highlightedFindings: [Finding] {
    guard storage.highlighted.count > 1 else { return [] }
    return storage.highlighted.compactMap(storage.list.finding)
  }

  private var selectedReceipt: Receipt? {
    guard let id = history.selection else { return nil }
    return model.receipts.first { !$0.dryRun && $0.id == id }
  }
}
