import Foundation

/// Finds installed Steam games and Workshop content, using Steam’s own app manifests
/// for the real last-played date rather than file access times (which Spotlight, backups
/// and Steam updates bump without the game ever running).
public struct SteamGameScanner: StorageScanner {
  public let id = "steam-games"
  public let title = "Steam games"

  static let minimumGameBytes: Int64 = 50_000_000
  static let minimumWorkshopBytes: Int64 = 50_000_000

  public init() {}

  struct Manifest: Sendable {
    var appID: String
    var name: String
    var installDir: String
    var lastPlayed: Date?
    var lastUpdated: Date?
  }

  public func scan(_ context: ScanContext) async -> [Finding] {
    guard !context.config.ignoredCategories.contains(.games) else { return [] }
    let steamapps = "\(context.home)/Library/Application Support/Steam/steamapps"
    guard FileFacts.isDirectory(steamapps), context.protection.canScan(steamapps) else { return [] }

    let manifests = await context.background { Self.readManifests(in: steamapps) }
    let byDir = Dictionary(manifests.map { ($0.installDir.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    let byAppID = Dictionary(manifests.map { ($0.appID, $0) }, uniquingKeysWith: { first, _ in first })

    let common = "\(steamapps)/common"
    let gameDirs = await context.background {
      DiskWalk.children(of: common).filter { FileFacts.isDirectory($0) && context.protection.canScan($0) }.sorted()
    }
    let workshopRoot = "\(steamapps)/workshop/content"
    let workshopDirs = await context.background {
      DiskWalk.children(of: workshopRoot).filter { FileFacts.isDirectory($0) && context.protection.canScan($0) }.sorted()
    }

    let gameFindings = await forEachConcurrently(gameDirs, limit: 8) { path -> Finding? in
      guard !context.cancel.isCancelled else { return nil }
      let measure = await context.measure([path])
      guard !measure.cancelled, measure.bytes >= Self.minimumGameBytes else { return nil }
      let folderName = (path as NSString).lastPathComponent
      let manifest = byDir[folderName.lowercased()]
      return Self.makeGameFinding(path: path, folderName: folderName, manifest: manifest, measure: measure, context: context)
    }.compactMap { $0 }

    let workshopFindings = await forEachConcurrently(workshopDirs, limit: 6) { path -> Finding? in
      guard !context.cancel.isCancelled else { return nil }
      let measure = await context.measure([path])
      guard !measure.cancelled, measure.bytes >= Self.minimumWorkshopBytes else { return nil }
      let appID = (path as NSString).lastPathComponent
      let manifest = byAppID[appID]
      return Self.makeWorkshopFinding(path: path, appID: appID, manifest: manifest, measure: measure, context: context)
    }.compactMap { $0 }

    return gameFindings + workshopFindings
  }

  // MARK: Manifests

  static func readManifests(in steamapps: String) -> [Manifest] {
    var result: [Manifest] = []
    for path in DiskWalk.children(of: steamapps) {
      let name = (path as NSString).lastPathComponent
      guard name.hasPrefix("appmanifest_"), name.hasSuffix(".acf") else { continue }
      guard let text = try? String(contentsOfFile: path, encoding: .utf8),
            let manifest = parseManifest(text) else { continue }
      result.append(manifest)
    }
    return result
  }

  /// Parses the flat key-value lines of a Steam `appmanifest_<appid>.acf` file.
  static func parseManifest(_ text: String) -> Manifest? {
    var values: [String: String] = [:]
    var depth = 0
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if line == "{" { depth += 1; continue }
      if line == "}" { depth = max(0, depth - 1); continue }
      guard depth == 1 else { continue }
      let quoted = extractQuoted(line)
      if quoted.count >= 2 { values[quoted[0].lowercased()] = quoted[1] }
    }
    guard let installDir = values["installdir"], !installDir.isEmpty else { return nil }
    let appID = values["appid"] ?? ""
    let name = values["name"].flatMap { $0.isEmpty ? nil : $0 } ?? installDir
    let lastPlayed = values["lastplayed"].flatMap(TimeInterval.init).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    let lastUpdated = values["lastupdated"].flatMap(TimeInterval.init).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    return Manifest(appID: appID, name: name, installDir: installDir, lastPlayed: lastPlayed, lastUpdated: lastUpdated)
  }

  private static func extractQuoted(_ line: String) -> [String] {
    var tokens: [String] = []
    var current: String?
    var escaped = false
    for ch in line {
      if escaped {
        current?.append(ch)
        escaped = false
        continue
      }
      if ch == "\\" {
        escaped = true
        continue
      }
      if ch == "\"" {
        if let value = current {
          tokens.append(value)
          current = nil
        } else {
          current = ""
        }
      } else {
        current?.append(ch)
      }
    }
    return tokens
  }

  // MARK: Findings

  private static func makeGameFinding(
    path: String, folderName: String, manifest: Manifest?, measure: Measure, context: ScanContext
  ) -> Finding {
    let title = "Steam game – \(manifest?.name ?? folderName)"
    var evidence: [String] = []
    let lastUsed: Date?
    if let played = manifest?.lastPlayed {
      lastUsed = played
      let days = context.days(since: played) ?? 0
      evidence.append(days == 0 ? "Last played today (from Steam)." : "Last played \(Format.age(played, now: context.now)) (from Steam).")
    } else if let updated = manifest?.lastUpdated {
      lastUsed = updated
      evidence.append("Steam has no record of this game being played on this Mac.")
      evidence.append("Last updated \(Format.age(updated, now: context.now)).")
    } else {
      lastUsed = measure.newestModification
      if let modified = measure.newestModification {
        evidence.append("Last changed \(Format.age(modified, now: context.now)); no Steam play record found.")
      }
    }
    evidence.append("\(measure.files) files.")
    var blockers: [Blocker] = []
    if measure.containsStrict {
      blockers.append(Blocker(.inUse, "Contains a library or backup that must stay whole."))
    }
    if let program = InUse.runningExecutable(inside: path, executables: context.running.executablePaths) {
      blockers.append(Blocker(.inUse, "\(program) is running from here."))
    }
    let verdict = context.protection.verdict(forRemoving: path)
    if !verdict.isAllowed { blockers.append(Blocker(.inUse, verdict.explanation)) }

    return Finding(
      id: Finding.makeID(rule: "games.steam", path: path),
      ruleID: "games.steam", category: .games, title: title,
      detail: "An installed Steam game. Steam downloads it again from your library; cloud saves depend on the game.",
      paths: [path], bytes: measure.bytes, fileCount: measure.files, lastUsed: lastUsed,
      recovery: .redownload, risk: .caution, owner: Catalog.steam, blockers: blockers,
      method: .trash, evidence: evidence, autoLevel: nil, idleDaysRequired: 0
    )
  }

  private static func makeWorkshopFinding(
    path: String, appID: String, manifest: Manifest?, measure: Measure, context: ScanContext
  ) -> Finding {
    let label = manifest?.name ?? "App \(appID)"
    let lastUsed = manifest?.lastPlayed ?? measure.newestModification
    var evidence = ["Steam Workshop mods and maps for \(label) (\(measure.files) files)."]
    if let played = manifest?.lastPlayed {
      evidence.append("Game last played \(Format.age(played, now: context.now)).")
    }
    var blockers: [Blocker] = []
    if measure.containsStrict {
      blockers.append(Blocker(.inUse, "Contains a library or backup that must stay whole."))
    }
    let verdict = context.protection.verdict(forRemoving: path)
    if !verdict.isAllowed { blockers.append(Blocker(.inUse, verdict.explanation)) }

    return Finding(
      id: Finding.makeID(rule: "games.steam-workshop", path: path),
      ruleID: "games.steam-workshop", category: .games, title: "Steam Workshop – \(label)",
      detail: "Downloaded Steam Workshop mods for \(label). Steam downloads subscribed mods again when needed.",
      paths: [path], bytes: measure.bytes, fileCount: measure.files, lastUsed: lastUsed,
      recovery: .redownload, risk: .caution, owner: Catalog.steam, blockers: blockers,
      method: .trash, evidence: evidence, autoLevel: nil, idleDaysRequired: 0
    )
  }
}
