import Foundation

/// Surfaces large temporary and staging folders that sit outside Glade’s removable
/// scopes (the home folder and `$TMP`/`$CACHE`), so big space hogs never stay invisible.
/// Every finding here is report-only: Glade never removes paths outside its safety scopes.
public struct SystemTempReportScanner: StorageScanner {
  public let id = "system-temp-report"
  public let title = "System temporary folders"

  static let minimumBytes: Int64 = 250_000_000

  public init() {}

  public func scan(_ context: ScanContext) async -> [Finding] {
    let ignored = context.config.ignoredCategories
    guard !ignored.contains(.temporaryFiles) || !ignored.contains(.appCaches) else { return [] }

    var findings: [Finding] = []
    if !ignored.contains(.temporaryFiles) {
      findings += await scanPrivateTmp(context)
    }
    if !ignored.contains(.appCaches) {
      findings += await scanCodeSignClones(context)
    }
    return findings
  }

  /// Large folders owned by the current user directly under `/private/tmp` (for example
  /// agent scratch trees or custom `-derivedDataPath /tmp/...` builds).
  private func scanPrivateTmp(_ context: ScanContext) async -> [Finding] {
    let uid = getuid()
    let candidates = await context.background {
      DiskWalk.children(of: "/private/tmp").filter { path in
        let name = (path as NSString).lastPathComponent
        guard !name.hasPrefix("."), !name.hasPrefix("com.apple.") else { return false }
        var info = stat()
        guard lstat(path, &info) == 0, info.st_uid == uid, (info.st_mode & S_IFMT) == S_IFDIR else { return false }
        return context.protection.canScan(path)
      }.sorted()
    }
    return await forEachConcurrently(candidates, limit: 6) { path -> Finding? in
      guard !context.cancel.isCancelled else { return nil }
      let measure = await context.measure([path], checkingLibraries: false)
      guard !measure.cancelled, measure.bytes >= Self.minimumBytes else { return nil }
      let name = (path as NSString).lastPathComponent
      var evidence = ["Owned by your account in /tmp (\(measure.files) files)."]
      if let modified = measure.newestModification {
        evidence.append("Last changed \(Format.age(modified, now: context.now)).")
      }
      return Finding(
        id: Finding.makeID(rule: "tmp.system", path: path),
        ruleID: "tmp.system", category: .temporaryFiles,
        title: "Temporary folder in /tmp – \(name)",
        detail: "Temporary files kept in /tmp outside your home folder. macOS clears /tmp on restart, or you can remove this folder once nothing is using it.",
        paths: [path], bytes: measure.bytes, fileCount: measure.files, lastUsed: measure.newestModification,
        recovery: .automatic, risk: .caution,
        blockers: [Blocker(.reportOnly, "Lives in /tmp outside your home folder. Restarting your Mac clears /tmp, or remove it in Finder/Terminal when nothing is using it.")],
        method: .delete, evidence: evidence, autoLevel: nil, idleDaysRequired: 0
      )
    }.compactMap { $0 }
  }

  /// macOS per-user `X` folder (`DARWIN_USER_DIR/X`), where Chromium/Electron updaters
  /// sometimes leave multi-gigabyte `*.code_sign_clone` staging copies behind.
  private func scanCodeSignClones(_ context: ScanContext) async -> [Finding] {
    guard let xDir = Self.darwinUserXDir() else { return [] }
    let candidates = await context.background {
      DiskWalk.children(of: xDir).filter { path in
        let name = (path as NSString).lastPathComponent
        guard name.hasSuffix(".code_sign_clone") else { return false }
        return context.protection.canScan(path)
      }.sorted()
    }
    return await forEachConcurrently(candidates, limit: 4) { path -> Finding? in
      guard !context.cancel.isCancelled else { return nil }
      let measure = await context.measure([path], checkingLibraries: false)
      guard !measure.cancelled, measure.bytes >= Self.minimumBytes else { return nil }
      let rawName = (path as NSString).lastPathComponent
      let bundleID = String(rawName.dropLast(".code_sign_clone".count))
      let appName = AppNames.name(forBundleID: bundleID) ?? bundleID
      var evidence = ["macOS updater code-sign staging copy for \(appName) (\(bundleID))."]
      if let modified = measure.newestModification {
        evidence.append("Last changed \(Format.age(modified, now: context.now)).")
      }
      return Finding(
        id: Finding.makeID(rule: "cache.codesign-clone", path: path),
        ruleID: "cache.codesign-clone", category: .appCaches,
        title: "\(appName) updater clone",
        detail: "A temporary copy macOS and the app’s updater made while verifying an update. Quitting and reopening \(appName), or restarting your Mac, usually clears it.",
        paths: [path], bytes: measure.bytes, fileCount: measure.files, lastUsed: measure.newestModification,
        recovery: .automatic, risk: .caution,
        owner: Owner(appName, bundleIDs: [bundleID]),
        blockers: [Blocker(.reportOnly, "Managed by macOS in your per-user X folder. Quit and reopen \(appName) or restart your Mac to clear it.")],
        method: .delete, evidence: evidence, autoLevel: nil, idleDaysRequired: 0
      )
    }.compactMap { $0 }
  }

  static func darwinUserXDir() -> String? {
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 else { return nil }
    let length = buffer.firstIndex(of: 0) ?? buffer.count
    let tempDir = String(decoding: buffer[..<length].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    let resolved = URL(fileURLWithPath: tempDir).resolvingSymlinksInPath().path
    let parent = (Protection.clean(resolved) as NSString).deletingLastPathComponent
    let xDir = Protection.clean(parent + "/X")
    return FileFacts.isDirectory(xDir) ? xDir : nil
  }
}
