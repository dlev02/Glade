import Foundation

/// One volatile or developer folder that Spotlight is actively indexing.
public struct SpotlightHotspot: Codable, Sendable, Hashable {
  public var path: String
  public var title: String
  public var indexedFiles: Int
  public var hasNoIndexMarker: Bool
  public var why: String
  public var advice: String
}

/// Spotlight’s live activity and volatile folders it is indexing.
public struct SpotlightAudit: Codable, Sendable {
  /// Combined CPU share (of one core) used by `mds`, `mds_stores` and `mdworker*`.
  public var cpuPercent: Double
  public var memoryBytes: Int64
  public var isBusy: Bool
  /// Volatile or developer folders with thousands of Spotlight-indexed files.
  public var hotspots: [SpotlightHotspot]

  static let minimumIndexedFiles = 2_000

  private struct Candidate: Sendable {
    var relativePath: String
    var title: String
    var why: String
  }

  private static let candidates: [Candidate] = [
    Candidate(relativePath: "Developer", title: "Developer repositories", why: "Code repositories and build outputs change constantly, causing Spotlight to re-index repeatedly."),
    Candidate(relativePath: "Projects", title: "Projects folder", why: "Code repositories and build outputs change constantly, causing Spotlight to re-index repeatedly."),
    Candidate(relativePath: "Code", title: "Code folder", why: "Code repositories and build outputs change constantly, causing Spotlight to re-index repeatedly."),
    Candidate(relativePath: ".t3", title: "T3 Code worktrees & data", why: "Agent worktrees and thread data mutate constantly."),
    Candidate(relativePath: ".aside", title: "Aside browser memory & sessions", why: "Aside writes session and memory files continuously while you browse."),
    Candidate(relativePath: ".claude", title: "Claude Code state & transcripts", why: "Agent sessions and checkpoints write continuously."),
    Candidate(relativePath: ".codex", title: "Codex state & sessions", why: "Agent sessions and worktrees write continuously."),
    Candidate(relativePath: ".gradle", title: "Gradle cache", why: "Gradle caches contain tens of thousands of build files Spotlight never needs to search."),
    Candidate(relativePath: ".android", title: "Android emulator & SDK data", why: "Android emulator images and caches churn constantly."),
    Candidate(relativePath: ".cargo", title: "Cargo registry", why: "Rust crate sources and caches contain tens of thousands of files."),
    Candidate(relativePath: ".npm", title: "npm cache", why: "Package caches contain thousands of tiny files."),
    Candidate(relativePath: ".local", title: "Local tool data (~/.local)", why: "Package stores, virtualenvs and agent tools write thousands of files here."),
    Candidate(relativePath: ".cache", title: "Developer caches (~/.cache)", why: "Caches (uv, Hugging Face, Playwright, etc.) churn constantly and don’t need Spotlight indexing."),
    Candidate(relativePath: ".vscode", title: "VS Code extensions", why: "Editor extensions contain thousands of source files."),
  ]

  public static func run(
    apps: [AppUsage] = [],
    config: GladeConfig = ConfigStore.load(),
    home: String = NSHomeDirectory()
  ) async -> SpotlightAudit {
    let spotlightNames: Set<String> = ["mds", "mds_stores", "mdworker", "mdworker_shared", "mds_sync"]
    var cpu = 0.0
    var memory: Int64 = 0
    for app in apps {
      let lower = app.name.lowercased()
      if spotlightNames.contains(lower) || lower.hasPrefix("mdworker") {
        cpu += app.cpuPercent
        memory += app.memoryBytes
      }
    }

    let cleanedHome = Protection.clean(home)
    let protection = Protection(config: config, home: cleanedHome)
    let existing = candidates.compactMap { candidate -> (Candidate, String)? in
      let full = "\(cleanedHome)/\(candidate.relativePath)"
      guard FileFacts.isDirectory(full), protection.canScan(full) else { return nil }
      return (candidate, full)
    }

    let hotspots: [SpotlightHotspot] = await forEachConcurrently(existing, limit: 6) { candidate, path -> SpotlightHotspot? in
      guard let count = await indexedCount(in: path), count >= Self.minimumIndexedFiles else { return nil }
      let marker = FileFacts.exists("\(path)/.metadata_never_index")
      let tilde = Redactor.tilde(path)
      let advice = "Add \(tilde) to System Settings › Spotlight › Search Privacy to stop Spotlight re-indexing \(count.formatted()) files."
      return SpotlightHotspot(
        path: tilde,
        title: candidate.title,
        indexedFiles: count,
        hasNoIndexMarker: marker,
        why: candidate.why,
        advice: advice
      )
    }.compactMap { $0 }.sorted { $0.indexedFiles > $1.indexedFiles }

    return SpotlightAudit(
      cpuPercent: cpu,
      memoryBytes: memory,
      isBusy: cpu >= 25.0,
      hotspots: hotspots
    )
  }

  /// Counts Spotlight-indexed entries under `path` using `mdfind -onlyin -count`.
  static func indexedCount(in path: String) async -> Int? {
    guard let result = try? await Shell.run(
      "/usr/bin/mdfind", ["-onlyin", path, "-count", "kMDItemFSName == '*'"], timeout: 4, quiet: true
    ), result.succeeded else { return nil }
    return Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}

/// An APFS local snapshot on the startup volume group.
public struct LocalSnapshot: Codable, Sendable, Hashable {
  public var name: String
  public var kind: String
  public var purgeable: Bool?

  public init(name: String, kind: String, purgeable: Bool? = nil) {
    self.name = name
    self.kind = kind
    self.purgeable = purgeable
  }
}

/// Reads APFS local snapshots (macOS updates and Time Machine) without requiring root.
public enum SnapshotReader {
  public static func current() async -> [LocalSnapshot] {
    guard let result = try? await Shell.run("/usr/sbin/diskutil", ["apfs", "listSnapshots", "/", "-plist"], timeout: 5, quiet: true),
          result.succeeded,
          let plist = try? PropertyListSerialization.propertyList(from: Data(result.stdout.utf8), format: nil) as? [String: Any],
          let list = plist["Snapshots"] as? [[String: Any]] else {
      return await fallbackFromTmutil()
    }
    return list.compactMap { entry in
      guard let name = entry["SnapshotName"] as? String else { return nil }
      let purgeable = entry["Purgeable"] as? Bool
      return LocalSnapshot(name: name, kind: classify(name), purgeable: purgeable)
    }
  }

  private static func fallbackFromTmutil() async -> [LocalSnapshot] {
    guard let result = try? await Shell.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"], timeout: 5, quiet: true),
          result.succeeded else { return [] }
    return result.stdout.split(separator: "\n").compactMap { line in
      let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard text.hasPrefix("com.apple.") else { return nil }
      return LocalSnapshot(name: text, kind: classify(text), purgeable: nil)
    }
  }

  static func classify(_ name: String) -> String {
    if name.contains("MSUPrepareUpdate") { return "Staged macOS update" }
    if name.hasPrefix("com.apple.os.update-") { return "macOS system snapshot" }
    if name.hasPrefix("com.apple.TimeMachine.") { return "Time Machine local snapshot" }
    return "APFS local snapshot"
  }
}
