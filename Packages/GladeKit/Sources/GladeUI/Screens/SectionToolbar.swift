import GladeKit
import SwiftUI

/// The single toolbar owner for the entire window, mounted once on `RootView`.
/// Keeping every section’s items here prevents macOS SwiftUI toolbar diffing from
/// leaking hidden-page controls (like Performance’s old Actions button on Battery).
struct SectionToolbar: ToolbarContent {
  var model: AppModel
  @Bindable var storage: StorageViewState
  @Bindable var performance: PerformanceViewState
  @Bindable var assistant: AssistantViewState
  @Bindable var history: HistoryViewState
  @Bindable var network: NetworkViewState
  var pageLayout: PageLayout
  var reduceMotion: Bool

  var body: some ToolbarContent {
    switch model.section {
    case .overview:
      ToolbarItem(placement: .primaryAction) {
        ScanButton()
      }

    case .storage:
      ToolbarItem(placement: .principal) {
        Picker("Show", selection: $storage.scope) {
          ForEach(StorageScope.allCases) { scope in
            Text(scope.title).tag(scope)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(model.scan == nil)
        .accessibilityIdentifier("storage.scope")
      }
      ToolbarItem(placement: .primaryAction) { ScanButton() }
      ToolbarSpacer(.fixed, placement: .primaryAction)
      ToolbarItem(placement: .primaryAction) {
        ToolbarSearchField(text: $storage.query, prompt: "Search", focusRequest: storage.searchFocus)
      }
      if !pageLayout.showsInlineInspector {
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
          Button("Inspector", systemImage: Symbols.inspector) {
            withAnimation(reduceMotion ? nil : .default) { storage.showsInspector.toggle() }
          }
          .help(storage.showsInspector ? "Hide the inspector (⌥⌘I)" : "Show the inspector (⌥⌘I)")
          .accessibilityValue(storage.showsInspector ? "Shown" : "Hidden")
          .accessibilityIdentifier("toolbar.inspector")
        }
      }

    case .performance:
      ToolbarItem(placement: .principal) {
        Picker("Show", selection: $performance.filter) {
          ForEach(AppFilter.allCases) { filter in
            Text(filter.title)
              .help(filter.help)
              .tag(filter)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("performance.filter")
      }
      ToolbarItem(placement: .primaryAction) {
        ToolbarSearchField(
          text: $performance.search, prompt: "Search", focusRequest: performance.searchFocus,
          identifier: "performance.search", help: "Search apps by name", minWidth: 160, maxWidth: 240
        )
      }

    case .battery:
      ToolbarItemGroup(placement: .primaryAction) {}

    case .network:
      ToolbarItem(placement: .primaryAction) {
        let net = model.network
        Button {
          network.confirmsTest = true
        } label: {
          if net.testing {
            HStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text("Testing…")
            }
          } else {
            Label("Test Speed", systemImage: "speedometer")
              .labelStyle(.titleAndIcon)
          }
        }
        .disabled(net.testing || !model.config.network.enabled)
        .help("Runs macOS’s speed test against Apple’s servers")
      }

    case .assistant:
      if !pageLayout.showsInlineInspector {
        ToolbarItem(placement: .primaryAction) {
          Button("Details", systemImage: Symbols.inspector) {
            withAnimation(reduceMotion ? nil : .default) { assistant.showsDetails.toggle() }
          }
          .accessibilityIdentifier("toolbar.details")
          .accessibilityValue(assistant.showsDetails ? "Shown" : "Hidden")
          .help("Show What Was Sent (⌥⌘I)")
        }
      }

    case .history:
      if !pageLayout.showsInlineHistory, selectedReceipt != nil {
        ToolbarItem(placement: .primaryAction) {
          Button {
            withAnimation(reduceMotion ? nil : .default) { history.showsReceipt.toggle() }
          } label: {
            Label(history.showsReceipt ? "Hide Receipt" : "Show Receipt", systemImage: Symbols.inspector)
          }
          .help(history.showsReceipt ? "Hide Receipt (⌥⌘I)" : "Show Receipt (⌥⌘I)")
        }
      }
    }
  }

  private var selectedReceipt: Receipt? {
    guard let id = history.selection else { return nil }
    return model.receipts.first { !$0.dryRun && $0.id == id }
  }
}
