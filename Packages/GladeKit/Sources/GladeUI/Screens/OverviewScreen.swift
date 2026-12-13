import GladeKit
import SwiftUI

/// The first thing you see: how full the disk is, what can be freed, and how the Mac
/// is doing right now.
struct OverviewScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.isPageShowing) private var isShowing
  @Environment(\.pageLayout) private var pageLayout
  @State private var isWatching = false

  var body: some View {
    let widthClass = pageLayout.widthClass
    let hasSuggestions = !model.suggestions.isEmpty
    Page {
      VStack(alignment: .leading, spacing: Metrics.l) {
        FullDiskAccessBanner()
        if widthClass == .wide, hasSuggestions {
          HStack(alignment: .top, spacing: Metrics.l) {
            StorageSummary()
              .frame(maxWidth: .infinity)
            SuggestionList()
              .frame(width: 400)
          }
        } else {
          StorageSummary()
        }
        // Each tile opens Performance, sorted by what it shows; the battery opens Battery.
        HStack(alignment: .top, spacing: Metrics.l) {
          TileLink(sort: KeyPathComparator(\UsageRow.memory, order: .reverse)) { memoryTile }
          TileLink(sort: KeyPathComparator(\UsageRow.processor, order: .reverse)) { processorTile }
          TileLink(sort: KeyPathComparator(\UsageRow.graphics, order: .reverse)) { graphicsTile }
          if model.battery.status?.reading.hasBattery ?? BatteryReader.hasBattery {
            TileLink(sort: KeyPathComparator(\UsageRow.memory, order: .reverse), opens: .battery) { batteryTile }
          }
        }
        if widthClass != .wide {
          SuggestionList()
        }
      }
    }
    .onChange(of: isShowing, initial: true) {
      watch(isShowing)
    }
    .onDisappear {
      watch(false)
    }
  }

  private func watch(_ on: Bool) {
    guard on != isWatching else { return }
    isWatching = on
    if on {
      model.surfaceAppeared(detail: true)
    } else {
      model.surfaceDisappeared(detail: true)
    }
  }

  private var memoryTile: some View {
    let memory = model.snapshot?.memory
    let pressure = memory?.pressure ?? .normal
    let top = model.apps.max { $0.memoryBytes < $1.memoryBytes }
    return MetricTile(
      title: "Memory", symbol: "memorychip",
      figure: memory.map { Format.bytes($0.usedBytes) } ?? "—",
      caption: memory.map { "of \(Format.bytes($0.totalBytes)) · \(pressure.title)" } ?? "Measuring…",
      footnote: top.map { "Using the most: \($0.name), \(Format.bytes($0.memoryBytes))" },
      history: model.history.map { Double($0.memory.usedBytes) / Double(max($0.memory.totalBytes, 1)) * 100 },
      color: memory == nil ? .secondary : pressure.color
    )
  }

  private var processorTile: some View {
    let cpu = model.snapshot?.cpu
    let top = model.apps.max { $0.cpuPercent < $1.cpuPercent }
    return MetricTile(
      title: "Processor", symbol: "cpu",
      figure: cpu.map { "\(Int($0.totalPercent.rounded()))%" } ?? "—",
      caption: cpu.map { "\($0.logicalCores) cores" } ?? "Measuring…",
      // Per-app figures are a share of one core; show them as a share of the whole Mac.
      footnote: top.flatMap { app in
        let share = app.cpuPercent / Double(max(cpu?.logicalCores ?? 1, 1))
        return share >= 1 ? "Using the most: \(app.name), \(Int(share.rounded()))%" : nil
      },
      history: model.history.map(\.cpu.totalPercent),
      color: Palette.load((cpu?.totalPercent ?? 0) / 100)
    )
  }

  private var batteryTile: some View {
    let status = model.battery.status
    let reading = status?.reading
    let caption: String =
      switch reading?.state {
      case .charging: status?.estimates.minutesToFull.map { "Full in \(BatteryFormat.minutes($0))" } ?? "Charging"
      case .onBattery: status?.estimates.minutesLeft.map { "\(BatteryFormat.timeLeft($0).prefix(1).uppercased())\(BatteryFormat.timeLeft($0).dropFirst()) left" } ?? "On battery"
      case .notCharging: "Not charging"
      case .charged: "Charged"
      case .noBattery, nil: "Measuring…"
      }
    let day = model.battery.history.samples(since: Date().addingTimeInterval(-86_400))
    return MetricTile(
      title: "Battery", symbol: "battery.75percent",
      figure: reading?.percent.map { "\($0)%" } ?? "—",
      caption: caption,
      footnote: status?.sentence,
      history: day.map { Double($0.percent) },
      color: Palette.good
    )
  }

  private var graphicsTile: some View {
    let gpu = model.snapshot?.gpu
    let top = model.apps.max { ($0.gpuPercent ?? 0) < ($1.gpuPercent ?? 0) }
    return MetricTile(
      title: "Graphics", symbol: "cube.transparent",
      figure: gpu?.utilizationPercent.map { "\(Int($0.rounded()))%" } ?? "—",
      caption: gpu?.name ?? "No reading",
      footnote: top.flatMap { app in
        (app.gpuPercent ?? 0) >= 1 ? "Using the most: \(app.name), \(Int(app.gpuPercent ?? 0))%" : nil
      },
      history: model.history.map { $0.gpu?.utilizationPercent ?? 0 },
      color: Palette.load((gpu?.utilizationPercent ?? 0) / 100)
    )
  }
}

/// A live tile as a button that opens Performance with its apps sorted by the same
/// reading. It looks the same at rest and lightens a little under the pointer.
private struct TileLink<Tile: View>: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isQuickOpenOpen) private var isQuickOpenOpen
  var sort: KeyPathComparator<UsageRow>
  var opens: AppModel.Section = .performance
  @ViewBuilder var tile: Tile
  @State private var isHovering = false

  var body: some View {
    Button {
      // Graphics sorts only when the table shows its column.
      if opens == .performance, sort.keyPath != \UsageRow.graphics || AppsTableMemory.columns.graphics {
        AppsTableMemory.sortOrder = [sort]
      }
      model.section = opens
    } label: {
      tile
        .overlay {
          RoundedRectangle(cornerRadius: Metrics.cardRadius)
            .fill(Color.primary.opacity(isHovering && !isQuickOpenOpen ? 0.04 : 0))
            .allowsHitTesting(false)
        }
        .contentShape(.rect(cornerRadius: Metrics.cardRadius))
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      guard !isQuickOpenOpen else { return }
      withAnimation(reduceMotion ? nil : .snappy(duration: 0.12)) { isHovering = hovering }
    }
    .onChange(of: isQuickOpenOpen) { _, open in
      if open { isHovering = false }
    }
    .accessibilityHint("Opens \(opens.title)")
  }
}

/// The disk at a glance, and the one decision that matters: how much to free.
private struct StorageSummary: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accentMark) private var accentMark
  @Environment(\.isQuickOpenOpen) private var isQuickOpenOpen
  /// The slice or legend entry under the pointer; `-demoHoverSegment <id>` sets one
  /// for screenshots.
  @State private var hovered: String?
  private let pinned = UserDefaults.standard.string(forKey: "demoHoverSegment")
  /// The sheet that says what everything else on the disk is.
  @State private var showsUsage = false

  var body: some View {
    let segments = legendSegments
    let hover = Binding(
      get: { isQuickOpenOpen ? nil : (pinned ?? hovered) },
      set: { if pinned == nil, !isQuickOpenOpen { hovered = $0 } }
    )
    // The same inner padding as the tiles and suggestions, so the large figures down
    // the page start on one edge.
    Card(padding: Metrics.l) {
      VStack(alignment: .leading, spacing: Metrics.l) {
        VStack(alignment: .leading, spacing: 2) {
          Text(volume.map { Format.bytes($0.availableBytes) } ?? "—")
            .font(.figure(40))
            .contentTransition(.numericText())
          Text(volume.map { "available of \(Format.bytes($0.totalBytes)) on \($0.name)" } ?? "Measuring…")
            .font(.title3)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        if let total = volume?.totalBytes {
          // Room for the bar’s hover bubble, so it never covers the line above.
          StorageBar(segments: segments, total: total, hovered: hover)
            .padding(.top, StorageBar.bubbleRoom - Metrics.l)
          Legend(segments: segments, hovered: hover) { showsUsage = true }
        }

        Divider()

        if case .scanning(let done, let total) = model.scanState {
          HStack(spacing: Metrics.m) {
            ProgressView(value: Double(done), total: Double(max(total, 1)))
              .frame(maxWidth: 240)
            Text("Looking for what can be freed…")
              .foregroundStyle(.secondary)
            Spacer()
            Button("Stop") { model.cancelScan() }
              .secondaryAction()
          }
        } else if model.scan == nil {
          HStack(spacing: Metrics.m) {
            Text("Scan to see what can be freed safely.")
              .foregroundStyle(.secondary)
            Spacer()
            Button("Scan Storage", systemImage: Symbols.scan) { model.startScan() }
              .principalAction()
              .accessibilityIdentifier("overview.scanStorage")
              .controlSize(.large)
          }
        } else {
          HStack(alignment: .center, spacing: Metrics.l) {
            // The big figure is what a clean frees now; what goes to the Trash frees
            // nothing until it’s emptied, so it’s named on its own.
            let free = model.immediateBytes
            let trash = model.trashBytes
            VStack(alignment: .leading, spacing: 2) {
              HStack(alignment: .firstTextBaseline, spacing: Metrics.s) {
                Text(Format.bytes(free > 0 ? free : trash))
                  .font(.figure(26))
                  .foregroundStyle(accentMark)
                  .contentTransition(.numericText())
                if free > 0, trash > 0 {
                  Text("+ \(Format.bytes(trash)) to the Trash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
              }
              HStack(spacing: Metrics.s) {
                Text(free > 0 || trash == 0 ? "ready to free" : "to move to the Trash")
                  .foregroundStyle(.secondary)
                LevelMenu()
              }
              .font(.callout)
            }
            .accessibilityElement(children: .contain)
            Spacer()
            Button("Review", systemImage: Symbols.review) { model.section = .storage }
              .principalAction()
              .accessibilityIdentifier("overview.review")
              .controlSize(.large)
              .keyboardShortcut(.return, modifiers: .command)
          }
        }
      }
    }
    .sheet(isPresented: $showsUsage) {
      DiskUsageSheet { showsUsage = false }
    }
    .onChange(of: isQuickOpenOpen) { _, open in
      if open { hovered = nil }
    }
    .task {
      // `-demoUsage YES` opens the sheet, for screenshots.
      if DemoState.value("demoUsage") != nil { showsUsage = true }
    }
  }

  private var volume: VolumeInfo? { model.snapshot?.disk ?? model.scan?.volume }

  /// The bar’s slices, with the catch-all given a short name.
  private var legendSegments: [BarSegment] {
    model.storageSegments.map { segment in
      var segment = segment
      if segment.id == "other", model.scan != nil { segment.title = "Other" }
      return segment
    }
  }
}

/// The key under the storage bar, in the bar’s order: what Glade can clear, family by
/// family, then everything else on the disk, in one fixed grid of four columns, so
/// every width and appearance lays it out the same way. Pointing at an entry lights
/// its slice; the entries' pointer areas meet, so moving from one to the next never
/// passes over nothing. Everything else is a button that opens what it's made of.
private struct Legend: View {
  var segments: [BarSegment]
  @Binding var hovered: String?
  var openOther: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let spacing = Metrics.xl
  private static let lineSpacing = Metrics.s
  private static let columns = Array(
    repeating: GridItem(.flexible(), spacing: spacing, alignment: .leading), count: 4
  )

  var body: some View {
    let shown = segments.filter { $0.bytes > 0 }
    let clearable = shown.filter { $0.id != "other" }
    VStack(alignment: .leading, spacing: Self.lineSpacing) {
      if !clearable.isEmpty {
        HStack(spacing: Metrics.xs) {
          Text("Glade can clear")
          Text(Format.bytes(clearable.reduce(0) { $0 + $1.bytes }))
            .monospacedDigit()
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
      }
      LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Self.lineSpacing) {
        ForEach(shown) { segment in
          if segment.id == "other" {
            Button(action: openOther) { entry(segment, opens: true) }
              .buttonStyle(.plain)
              .help("See what else is on this disk")
              .accessibilityIdentifier("overview.other")
          } else {
            entry(segment)
          }
        }
      }
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: hovered)
  }

  private func entry(_ segment: BarSegment, opens: Bool = false) -> some View {
    HStack(spacing: 6) {
      Circle()
        .fill(segment.legendColor)
        .frame(width: 8, height: 8)
      Text(segment.title)
        .foregroundStyle(hovered == segment.id ? .primary : .secondary)
        .lineLimit(1)
      Spacer(minLength: Metrics.s)
      Text(Format.bytes(segment.bytes))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
      if opens {
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
    }
    .font(.callout)
    .padding(.horizontal, 4)
    .padding(.vertical, 1)
    .background(Color.primary.opacity(hovered == segment.id ? 0.06 : 0), in: .rect(cornerRadius: 5))
    .padding(.horizontal, -4)
    // The pointer area reaches halfway to each neighbour.
    .padding(.horizontal, Self.spacing / 2)
    .padding(.vertical, Self.lineSpacing / 2)
    .contentShape(.rect)
    .onHover { inside in
      if inside { hovered = segment.id } else if hovered == segment.id { hovered = nil }
    }
    .padding(.horizontal, -Self.spacing / 2)
    .padding(.vertical, -Self.lineSpacing / 2)
    .accessibilityElement(children: .combine)
  }
}

/// Things Glade’s rules would quit or shut down to free memory.
private struct SuggestionList: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var outcome: String?

  var body: some View {
    let suggestions = Array(model.suggestions.prefix(4))
    VStack(alignment: .leading, spacing: Metrics.s) {
      if !suggestions.isEmpty {
        HStack(alignment: .firstTextBaseline) {
          SectionTitle("Suggestions")
          Spacer(minLength: Metrics.s)
          // Review is Overview’s main action, so this one is quiet.
          FreeUpMemoryButton(style: .secondary, identifier: "overview.freeUpMemory")
        }
        Card(padding: 0) {
          VStack(spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
              VStack(spacing: 0) {
                // The same insets as Storage’s row separators: from the text edge to
                // the content’s trailing edge.
                if index > 0 { Divider().padding(.leading, 56).padding(.trailing, Metrics.l) }
                SuggestionRow(suggestion) { outcome = $0 }
                  .padding(.horizontal, Metrics.l)
                  .padding(.vertical, Metrics.m)
              }
              .suggestionTransition(reduceMotion: reduceMotion)
            }
          }
        }
      }
      if let outcome {
        Text(outcome)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
    .animation(.smooth(duration: 0.3), value: suggestions.map(\.id))
  }
}

extension MemoryPressure {
  var title: String {
    switch self {
    case .normal: "Normal"
    case .warning: "Under pressure"
    case .critical: "Critical"
    }
  }

  /// Memory’s colour follows pressure, not how full it is: macOS keeps memory full on
  /// purpose, so a full bar is no cause for alarm.
  var color: Color {
    switch self {
    case .normal: Palette.good
    case .warning: Palette.warning
    case .critical: Palette.critical
    }
  }
}
