import AppKit
import Foundation

/// What’s running right now, so a scan can tell which caches are in use.
public struct RunningApps: Sendable {
  public var bundleIDs: Set<String>
  public var processNames: Set<String> {
    didSet { normalizedNames = Self.buildNormalizedNames(appNames: appNames, processNames: processNames) }
  }
  /// Lowercased app names, for owners known only by the folder they write to.
  public var appNames: Set<String> {
    didSet { normalizedNames = Self.buildNormalizedNames(appNames: appNames, processNames: processNames) }
  }
  /// Where each running program was started from, so a toolkit or runtime that’s
  /// running isn’t offered for removal.
  public var executablePaths: [String]
  /// Precomputed normalised names of running apps and processes for fast prefix checks.
  private var normalizedNames: [(normalized: String, display: String)]

  public init(bundleIDs: Set<String> = [], processNames: Set<String> = [], appNames: Set<String> = [], executablePaths: [String] = []) {
    self.bundleIDs = bundleIDs
    self.processNames = processNames
    self.appNames = appNames
    self.executablePaths = executablePaths
    self.normalizedNames = Self.buildNormalizedNames(appNames: appNames, processNames: processNames)
  }

  public static func current() -> RunningApps {
    var bundleIDs = Set<String>(), appNames = Set<String>(), processNames = Set<String>()
    for app in NSWorkspace.shared.runningApplications {
      if let id = app.bundleIdentifier { bundleIDs.insert(id.lowercased()) }
      if let name = app.localizedName { appNames.insert(name.lowercased()) }
      if let executable = app.executableURL?.lastPathComponent { processNames.insert(executable.lowercased()) }
    }
    let snapshot = ProcessNames.snapshot()
    for name in snapshot.names { processNames.insert(name.lowercased()) }
    return RunningApps(bundleIDs: bundleIDs, processNames: processNames, appNames: appNames, executablePaths: snapshot.executablePaths)
  }

  private static func normalise(_ name: String) -> String {
    String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
  }

  private static func buildNormalizedNames(appNames: Set<String>, processNames: Set<String>) -> [(normalized: String, display: String)] {
    var result: [(normalized: String, display: String)] = []
    for name in appNames.union(processNames) {
      let candidate = normalise(name)
      if candidate.count >= 4 {
        result.append((candidate, name.capitalized))
      }
    }
    return result
  }

  /// The running app or process that owns something, if any.
  public func runningName(of owner: Owner) -> String? {
    for id in owner.bundleIDs {
      let wanted = id.lowercased()
      if wanted.hasSuffix("*") {
        let prefix = String(wanted.dropLast())
        if bundleIDs.contains(where: { $0.hasPrefix(prefix) }) { return owner.name }
      } else if bundleIDs.contains(wanted) {
        return owner.name
      }
    }
    for name in owner.processNames where processNames.contains(name.lowercased()) { return owner.name }
    // Owners known only by the folder they write to ("claude-cli-nodejs", "aside-memory"):
    // treat the folder as in use when its name starts with a running app’s or tool’s name.
    if owner.bundleIDs.isEmpty || owner.bundleIDs.allSatisfy({ !$0.contains(".") }) {
      let folder = Self.normalise(owner.bundleIDs.first ?? owner.name)
      for entry in normalizedNames where folder.hasPrefix(entry.normalized) {
        return entry.display
      }
    }
    return nil
  }
}

enum ProcessNames {
  /// Names and executable paths of every process this user can see, gathered in a
  /// single `proc_listallpids` pass.
  static func snapshot() -> (names: [String], executablePaths: [String]) {
    let capacity = Int(proc_listallpids(nil, 0))
    guard capacity > 0 else { return ([], []) }
    var pids = [pid_t](repeating: 0, count: capacity + 64)
    let filled = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
    guard filled > 0 else { return ([], []) }
    var names: [String] = []
    names.reserveCapacity(filled)
    var paths = Set<String>()
    var nameBuffer = [CChar](repeating: 0, count: 256)
    var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    for pid in pids.prefix(filled) where pid > 0 {
      let nameLength = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
      if nameLength > 0 {
        names.append(String(decoding: nameBuffer.prefix(Int(nameLength)).map { UInt8(bitPattern: $0) }, as: UTF8.self))
      }
      let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
      if pathLength > 0 {
        paths.insert(String(decoding: pathBuffer.prefix(Int(pathLength)).map { UInt8(bitPattern: $0) }, as: UTF8.self))
      }
    }
    return (names, paths.sorted())
  }

  /// The names of every process this user can see.
  static func all() -> [String] {
    snapshot().names
  }
}

/// A thread-safe flag scanners poll so a scan can be stopped.
public final class CancelFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var cancelled = false

  public init() {}
  public var isCancelled: Bool { lock.withLock { cancelled } }
  public func cancel() { lock.withLock { cancelled = true } }
}

public struct ScanProgress: Sendable {
  public var scanner: String
  /// What the scanner that just finished looked at, in words ("Agent sessions").
  public var message: String
  public var finished: Int
  public var total: Int
  /// Everything found so far, before nested findings are counted once.
  public var foundBytes: Int64 = 0
}

/// Everything a scanner needs. Scanners never reach outside this.
public struct ScanContext: Sendable {
  public let config: GladeConfig
  public let protection: Protection
  public let home: String
  public let now: Date
  public let running: RunningApps
  public let cancel: CancelFlag
  /// Whether the slow scanners (duplicates, similar photos) are running too.
  public let deep: Bool
  public let progress: @Sendable (ScanProgress) -> Void
  private let limiter: Limiter
  private let measureCache: MeasureCache
  private let workingDirsCache: WorkingDirectoriesCache

  public init(
    config: GladeConfig, protection: Protection? = nil, home: String = NSHomeDirectory(),
    now: Date = Date(), running: RunningApps = .current(), cancel: CancelFlag = CancelFlag(),
    concurrency: Int = min(16, max(8, ProcessInfo.processInfo.activeProcessorCount)),
    deep: Bool = false,
    progress: @escaping @Sendable (ScanProgress) -> Void = { _ in }
  ) {
    self.deep = deep
    self.config = config
    self.protection = protection ?? Protection(config: config, home: home)
    self.home = home
    self.now = now
    self.running = running
    self.cancel = cancel
    self.progress = progress
    limiter = Limiter(concurrency)
    measureCache = MeasureCache()
    workingDirsCache = WorkingDirectoriesCache()
  }

  /// Working directories of this user’s running processes, computed once per scan
  /// and shared across scanners.
  func workingDirectories() async -> [String] {
    let limiter = self.limiter
    return await workingDirsCache.get {
      await limiter.acquire()
      let result = await Task.detached(priority: .utility) {
        WorkingDirectories.current()
      }.value
      await limiter.release()
      return result
    }
  }

  /// Measures paths off the main thread, a few at a time, at background priority.
  /// Identical single-path measurements within one scan are deduplicated so two
  /// scanners never walk the same folder twice; multi-path calls fan out concurrently
  /// through the same cache.
  /// - Parameter checkingLibraries: Pass false for places that hold libraries of their
  ///   own, so those are counted instead of flagged.
  public func measure(_ paths: [String], checkingLibraries: Bool = true) async -> Measure {
    guard !paths.isEmpty else { return Measure() }
    if paths.count == 1 {
      return await measureOne(paths[0], checkingLibraries: checkingLibraries)
    }
    var unique: [String] = []
    var seen = Set<String>()
    for path in paths where seen.insert(path).inserted { unique.append(path) }
    if unique.count == 1 {
      return await measureOne(unique[0], checkingLibraries: checkingLibraries)
    }
    return await withTaskGroup(of: Measure.self) { group in
      for path in unique {
        group.addTask {
          await self.measureOne(path, checkingLibraries: checkingLibraries)
        }
      }
      var total = Measure()
      for await part in group {
        total = total + part
      }
      return total
    }
  }

  private func measureOne(_ path: String, checkingLibraries: Bool) async -> Measure {
    let key = MeasureCache.Key(path: path, checkingLibraries: checkingLibraries)
    let limiter = self.limiter
    let protection: Protection? = checkingLibraries ? self.protection : nil
    let cancel = self.cancel
    return await measureCache.get(key) {
      await limiter.acquire()
      let result = await Task.detached(priority: .utility) {
        DiskWalk.measure([path], protection: protection) { cancel.isCancelled }
      }.value
      await limiter.release()
      return result
    }
  }

  /// Runs blocking file-system work at background priority, a few at a time.
  public func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await limiter.acquire()
    let result = await Task.detached(priority: .utility, operation: work).value
    await limiter.release()
    return result
  }

  public func days(since date: Date?) -> Int? {
    guard let date else { return nil }
    return max(0, Int(now.timeIntervalSince(date) / 86_400))
  }

  public func tilde(_ path: String) -> String {
    path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
  }
}

actor Limiter {
  private var available: Int
  private var waiters: [CheckedContinuation<Void, Never>] = []

  init(_ count: Int) { available = max(1, count) }

  func acquire() async {
    if available > 0 {
      available -= 1
      return
    }
    await withCheckedContinuation { waiters.append($0) }
  }

  func release() {
    if waiters.isEmpty {
      available += 1
    } else {
      waiters.removeFirst().resume()
    }
  }
}

/// Deduplicates identical single-path measurements across concurrent scanners in one scan.
actor MeasureCache {
  struct Key: Hashable, Sendable {
    var path: String
    var checkingLibraries: Bool
  }

  private var tasks: [Key: Task<Measure, Never>] = [:]

  func get(_ key: Key, compute: @escaping @Sendable () async -> Measure) async -> Measure {
    if let existing = tasks[key] { return await existing.value }
    let task = Task { await compute() }
    tasks[key] = task
    return await task.value
  }
}

/// Computes `WorkingDirectories.current()` at most once per scan and shares it across scanners.
actor WorkingDirectoriesCache {
  private var task: Task<[String], Never>?

  func get(compute: @escaping @Sendable () async -> [String]) async -> [String] {
    if let task { return await task.value }
    let created = Task { await compute() }
    task = created
    return await created.value
  }
}

/// One way of finding removable things.
public protocol StorageScanner: Sendable {
  var id: String { get }
  /// What the scanner is looking at, for progress display.
  var title: String { get }
  /// Scanners that take a long time (duplicates, whole-disk walks) run only when asked.
  var isDeep: Bool { get }
  func scan(_ context: ScanContext) async -> [Finding]
}

extension StorageScanner {
  public var isDeep: Bool { false }
}

/// Runs scanners and assembles their findings into one result.
public enum ScanEngine {
  /// The scanners a normal scan runs, in priority order: when two scanners report the
  /// same path, the earlier one wins.
  public static var standard: [any StorageScanner] {
    [
      CatalogScanner(),
      SteamGameScanner(),
      AgentHistoryScanner(),
      SimulatorScanner(),
      SimulatorCloneScanner(),
      WorktreeScanner(),
      ProjectScanner(),
      EditorExtensionScanner(),
      AgentVersionScanner(),
      // Give copy sets first choice of personal files, including the one that stays.
      DuplicateScanner(),
      SimilarPhotoScanner(),
      DownloadsScanner(),
      AppCopyScanner(),
      AppLeftoverScanner(),
      SystemTempReportScanner(),
      LargeFileScanner(),
      InstalledAppScanner(),
    ]
  }

  public static func run(
    config: GladeConfig = ConfigStore.load(),
    scanners: [any StorageScanner]? = nil,
    deep: Bool = false,
    cancel: CancelFlag = CancelFlag(),
    progress: @escaping @Sendable (ScanProgress) -> Void = { _ in }
  ) async -> ScanResult {
    let started = Date()
    let context = ScanContext(config: config, cancel: cancel, deep: deep, progress: progress)
    let active = (scanners ?? standard).filter { deep || !$0.isDeep }
    let fullDiskAccess = FullDiskAccess.isGranted
    Log.info(.scan, "Scan started: \(active.count) scanners, Full Disk Access \(fullDiskAccess ? "on" : "off")")

    var collected: [(order: Int, findings: [Finding], id: String, seconds: Double)] = []
    await withTaskGroup(of: (Int, [Finding], String, String, Double).self) { group in
      for (order, scanner) in active.enumerated() {
        group.addTask {
          let begin = Date()
          let findings = await scanner.scan(context)
          return (order, findings, scanner.id, scanner.title, Date().timeIntervalSince(begin))
        }
      }
      var finished = 0
      var found: Int64 = 0
      for await (order, findings, id, title, seconds) in group {
        finished += 1
        collected.append((order, findings, id, seconds))
        let bytes = findings.filter { $0.within == nil && $0.category.countsAsReclaimable }.reduce(0) { $0 + $1.bytes }
        found += bytes
        Log.info(.scan, "Scanner \(id): \(findings.count) findings, \(Format.bytes(bytes)), \(String(format: "%.1f", seconds))s")
        progress(ScanProgress(scanner: id, message: title, finished: finished, total: active.count, foundBytes: found))
      }
    }

    var findings: [Finding] = []
    var claimed = Set<String>()
    var keeperFolders = Set<String>()
    for batch in collected.sorted(by: { $0.order < $1.order }) {
      for finding in batch.findings where !config.ignoredCategories.contains(finding.category) {
        // Belt and braces: a scanner bug must not surface a protected path.
        guard finding.paths.allSatisfy({ context.protection.canScan($0) }) else {
          Log.error(.safety, "Dropped finding \(finding.ruleID) from \(batch.id): it points into a protected zone")
          continue
        }
        // An app’s data folders may also be offered on their own (its cache, say), so
        // only the app itself has to be unclaimed, and only it is claimed.
        var finding = finding
        var owned = finding.category == .installedApps ? Array(finding.paths.prefix(1)) : finding.paths
        if let keeper = finding.keeps {
          guard context.protection.canScan(keeper), !claimed.contains(keeper) else { continue }
          var covered = false
          PathContainment.forEachStrictAncestor(of: keeper) {
            covered = claimed.contains($0)
            return !covered
          }
          if covered { continue }
        }
        let taken = owned.filter { claimed.contains($0) || keeperFolders.contains($0) }
        if !taken.isEmpty {
          // A set of photos loses only the copies something earlier already offers.
          guard SimilarPhotoScanner.rules.contains(finding.ruleID),
                let trimmed = SimilarPhotoScanner.without(Set(taken), in: finding) else { continue }
          finding = trimmed
          owned = finding.paths
        }
        if let keeper = finding.keeps {
          claimed.insert(keeper)
          PathContainment.forEachStrictAncestor(of: keeper) { keeperFolders.insert($0).inserted }
        }
        claimed.formUnion(owned)
        findings.append(finding)
      }
    }
    // A finding that sits inside another one (a worktree’s node_modules) is still
    // offered, but its space is already counted by the one that contains it.
    // An app isn’t a container: its cache stays counted as space to free.
    var ownersByPath: [String: [(order: Int, owner: String)]] = [:]
    var rootOrder = 0
    for finding in findings where finding.category != .installedApps {
      for path in finding.paths where !path.isEmpty {
        ownersByPath[path, default: []].append((rootOrder, finding.id))
        rootOrder += 1
      }
    }
    for index in findings.indices where !findings[index].paths.isEmpty {
      let finding = findings[index]
      let first = finding.paths[0]
      var best: (order: Int, owner: String)?
      PathContainment.forEachStrictAncestor(of: first) { ancestor in
        guard let entries = ownersByPath[ancestor] else { return true }
        if finding.paths.count > 1 {
          let prefix = ancestor + "/"
          guard finding.paths.dropFirst().allSatisfy({ $0.hasPrefix(prefix) }) else { return true }
        }
        for entry in entries where entry.owner != finding.id {
          if best == nil || entry.order < best!.order { best = entry }
        }
        return true
      }
      findings[index].within = best?.owner
    }
    findings.sort { $0.bytes > $1.bytes }

    var skipped: [SkippedArea] = []
    if !fullDiskAccess {
      skipped.append(SkippedArea(
        path: "~/Library and other guarded folders",
        reason: "Full Disk Access is off, so the Trash, app containers and some app data couldn’t be measured."
      ))
    }
    let result = ScanResult(
      started: started, finished: Date(), volume: .current(), findings: findings, skipped: skipped,
      timings: Dictionary(uniqueKeysWithValues: collected.map { ($0.id, $0.seconds) }),
      hasFullDiskAccess: fullDiskAccess
    )
    Log.info(.scan, "Scan finished: \(findings.count) findings, \(Format.bytes(result.totalBytes)) in \(String(format: "%.1f", result.finished.timeIntervalSince(started)))s\(cancel.isCancelled ? " (cancelled)" : "")")
    return result
  }

  /// Saves a result so a later `clean` can refer to findings by identifier. Folders
  /// the person picked in the window are never saved, so nothing outside the window
  /// (the command line, an agent) can remove one.
  public static func save(_ result: ScanResult) {
    guard !result.id.hasPrefix(PickedFolder.scanPrefix) else { return }
    var result = result
    result.findings.removeAll { ScanEngine.windowOnlyRules.contains($0.ruleID) }
    do {
      try JSONFiles.write(result, to: GladePaths.lastScan)
    } catch {
      Log.error(.scan, "Couldn’t save scan result: \(error)")
    }
  }

  /// Findings made for one confirmation in the window (a picked folder, an app reset,
  /// a plug-in chosen from the inventory). They are never saved with the scan.
  public static let windowOnlyRules: Set<String> = [PickedFolder.ruleID, Cleaner.resetRuleID, ExtensionsScanner.pluginRuleID]

  public static func loadLast() -> ScanResult? {
    JSONFiles.read(ScanResult.self, from: GladePaths.lastScan)
  }
}
