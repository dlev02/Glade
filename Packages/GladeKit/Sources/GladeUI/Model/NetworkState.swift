import Foundation
import GladeKit

/// What the Network section shows, kept fresh by `AppModel` while it’s on screen.
public struct NetworkState {
  var liveRevision = UUID()
  var statusRevision = UUID()
  var historyRevision = UUID()
  var testsRevision = UUID()
  var littleSnitchRevision = UUID()

  /// The last full reading: path, Wi-Fi, router and the speed test.
  public var status: NetworkStatus? {
    didSet {
      liveRevision = UUID()
      statusRevision = UUID()
    }
  }
  /// One sample a second for the last two minutes, while the section shows.
  public var live: [NetworkWatch.Sample] = [] { didSet { liveRevision = UUID() } }
  /// Every app’s traffic, bytes a second, busiest first.
  public var traffic: [AppTraffic] = [] { didSet { liveRevision = UUID() } }
  public var wifi: WiFiLink? {
    didSet {
      liveRevision = UUID()
      statusRevision = UUID()
    }
  }
  public var targets: NetworkTargets? {
    didSet {
      liveRevision = UUID()
      statusRevision = UUID()
    }
  }
  /// Verdicts worked out from the live readings rather than a short burst.
  public var verdicts: [NetworkVerdict] = [] { didSet { liveRevision = UUID() } }
  public var history = NetworkHistory() { didSet { historyRevision = UUID() } }
  public var tests: [SpeedTestResult] = [] { didSet { testsRevision = UUID() } }
  public var testing = false { didSet { liveRevision = UUID() } }
  public var testStarted: Date? { didSet { liveRevision = UUID() } }
  public var testProblem: String? { didSet { liveRevision = UUID() } }
  public var loadingRouter = false { didSet { liveRevision = UUID() } }
  /// The Little Snitch rules last imported, if any.
  public var littleSnitch: LittleSnitchRules? { didSet { littleSnitchRevision = UUID() } }
  /// The Wi-Fi signal over the last few minutes, 0 (−90 dBm) to 100 (−30 dBm).
  var signal: [HistoryChart.Point] = [] { didSet { liveRevision = UUID() } }

  /// How many samples the live chart keeps.
  static let liveLength = 120

  public init() {}

  public var lastTest: SpeedTestResult? { tests.first }

  /// Latency over the last minute for one segment.
  public func stats(_ kind: NetworkTargets.Kind, seconds: Int = 60) -> LatencyStats? {
    let values = live.suffix(seconds).map { $0.value(kind) }
    guard values.contains(where: { $0 != nil }) else { return status?.latency(kind) }
    return LatencyStats(values)
  }
}
