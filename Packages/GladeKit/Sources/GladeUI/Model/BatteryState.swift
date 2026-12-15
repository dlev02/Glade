import Foundation
import GladeKit

/// What the Battery section shows, refreshed by `AppModel.sampleBattery()`.
public struct BatteryState {
  var liveRevision = UUID()
  var historyRevision = UUID()
  var sleepsRevision = UUID()

  public var status: BatteryStatus? { didSet { liveRevision = UUID() } }
  public var history = BatteryHistory() { didSet { historyRevision = UUID() } }
  public var awake: AwakeReport? { didSet { liveRevision = UUID() } }
  /// Recent sleeps, newest first, once the power log has been read.
  public var sleeps: [SleepRecord] = [] { didSet { sleepsRevision = UUID() } }
  public var sleepsLoaded = false { didSet { sleepsRevision = UUID() } }
  public var suggestions: [PerformanceSuggestion] = [] { didSet { liveRevision = UUID() } }
  /// The last hour’s energy per app, for suggestions.
  public var hourEnergy: EnergyReport? { didSet { liveRevision = UUID() } }
  /// Fixed energy tables for snapshots and sample data, by period.
  var sampleEnergy: [EnergyPeriod: EnergyReport]? { didSet { liveRevision = UUID() } }

  public init() {}
}
