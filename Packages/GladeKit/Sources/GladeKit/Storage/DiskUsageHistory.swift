import Foundation

/// Folder sizes from the last few whole-disk measurements, kept so a new one can say
/// what grew. Paths and sizes only, in Glade’s own support folder.
public enum DiskUsageHistory {
  /// The sizes one measurement listed.
  public struct Baseline: Codable, Sendable, Equatable {
    public var measured: Date
    /// Bytes for every place the measurement listed, by its identifier (its path).
    public var bytes: [String: Int64]
    /// For each folder, the most a place inside it that wasn’t listed could have taken.
    public var hidden: [String: Int64]

    public init(measured: Date, bytes: [String: Int64], hidden: [String: Int64] = [:]) {
      self.measured = measured
      self.bytes = bytes
      self.hidden = hidden
    }
  }

  struct Stored: Codable {
    var baselines: [Baseline]
  }

  public static let maximumBaselines = 5
  /// A measurement made sooner than this after the last kept one isn’t kept, so
  /// measuring twice in a row doesn’t push older ones out or compare a disk with itself.
  public static let minimumSpacing: TimeInterval = 3600

  /// The baselines kept, oldest first.
  public static func load(from url: URL = GladePaths.diskUsageHistory) -> [Baseline] {
    (JSONFiles.read(Stored.self, from: url)?.baselines ?? []).sorted { $0.measured < $1.measured }
  }

  /// The sizes a measurement lists, ready to compare a later one with.
  public static func baseline(of usage: DiskUsage) -> Baseline {
    var baseline = Baseline(measured: usage.measured, bytes: [:])
    func visit(_ node: UsageNode) {
      baseline.bytes[node.id] = node.bytes
      // A folder that isn’t listed was either too small to list or smaller than every
      // listed one, and never more than the space the list leaves over.
      let full = node.children.count >= DiskUsageMeter.maximumChildren
      let ceiling = full ? node.children.map(\.bytes).min() ?? 0 : DiskUsageMeter.minimumChildBytes
      baseline.hidden[node.id] = min(ceiling, node.unlistedBytes)
      node.children.forEach(visit)
    }
    usage.areas.forEach(visit)
    return baseline
  }

  /// The baseline a new measurement is compared with: the latest one old enough to be
  /// a different look at the disk, or failing that the oldest kept.
  public static func comparison(for measured: Date, in baselines: [Baseline]) -> Baseline? {
    let earlier = baselines.filter { $0.measured < measured }
    return earlier.last { measured.timeIntervalSince($0.measured) >= minimumSpacing } ?? earlier.first
  }

  /// Fills in what each folder was and how much it grew, against the kept baselines.
  public static func annotate(_ usage: inout DiskUsage, from url: URL = GladePaths.diskUsageHistory) {
    guard let baseline = comparison(for: usage.measured, in: load(from: url)) else { return }
    annotate(&usage, against: baseline)
  }

  public static func annotate(_ usage: inout DiskUsage, against baseline: Baseline) {
    func visit(_ node: UsageNode, parent: String?) -> UsageNode {
      var copy = node
      if let previous = baseline.bytes[node.id] {
        copy.previousBytes = previous
        copy.deltaBytes = node.bytes - previous
      } else if let parent, baseline.bytes[parent] != nil {
        // Its folder was measured then, so this was there but unlisted, or is new.
        copy.previousBytes = nil
        copy.deltaBytes = max(0, node.bytes - (baseline.hidden[parent] ?? 0))
      }
      copy.children = node.children.map { visit($0, parent: node.id) }
      return copy
    }
    usage.areas = usage.areas.map { visit($0, parent: nil) }
    usage.comparedWith = baseline.measured
  }

  /// Keeps this measurement’s sizes for the next one to compare with. One made soon
  /// after the last kept is left out, so the kept ones stay far enough apart to show
  /// a change.
  public static func record(_ usage: DiskUsage, to url: URL = GladePaths.diskUsageHistory) {
    var baselines = load(from: url)
    if let last = baselines.last, usage.measured.timeIntervalSince(last.measured) < minimumSpacing { return }
    baselines.append(baseline(of: usage))
    baselines = Array(baselines.suffix(maximumBaselines))
    do {
      try JSONFiles.write(Stored(baselines: baselines), to: url)
    } catch {
      Log.error(.scan, "Couldn’t save the disk usage history: \(error)")
    }
  }
}
