import Foundation

public struct CleanOptions: Sendable {
  /// Work out what would happen without removing anything.
  public var dryRun: Bool
  public var initiator: Initiator
  /// When an app needs the person’s password to move, ask Finder to move it, which
  /// shows Finder’s own password prompt. Only when a person is there to answer it.
  public var askFinder: Bool

  public init(dryRun: Bool = true, initiator: Initiator = .user, askFinder: Bool = false) {
    self.dryRun = dryRun
    self.initiator = initiator
    self.askFinder = askFinder
  }
}

public enum CleanError: Error, LocalizedError {
  case noScan
  case staleScan(hours: Int)
  case nothingToReset

  public var errorDescription: String? {
    switch self {
    case .nothingToReset: "That app keeps nothing in your home folder that Glade can reset."
    case .noScan: "There’s no scan to clean from. Run a scan first."
    case .staleScan(let hours): "The last scan is \(hours) hours old. Scan again so nothing has changed underneath."
    }
  }
}

/// Removes findings. This is the only code in Glade that deletes anything, and it
/// trusts nothing it’s handed: every path is checked against the safety policy again
/// at the moment of removal, whatever the scan or an assistant said earlier.
public enum Cleaner {
  /// A scan older than this must be redone before cleaning from it.
  public static let maximumScanAge: TimeInterval = 12 * 3600

  /// Removes the findings with the given identifiers.
  ///
  /// Identifiers that aren’t in `scan` are skipped: nothing outside what the scanner
  /// itself found can be removed, so no caller can name a path of its own.
  public static func clean(
    ids: [String],
    from scan: ScanResult,
    config: GladeConfig = ConfigStore.load(),
    options: CleanOptions,
    protection: Protection? = nil,
    running: RunningApps? = nil,
    progress: @escaping @Sendable (_ done: Int, _ total: Int, _ title: String) -> Void = { _, _, _ in }
  ) async throws -> Receipt {
    let age = Date().timeIntervalSince(scan.finished)
    guard age < maximumScanAge else { throw CleanError.staleScan(hours: Int(age / 3600)) }

    let protection = protection ?? Protection(config: config)
    let running = running ?? RunningApps.current()
    let freeBefore = VolumeInfo.current().freeBytes
    var entries: [ReceiptEntry] = []
    var seen = Set<String>()
    let unique = ids.filter { seen.insert($0).inserted }
    let byID = Dictionary(scan.findings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let selectedFindings = unique.compactMap { byID[$0] }
    let kept = CopyChoice.KeptPaths(selectedFindings)
    var ownersByPath: [String: [String]] = [:]
    for finding in selectedFindings {
      for path in finding.paths where !path.isEmpty {
        ownersByPath[path, default: []].append(finding.id)
      }
    }
    var insideBytes: [String: Int64] = [:]
    for other in selectedFindings where !other.paths.isEmpty {
      var containers = Set<String>()
      PathContainment.forEachStrictAncestor(of: other.paths[0]) { ancestor in
        if let owners = ownersByPath[ancestor] {
          for owner in owners where owner != other.id { containers.insert(owner) }
        }
        return true
      }
      if !containers.isEmpty, other.paths.count > 1 {
        for path in other.paths.dropFirst() {
          var forPath = Set<String>()
          PathContainment.forEachStrictAncestor(of: path) { ancestor in
            if let owners = ownersByPath[ancestor] {
              for owner in owners where owner != other.id { forPath.insert(owner) }
            }
            return true
          }
          containers.formIntersection(forPath)
          if containers.isEmpty { break }
        }
      }
      for container in containers {
        insideBytes[container, default: 0] += other.bytes
      }
    }
    Log.info(.clean, "\(options.dryRun ? "Dry run" : "Clean") started by \(options.initiator.title): \(unique.count) items")

    for (index, id) in unique.enumerated() {
      guard let finding = byID[id] else {
        Log.warning(.clean, "Skipped \(id): not in the scan")
        entries.append(ReceiptEntry(
          id: id, title: "Unknown item", category: .temporaryFiles, paths: [], bytes: 0,
          outcome: .skipped(reason: "Not something the last scan found.")
        ))
        continue
      }
      progress(index, unique.count, finding.title)
      let outcome: RemovalOutcome
      var leftInPlace: [String: String] = [:]
      if finding.paths.contains(where: kept.contains) {
        Log.warning(.safety, "Skipped \(finding.ruleID) because it would remove a kept copy")
        outcome = .skipped(reason: "This would remove a copy you chose to keep.")
      } else if case .uninstallApp(let bundleID) = finding.method {
        (outcome, leftInPlace) = await uninstall(
          finding, bundleID: bundleID, protection: protection, running: running, dryRun: options.dryRun,
          askFinder: options.askFinder
        )
      } else if case .resetApp(let bundleID) = finding.method {
        (outcome, leftInPlace) = reset(
          finding, bundleID: bundleID, protection: protection, running: running, dryRun: options.dryRun
        )
      } else {
        outcome = await remove(finding, protection: protection, running: running, config: config, dryRun: options.dryRun)
      }
      // A folder that holds other selected findings counts only what they don’t, so a
      // receipt’s total matches the plan’s and nothing is counted twice.
      let own = max(0, finding.bytes - (insideBytes[finding.id] ?? 0))
      var entry = ReceiptEntry(
        id: finding.id, title: finding.title, category: finding.category, paths: finding.paths,
        bytes: own, outcome: outcome
      )
      if !leftInPlace.isEmpty { entry.leftInPlace = leftInPlace }
      entries.append(entry)
      Log.info(.clean, "\(finding.title) [\(finding.ruleID)] \(Format.bytes(finding.bytes)): \(describe(outcome))")
    }
    progress(unique.count, unique.count, "")

    let receipt = Receipt(
      id: UUID().uuidString, date: Date(), initiator: options.initiator, dryRun: options.dryRun,
      entries: entries, freeBefore: freeBefore, freeAfter: VolumeInfo.current().freeBytes
    )
    if !options.dryRun {
      do {
        try JSONFiles.write(receipt, to: GladePaths.receipts.appendingPathComponent("\(Int(receipt.date.timeIntervalSince1970))-\(receipt.id.prefix(8)).json"))
      } catch {
        Log.error(.clean, "Couldn’t save the receipt: \(error)")
      }
      Log.info(.clean, "Clean finished: removed \(Format.bytes(receipt.removedBytes)) (\(Format.bytes(receipt.trashedBytes)) to Trash), \(receipt.failures.count) failures, free space \(Format.bytes(receipt.freeBefore)) → \(Format.bytes(receipt.freeAfter))")
    }
    return receipt
  }

  // MARK: One finding

  private static func remove(
    _ finding: Finding, protection: Protection, running: RunningApps, config: GladeConfig, dryRun: Bool
  ) async -> RemovalOutcome {
    if let held = heldBack(finding, running: running) { return held }

    switch finding.method {
    case .emptyTrash:
      return emptyTrash(finding, protection: protection, dryRun: dryRun)
    case .simulatorDevice(let udid):
      return await simulator(["delete", udid], udid: udid, dryRun: dryRun)
    case .simulatorErase(let udid):
      return await simulator(["erase", udid], udid: udid, dryRun: dryRun)
    case .unavailableSimulators:
      return await simulator(["delete", "unavailable"], udid: nil, dryRun: dryRun)
    case .simulatorSet(let name, let udid):
      guard ["previews", "testing"].contains(name) else { return .skipped(reason: "Not a known simulator set.") }
      guard let udid else { return await simulator(["--set", name, "delete", "all"], udid: nil, dryRun: dryRun) }
      return await simulatorClone(finding, set: name, udid: udid, protection: protection, running: running, dryRun: dryRun)
    case .simulatorRuntime(let identifier):
      return await simulator(["runtime", "delete", identifier], udid: identifier, dryRun: dryRun)
    case .gitWorktree(let repository):
      return await worktree(finding, repository: repository, protection: protection, dryRun: dryRun)
    case .uninstallApp, .resetApp:
      // Handled by `uninstall` and `reset`, which also report what they left in place.
      return .skipped(reason: "Not an app this can remove.")
    case .delete, .trash:
      break
    }

    // A set of copies never loses every copy: the one that stays must be there now.
    if let refusal = CopyChoice.refusalOnDisk(for: finding) {
      Log.error(.safety, "Refused to remove copies for \(finding.ruleID): \(refusal)")
      return .skipped(reason: refusal)
    }

    // Collect what will actually be removed, and check every piece.
    var targets: [String] = []
    for path in finding.paths {
      if finding.contentsOnly {
        guard protection.canScan(path) else { return refuse(finding, path, .protected(zone: "", title: "protected area")) }
        targets += DiskWalk.children(of: path)
      } else {
        targets.append(path)
      }
    }
    var present: [String] = []
    for target in targets {
      var info = stat()
      guard lstat(target, &info) == 0 else { continue }
      let verdict = protection.verdict(forRemoving: target)
      guard verdict.isAllowed else { return refuse(finding, target, verdict) }
      present.append(target)
    }
    guard !present.isEmpty else { return .skipped(reason: "Already gone.") }
    // Asked again now, whatever the scan saw: an app may have opened since, or a
    // program may have started from one of these folders.
    for target in present {
      if let app = InUse.liveAppLock(for: target, home: protection.home) {
        Log.info(.clean, "Kept \(finding.ruleID): \(app) is open")
        return .skipped(reason: "\(app) is open. Quit it first.")
      }
      if let program = InUse.runningExecutable(inside: target, executables: running.executablePaths) {
        Log.info(.clean, "Kept \(finding.ruleID): \(program) is running from it")
        return .skipped(reason: "\(program) is running from here.")
      }
    }

    let toTrash = finding.method == .trash || config.trashEverything || finding.risk == .personal
      || present.contains { protection.isPersonalArea($0) && !rebuildable.contains(finding.category) }
    if dryRun { return .wouldRemove }

    if toTrash {
      var locations: [String: String] = [:]
      for path in present {
        do {
          var resulting: NSURL?
          try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
          locations[path] = resulting?.path ?? ""
        } catch {
          return locations.isEmpty
            ? .failed(reason: reason(error))
            : .failed(reason: "Moved \(locations.count) of \(present.count) to the Trash, then: \(reason(error))")
        }
      }
      return .trashed(locations: locations)
    }

    // One stubborn file (often a temporary file another process owns) shouldn’t stop
    // the rest of a group from being cleared.
    var failures: [String] = []
    for path in present {
      do {
        try delete(path)
      } catch {
        failures.append(reason(error))
        Log.warning(.clean, "Couldn’t remove \(path): \(reason(error))")
      }
    }
    if failures.isEmpty { return .deleted }
    if failures.count == present.count { return .failed(reason: failures[0]) }
    return .failed(reason: "\(failures.count) of \(present.count) items couldn’t be removed (\(failures[0])); the rest were.")
  }

  /// A reason recorded by the scan that still holds, or that the owner is open now.
  static func heldBack(_ finding: Finding, running: RunningApps) -> RemovalOutcome? {
    for blocker in finding.blockers {
      switch blocker.kind {
      case .reportOnly, .needsAdmin, .needsFullDiskAccess, .uncommittedWork, .inUse, .ownUninstaller:
        return .skipped(reason: blocker.detail)
      case .appRunning:
        // Only still a blocker if the app is open right now.
        if let owner = finding.owner, running.runningName(of: owner) == nil { continue }
        return .skipped(reason: blocker.detail)
      }
    }
    if finding.needsOwnerClosed, let owner = finding.owner, let name = running.runningName(of: owner) {
      return .skipped(reason: "\(name) is open. Quit it first.")
    }
    return nil
  }

  /// Categories whose contents rebuild from a manifest, so they’re deleted outright
  /// even inside Documents or Desktop.
  private static let rebuildable: Set<StorageCategory> = [.projectDependencies, .buildOutputs]

  static func refuse(_ finding: Finding, _ path: String, _ verdict: Verdict) -> RemovalOutcome {
    Log.error(.safety, "Refused to remove \(path) for \(finding.ruleID): \(verdict.explanation)")
    return .skipped(reason: verdict.explanation)
  }

  /// Deletes a file or folder without following links. Folders some tools mark
  /// read-only (Go’s module cache) are made writable and tried once more.
  private static func delete(_ path: String) throws {
    do {
      try FileManager.default.removeItem(atPath: path)
    } catch {
      DiskWalk.walk([path]) { entry in
        if entry.isDirectory { chmod(entry.path, 0o700) }
        return .proceed
      }
      try FileManager.default.removeItem(atPath: path)
    }
  }

  // MARK: Special methods

  private static func emptyTrash(_ finding: Finding, protection: Protection, dryRun: Bool) -> RemovalOutcome {
    let trash = protection.home + "/.Trash"
    guard finding.paths == [trash] else { return .skipped(reason: "Not the Trash.") }
    let items = DiskWalk.children(of: trash)
    guard !items.isEmpty else { return .skipped(reason: "Already empty.") }
    if dryRun { return .wouldRemove }
    var failures = 0
    for item in items {
      // The parent must still be the Trash itself, never somewhere a link leads.
      guard (item as NSString).deletingLastPathComponent == trash else { continue }
      do {
        try delete(item)
      } catch {
        failures += 1
        Log.warning(.clean, "Couldn’t remove \(item) from the Trash: \(reason(error))")
      }
    }
    return failures == 0 ? .deleted : .failed(reason: "\(failures) of \(items.count) items couldn’t be removed.")
  }

  private static func simulator(_ arguments: [String], udid: String?, dryRun: Bool) async -> RemovalOutcome {
    if let udid, UUID(uuidString: udid) == nil { return .skipped(reason: "Not a simulator identifier.") }
    if dryRun { return .wouldRemove }
    do {
      let result = try await Shell.run("xcrun", ["simctl"] + arguments, timeout: 120)
      return result.succeeded ? .deleted : .failed(reason: firstLine(result.stderr))
    } catch {
      return .failed(reason: reason(error))
    }
  }

  /// Deletes one test or preview simulator with `simctl`, after checking again, right
  /// now, that the finding names that clone’s own folder, that the set still lists it,
  /// and that it’s shut down. A dry run asks the same questions.
  static func simulatorClone(
    _ finding: Finding, set: String, udid: String, protection: Protection, running: RunningApps, dryRun: Bool,
    listing: SimulatorCloneScanner.DeviceList? = nil
  ) async -> RemovalOutcome {
    guard let folder = SimulatorCloneScanner.folder(set: set, udid: udid, home: protection.home) else {
      return .skipped(reason: "Not a simulator identifier.")
    }
    guard finding.paths.map(Protection.clean) == [folder] else {
      Log.error(.safety, "Refused to delete simulator \(udid) for \(finding.ruleID): the finding doesn’t name its folder")
      return .skipped(reason: "Not that simulator’s folder.")
    }
    let verdict = protection.verdict(forRemoving: folder)
    guard verdict.isAllowed else { return refuse(finding, folder, verdict) }
    if let program = InUse.runningExecutable(inside: folder, executables: running.executablePaths) {
      return .skipped(reason: "\(program) is running from here.")
    }
    var current = listing
    if current == nil { current = await SimulatorCloneScanner.list(set: set) }
    guard let current else { return .skipped(reason: "Couldn’t read Xcode’s list of \(set) simulators.") }
    if let refusal = SimulatorCloneScanner.refusal(udid: udid, folder: folder, listing: current) {
      Log.info(.clean, "Kept \(set) simulator \(udid): \(refusal)")
      return .skipped(reason: refusal)
    }
    return await simulator(["--set", set, "delete", udid], udid: udid, dryRun: dryRun)
  }

  private static func worktree(_ finding: Finding, repository: String, protection: Protection, dryRun: Bool) async -> RemovalOutcome {
    guard finding.paths.count == 1, let path = finding.paths.first else { return .skipped(reason: "Not a single worktree.") }
    let verdict = protection.verdict(forRemoving: path, allowRepository: true)
    guard verdict.isAllowed else { return refuse(finding, path, verdict) }
    guard protection.canScan(repository) else { return refuse(finding, repository, .protected(zone: "", title: "protected area")) }
    // A worktree’s .git is a file. A folder there means this is a full repository.
    var info = stat()
    guard lstat(path + "/.git", &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
      return .skipped(reason: "Not a worktree.")
    }
    do {
      // Check again, right now, that nothing uncommitted would be lost.
      let status = try await Shell.run("git", ["-C", path, "status", "--porcelain", "--untracked-files=normal"], timeout: 30)
      guard status.succeeded else { return .skipped(reason: "Git couldn’t read it: \(firstLine(status.stderr))") }
      guard status.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return .skipped(reason: "It has uncommitted changes.")
      }
      if dryRun { return .wouldRemove }
      let result = try await Shell.run("git", ["-C", repository, "worktree", "remove", path], timeout: 120)
      return result.succeeded ? .deleted : .failed(reason: firstLine(result.stderr))
    } catch {
      return .failed(reason: reason(error))
    }
  }

  // MARK: Putting things back

  public struct RestoreResult: Sendable, Codable {
    public var restored: [String]
    public var missing: [String]
    public var blocked: [String]
  }

  /// Moves everything a clean sent to the Trash back where it was. Things that were
  /// deleted outright can’t be put back; they rebuild or download again.
  /// - Parameter askFinder: An app that needs the person’s password to move goes back
  ///   through Finder, which asks for it.
  public static func restore(_ receipt: Receipt, askFinder: Bool = false) async -> RestoreResult {
    var result = RestoreResult(restored: [], missing: [], blocked: [])
    let manager = FileManager.default
    for entry in receipt.entries {
      guard case .trashed(let locations) = entry.outcome else { continue }
      for (original, trashed) in locations {
        guard !trashed.isEmpty, manager.fileExists(atPath: trashed) else {
          result.missing.append(original)
          continue
        }
        guard !manager.fileExists(atPath: original) else {
          result.blocked.append(original)
          continue
        }
        let folder = (original as NSString).deletingLastPathComponent
        do {
          try manager.createDirectory(atPath: folder, withIntermediateDirectories: true)
          try manager.moveItem(atPath: trashed, toPath: original)
          result.restored.append(original)
        } catch {
          if askFinder, isPermission(error), entry.category == .installedApps, original.hasSuffix(".app"),
            case .success(let now) = await FinderHandoff.move(trashed, into: folder) {
            if now != original { Log.warning(.clean, "Finder put \(original) back as \(now)") }
            result.restored.append(original)
            continue
          }
          result.blocked.append(original)
          Log.warning(.clean, "Couldn’t put back \(original): \(reason(error))")
        }
      }
    }
    Log.info(.clean, "Put back \(result.restored.count) items from receipt \(receipt.id.prefix(8)); \(result.missing.count) no longer in the Trash, \(result.blocked.count) blocked")
    return result
  }

  public static func receipts() -> [Receipt] {
    let files = (try? FileManager.default.contentsOfDirectory(at: GladePaths.receipts, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "json" }
      .compactMap { JSONFiles.read(Receipt.self, from: $0) }
      .sorted { $0.date > $1.date }
  }

  // MARK: Helpers

  static func reason(_ error: Error) -> String {
    let nsError = error as NSError
    return "\(nsError.localizedDescription) (\(nsError.domain) \(nsError.code))"
  }

  private static func firstLine(_ text: String) -> String {
    text.split(separator: "\n").first.map(String.init) ?? "Unknown error"
  }

  private static func describe(_ outcome: RemovalOutcome) -> String {
    switch outcome {
    case .deleted: "deleted"
    case .trashed(let locations): "moved \(locations.count) to Trash"
    case .skipped(let reason): "skipped (\(reason))"
    case .failed(let reason): "FAILED (\(reason))"
    case .wouldRemove: "would remove"
    }
  }
}
