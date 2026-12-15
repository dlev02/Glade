import AppKit
import GladeKit
import SwiftUI

/// The menu bar popover: the Mac at a glance, and the one or two things worth doing,
/// without opening the window. The popover itself is the only glass; everything in it
/// sits on plain fills.
struct MenuBarView: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.displayScale) private var scale
  @Environment(AppModel.self) private var model
  @Environment(\.screenOverrides) private var overrides
  @Environment(\.openWindow) private var openWindow
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var outcome: String?
  @State private var confirmingTrash = false
  @State private var working = false

  var body: some View {
    let suggestion = (overrides.suggestions ?? model.suggestions).first
    VStack(alignment: .leading, spacing: Metrics.m) {
      freeSpace
      readings
      if let line = model.batteryLine {
        Button { showBattery() } label: {
          HStack(spacing: Metrics.m) {
            Image(systemName: line.symbol)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(.secondary)
              .frame(width: 24, height: 24)
              .background(.fill.opacity(0.5), in: .rect(cornerRadius: 6))
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
              Text(line.text)
                .lineLimit(1)
              if let detail = [line.detail, batteryHealth].compactMap({ $0 }).first {
                Text([line.detail, batteryHealth].compactMap { $0 }.joined(separator: " · "))
                  .font(.callout)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
                  .minimumScaleFactor(0.85)
                  .accessibilityLabel(detail)
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Metrics.m)
        .help("Show \(model.batteryTitle)")
        .accessibilityIdentifier("popover.battery")
      }
      if !model.upkeep.accessories.isEmpty { accessories }
      if let suggestion {
        SuggestionRow(suggestion, iconSize: 24, onGlass: false) { outcome = $0 }
          .padding(.horizontal, Metrics.m)
          .suggestionTransition(reduceMotion: reduceMotion)
      }
      quickActions
      if let outcome {
        Text(outcome)
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, Metrics.m)
          .accessibilityIdentifier("popover.outcome")
      }
      if model.scan != nil, model.selectedBytes > 0 {
        let free = model.immediateBytes
        let count = model.cleanItems.count
        Button {
          showStorage()
        } label: {
          // The figure is what a clean frees now, as on Overview; Trash-only
          // selections are counted in items, since they free nothing yet.
          Text(free > 0 ? "Review \(Format.bytes(free))…" : count == 1 ? "Review 1 Item…" : "Review \(count) Items…")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(model.tint)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 9))
        .accessibilityIdentifier("popover.review")
        .keyboardShortcut(.defaultAction)
      }
      footer
    }
    .padding(Metrics.l)
    .frame(width: 344)
    .monospacedDigit()
    .background(scheme == .dark ? Color(nsColor: NSColor(hex: 0x111112)) : Color(nsColor: NSColor(hex: 0xF7F7F5)))
    .fixedSize(horizontal: false, vertical: true)
    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: suggestion?.id)
    .onAppear { model.menuAppeared() }
    .onDisappear {
      model.menuDisappeared()
      confirmingTrash = false
    }
  }

  private var card: Color { scheme == .dark ? Color(nsColor: NSColor(hex: 0x1C1C1F)) : .white }

  // MARK: Free space

  @ViewBuilder private var freeSpace: some View {
    let disk = model.snapshot?.disk ?? model.scan?.volume
    VStack(alignment: .leading, spacing: Metrics.s) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(disk.map { Format.bytes($0.availableBytes) } ?? "—")
          .font(.figure(28))
          .contentTransition(.numericText())
        Text(disk.map { "available of \(Format.bytes($0.totalBytes))" } ?? "Measuring…")
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .layoutPriority(-1)
        Spacer(minLength: Metrics.xs)
        diskHealth
      }
      if let disk {
        LevelBar(fraction: 1 - disk.freeFraction, color: Palette.load(1 - disk.freeFraction))
      }
      if let traffic = model.throughput, traffic.down + traffic.up >= 1_000 {
        Text("↓ \(Format.bytes(Int64(traffic.down)))/s · ↑ \(Format.bytes(Int64(traffic.up)))/s")
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.horizontal, Metrics.s)
          .padding(.vertical, 3)
          .background(.fill.opacity(0.5), in: .capsule)
          .contentTransition(.numericText())
          .accessibilityLabel("Network: receiving \(Format.bytes(Int64(traffic.down))) a second, sending \(Format.bytes(Int64(traffic.up))) a second")
          .accessibilityIdentifier("popover.network")
      }
    }
    .padding(.horizontal, Metrics.m)
    .accessibilityElement(children: .combine)
  }

  /// A dot and a word for the startup disk’s own health, when it reports one.
  @ViewBuilder private var diskHealth: some View {
    if let health = model.upkeep.diskHealth, health.status == .verified || health.status == .failing {
      let colour: Color = health.status == .failing ? Palette.critical : health.isWorn ? Palette.warning : Palette.good
      HStack(spacing: 4) {
        Circle().fill(colour).frame(width: 6, height: 6)
        Text(health.label)
          .font(.caption)
          .foregroundStyle(health.status == .failing ? AnyShapeStyle(Palette.critical) : AnyShapeStyle(.secondary))
      }
      .fixedSize()
      .help(health.summary)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Disk health: \(health.summary)")
      .accessibilityIdentifier("popover.diskHealth")
    }
  }

  // MARK: Battery and devices

  /// "Health 96% · 412 cycles", beside whatever the battery line says.
  private var batteryHealth: String? {
    guard let reading = model.battery.status?.reading, let health = reading.healthPercent else { return nil }
    let cycles = reading.cycleCount.map { " · \($0.formatted()) cycles" } ?? ""
    return "Health \(health)%\(cycles)"
  }

  /// The charge of connected mice, keyboards and earbuds, in one line.
  private var accessories: some View {
    HStack(spacing: Metrics.m) {
      ForEach(model.upkeep.accessories.prefix(4)) { device in
        HStack(spacing: 4) {
          Image(systemName: Self.symbol(for: device.kind))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
          Text("\(device.percent)%")
            .font(.callout)
            .foregroundStyle(device.isLow ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.primary))
          if device.isCharging {
            Image(systemName: "bolt.fill")
              .font(.system(size: 8))
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
          }
        }
        .help(device.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name): \(device.percent)%\(device.isCharging ? ", charging" : device.isLow ? ", low" : "")")
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Metrics.m)
    .accessibilityIdentifier("popover.devices")
  }

  static func symbol(for kind: AccessoryBattery.Kind) -> String {
    switch kind {
    case .airpods: "airpodspro"
    case .headphones: "headphones"
    case .mouse: "magicmouse"
    case .trackpad: "hand.point.up.left"
    case .keyboard: "keyboard"
    case .other: "battery.75percent"
    }
  }

  // MARK: Quick actions

  /// Free Up Memory, Empty Trash and, when a disk is connected, Eject, in one tile.
  @ViewBuilder private var quickActions: some View {
    let plan = model.reliefPlan
    let memory = plan.memoryBytes(of: plan.defaultSelection)
    let trash = model.upkeep.trashBytes
    let volumes = model.upkeep.volumes
    Group {
      if confirmingTrash {
        VStack(alignment: .leading, spacing: Metrics.s) {
          Text("Empty the Trash?")
            .fontWeight(.medium)
          Text("\(Format.bytes(trash)) will be removed for good.")
            .font(.callout)
            .foregroundStyle(.secondary)
          HStack {
            Spacer()
            Button("Cancel") { confirmingTrash = false }
              .keyboardShortcut(.cancelAction)
              .accessibilityIdentifier("popover.emptyTrash.cancel")
            Button("Empty Trash", role: .destructive) { emptyTrash() }
              .accessibilityIdentifier("popover.emptyTrash.confirm")
          }
          .controlSize(.small)
        }
        .padding(Metrics.m)
      } else {
        HStack(spacing: 0) {
          MenuQuickAction(
            symbol: "memorychip", title: "Free Up Memory",
            caption: memory >= 50_000_000 ? Format.bytes(memory) : nil, identifier: "popover.freeUpMemory"
          ) { showRelief() }
          Divider().padding(.vertical, Metrics.m)
          MenuQuickAction(
            symbol: "trash", title: "Empty Trash", caption: trash > 0 ? Format.bytes(trash) : "Empty",
            identifier: "popover.emptyTrash"
          ) {
            outcome = nil
            confirmingTrash = true
          }
          .disabled(trash <= 0 || working)
          if let only = volumes.first, volumes.count == 1 {
            Divider().padding(.vertical, Metrics.m)
            MenuQuickAction(symbol: "eject", title: "Eject", caption: only.name, identifier: "popover.eject") { eject(only) }
              .disabled(working)
          } else if volumes.count > 1 {
            Divider().padding(.vertical, Metrics.m)
            Menu {
              ForEach(volumes) { volume in
                Button(volume.name) { eject(volume) }
              }
            } label: {
              MenuQuickAction(symbol: "eject", title: "Eject", caption: "\(volumes.count) disks", identifier: "popover.eject") {}
                .allowsHitTesting(false)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .disabled(working)
          }
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .background(card, in: .rect(cornerRadius: 11))
    .overlay {
      RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.12), lineWidth: 1 / scale)
    }
  }

  private func emptyTrash() {
    confirmingTrash = false
    working = true
    Task {
      let result = await model.runMaintenance(.trash)
      outcome = result.message
      working = false
    }
  }

  private func eject(_ volume: EjectableVolume) {
    working = true
    Task {
      outcome = await model.eject(volume)
      working = false
    }
  }

  // MARK: Readings

  /// Memory, processor and graphics in one tile, divided by hairlines.
  private var readings: some View {
    HStack(spacing: 0) {
      memory
      Divider().padding(.vertical, Metrics.m)
      processor
      Divider().padding(.vertical, Metrics.m)
      graphics
    }
    .fixedSize(horizontal: false, vertical: true)
    .background(card, in: .rect(cornerRadius: 11))
    .overlay {
      RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.12), lineWidth: 1 / scale)
    }
  }

  private var memory: some View {
    let memory = model.snapshot?.memory
    let pressure = memory?.pressure ?? .normal
    return MenuReading(
      title: "Memory",
      figure: memory.map { Format.bytes($0.usedBytes) } ?? "—",
      caption: memory == nil ? "Measuring…" : pressure.title,
      history: model.history.map { Double($0.memory.usedBytes) / Double(max($0.memory.totalBytes, 1)) * 100 },
      color: memory == nil ? .secondary : pressure.color
    )
  }

  private var processor: some View {
    let cpu = model.snapshot?.cpu
    return MenuReading(
      title: "Processor",
      figure: cpu.map { "\(Int($0.totalPercent.rounded()))%" } ?? "—",
      caption: cpu.map { "\($0.logicalCores) cores" } ?? "Measuring…",
      history: model.history.map(\.cpu.totalPercent),
      color: Palette.load((cpu?.totalPercent ?? 0) / 100)
    )
  }

  private var graphics: some View {
    let gpu = model.snapshot?.gpu
    return MenuReading(
      title: "Graphics",
      figure: gpu?.utilizationPercent.map { "\(Int($0.rounded()))%" } ?? "—",
      caption: gpu?.coreCount.map { "\($0) cores" } ?? "No reading",
      history: model.history.map { $0.gpu?.utilizationPercent ?? 0 },
      color: Palette.load((gpu?.utilizationPercent ?? 0) / 100)
    )
  }

  // MARK: Footer

  private var footer: some View {
    HStack(spacing: Metrics.xs) {
      Button("Open \(Brand.name)") { showWindow() }
        .accessibilityIdentifier("popover.open")
      Spacer()
      Button("Settings") {
        showWindow()
        WebWindowHost.sendWhenOpen(.gladeOpenSettings)
      }
      .accessibilityIdentifier("popover.settings")
      Button("Quit \(Brand.name)") { NSApp.terminate(nil) }
        .accessibilityIdentifier("popover.quit")
    }
    .buttonStyle(PopoverFooterButtonStyle())
    // The buttons' words sit on the same edge as the readings above them.
    .padding(.horizontal, Metrics.m - Metrics.s)
  }

  private func showWindow() {
    openWindow(id: "main")
    NSApp.activate()
  }

  private func showRelief() {
    model.section = .performance
    showWindow()
    model.openRelief()
  }

  private func showBattery() {
    model.section = .battery
    showWindow()
  }

  private func showStorage() {
    model.section = .storage
    showWindow()
  }
}
