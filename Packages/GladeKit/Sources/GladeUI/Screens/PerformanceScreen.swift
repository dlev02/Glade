import GladeKit
import SwiftUI

/// Glade’s answer to Activity Monitor: what’s using memory, the processor and the
/// graphics chip right now, grouped by app, with what’s worth quitting.
struct PerformanceScreen: View {
  nonisolated private struct LocalLayout: Equatable, Sendable {
    var twoColumnPanels = false
    var suggestionLimit = 3

    init(size: CGSize) {
      twoColumnPanels = size.width > 0 && size.width < 642
      suggestionLimit = switch size.height {
      case 1..<608: 1
      case 608..<728: 2
      default: 3
      }
    }

    init() {}
  }

  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.isPageShowing) private var isShowing
  @Environment(\.pageLayout) private var pageLayout
  @Bindable var state: PerformanceViewState
  @State private var notice: String?
  @State private var noticeTask: Task<Void, Never>?
  @State private var localLayout = LocalLayout()
  @State private var tableRows = 12
  /// What was showing when another section took over. Hidden, the screen draws this
  /// rather than following every reading.
  @State private var frozen: PerformanceReadings?
  /// Whether this screen counts as watching live readings.
  @State private var isWatching = false

  /// For snapshots: picks a row to show selected.
  private let preselect: (@MainActor (AppModel) -> AppUsage.ID?)?
  /// For snapshots: replaces the model’s live readings.
  private let readingsOverride: (@MainActor (AppModel) -> PerformanceReadings)?

  init(
    state: PerformanceViewState? = nil,
    filter: AppFilter? = nil,
    preselect: (@MainActor (AppModel) -> AppUsage.ID?)? = nil,
    readings: (@MainActor (AppModel) -> PerformanceReadings)? = nil
  ) {
    self.state = state ?? PerformanceViewState(filter: filter)
    self.preselect = preselect
    readingsOverride = readings
  }

  var body: some View {
    let readings = readingsOverride?(model) ?? (isShowing ? nil : frozen) ?? PerformanceReadings(model: model)
    let widthClass = pageLayout.widthClass
    VStack(alignment: .leading, spacing: Metrics.l) {
      if widthClass == .wide, !readings.suggestions.isEmpty {
        HStack(alignment: .top, spacing: Metrics.l) {
          LivePanels(readings: readings, columns: 3)
            .frame(maxWidth: .infinity)
          SuggestionsCard(suggestions: Array(readings.suggestions.prefix(3)), report: show)
            .frame(width: 380)
        }
      } else {
        LivePanels(readings: readings, columns: localLayout.twoColumnPanels ? 2 : 3)
        if !readings.suggestions.isEmpty {
          SuggestionsCard(suggestions: Array(readings.suggestions.prefix(localLayout.suggestionLimit)), report: show)
        }
      }
      // The table takes the room left, snapped to whole rows so the last one is never
      // cut in half.
      Color.clear
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: Int.self) { proxy in
          max(3, Int((proxy.size.height - Self.headerHeight - 4) / Self.rowHeight))
        } action: { rows in
          tableRows = rows
        }
        .overlay(alignment: .top) { table(readings) }
    }
    .frame(maxWidth: Metrics.wideWidth, alignment: .leading)
    .onGeometryChange(for: LocalLayout.self) { LocalLayout(size: $0.size) } action: { localLayout = $0 }
    .padding(.horizontal, Metrics.xl)
    .padding(.top, Metrics.l)
    .padding(.bottom, Metrics.l)
    .frame(maxWidth: .infinity)
    .onChange(of: state.filter) { AppsTableMemory.filter = state.filter }
    .background {
      if isShowing {
        Button("Free Up Memory") { model.openRelief() }
          .keyboardShortcut(.return, modifiers: .command)
          .hidden()
      }
    }
    .onAppear {
      if let preselect { state.selection = preselect(model) }
    }
    .onChange(of: isShowing, initial: true) {
      frozen = isShowing ? nil : PerformanceReadings(model: model)
      watch(isShowing)
    }
    .onDisappear {
      watch(false)
      noticeTask?.cancel()
    }
  }

  /// Counts this screen among those showing live readings, once.
  private func watch(_ on: Bool) {
    guard on != isWatching else { return }
    isWatching = on
    if on {
      model.surfaceAppeared(detail: true)
      model.trafficAppeared()
    } else {
      model.surfaceDisappeared(detail: true)
      model.trafficDisappeared()
    }
  }

  nonisolated private static let rowHeight: CGFloat = 26
  nonisolated private static let headerHeight: CGFloat = 30

  private func table(_ readings: PerformanceReadings) -> some View {
    AppsTable(
      apps: readings.apps,
      logicalCores: readings.logicalCores,
      filter: $state.filter,
      search: $state.search,
      selection: $state.selection,
      notice: notice,
      report: show
    )
    .frame(height: Self.headerHeight + 4 + CGFloat(tableRows) * Self.rowHeight)
    .clipShape(.rect(cornerRadius: Metrics.cardRadius))
    .overlay {
      if colorScheme == .light {
        RoundedRectangle(cornerRadius: Metrics.cardRadius)
          .strokeBorder(Palette.hairline.opacity(0.6), lineWidth: Metrics.hairline)
      }
    }
  }

  /// Shows what an action did for a few seconds, then lets it go.
  private func show(_ message: String) {
    noticeTask?.cancel()
    withAnimation(.smooth) { notice = message }
    AccessibilityNotification.Announcement(message).post()
    noticeTask = Task {
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      withAnimation(.smooth) { notice = nil }
    }
  }
}
