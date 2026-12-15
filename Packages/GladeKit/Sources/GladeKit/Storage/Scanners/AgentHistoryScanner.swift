import Foundation

/// Finds stale session transcripts kept by coding agents: the conversations
/// themselves, which pile up fast. Memory, skills, settings and sign-in files are a
/// protected zone and are never seen here.
public struct AgentHistoryScanner: StorageScanner {
  public let id = "agent-history"
  public let title = "Agent sessions"

  /// A place where an agent keeps one folder (or file) per session, grouped somehow.
  struct Source: Sendable {
    var id: String
    var agent: String
    /// Folders whose children are sessions. `*` matches one path component.
    var groups: [String]
    var detail: String
    /// How to label a group folder.
    var label: @Sendable (String) -> String
  }

  static let sources: [Source] = [
    Source(
      id: "claude.sessions", agent: "Claude Code", groups: ["~/.claude/projects/*"],
      detail: "Conversation transcripts from Claude Code sessions in this folder. Removing them means those sessions can no longer be resumed; your memory and skills are untouched.",
      label: { claudeProjectName($0) }
    ),
    Source(
      id: "codex.sessions", agent: "Codex", groups: ["~/.codex/sessions/*/*", "~/.codex/archived_sessions"],
      detail: "Conversation transcripts from Codex sessions. Removing them means those sessions can no longer be resumed.",
      label: { path in
        let parts = path.components(separatedBy: "/")
        return parts.last == "archived_sessions" ? "archived" : parts.suffix(2).joined(separator: "-")
      }
    ),
    Source(
      id: "cursor.sessions", agent: "Cursor", groups: ["~/.cursor/chats", "~/.cursor/projects/*", "~/.cursor/ai-tracking"],
      detail: "Conversation history from Cursor’s agent. Removing it means those conversations can no longer be reopened.",
      label: { ($0 as NSString).lastPathComponent }
    ),
    Source(
      id: "opencode.sessions", agent: "OpenCode",
      groups: ["~/.local/share/opencode/storage/*", "~/.local/share/opencode/snapshot", "~/.local/share/opencode/log", "~/.local/share/opencode/tool-output"],
      detail: "Session data from OpenCode. Removing it means those sessions can no longer be resumed.",
      label: { ($0 as NSString).lastPathComponent }
    ),
    Source(
      id: "claude-desktop.sessions", agent: "Claude",
      groups: [
        "~/Library/Application Support/Claude/local-agent-mode-sessions/*/*",
        "~/Library/Application Support/Claude/claude-code-sessions/*/*",
      ],
      detail: "Working files from Claude desktop’s agent sessions. Removing them means those sessions can no longer be reopened.",
      label: { path in
        let parts = path.components(separatedBy: "/")
        let kind = parts.contains("claude-code-sessions") ? "code" : "agent mode"
        return "\(kind) \((path as NSString).lastPathComponent.prefix(8))"
      }
    ),
  ]

  public init() {}

  public func scan(_ context: ScanContext) async -> [Finding] {
    guard !context.config.ignoredCategories.contains(.agentHistory) else { return [] }
    var targets: [(group: String, source: Source)] = []
    for source in Self.sources {
      for pattern in source.groups {
        for group in DiskWalk.expand(pattern, home: context.home) where context.protection.canScan(group) {
          targets.append((group, source))
        }
      }
    }
    return await forEachConcurrently(targets, limit: 8) { target -> Finding? in
      guard !context.cancel.isCancelled else { return nil }
      return await self.scan(group: target.group, source: target.source, context: context)
    }.compactMap { $0 }
  }

  private func scan(group: String, source: Source, context: ScanContext) async -> Finding? {
    let staleDays = Catalog.staleAgentDays
    let protection = context.protection
    let now = context.now
    let cancel = context.cancel

    // Sessions are often thousands of direct child files; read their sizes and timestamps
    // in one `getattrlistbulk` pass and only recurse with `DiskWalk.measure` for subdirectories.
    let result: (paths: [String], measure: Measure, kept: Int) = await context.background {
      Self.measureGroup(group, staleDays: staleDays, now: now, protection: protection, cancel: cancel)
    }
    guard !cancel.isCancelled, result.measure.bytes >= 1_000_000 else { return nil }

    var evidence = ["\(result.paths.count) sessions untouched for \(staleDays) days or more."]
    if result.kept > 0 { evidence.append("\(result.kept) recent sessions are kept.") }
    if let last = result.measure.newestModification {
      evidence.append("Newest of these last changed \(Format.age(last, now: now)).")
    }
    return Finding(
      id: Finding.makeID(rule: source.id, path: group), ruleID: source.id, category: .agentHistory,
      title: "\(source.agent) sessions – \(source.label(group))", detail: source.detail,
      paths: result.paths, bytes: result.measure.bytes, fileCount: result.measure.files,
      lastUsed: result.measure.newestModification, recovery: .permanent, risk: .caution,
      method: .delete, evidence: evidence, autoLevel: .balanced, idleDaysRequired: 0
    )
  }

  /// Measures direct children of a session group using `getattrlistbulk` so direct files
  /// avoid per-file `lstat` calls and buffer allocations, falling back to `DiskWalk.measure`
  /// only for child directories.
  private static func measureGroup(
    _ group: String, staleDays: Int, now: Date, protection: Protection, cancel: CancelFlag
  ) -> (paths: [String], measure: Measure, kept: Int) {
    let fd = open(group, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return ([], Measure(), 0) }
    defer { close(fd) }
    var dirStat = stat()
    guard fstat(fd, &dirStat) == 0 else { return ([], Measure(), 0) }
    let groupDev = dirStat.st_dev
    let groupClear = protection.zoneBeneath(group) == nil
    let prefix = group == "/" ? "/" : group + "/"
    let cutoff = Double(staleDays) * 86_400

    let bufferSize = 64 * 1024
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    defer { buffer.deallocate() }

    var attrs = attrlist()
    attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    attrs.commonattr =
      attrgroup_t(ATTR_CMN_RETURNED_ATTRS) |
      attrgroup_t(ATTR_CMN_NAME) |
      attrgroup_t(ATTR_CMN_DEVID) |
      attrgroup_t(ATTR_CMN_OBJTYPE) |
      attrgroup_t(ATTR_CMN_MODTIME) |
      attrgroup_t(ATTR_CMN_ACCTIME) |
      attrgroup_t(ATTR_CMN_FLAGS) |
      attrgroup_t(ATTR_CMN_FILEID)
    attrs.fileattr =
      attrgroup_t(ATTR_FILE_LINKCOUNT) |
      attrgroup_t(ATTR_FILE_ALLOCSIZE) |
      attrgroup_t(ATTR_FILE_DATALENGTH)

    var stale: [String] = []
    var total = Measure()
    var kept = 0
    var counter = 0

    while true {
      let count = Int(getattrlistbulk(fd, &attrs, buffer, bufferSize, 0))
      if count <= 0 { break }
      var entryPtr = buffer
      for _ in 0..<count {
        counter += 1
        if counter & 0x3FF == 0, cancel.isCancelled { return ([], Measure(), 0) }
        let entryLength = Int(entryPtr.loadUnaligned(as: UInt32.self))
        guard entryLength >= 4 else { break }
        var cursor = entryPtr + 4
        let returned = cursor.loadUnaligned(as: attribute_set_t.self)
        cursor += MemoryLayout<attribute_set_t>.size

        var nameCString: UnsafePointer<CChar>?
        var dev: dev_t = groupDev
        var objType: UInt32 = 0
        var modSec: Int = 0
        var accSec: Int = 0
        var flags: UInt32 = 0
        var allocSize: Int64 = 0
        var dataLength: Int64 = 0

        if returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 {
          let ref = cursor.loadUnaligned(as: attrreference_t.self)
          nameCString = UnsafePointer((cursor + Int(ref.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
          cursor += MemoryLayout<attrreference_t>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_DEVID) != 0 {
          dev = cursor.loadUnaligned(as: dev_t.self)
          cursor += MemoryLayout<dev_t>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 {
          objType = cursor.loadUnaligned(as: fsobj_type_t.self)
          cursor += MemoryLayout<fsobj_type_t>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_MODTIME) != 0 {
          modSec = cursor.loadUnaligned(as: timespec.self).tv_sec
          cursor += MemoryLayout<timespec>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_ACCTIME) != 0 {
          accSec = cursor.loadUnaligned(as: timespec.self).tv_sec
          cursor += MemoryLayout<timespec>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_FLAGS) != 0 {
          flags = cursor.loadUnaligned(as: UInt32.self)
          cursor += MemoryLayout<UInt32>.size
        }
        if returned.commonattr & attrgroup_t(ATTR_CMN_FILEID) != 0 {
          cursor += MemoryLayout<UInt64>.size
        }
        if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 {
          cursor += MemoryLayout<UInt32>.size
        }
        if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
          allocSize = Int64(cursor.loadUnaligned(as: off_t.self))
          cursor += MemoryLayout<off_t>.size
        }
        if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
          dataLength = Int64(cursor.loadUnaligned(as: off_t.self))
          cursor += MemoryLayout<off_t>.size
        }

        entryPtr += entryLength

        guard dev == groupDev, let nameCString else { continue }
        let name = String(cString: nameCString)
        if protection.isProtectedName(name) { continue }
        let childPath = prefix + name
        if !groupClear, !protection.canScan(childPath) { continue }

        if objType == UInt32(VDIR.rawValue) {
          if flags & UInt32(SF_DATALESS) != 0 { continue }
          let measure = DiskWalk.measure([childPath], protection: protection) { cancel.isCancelled }
          if measure.cancelled { return ([], Measure(), 0) }
          guard let last = measure.newestModification else { continue }
          if now.timeIntervalSince(last) >= cutoff, !measure.containsStrict {
            stale.append(childPath)
            total = total + measure
          } else {
            kept += 1
          }
        } else {
          guard modSec > 0 else { continue }
          let modified = Date(timeIntervalSince1970: TimeInterval(modSec))
          let containsStrict = dataLength > 64_000_000 && protection.isStrictName(name)
          if now.timeIntervalSince(modified) >= cutoff, !containsStrict {
            stale.append(childPath)
            total.bytes += allocSize
            total.files += 1
            if total.newestModification == nil || modified > total.newestModification! {
              total.newestModification = modified
            }
            if accSec > 0 {
              let accessed = Date(timeIntervalSince1970: TimeInterval(accSec))
              if total.newestAccess == nil || accessed > total.newestAccess! {
                total.newestAccess = accessed
              }
            }
          } else {
            kept += 1
          }
        }
      }
    }
    return (stale, total, kept)
  }

  /// Claude names project folders after the path with slashes turned into dashes
  /// (`-Users-name-Developer-App`). Show the part after the home folder.
  static func claudeProjectName(_ path: String) -> String {
    let name = (path as NSString).lastPathComponent
    let home = NSHomeDirectory().replacingOccurrences(of: "/", with: "-")
    if name == home { return "home folder" }
    if name.hasPrefix(home + "-") {
      return String(name.dropFirst(home.count + 1))
    }
    return name
  }
}
