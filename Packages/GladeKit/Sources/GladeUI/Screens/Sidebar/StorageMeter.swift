import GladeKit
import SwiftUI

/// Free space and clearable storage at the foot of the sidebar: a three-part bar
/// (used, clearable in the accent colour, free) with a hover popover breaking down
/// the largest clearable categories. Clicking opens Storage.
struct StorageMeter: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accentMark) private var accentMark
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var openCategory: (StorageCategory) -> Void

  @State private var isHovering = false
  @State private var showsPopover = false
  @State private var hoverTask: Task<Void, Never>?

  var body: some View {
    if let disk = model.snapshot?.disk ?? model.scan?.volume {
      let low = isLow(disk)
      let readyBytes = model.immediateBytes + model.trashBytes
      let clearable = clearableBytes
      let usedFraction = min(1, max(0, 1 - disk.freeFraction))
      let clearableFraction = disk.totalBytes > 0 ? min(usedFraction, Double(readyBytes) / Double(disk.totalBytes)) : 0
      let steadyFraction = max(0, usedFraction - clearableFraction)

      Button {
        showsPopover = false
        model.section = .storage
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          threePartBar(steady: steadyFraction, clearable: clearableFraction, low: low)
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(Format.bytes(disk.availableBytes)) available")
              .font(.callout.weight(low ? .medium : .regular))
              .foregroundStyle(low ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
              .monospacedDigit()
              .lineLimit(1)
            Spacer(minLength: 0)
          }
          if readyBytes > 0 {
            Text("\(Format.bytes(readyBytes)) ready to free")
              .font(.caption)
              .foregroundStyle(accentMark)
              .monospacedDigit()
              .lineLimit(1)
          }
        }
        .padding(.horizontal, Metrics.s)
        .padding(.vertical, Metrics.s)
        .background(Color.primary.opacity(isHovering ? 0.06 : 0), in: .rect(cornerRadius: Metrics.s))
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .onHover { hovering in
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.12)) { isHovering = hovering }
        hoverTask?.cancel()
        if hovering, !topCategories.isEmpty {
          hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, isHovering else { return }
            showsPopover = true
          }
        }
      }
      .popover(isPresented: $showsPopover, arrowEdge: .trailing) {
        breakdownPopover(disk: disk, clearable: clearable)
      }
      .padding(.horizontal, Metrics.s)
      .padding(.bottom, Metrics.s)
      .help("Show Storage")
      .accessibilityIdentifier("sidebar.freeSpace")
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(Format.bytes(disk.availableBytes)) available")
      .accessibilityHint("Shows Storage")
      .accessibilityAddTraits(.isButton)
    }
  }

  private func threePartBar(steady: Double, clearable: Double, low: Bool) -> some View {
    GeometryReader { proxy in
      let width = max(proxy.size.width, 1)
      let steadyWidth = width * steady
      let clearableWidth = width * clearable
      ZStack(alignment: .leading) {
        Capsule().fill(Palette.track)
        HStack(spacing: 1) {
          if steadyWidth > 0 {
            Rectangle()
              .fill(low ? Palette.critical : Color.secondary.opacity(0.65))
              .frame(width: steadyWidth)
          }
          if clearableWidth > 0 {
            Rectangle()
              .fill(accentMark)
              .frame(width: clearableWidth)
          }
        }
        .clipShape(.capsule)
      }
    }
    .frame(height: 6)
  }

  private func breakdownPopover(disk: VolumeInfo, clearable: Int64) -> some View {
    VStack(alignment: .leading, spacing: Metrics.s) {
      HStack {
        Text(disk.name)
          .font(.headline)
        Spacer()
        Text("\(Format.bytes(disk.usedBytes)) of \(Format.bytes(disk.totalBytes))")
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      Divider()
      Text("Largest clearable")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
      ForEach(topCategories, id: \.category) { entry in
        Button {
          showsPopover = false
          openCategory(entry.category)
        } label: {
          HStack(spacing: Metrics.s) {
            Circle()
              .fill(entry.category.family.color)
              .frame(width: 7, height: 7)
            Text(entry.category.title)
              .font(.callout)
              .lineLimit(1)
            Spacer(minLength: Metrics.m)
            Text(Format.bytes(entry.bytes))
              .font(.callout)
              .foregroundStyle(.secondary)
              .monospacedDigit()
          }
          .padding(.vertical, 3)
          .padding(.horizontal, 4)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
      Divider()
      HStack {
        Text("\(Format.bytes(clearable)) clearable across scan")
          .font(.caption)
          .foregroundStyle(accentMark)
          .monospacedDigit()
        Spacer()
        Button("Open Storage") {
          showsPopover = false
          model.section = .storage
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
      }
    }
    .padding(Metrics.m)
    .frame(width: 268)
  }

  private var clearableBytes: Int64 {
    guard let scan = model.scan else { return 0 }
    return scan.findings
      .filter { $0.category != .installedApps && !$0.isBlocked && $0.recovery != .permanent && $0.risk != .personal }
      .reduce(0) { $0 + $1.bytes }
  }

  private var topCategories: [(category: StorageCategory, bytes: Int64)] {
    guard let scan = model.scan else { return [] }
    var totals: [StorageCategory: Int64] = [:]
    for finding in scan.findings where finding.category != .installedApps && !finding.isBlocked && finding.recovery != .permanent && finding.risk != .personal {
      totals[finding.category, default: 0] += finding.bytes
    }
    return totals
      .map { (category: $0.key, bytes: $0.value) }
      .sorted { $0.bytes > $1.bytes }
      .prefix(5)
      .map { $0 }
  }

  private func isLow(_ disk: VolumeInfo) -> Bool {
    let threshold = Int64(model.config.automation.storageFreeGB * 1_000_000_000)
    return disk.availableBytes < threshold || disk.freeFraction < 0.1
  }
}
