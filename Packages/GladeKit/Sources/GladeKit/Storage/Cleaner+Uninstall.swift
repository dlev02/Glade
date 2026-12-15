import AppKit
import Foundation

/// Uninstalling an app: the app to the Trash, then each of its data folders, all
/// checked again now. Nothing here is deleted outright, so `glade undo` and Put Back
/// bring everything back.
extension Cleaner {
  /// Moves an app finding’s bundle and data to the Trash.
  /// - Returns: What happened, and the data folders left where they are with the reason.
  static func uninstall(
    _ finding: Finding, bundleID: String, protection: Protection, running: RunningApps, dryRun: Bool,
    askFinder: Bool = false
  ) async -> (RemovalOutcome, [String: String]) {
    if let held = heldBack(finding, running: running) { return (held, [:]) }
    guard finding.category == .installedApps, let bundle = finding.paths.first.map(Protection.clean) else {
      return (.skipped(reason: "Not an app."), [:])
    }
    let name = finding.app?.name ?? finding.title

    // The app itself, by the uninstall rules, never the general ones.
    let verdict = protection.verdict(forUninstalling: bundle)
    guard verdict.isAllowed else { return (refuse(finding, bundle, verdict), [:]) }
    // Still the same app: a different one put in its place isn’t what the person chose.
    let current = InstalledApps.infoPlist(of: bundle)?["CFBundleIdentifier"] as? String
    guard let current, current.caseInsensitiveCompare(bundleID) == .orderedSame else {
      Log.error(.safety, "Refused to uninstall \(Redactor.tilde(bundle)): it is no longer \(bundleID)")
      return (.skipped(reason: "It’s no longer the same app. Scan again."), [:])
    }
    // Running right now, by identifier or from inside the bundle.
    if let open = Self.runningNow(bundle: bundle, bundleID: bundleID, running: running) {
      Log.info(.clean, "Kept \(bundleID): \(open) is open")
      return (.skipped(reason: "\(open) is open. Quit it first."), [:])
    }

    // Each data folder on its own: one that fails the check stays, the rest go.
    var targets: [String] = []
    var left: [String: String] = [:]
    for path in finding.paths.dropFirst() {
      var info = stat()
      guard lstat(path, &info) == 0 else { continue }
      let check = protection.verdict(forRemoving: path)
      guard check.isAllowed else {
        Log.warning(.safety, "Left \(Redactor.tilde(path)) in place for \(finding.ruleID): \(check.explanation)")
        left[path] = check.explanation
        continue
      }
      if let app = InUse.liveAppLock(for: path, home: protection.home) {
        left[path] = "\(app) is open."
        continue
      }
      if let program = InUse.runningExecutable(inside: path, executables: running.executablePaths) {
        left[path] = "\(program) is running from here."
        continue
      }
      targets.append(path)
    }
    if dryRun { return (.wouldRemove, left) }

    // The app first. If it can’t go, its data stays too, so the app isn’t left
    // without its settings.
    var locations: [String: String] = [:]
    do {
      var resulting: NSURL?
      try FileManager.default.trashItem(at: URL(fileURLWithPath: bundle), resultingItemURL: &resulting)
      locations[bundle] = resulting?.path ?? ""
    } catch {
      Log.warning(.clean, "Couldn’t move \(name) to the Trash: \(reason(error))")
      guard Self.isPermission(error) else { return (.failed(reason: reason(error)), [:]) }
      // Owned by the system: only Finder, with the person’s password, can move it.
      guard askFinder else {
        return (.failed(reason: "macOS needs your password to remove \(name). Uninstall it in Glade’s window, or with `glade uninstall --finder`, and Finder will ask for it."), [:])
      }
      switch await FinderHandoff.trash(bundle) {
      case .success(let moved):
        locations[bundle] = moved
      case .failure(.cancelled):
        return (.skipped(reason: FinderHandoff.Failure.cancelled.reason), [:])
      case .failure(let failure):
        return (.failed(reason: failure.reason), [:])
      }
    }
    for path in targets {
      do {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        locations[path] = resulting?.path ?? ""
      } catch {
        Log.warning(.clean, "Couldn’t move \(Redactor.tilde(path)) to the Trash: \(reason(error))")
        left[path] = isPermission(error) ? "macOS wouldn’t let Glade move it." : reason(error)
      }
    }
    return (.trashed(locations: locations), left)
  }

  // MARK: Resetting

  public static let resetRuleID = "apps.reset"

  /// The finding that resets an installed app: its data folders, and nothing else.
  /// Folders the app finding already says stay (protected, shared with another app)
  /// stay here too. `nil` when the finding isn’t an app or has nothing to reset.
  public static func resetFinding(for app: Finding) -> Finding? {
    guard app.category == .installedApps, case .uninstallApp(let bundleID) = app.method, let details = app.app,
          !details.parts.isEmpty else { return nil }
    var finding = Finding(
      id: Finding.makeID(rule: resetRuleID, path: details.bundlePath), ruleID: resetRuleID, category: .installedApps,
      title: "Reset \(details.name)",
      detail: "The settings, caches and data \(details.name) keeps in your home folder go to the Trash, so it starts again as new. The app itself stays.",
      paths: details.parts.map(\.path), bytes: details.dataBytes, lastUsed: app.lastUsed,
      recovery: .permanent, risk: .personal, owner: app.owner,
      blockers: app.blockers.filter { $0.kind == .appRunning },
      method: .resetApp(bundleID: bundleID),
      evidence: ["\(details.name) stays in \(Redactor.tilde((details.bundlePath as NSString).deletingLastPathComponent))."]
        + details.kept.map { "Stays: \(Redactor.tilde($0.path)) (\($0.reason))" },
      autoLevel: nil, needsOwnerClosed: true
    )
    finding.app = details
    return finding
  }

  /// Resets an installed app: moves its data folders to the Trash and leaves the app
  /// where it is. The app finding must come from `scan`; the receipt puts it all back.
  public static func resetApp(
    _ appID: String, from scan: ScanResult, config: GladeConfig = ConfigStore.load(), options: CleanOptions,
    protection: Protection? = nil, running: RunningApps? = nil
  ) async throws -> Receipt {
    guard let app = scan.finding(appID), let finding = resetFinding(for: app) else { throw CleanError.nothingToReset }
    var only = scan
    only.findings = [finding]
    return try await clean(ids: [finding.id], from: only, config: config, options: options, protection: protection, running: running)
  }

  /// Moves a reset finding’s data folders to the Trash. The app is never touched: a
  /// path that is the app, or inside it, or any app at all, is refused outright.
  /// - Returns: What happened, and the folders left where they are with the reason.
  static func reset(
    _ finding: Finding, bundleID: String, protection: Protection, running: RunningApps, dryRun: Bool
  ) -> (RemovalOutcome, [String: String]) {
    if let held = heldBack(finding, running: running) { return (held, [:]) }
    guard finding.ruleID == resetRuleID, let details = finding.app else { return (.skipped(reason: "Not an app."), [:]) }
    let bundle = Protection.clean(details.bundlePath)
    // Still the same app, and closed: its data is only safe to move while it isn’t running.
    let current = InstalledApps.infoPlist(of: bundle)?["CFBundleIdentifier"] as? String
    guard let current, current.caseInsensitiveCompare(bundleID) == .orderedSame else {
      Log.error(.safety, "Refused to reset \(Redactor.tilde(bundle)): it is no longer \(bundleID)")
      return (.skipped(reason: "It’s no longer the same app. Scan again."), [:])
    }
    if let open = runningNow(bundle: bundle, bundleID: bundleID, running: running) {
      Log.info(.clean, "Kept \(bundleID)’s data: \(open) is open")
      return (.skipped(reason: "\(open) is open. Quit it first."), [:])
    }
    let known = Set(details.parts.map { Protection.clean($0.path) })
    var targets: [String] = []
    var left: [String: String] = [:]
    for raw in finding.paths {
      let path = Protection.clean(raw)
      // Only folders the scan listed as this app’s data, and never an app.
      guard known.contains(path), path != bundle, !path.hasPrefix(bundle + "/"),
            !path.lowercased().hasSuffix(".app"), !protection.applicationFolders.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else {
        Log.error(.safety, "Refused to reset \(Redactor.tilde(path)) for \(bundleID): not one of its data folders")
        left[path] = "Not one of this app’s data folders."
        continue
      }
      var info = stat()
      guard lstat(path, &info) == 0 else { continue }
      let check = protection.verdict(forRemoving: path)
      guard check.isAllowed else {
        Log.warning(.safety, "Left \(Redactor.tilde(path)) in place for \(finding.ruleID): \(check.explanation)")
        left[path] = check.explanation
        continue
      }
      if let app = InUse.liveAppLock(for: path, home: protection.home) {
        left[path] = "\(app) is open."
        continue
      }
      if let program = InUse.runningExecutable(inside: path, executables: running.executablePaths) {
        left[path] = "\(program) is running from here."
        continue
      }
      targets.append(path)
    }
    guard !targets.isEmpty else { return (.skipped(reason: left.isEmpty ? "Already gone." : "Nothing here could be moved."), left) }
    if dryRun { return (.wouldRemove, left) }
    var locations: [String: String] = [:]
    for path in targets {
      do {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        locations[path] = resulting?.path ?? ""
      } catch {
        Log.warning(.clean, "Couldn’t move \(Redactor.tilde(path)) to the Trash: \(reason(error))")
        left[path] = isPermission(error) ? "macOS wouldn’t let Glade move it." : reason(error)
      }
    }
    guard !locations.isEmpty else { return (.failed(reason: left.values.first ?? "Nothing could be moved."), left) }
    return (.trashed(locations: locations), left)
  }

  /// The running app that holds this bundle, asked of macOS now rather than taken
  /// from when the clean started.
  static func runningNow(bundle: String, bundleID: String, running: RunningApps) -> String? {
    for app in NSWorkspace.shared.runningApplications {
      let id = app.bundleIdentifier?.lowercased()
      let path = app.bundleURL.map { Protection.clean($0.path) }
      if id == bundleID.lowercased() || path == bundle || path?.hasPrefix(bundle + "/") == true {
        return app.localizedName ?? bundleID
      }
    }
    return InUse.runningExecutable(inside: bundle, executables: running.executablePaths)
  }

  static func isPermission(_ error: Error) -> Bool {
    let nsError = error as NSError
    if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteNoPermissionError { return true }
    if nsError.domain == NSPOSIXErrorDomain, [Int(EACCES), Int(EPERM)].contains(nsError.code) { return true }
    if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error { return isPermission(underlying) }
    return false
  }
}
