import GladeKit

/// The live figures the Performance screen draws. Normally read straight from the
/// model; snapshots can swap in a variation (no data yet, memory under pressure)
/// without touching the model.
struct PerformanceReadings {
  var snapshot: SystemSnapshot?
  var history: [SystemSnapshot]
  var apps: [AppUsage]
  var suggestions: [PerformanceSuggestion]

  init(snapshot: SystemSnapshot?, history: [SystemSnapshot], apps: [AppUsage], suggestions: [PerformanceSuggestion]) {
    self.snapshot = snapshot
    self.history = history
    self.apps = apps
    self.suggestions = suggestions
  }

  init(model: AppModel) {
    self.init(snapshot: model.snapshot, history: model.history, apps: model.apps, suggestions: model.suggestions)
  }

  /// Logical cores, used to turn per-app figures (a share of one core) into a share
  /// of the whole Mac.
  var logicalCores: Int { max(snapshot?.cpu.logicalCores ?? 1, 1) }

  /// The busiest process or app on the processor right now (including compilers & system daemons).
  var topCPUDriver: (name: String, sharePercent: Double)? {
    guard let top = apps.max(by: { $0.cpuPercent < $1.cpuPercent }), top.cpuPercent >= 5 else { return nil }
    let share = top.cpuPercent / Double(logicalCores)
    return share >= 0.5 ? (top.name, share) : nil
  }

  /// The busiest process or app on the graphics chip right now.
  var topGPUDriver: (name: String, percent: Double)? {
    guard let top = apps.max(by: { ($0.gpuPercent ?? 0) < ($1.gpuPercent ?? 0) }),
          let gpu = top.gpuPercent, gpu >= 1 else { return nil }
    return (top.name, gpu)
  }
}
