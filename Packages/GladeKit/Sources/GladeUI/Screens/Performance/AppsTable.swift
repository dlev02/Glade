import AppKit
import GladeKit
import SwiftUI

/// Every running app (and, if asked, every process) with what it’s using, sortable,
/// plus a floating Liquid Glass action bar when a row is selected.
///
/// Filter and sort rebuilds yield one frame so macOS 26’s segmented picker animation
/// stays smooth. While the pointer is over the table the row order holds still so a
/// row never slides out from under a click; figures keep updating in place.
struct AppsTable: View {
  @Environment(AppModel.self) private var model
  @Environment(\.isPageShowing) private var isShowing
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.drawsOffscreen) private var drawsOffscreen
  var apps: [AppUsage]
  var logicalCores: Int
  @Binding var filter: AppFilter
  @Binding var search: String
  @Binding var selection: AppUsage.ID?
  var notice: String?
  /// Shows the sentence describing what an action did.
  var report: (String) -> Void

  @State private var rows: [UsageRow] = AppsTableMemory.rows
  @State private var sortOrder = AppsTableMemory.sortOrder
  @State private var isHovering = false
  @State private var forceQuitTarget: UsageRow?
  @State private var working: Set<String> = []
  @State private var columns = OptionalColumns.memory
  @State private var rebuildTask: Task<Void, Never>?

  private static let processorHelp = "Share of the whole Mac’s processor, across all its cores."
  private static let networkHelp = "Received and sent together, each second."

  var body: some View {
    let dialogTitle = forceQuitTarget.map { "Force quit \($0.name)?" } ?? ""
    configuredTable
      .onChange(of: apps, initial: true) { rebuild(resort: false) }
      .onChange(of: logicalCores) { rebuild(resort: false) }
      .onChange(of: model.network.traffic) { rebuild(resort: false) }
      .onChange(of: sortOrder) {
        AppsTableMemory.sortOrder = sortOrder
        scheduleRebuild(resort: true)
      }
      .onChange(of: filter) { scheduleRebuild(resort: true) }
      .onChange(of: isShowing) {
        if isShowing, AppsTableMemory.sortOrder != sortOrder { sortOrder = AppsTableMemory.sortOrder }
      }
      .onChange(of: search) { scheduleRebuild(resort: true) }
      .onDisappear { rebuildTask?.cancel() }
      .confirmationDialog(
        dialogTitle,
        isPresented: forceQuitPresented,
        titleVisibility: .visible,
        presenting: forceQuitTarget
      ) { row in
        Button("Force Quit", role: .destructive) { run(row) { await model.quit(row.app, force: true) } }
        Button("Cancel", role: .cancel) {}
      } message: { row in
        Text("\(row.name) closes at once, without saving. Any unsaved changes are lost.")
      }
  }

  private var configuredTable: some View {
    tableView
      .contextMenu(forSelectionType: AppUsage.ID.self) { ids in
        if let id = ids.first, let row = rows.first(where: { $0.id == id }) {
          menu(for: row)
        }
      }
      .onHover { hovering in
        isHovering = hovering
        if !hovering { rebuild(resort: true) }
      }
      .onExitCommand { selection = nil }
      .onKeyPress(.delete, phases: .down) { press in
        guard press.modifiers.contains(.command),
              !(NSApp.keyWindow?.firstResponder is NSTextView),
              let row = selectedRow, row.canQuit, !working.contains(row.id) else {
          return .ignored
        }
        if press.modifiers.contains(.option) {
          forceQuitTarget = row
        } else {
          run(row) { await model.quit(row.app) }
        }
        return .handled
      }
      .overlay { emptyOverlay }
      .overlay(alignment: .bottom) { bottomOverlay }
      .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: selectedRow?.id)
      .transaction { $0.animation = nil }
      .scrollContentBackground(.hidden)
      .background(Palette.card)
  }

  private var forceQuitPresented: Binding<Bool> {
    Binding(get: { forceQuitTarget != nil }, set: { if !$0 { forceQuitTarget = nil } })
  }

  private var tableView: some View {
    Table(rows, selection: $selection, sortOrder: $sortOrder) {
      TableColumn("Name", value: \.name, comparator: .localizedStandard) { row in
        HStack(spacing: Metrics.s) {
          AppIconView(path: row.app.bundlePath, size: 18)
          nameLabel(row)
          if let unusual = row.note?.unusual {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(Palette.warning)
              .help(unusual)
              .accessibilityLabel(unusual)
          }
          StatusMarks(app: row.app, keepsRunning: model.keepsRunning(row.app))
        }
        .foregroundStyle(row.app.isSystem ? .secondary : .primary)
      }
      .width(min: 160, ideal: 220)

      TableColumn("Memory", value: \.memory) { row in
        figure(Format.bytes(row.memory), row)
      }
      .width(min: 72, ideal: 90)
      .alignment(.numeric)

      TableColumn("Processor", value: \.processor) { row in
        figure(PerformanceFormat.percent(row.processor), row, quiet: row.processor < 0.05)
          .help(Self.processorHelp)
      }
      .width(min: 72, ideal: 86)
      .alignment(.numeric)

      if columns.graphics {
        TableColumn("Graphics", value: \.graphics) { row in
          figure(row.graphics < 0 ? "—" : PerformanceFormat.percent(row.graphics), row, quiet: row.graphics <= 0)
        }
        .width(min: 64, ideal: 78)
        .alignment(.numeric)
      }

      if columns.network {
        TableColumn("Network", value: \.network) { row in
          figure(NetworkFormat.rate(row.network), row, quiet: row.network < 1_000)
            .help(Self.networkHelp)
        }
        .width(min: 72, ideal: 88)
        .alignment(.numeric)
      }

      if columns.lastUsed {
        TableColumn("Last Used", value: \.lastUsed) { row in
          let text = PerformanceFormat.lastUsed(row.app)
          Text(text)
            .foregroundStyle(row.app.isFrontmost ? AnyShapeStyle(.primary) : text == "—" ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.secondary))
            .monospacedDigit()
        }
        .width(min: 76, ideal: 96)
      }
    }
  }

  @ViewBuilder
  private var emptyOverlay: some View {
    if rows.isEmpty {
      if apps.isEmpty {
        ProgressView("Measuring…")
          .controlSize(.small)
          .foregroundStyle(.secondary)
      } else if !search.isEmpty {
        ContentUnavailableView.search(text: search)
      } else {
        ContentUnavailableView("Nothing Running", systemImage: "cpu")
      }
    }
  }

  @ViewBuilder
  private var bottomOverlay: some View {
    if let notice {
      Text(notice)
        .font(.callout)
        .multilineTextAlignment(.center)
        .padding(.horizontal, Metrics.l)
        .padding(.vertical, Metrics.s)
        .glassEffect(.regular, in: .capsule)
        .padding(Metrics.m)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .accessibilityAddTraits(.isStaticText)
    } else if let row = selectedRow {
      selectionBar(for: row)
        .padding(Metrics.m)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
    }
  }

  // MARK: Cells

  @ViewBuilder
  private func nameLabel(_ row: UsageRow) -> some View {
    if let caption = row.note?.caption {
      Text("\(row.name)\(Text("  \(caption)").foregroundStyle(.tertiary))")
        .lineLimit(1)
        .truncationMode(.tail)
        .help(caption)
    } else {
      Text(row.name)
        .lineLimit(1)
        .truncationMode(.tail)
    }
  }

  private func figure(_ text: String, _ row: UsageRow, quiet: Bool = false) -> some View {
    Text(text)
      .monospacedDigit()
      .foregroundStyle(quiet ? AnyShapeStyle(.tertiary) : row.app.isSystem ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
  }

  // MARK: Floating Selection Capsule

  private var selectedRow: UsageRow? {
    guard let selection else { return nil }
    return rows.first { $0.id == selection }
  }

  private func selectionBar(for row: UsageRow) -> some View {
    let busy = working.contains(row.id)
    let canQuit = !busy && row.canQuit
    return HStack(spacing: Metrics.m) {
      AppIconView(path: row.app.bundlePath, size: 18)
      Text(row.name)
        .font(.callout.weight(.medium))
        .lineLimit(1)
      Text(Format.bytes(row.memory))
        .font(.callout)
        .foregroundStyle(.secondary)
        .monospacedDigit()
      if row.processor >= 0.5 {
        Text("· \(PerformanceFormat.percent(row.processor)) CPU")
          .font(.callout)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      Divider()
        .frame(height: 16)
      if canQuit {
        Button("Quit") {
          run(row) { await model.quit(row.app) }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .help("Quit \(row.name) (⌘⌫)")
      } else if let refusal = row.quitRefusal {
        Text(refusal)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Menu {
        menu(for: row)
      } label: {
        Image(systemName: Symbols.more)
          .frame(width: 24, height: 22)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .help("More actions for \(row.name)")
      .accessibilityLabel("More actions for \(row.name)")
      Button {
        selection = nil
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(.secondary)
          .frame(width: 20, height: 20)
      }
      .buttonStyle(.plain)
      .help("Clear selection (Esc)")
    }
    .padding(.leading, Metrics.m)
    .padding(.trailing, Metrics.s)
    .padding(.vertical, 6)
    .background {
      if drawsOffscreen {
        Capsule()
          .fill(Palette.card)
          .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: Metrics.hairline))
          .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
      }
    }
    .glassEffect(.regular, in: .capsule)
    .accessibilityIdentifier("performance.selectionBar")
  }

  @ViewBuilder private func menu(for row: UsageRow) -> some View {
    let busy = working.contains(row.id)
    Button("Quit") { run(row) { await model.quit(row.app) } }
      .disabled(!row.canQuit || busy)
    Button("Force Quit…") { forceQuitTarget = row }
      .disabled(!row.canQuit || busy)
    Divider()
    Button("Relaunch") { run(row) { await model.relaunch(row.app) } }
      .disabled(!row.canRelaunch || busy)
    Toggle("Keep Running", isOn: keepBinding(row))
      .disabled(row.app.isSystem || row.app.isGlade)
    Divider()
    if let path = row.app.bundlePath {
      Button("Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
      }
    }
    Button("Copy Name") { Copying.copy(row.name) }
  }

  private func keepBinding(_ row: UsageRow?) -> Binding<Bool> {
    Binding(
      get: { row.map { model.keepsRunning($0.app) } ?? false },
      set: { keep in if let row { model.setKeepRunning(row.app, keep) } }
    )
  }

  private func run(_ row: UsageRow, _ action: @escaping () async -> String) {
    working.insert(row.id)
    Task {
      report(await action())
      working.remove(row.id)
    }
  }

  // MARK: Rows

  private var traffic: [String: AppTraffic] {
    Dictionary(model.network.traffic.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// Yields one frame before rebuilding on filter/sort/search changes so the toolbar’s
  /// segmented control animates smoothly without competing for main-thread time.
  private func scheduleRebuild(resort: Bool) {
    rebuildTask?.cancel()
    rebuildTask = Task {
      await Task.yield()
      guard !Task.isCancelled else { return }
      rebuild(resort: resort)
    }
  }

  private func rebuild(resort: Bool) {
    let query = search.trimmingCharacters(in: .whitespaces)
    let fresh = apps
      .filter { filter.includes($0) && (query.isEmpty || $0.name.localizedStandardContains(query)) }
      .map { UsageRow($0, logicalCores: logicalCores, traffic: traffic[$0.id]) }

    if !resort, isHovering, !rows.isEmpty {
      let position = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
      rows = fresh.sorted { (position[$0.id] ?? .max, $0.id) < (position[$1.id] ?? .max, $1.id) }
    } else {
      rows = fresh.sorted(using: sortOrder + [KeyPathComparator(\UsageRow.id)])
    }
    AppsTableMemory.rows = rows
    columns.update(rows)
    AppsTableMemory.columns = columns
    if let selection, !rows.contains(where: { $0.id == selection }) {
      self.selection = nil
    }
  }
}
