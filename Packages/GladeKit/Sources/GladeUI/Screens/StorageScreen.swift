import AppKit
import GladeKit
import SwiftUI

/// Everything the scan found, what a clean would remove, and the clean itself.
/// People adjust the selection here, see why each thing is or isn’t included, and
/// free the space.
struct StorageScreen: View {
  /// What the list is built from; when any of it changes the rows are worked out again.
  private struct ListInputs: Equatable {
    var scanID: String?
    var findingCount: Int
    var scope: StorageScope
    var query: String
  }

  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.pageLayout) private var pageLayout
  /// False while another section shows; the screen stays built behind it.
  @Environment(\.isPageShowing) private var isShowing
  /// Kept by the window, so it outlives a visit to another section.
  @Bindable var state: StorageViewState
  @State private var showsCleanSheet = false
  @State private var protectedPath: String?
  /// A finding asked for from elsewhere (the whole-disk sheet), to scroll to.
  @State private var scrollTarget: String?
  /// The list is too narrow for words in the recovery column.
  @State private var isCompact = false
  /// Advice to show instead of the model’s, for drawing the screen in snapshots.
  private let adviceOverride: StorageAdvice?

  /// Set by the snapshots. The offscreen renderer has nothing behind glass, so a
  /// scroll-edge effect under the clean bar paints over the whole list; snapshots
  /// use a plain inset instead.
  static var drawsOffscreen = false

  init(state: StorageViewState, advice: StorageAdvice? = nil) {
    self.state = state
    adviceOverride = advice
  }

  var body: some View {
    content
      .sheet(isPresented: $showsCleanSheet, onDismiss: model.endCleanFocus) {
        CleanSheet { showsCleanSheet = false }
      }
      .task {
        // `-demoClean confirm|result|putback` opens the clean sheet at that step.
        guard let step = DemoState.value("demoClean") else { return }
        // Sample findings arrive a moment after launch.
        for _ in 0..<20 where model.cleanItems.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
        showsCleanSheet = true
        if step != "confirm" { await model.clean() }
      }
      .task {
        // `-demoHighlight <title>` highlights a row, for the inspector.
        guard let title = DemoState.value("demoHighlight") else { return }
        for _ in 0..<20 {
          try? await Task.sleep(for: .milliseconds(500))
          let words = title.split(separator: " ").map(String.init)
          if let id = state.list.groups.flatMap(\.entries).first(where: { entry in
            words.allSatisfy { entry.finding.title.localizedCaseInsensitiveContains($0) }
          })?.id {
            state.highlighted = [id]
            return
          }
        }
      }
      .alert(
        "Folder protected",
        isPresented: Binding(get: { protectedPath != nil }, set: { if !$0 { protectedPath = nil } })
      ) {
        Button("OK") { protectedPath = nil }
      } message: {
        Text("\(Brand.name) will leave \(protectedPath.map(Redactor.tilde) ?? "it") alone from the next scan on.")
      }
      .onChange(of: inputs, initial: true) {
        state.refresh(scan: model.scan)
      }
      .onReceive(NotificationCenter.default.publisher(for: .gladeRevealFinding)) { _ in takeReveal() }
      .onAppear { takeReveal() }
  }

  /// Shows a finding another part of the window asked for.
  private func takeReveal() {
    guard let id = StorageReveal.take(), let finding = model.scan?.finding(id) else { return }
    if !state.scope.includes(finding) {
      state.scope = StorageScope.review.includes(finding) ? .review : .everything
    }
    if !state.query.isEmpty { state.query = "" }
    state.collapsed.remove(finding.category)
    state.refresh(scan: model.scan)
    state.highlighted = [id]
    scrollTarget = id
  }

  private var inputs: ListInputs {
    ListInputs(scanID: model.scan?.id, findingCount: model.scan?.findings.count ?? 0, scope: state.scope, query: state.query)
  }

  // MARK: Content

  @ViewBuilder
  private var content: some View {
    if case .scanning(let done, let total) = model.scanState {
      StorageScanning(done: done, total: total)
    } else if model.scan == nil {
      StorageEmptyState()
    } else {
      let inlineInspector = pageLayout.showsInlineInspector && (!Self.drawsOffscreen || state.showsInspector)
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          header
          if Self.drawsOffscreen {
            findings
            CleanBar { showsCleanSheet = true }
          } else {
            // The bar sits below the list rather than over it, with a lightweight gradient
            // overlay fading rows softly above the bar (no offscreen mask pass).
            findings
              .scrollContentBackground(.hidden)
              .contentMargins(.bottom, Self.fadeHeight, for: .scrollContent)
              .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Palette.card], startPoint: .top, endPoint: .bottom)
                  .frame(height: Self.fadeHeight)
                  .allowsHitTesting(false)
              }
            CleanBar { showsCleanSheet = true }
          }
        }
        .background(Palette.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        if inlineInspector {
          Divider()
          FindingInspector(
            finding: state.highlightedFinding,
            highlightedFindings: highlightedFindings
          )
          .frame(width: 280)
          .frame(maxHeight: .infinity)
          .background(.windowBackground)
        }
      }
    }
  }

  private var highlightedFindings: [Finding] {
    guard state.highlighted.count > 1 else { return [] }
    return state.highlighted.compactMap(state.list.finding)
  }

  /// How far above the clean bar the rows fade out.
  private static let fadeHeight: CGFloat = 24

  /// The Full Disk Access line and the assistant’s advice, only when there’s
  /// something to say.
  @ViewBuilder
  private var header: some View {
    let advice = adviceOverride ?? model.advice
    let failure: String? = if case .failed(let message) = model.assistantState { message } else { nil }
    if advice == nil, let failure {
      Label(failure, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(2)
        .padding(.horizontal, Metrics.l)
        .padding(.vertical, Metrics.m)
      Divider()
    }
  }

  @ViewBuilder
  private var findings: some View {
    if state.list.groups.isEmpty {
      emptyScope
    } else {
      ScrollViewReader { proxy in
      List(selection: $state.highlighted) {
        // The advice is the list’s first row, so it sits on the same grid as the
        // rows: its sparkle in the checkbox column, its text on the titles' edge.
        if let advice = adviceOverride ?? model.advice {
          AdviceBanner(advice: advice, title: { model.scan?.finding($0)?.title }) { id in
            reveal(id, proxy: proxy)
          }
          .selectionDisabled()
        }
        // Each heading is an ordinary row, not a section header: macOS pins section
        // headers to the top on its own lighter strip, which clashes with the card.
        ForEach(state.list.groups) { group in
          Section {
            GroupHeader(group: group, isExpanded: expanded(group.category))
              .selectionDisabled()
            if !state.collapsed.contains(group.category) {
              ForEach(group.entries) { entry in
                FindingRow(entry: entry, compact: isCompact)
                  .tag(entry.id)
              }
            }
          }
        }
      }
      .listStyle(.inset)
      .onGeometryChange(for: Bool.self) { $0.size.width < 640 } action: { isCompact = $0 }
      .contextMenu(forSelectionType: String.self) { ids in
        menu(for: ids)
      } primaryAction: { _ in
        // Double-click or Return opens the inspector when the window is too narrow to show it inline.
        if !pageLayout.showsInlineInspector { state.showsInspector = true }
      }
      .onKeyPress(.space) {
        toggleChecks(state.highlighted)
        return .handled
      }
      // Delete asks about freeing the highlighted rows, as the menu does.
      .onDeleteCommand { freeUp(state.highlighted) }
      .onChange(of: scrollTarget) {
        guard let id = scrollTarget else { return }
        scrollTarget = nil
        Task {
          await Task.yield()
          withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(id, anchor: .center) }
        }
      }
      }
    }
  }

  /// Highlights a finding’s row and scrolls to it, first showing the scope that lists
  /// it, clearing a search that hides it and opening its group.
  private func reveal(_ id: String, proxy: ScrollViewProxy) {
    guard let finding = model.scan?.finding(id) else { return }
    if !state.scope.includes(finding) {
      state.scope = StorageScope.review.includes(finding) ? .review : .everything
    }
    if !state.query.isEmpty { state.query = "" }
    state.collapsed.remove(finding.category)
    state.refresh(scan: model.scan)
    state.highlighted = [id]
    Task {
      await Task.yield()
      withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo(id, anchor: .center) }
    }
  }

  /// Fills the space above the clean bar, so the bar stays at the bottom and the
  /// card colour reaches the top.
  private var emptyScope: some View {
    Group {
      if !state.query.trimmingCharacters(in: .whitespaces).isEmpty {
        ContentUnavailableView.search(text: state.query)
      } else {
        switch state.scope {
        case .ready: EmptyState("Nothing to free right now", symbol: "checkmark.circle")
        case .review: EmptyState("Nothing to review", symbol: Symbols.review)
        case .everything: EmptyState("Nothing found", symbol: AppModel.Section.storage.symbol)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func expanded(_ category: StorageCategory) -> Binding<Bool> {
    Binding(
      get: { !state.collapsed.contains(category) },
      set: { isExpanded in
        if isExpanded { state.collapsed.remove(category) } else { state.collapsed.insert(category) }
      }
    )
  }

  // MARK: Actions

  @ViewBuilder
  private func menu(for ids: Set<String>) -> some View {
    let chosen = ids.compactMap(state.list.finding)
    let selectable = chosen.filter { !$0.isBlocked }
    if selectable.contains(where: { !model.isSelected($0.id) }) {
      Button("Select", systemImage: "checkmark.circle") { model.setSelected(selectable.map(\.id), true) }
    }
    if selectable.contains(where: { model.isSelected($0.id) }) {
      Button("Deselect", systemImage: "circle") { model.setSelected(selectable.map(\.id), false) }
    }
    if !selectable.isEmpty {
      // Frees just these rows, whatever else is ticked; the sheet asks first.
      let trashOnly = selectable.allSatisfy { $0.goesToTrash(model.config) }
      let apps = selectable.allSatisfy(\.isApp)
      let verb = apps ? "Uninstall" : trashOnly ? "Move to Trash" : "Free Up"
      Button(
        selectable.count == 1 ? "\(verb)…" : "\(verb) \(selectable.count) \(apps ? "Apps" : "Items")…",
        systemImage: trashOnly ? "trash" : "bolt"
      ) { freeUp(ids) }
      .disabled(model.isScanning || model.isCleaning)
    }
    if chosen.count == 1, let app = chosen.first, app.hasOwnUninstaller, app.app?.uninstaller != nil {
      Button("Open Uninstaller", systemImage: Symbols.uninstaller) { model.openUninstaller(app) }
    }
    let paths = chosen.flatMap(\.paths)
    if !paths.isEmpty {
      Divider()
      Button("Show in Finder", systemImage: Symbols.showInFinder) {
        NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
      }
      Button("Copy Path", systemImage: "document.on.document") {
        Copying.copy(paths.joined(separator: "\n"))
      }
      if chosen.count == 1, let path = paths.first {
        Divider()
        Button("Protect This Folder", systemImage: "lock.shield") { protect(path) }
      }
    }
  }

  /// Opens the clean sheet for these rows only, leaving the ticks as they are.
  private func freeUp(_ ids: Set<String>) {
    let removable = ids.compactMap(state.list.finding).filter { !$0.isBlocked }.map(\.id)
    guard !removable.isEmpty, !model.isScanning, !model.isCleaning else { return }
    model.focusClean(on: removable)
    showsCleanSheet = true
  }

  /// Space ticks the highlighted rows, or clears them when they’re all ticked already.
  private func toggleChecks(_ ids: Set<String>) {
    let selectable = ids.compactMap(state.list.finding).filter { !$0.isBlocked }.map(\.id)
    guard !selectable.isEmpty else { return }
    let selectAll = selectable.contains { !model.isSelected($0) }
    model.setSelected(selectable, selectAll)
  }

  private func protect(_ path: String) {
    if !model.config.protectedPaths.contains(path) {
      model.config.protectedPaths.append(path)
    }
    protectedPath = path
  }
}
