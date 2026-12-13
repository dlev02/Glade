import GladeKit
import SwiftUI

/// Every clean Glade has done, newest first, grouped by day under what they freed in
/// total. Wide windows show the receipt inline beside the list; narrower windows open
/// it in the root inspector.
struct HistoryScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageLayout) private var pageLayout
  @Bindable var state: HistoryViewState
  /// Only set when drawing snapshots.
  var previewReceipts: [Receipt]?

  init(state: HistoryViewState? = nil, selection: String? = nil, previewReceipts: [Receipt]? = nil) {
    self.state = state ?? HistoryViewState(selection: selection)
    self.previewReceipts = previewReceipts
  }

  var body: some View {
    let cleans = (previewReceipts ?? model.receipts).filter { !$0.dryRun }
    let inlineDetail = pageLayout.showsInlineHistory
    let selected = cleans.first { $0.id == state.selection } ?? (inlineDetail ? cleans.first : nil)

    Group {
      if cleans.isEmpty {
        EmptyState("Nothing cleaned yet", symbol: AppModel.Section.history.symbol)
      } else if inlineDetail {
        HStack(alignment: .top, spacing: 0) {
          list(cleans: cleans, selectedID: selected?.id, maxWidth: 560)
            .frame(maxWidth: 600)
          Divider()
          Group {
            if let selected {
              ReceiptDetail(receipt: selected)
                .id(selected.id)
            } else {
              EmptyState("Select a clean to view its receipt", symbol: AppModel.Section.history.symbol)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        list(cleans: cleans, selectedID: selected?.id, maxWidth: Metrics.listWidth)
      }
    }
    .task {
      guard DemoState.value("demoReceipt") != nil else { return }
      for _ in 0..<20 where state.selection == nil {
        try? await Task.sleep(for: .milliseconds(500))
        state.selection = (previewReceipts ?? model.receipts).first { !$0.dryRun }?.id
      }
    }
    .onChange(of: state.selection) { old, new in
      if new == nil {
        state.showsReceipt = false
      } else if new != old, !pageLayout.showsInlineHistory {
        state.showsReceipt = true
      }
    }
  }

  private func list(cleans: [Receipt], selectedID: String?, maxWidth: CGFloat) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        HistorySummary(cleans: cleans)
          .padding(.horizontal, Metrics.s)
        ForEach(CleanDay.grouped(cleans)) { day in
          Text(day.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Metrics.s)
            .padding(.top, Metrics.l)
            .padding(.bottom, Metrics.xs)
            .accessibilityAddTraits(.isHeader)
          ForEach(day.receipts) { receipt in
            HistoryRow(receipt: receipt, isSelected: selectedID == receipt.id) {
              state.selection = receipt.id
            }
          }
        }
      }
      .frame(maxWidth: maxWidth, alignment: .leading)
      .padding(.horizontal, Metrics.l)
      .padding(.vertical, Metrics.m)
      .frame(maxWidth: .infinity)
    }
    .scrollEdgeEffectHidden(true, for: .top)
    .focusable()
    .focusEffectDisabled()
    .onKeyPress(.downArrow) { move(1, in: cleans) }
    .onKeyPress(.upArrow) { move(-1, in: cleans) }
    .onExitCommand { state.selection = nil }
  }

  private func move(_ step: Int, in cleans: [Receipt]) -> KeyPress.Result {
    let ordered = CleanDay.grouped(cleans).flatMap(\.receipts)
    guard !ordered.isEmpty else { return .ignored }
    let index = ordered.firstIndex { $0.id == state.selection } ?? (step > 0 ? -1 : ordered.count)
    state.selection = ordered[min(max(index + step, 0), ordered.count - 1)].id
    return .handled
  }
}
