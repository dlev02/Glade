import Foundation

/// One upkeep job Glade can check and, where it’s safe, carry out.
public struct MaintenanceTask: Codable, Sendable, Identifiable, Hashable {
  public enum Kind: String, Codable, Sendable, CaseIterable {
    case diagnose, helpers, dns, spotlight, snapshots, trash
  }

  public enum State: String, Codable, Sendable {
    /// Nothing to do.
    case good
    /// Worth a look.
    case attention
    /// Available whenever it’s wanted; nothing measured.
    case ready
  }

  /// A helper, a folder or a snapshot the job is about.
  public struct Item: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var bytes: Int64?

    public init(id: String, title: String, detail: String, bytes: Int64? = nil) {
      self.id = id
      self.title = title
      self.detail = detail
      self.bytes = bytes
    }
  }

  public var id: Kind
  public var title: String
  public var state: State
  /// A word or two for the badge: "All good", "2 to restart".
  public var badge: String
  public var detail: String
  /// What was measured: memory to give back, space in the Trash, purgeable space.
  public var bytes: Int64?
  /// The measurement in words: "19.4 GB purgeable".
  public var measure: String?
  public var items: [Item]
  /// The button, or `nil` when there’s nothing to press.
  public var action: String?
  /// Whether the button asks first.
  public var confirms: Bool
  public var lastRun: Date?
  public var lastResult: String?

  public init(
    id: Kind, title: String, state: State, badge: String, detail: String, bytes: Int64? = nil, measure: String? = nil,
    items: [Item] = [], action: String? = nil, confirms: Bool = false, lastRun: Date? = nil, lastResult: String? = nil
  ) {
    self.id = id
    self.title = title
    self.state = state
    self.badge = badge
    self.detail = detail
    self.bytes = bytes
    self.measure = measure
    self.items = items
    self.action = action
    self.confirms = confirms
    self.lastRun = lastRun
    self.lastResult = lastResult
  }
}

/// Every upkeep job with what it found, and the diagnosis they came from.
public struct MaintenanceReport: Codable, Sendable {
  public var date: Date
  public var tasks: [MaintenanceTask]
  public var findings: [DiagnosisFinding]

  public init(date: Date, tasks: [MaintenanceTask], findings: [DiagnosisFinding] = []) {
    self.date = date
    self.tasks = tasks
    self.findings = findings
  }

  public func task(_ kind: MaintenanceTask.Kind) -> MaintenanceTask? { tasks.first { $0.id == kind } }
}

/// What happened when a job ran.
public struct MaintenanceResult: Codable, Sendable, Hashable {
  public var task: MaintenanceTask.Kind
  /// Nothing was changed; this is what would have happened.
  public var dryRun: Bool
  public var succeeded: Bool
  public var message: String
  /// Memory or space given back, when it could be measured.
  public var bytes: Int64?
  public var date: Date

  public init(task: MaintenanceTask.Kind, dryRun: Bool, succeeded: Bool, message: String, bytes: Int64? = nil, date: Date = Date()) {
    self.task = task
    self.dryRun = dryRun
    self.succeeded = succeeded
    self.message = message
    self.bytes = bytes
    self.date = date
  }
}

/// Upkeep that’s safe to offer anyone: every job uses a tool macOS ships, as the person,
/// with no administrator password and nothing invented to fill or free space. Anything
/// that removes files goes through `Cleaner`.
public enum MaintenanceRunner {
  static let flushCommand = (path: "/usr/bin/dscacheutil", arguments: ["-flushcache"])
  /// Ask Time Machine to give back up to 10 GB of its local snapshots, at the gentlest
  /// urgency. macOS decides which snapshots go.
  static let thinCommand = (path: "/usr/bin/tmutil", arguments: ["thinlocalsnapshots", "/", "10000000000", "1"])
  /// Opens System Settings › Spotlight, where folders are kept out of search.
  public static let spotlightSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")!

  // MARK: Looking

  /// Checks everything. Reads and measures only.
  public static func report(config: GladeConfig = ConfigStore.load()) async -> MaintenanceReport {
    async let diagnosis = SystemDiagnosis.collect(config: config)
    async let trash = trashFinding(config: config)
    let (found, trashed) = await (diagnosis, trash)
    return build(
      date: found.date, findings: found.findings, helpers: found.leakingHelpers, hotspots: found.spotlight.hotspots,
      snapshots: found.apfsSnapshots, purgeableBytes: found.storage.purgeableBytes,
      trashBytes: trashed?.finding.bytes ?? 0, history: History.load()
    )
  }

  /// Turns readings into the list of jobs. Kept apart from the reading so it can be
  /// checked with made-up readings.
  static func build(
    date: Date, findings: [DiagnosisFinding], helpers: [ResourceDriver], hotspots: [SpotlightHotspot],
    snapshots: [LocalSnapshot], purgeableBytes purgeable: Int64, trashBytes: Int64, history: History
  ) -> MaintenanceReport {
    func last(_ kind: MaintenanceTask.Kind) -> (Date?, String?) {
      let entry = history.entries[kind.rawValue]
      return (entry?.date, entry?.message)
    }

    let notable = findings.filter { $0.severity != .info }
    let helperBytes = helpers.reduce(Int64(0)) { total, helper in
      total + max(0, helper.memoryBytes - (ProcessGuide.ceilings[helper.id.lowercased()] ?? helper.memoryBytes))
    }
    let timeMachine = snapshots.filter { $0.name.hasPrefix("com.apple.TimeMachine.") }

    var tasks: [MaintenanceTask] = []

    tasks.append(MaintenanceTask(
      id: .diagnose, title: "Diagnose This Mac",
      state: notable.isEmpty ? .good : .attention,
      badge: notable.isEmpty ? "Nothing unusual" : "\(notable.count) to look at",
      detail: notable.first?.title ?? "Processor, memory, graphics, search, battery and storage all look normal.",
      bytes: nil, measure: nil,
      // The list is what the badge counts; plain notes show only when nothing needs a look.
      items: (notable.isEmpty ? findings : notable).enumerated().map { index, finding in
        MaintenanceTask.Item(id: "\(finding.area.rawValue)-\(index)", title: finding.title, detail: finding.detail, bytes: nil)
      },
      action: "Diagnose", confirms: false, lastRun: date, lastResult: nil
    ))

    tasks.append(MaintenanceTask(
      id: .helpers, title: "Restart Leaking macOS Helpers",
      state: helpers.isEmpty ? .good : .attention,
      badge: helpers.isEmpty ? "All good" : "\(helpers.count) to restart",
      detail: helpers.isEmpty
        ? "The parts of macOS that tend to grow over time are their usual size."
        : "macOS opens each one again by itself, at its usual size.",
      bytes: helpers.isEmpty ? nil : helperBytes,
      measure: helpers.isEmpty ? nil : "\(Format.bytes(helperBytes)) to give back",
      items: helpers.map { helper in
        let ceiling = ProcessGuide.ceilings[helper.id.lowercased()]
        return MaintenanceTask.Item(
          id: helper.id, title: helper.name,
          detail: ceiling.map { "\(Format.bytes(helper.memoryBytes)), usually under \(Format.bytes($0))" } ?? Format.bytes(helper.memoryBytes),
          bytes: helper.memoryBytes
        )
      },
      action: helpers.isEmpty ? nil : "Restart", confirms: false, lastRun: last(.helpers).0, lastResult: last(.helpers).1
    ))

    tasks.append(MaintenanceTask(
      id: .dns, title: "Flush DNS Cache",
      state: .ready, badge: "Ready",
      detail: "Forgets saved website addresses, which helps when a site won’t load or has moved.",
      bytes: nil, measure: nil, items: [], action: "Flush", confirms: false, lastRun: last(.dns).0, lastResult: last(.dns).1
    ))

    let indexed = hotspots.reduce(0) { $0 + $1.indexedFiles }
    tasks.append(MaintenanceTask(
      id: .spotlight, title: "Spotlight Indexing Hotspots",
      state: hotspots.isEmpty ? .good : .attention,
      badge: hotspots.isEmpty ? "All good" : "\(hotspots.count) \(hotspots.count == 1 ? "folder" : "folders")",
      detail: hotspots.isEmpty
        ? "Search isn’t indexing any folder that changes constantly."
        : "Search keeps re-reading \(indexed.formatted()) files in folders that change all day. Keeping them out of Spotlight stops that.",
      bytes: nil, measure: hotspots.isEmpty ? nil : "\(indexed.formatted()) files",
      items: hotspots.map {
        MaintenanceTask.Item(id: $0.path, title: $0.title, detail: "\(Redactor.tilde($0.path)) · \($0.indexedFiles.formatted()) files", bytes: nil)
      },
      action: hotspots.isEmpty ? nil : "Open Spotlight Privacy…", confirms: false, lastRun: nil, lastResult: nil
    ))

    tasks.append(MaintenanceTask(
      id: .snapshots, title: "Local Snapshots & Purgeable Space",
      state: timeMachine.isEmpty ? .good : .ready,
      badge: snapshots.isEmpty ? "None" : "\(snapshots.count) \(snapshots.count == 1 ? "snapshot" : "snapshots")",
      detail: timeMachine.isEmpty
        ? (snapshots.isEmpty
          ? "No snapshots are being kept on this disk."
          : "Only macOS’s own snapshots are here, and it looks after those.")
        : "Time Machine keeps recent copies on this disk and gives the space back when it’s needed. Thinning asks for it now.",
      bytes: purgeable > 0 ? purgeable : nil,
      measure: purgeable > 0 ? "\(Format.bytes(purgeable)) purgeable" : nil,
      items: snapshots.map { MaintenanceTask.Item(id: $0.name, title: $0.kind, detail: $0.name, bytes: nil) },
      action: timeMachine.isEmpty ? nil : "Thin Local Snapshots…", confirms: true,
      lastRun: last(.snapshots).0, lastResult: last(.snapshots).1
    ))

    tasks.append(MaintenanceTask(
      id: .trash, title: "Empty Trash",
      state: trashBytes > 0 ? .ready : .good,
      badge: trashBytes > 0 ? Format.bytes(trashBytes) : "Empty",
      detail: trashBytes > 0
        ? "Things you’ve already thrown away. Emptying it removes them for good."
        : "There’s nothing worth emptying.",
      bytes: trashBytes > 0 ? trashBytes : nil, measure: nil, items: [],
      action: trashBytes > 0 ? "Empty Trash…" : nil, confirms: true,
      lastRun: last(.trash).0, lastResult: last(.trash).1
    ))

    return MaintenanceReport(date: date, tasks: tasks, findings: findings)
  }

  /// How much is in the Trash, measured the way a scan measures it.
  public static func trashBytes(config: GladeConfig = ConfigStore.load()) async -> Int64 {
    await trashFinding(config: config)?.finding.bytes ?? 0
  }

  /// A scan of the Trash alone, so emptying it has a finding for `Cleaner` to act on.
  /// It’s never saved as the last scan.
  static func trashFinding(config: GladeConfig, home: String = NSHomeDirectory(), protection: Protection? = nil) async -> (scan: ScanResult, finding: Finding)? {
    let started = Date()
    // One normalised home for the scan and for `Cleaner`, which compares the two.
    let guardrail = protection ?? Protection(config: config, home: home)
    let context = ScanContext(config: config, protection: guardrail, home: guardrail.home)
    let found = await CatalogScanner(rules: Catalog.trash).scan(context)
    guard let finding = found.first(where: { $0.ruleID == "trash.user" }),
      finding.paths.allSatisfy({ context.protection.canScan($0) })
    else { return nil }
    let scan = ScanResult(
      started: started, finished: Date(), volume: .current(), findings: [finding], skipped: [], timings: [:],
      hasFullDiskAccess: FullDiskAccess.isGranted
    )
    return (scan, finding)
  }

  // MARK: Doing

  /// Clears this person’s saved website addresses. The system-wide lookup service
  /// (mDNSResponder) keeps its own until an administrator resets it, and Glade never
  /// asks for a password to do that.
  public static func flushDNS(dryRun: Bool) async -> MaintenanceResult {
    if dryRun {
      return MaintenanceResult(
        task: .dns, dryRun: true, succeeded: true,
        message: "Would clear saved website addresses (\(flushCommand.path) \(flushCommand.arguments.joined(separator: " "))).",
        bytes: nil, date: Date()
      )
    }
    let outcome: (Bool, String)
    do {
      let result = try await Shell.run(flushCommand.path, flushCommand.arguments, timeout: 15)
      outcome = result.succeeded
        ? (true, "Saved website addresses were cleared. The system-wide lookup service keeps its own until an administrator resets it.")
        : (false, "The DNS cache couldn’t be cleared (exit \(result.status)).")
      if !result.succeeded { Log.warning(.system, "dscacheutil -flushcache failed: exit \(result.status)\(result.timedOut ? ", timed out" : "")") }
    } catch {
      Log.warning(.system, "dscacheutil couldn’t run: \(error.localizedDescription)")
      outcome = (false, "The DNS cache couldn’t be cleared: \(error.localizedDescription)")
    }
    return record(MaintenanceResult(task: .dns, dryRun: false, succeeded: outcome.0, message: outcome.1, bytes: nil, date: Date()))
  }

  /// Asks Time Machine to give back up to 10 GB of local snapshots. Which ones go is
  /// macOS’s decision; macOS’s own update snapshots are never touched by this.
  public static func thinSnapshots(dryRun: Bool) async -> MaintenanceResult {
    let before = VolumeInfo.current()
    if dryRun {
      let snapshots = await SnapshotReader.current().filter { $0.name.hasPrefix("com.apple.TimeMachine.") }
      return MaintenanceResult(
        task: .snapshots, dryRun: true, succeeded: true,
        message: snapshots.isEmpty
          ? "There are no Time Machine snapshots on this disk to thin."
          : "Would ask Time Machine to give back up to 10 GB from \(snapshots.count) local \(snapshots.count == 1 ? "snapshot" : "snapshots") (\(Format.bytes(before.purgeableBytes)) is purgeable now).",
        bytes: nil, date: Date()
      )
    }
    let outcome: (Bool, String, Int64?)
    do {
      let result = try await Shell.run(thinCommand.path, thinCommand.arguments, timeout: 180)
      let after = VolumeInfo.current()
      let freed = max(0, after.freeBytes - before.freeBytes)
      if result.succeeded {
        outcome = (true, freed > 0 ? "Time Machine gave back \(Format.bytes(freed))." : "Time Machine had nothing it could give back right now.", freed)
      } else {
        Log.warning(.system, "tmutil thinlocalsnapshots failed: exit \(result.status)\(result.timedOut ? ", timed out" : "")")
        outcome = (false, "Snapshots couldn’t be thinned (exit \(result.status)).", nil)
      }
    } catch {
      Log.warning(.system, "tmutil couldn’t run: \(error.localizedDescription)")
      outcome = (false, "Snapshots couldn’t be thinned: \(error.localizedDescription)", nil)
    }
    return record(MaintenanceResult(task: .snapshots, dryRun: false, succeeded: outcome.0, message: outcome.1, bytes: outcome.2, date: Date()))
  }

  /// Restarts the macOS helpers that have grown far past their usual size, or just the
  /// one named. `AppControl.restartHelper` checks each again at the moment of acting.
  public static func restartHelpers(dryRun: Bool, only bundleID: String? = nil) async -> MaintenanceResult {
    let sampler = SystemSampler()
    let apps = AppGrouper.group(await sampler.processes(full: true))
    let leaking = apps.filter { ProcessGuide.isRestartable($0) }
      .filter { bundleID == nil || $0.bundleIdentifier?.lowercased() == bundleID?.lowercased() }
      .sorted { $0.memoryBytes > $1.memoryBytes }
    guard !leaking.isEmpty else {
      return MaintenanceResult(
        task: .helpers, dryRun: dryRun, succeeded: true,
        message: bundleID == nil ? "No macOS helper is over its usual size." : "That helper is back to its usual size.",
        bytes: 0, date: Date()
      )
    }
    let total = leaking.reduce(Int64(0)) { $0 + $1.memoryBytes }
    let names = Format.listed(leaking.map { "\($0.name) (\(Format.bytes($0.memoryBytes)))" })
    if dryRun {
      return MaintenanceResult(task: .helpers, dryRun: true, succeeded: true, message: "Would restart \(names).", bytes: total, date: Date())
    }
    var restarted: [String] = []
    var failed: [String] = []
    var given: Int64 = 0
    for app in leaking {
      guard let id = app.bundleIdentifier else { continue }
      do {
        let result = try await AppControl.restartHelper(id, memoryBytes: app.memoryBytes)
        if result.exited {
          restarted.append(app.name)
          given += app.memoryBytes
        } else {
          failed.append(app.name)
        }
      } catch {
        Log.warning(.system, "Couldn’t restart \(app.name): \(error.localizedDescription)")
        failed.append(app.name)
      }
    }
    let message = failed.isEmpty
      ? "Restarted \(Format.listed(restarted)); macOS opens \(restarted.count == 1 ? "it" : "them") again."
      : restarted.isEmpty
        ? "\(Format.listed(failed)) didn’t stop when asked."
        : "Restarted \(Format.listed(restarted)). \(Format.listed(failed)) didn’t stop when asked."
    return record(MaintenanceResult(task: .helpers, dryRun: false, succeeded: failed.isEmpty, message: message, bytes: given, date: Date()))
  }

  /// Empties the Trash through `Cleaner`, which checks the path again before removing
  /// anything and writes a receipt like any other clean.
  public static func emptyTrash(dryRun: Bool, initiator: Initiator = .user, config: GladeConfig = ConfigStore.load()) async -> MaintenanceResult {
    await emptyTrash(dryRun: dryRun, initiator: initiator, config: config, home: NSHomeDirectory(), protection: nil)
  }

  static func emptyTrash(dryRun: Bool, initiator: Initiator, config: GladeConfig, home: String, protection: Protection?) async -> MaintenanceResult {
    guard let (scan, finding) = await trashFinding(config: config, home: home, protection: protection) else {
      return MaintenanceResult(task: .trash, dryRun: dryRun, succeeded: true, message: "The Trash is already empty.", bytes: 0, date: Date())
    }
    do {
      let receipt = try await Cleaner.clean(ids: [finding.id], from: scan, config: config, options: CleanOptions(dryRun: dryRun, initiator: initiator), protection: protection)
      let entry = receipt.entries.first
      let result: MaintenanceResult
      switch entry?.outcome {
      case .wouldRemove:
        result = MaintenanceResult(task: .trash, dryRun: true, succeeded: true, message: "Would empty the Trash: \(Format.bytes(finding.bytes)), for good.", bytes: finding.bytes, date: Date())
      case .deleted:
        result = MaintenanceResult(task: .trash, dryRun: false, succeeded: true, message: "The Trash was emptied: \(Format.bytes(finding.bytes)) given back.", bytes: finding.bytes, date: Date())
      case .failed(let reason):
        result = MaintenanceResult(task: .trash, dryRun: dryRun, succeeded: false, message: "The Trash couldn’t be emptied completely: \(reason)", bytes: nil, date: Date())
      case .skipped(let reason):
        result = MaintenanceResult(task: .trash, dryRun: dryRun, succeeded: false, message: "The Trash was left alone: \(reason)", bytes: nil, date: Date())
      case .trashed, .none:
        result = MaintenanceResult(task: .trash, dryRun: dryRun, succeeded: false, message: "The Trash was left alone.", bytes: nil, date: Date())
      }
      return dryRun ? result : record(result)
    } catch {
      Log.warning(.clean, "Emptying the Trash failed: \(error.localizedDescription)")
      return MaintenanceResult(task: .trash, dryRun: dryRun, succeeded: false, message: "The Trash couldn’t be emptied: \(error.localizedDescription)", bytes: nil, date: Date())
    }
  }

  // MARK: Remembering

  /// When each job last ran and what it said, kept beside Glade’s other files.
  struct History: Codable, Sendable {
    struct Entry: Codable, Sendable {
      var date: Date
      var message: String
      var succeeded: Bool
    }

    var entries: [String: Entry] = [:]

    static var url: URL { GladePaths.support.appendingPathComponent("maintenance.json") }

    static func load() -> History {
      guard let data = try? Data(contentsOf: url) else { return History() }
      return (try? JSONFiles.decoder().decode(History.self, from: data)) ?? History()
    }

    func save() {
      do {
        try JSONFiles.encoder().encode(self).write(to: Self.url, options: .atomic)
      } catch {
        Log.warning(.system, "Couldn’t save when upkeep last ran: \(error.localizedDescription)")
      }
    }
  }

  @discardableResult
  private static func record(_ result: MaintenanceResult) -> MaintenanceResult {
    var history = History.load()
    history.entries[result.task.rawValue] = History.Entry(date: result.date, message: result.message, succeeded: result.succeeded)
    history.save()
    Log.info(.system, "Upkeep \(result.task.rawValue): \(result.succeeded ? "done" : "failed")\(result.bytes.map { ", \(Format.bytes($0))" } ?? "")")
    return result
  }
}
