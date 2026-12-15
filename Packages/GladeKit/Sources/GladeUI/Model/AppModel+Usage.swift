import Foundation
import GladeKit

/// What everything on the disk is: measuring it, and what the last scan found in each place.
extension AppModel {
  public var isMeasuringUsage: Bool { usageState != .idle }

  /// Shows the last measurement if there is one, and measures when there isn't.
  public func openUsage() async {
    guard !isMeasuringUsage else { return }
    if usage == nil, !isDemo {
      let saved = await Task.detached(priority: .userInitiated) { DiskUsageMeter.loadLast() }.value
      if usage == nil, let saved { usage = saved }
    }
    if usage == nil { measureUsage() }
  }

  public func measureUsage() {
    guard !isMeasuringUsage else { return }
    // Sample data never walks the real disk.
    if isDemo {
      usage = Self.sampleUsage(volume: snapshot?.disk ?? scan?.volume ?? .current())
      return
    }
    let cancel = CancelFlag()
    usageCancel = cancel
    usagePartial = []
    usageState = .measuring(done: 0, total: 1)
    let config = config
    Task { [weak self] in
      let result = await DiskUsageMeter.measure(config: config, cancel: cancel) { [weak self] progress in
        Task { @MainActor [weak self] in
          guard let self, self.isMeasuringUsage else { return }
          self.usageState = .measuring(done: progress.finished, total: progress.total)
          if let area = progress.area {
            self.usagePartial.append(area)
            self.usagePartial.sort { $0.bytes > $1.bytes }
          }
        }
      }
      guard let self else { return }
      if let result {
        Task { await PersistenceWriter.shared.saveUsage(result) }
        self.usage = result
      }
      self.usagePartial = []
      self.usageState = .idle
    }
  }

  public func cancelUsage() {
    usageCancel?.cancel()
  }

  /// For each folder, how much of it the last scan lists in Storage.
  public var usageListed: [String: Int64] {
    guard let usage, let scan else { return [:] }
    return usage.clearable(in: scan)
  }

  /// A made-up disk for screenshots. Places in the home folder and Applications carry
  /// the paths they’d have, so the sheet offers what it would for them; the sample
  /// findings and apps sit at the same paths.
  static func sampleUsage(volume: VolumeInfo) -> DiskUsage {
    let home = Protection.clean(NSHomeDirectory())
    let day: TimeInterval = 86_400
    /// `grew` is how much bigger it is than at the earlier measurement, in gigabytes;
    /// `idle` is how many days since anything inside changed.
    func node(
      _ title: String, _ gigabytes: Double, path: String? = nil, grew: Double? = nil, idle: Double = 3,
      _ children: [UsageNode] = []
    ) -> UsageNode {
      var node = UsageNode(
        id: path ?? "sample:" + title, title: title, path: path, bytes: Int64(gigabytes * 1e9), children: children,
        lastUsed: Date().addingTimeInterval(-idle * day)
      )
      if path != nil {
        node.deltaBytes = Int64((grew ?? 0) * 1e9)
        node.previousBytes = node.bytes - (node.deltaBytes ?? 0)
      }
      return node
    }
    let support = home + "/Library/Application Support"
    let areas = [
      node("Home Folder", 212, path: home, grew: 19.6, idle: 0, [
        node("Library", 131, path: home + "/Library", grew: 13.9, idle: 0, [
          node("Application Support", 58, path: support, grew: 5.1, idle: 0, [
            node("CleanShot", 22.4, path: support + "/CleanShot", grew: 3.8, idle: 1),
            node("Dreamtime", 14.2, path: support + "/Dreamtime", idle: 540),
            node("Steam", 9.9, path: support + "/Steam", grew: 1.3, idle: 140), node("minecraft", 2.9, path: support + "/minecraft", idle: 330),
          ]),
          node("Developer", 49, path: home + "/Library/Developer", grew: 7.4, idle: 0, [
            node("Xcode", 31, path: home + "/Library/Developer/Xcode", grew: 6.2, idle: 0),
            node("CoreSimulator", 15, path: home + "/Library/Developer/CoreSimulator", grew: 1.2, idle: 1),
          ]),
          node("Containers", 14, path: home + "/Library/Containers", grew: 1.4, idle: 0, [
            node("Docker", 11.5, path: home + "/Library/Containers/com.docker.docker", grew: 1.4, idle: 0),
            node("Final Cut Pro", 2.4, path: home + "/Library/Containers/com.apple.FinalCut", idle: 420),
          ]),
        ]),
        node("Movies", 38, path: home + "/Movies", grew: 0.2, idle: 12, [
          node("Holiday", 21, path: home + "/Movies/Holiday", idle: 200),
          node("Samples", 9.6, path: home + "/Movies/Samples", idle: 610),
          node("Screen Recordings", 6.8, path: home + "/Movies/Screen Recordings", grew: 0.2, idle: 12),
        ]),
        node("Developer", 24, path: home + "/Developer", grew: 4.3, idle: 0, [
          node("Lantern", 9.4, path: home + "/Developer/Lantern", grew: 2.9, idle: 0),
          node("Atlas", 7.1, path: home + "/Developer/Atlas", grew: 1.4, idle: 0),
          node("old-prototypes", 5.2, path: home + "/Developer/old-prototypes", idle: 720),
        ]),
        node("Pictures", 11, path: home + "/Pictures", grew: 1.2, idle: 2),
        node("Documents", 6.2, path: home + "/Documents", idle: 5, [
          node("Tax 2023", 1.8, path: home + "/Documents/Tax 2023", idle: 880),
        ]),
      ]),
      node("Applications", 30, path: "/Applications", grew: 0.6, idle: 1, [
        node("Adobe Photoshop 2025", 6.1, path: "/Applications/Adobe Photoshop 2025", idle: 42),
        node("Final Cut Pro.app", 6, path: "/Applications/Final Cut Pro.app", idle: 420), node("Xcode.app", 4.2, path: "/Applications/Xcode.app", grew: 0.6, idle: 1),
        node("iMovie.app", 4, path: "/Applications/iMovie.app", idle: 240),
        node("Android Studio.app", 3.5, path: "/Applications/Android Studio.app", idle: 60),
        node("Docker.app", 2.1, path: "/Applications/Docker.app", idle: 1), node("Blender.app", 1, path: "/Applications/Blender.app", idle: 35),
      ]),
      node("macOS Downloads & Assets", 48, [node("iOS Simulator Systems", 25), node("visionOS Simulator Systems", 15)]),
      node("macOS", 37, [node("Preboot", 19), node("System", 14), node("Recovery", 3)]),
      node("System Data", 22), node("Library (Shared by All Accounts)", 18), node("Memory Swap", 8),
    ]
    let measured = areas.reduce(0) { $0 + $1.bytes }
    var usage = DiskUsage(
      measured: Date(), seconds: 41, volume: volume, areas: areas,
      unmeasuredBytes: max(Int64(31e9), volume.usedBytes - measured), protectedSkipped: 212, unreadable: 0
    )
    usage.purgeableBytes = Int64(18.4e9)
    usage.snapshots = [
      LocalSnapshot(name: "com.apple.os.update-4F2A91C07B3D", kind: "macOS system snapshot", purgeable: false),
      LocalSnapshot(name: "com.apple.TimeMachine.2026-12-14-221503.local", kind: "Time Machine local snapshot", purgeable: true),
    ]
    usage.comparedWith = Date().addingTimeInterval(-9 * day)
    return usage
  }
}
