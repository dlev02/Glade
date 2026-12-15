import Foundation

/// The folders a walk through the person’s own files steps around: everything another
/// scanner owns, everything protected, and everything an app manages as a unit.
struct PersonalWalk: Sendable {
  let home: String
  let protection: Protection

  /// Folders an app or tool manages as one unit. They’re never entered or reported.
  static let packageExtensions: Set<String> = [
    "app", "appex", "bundle", "framework", "plugin", "kext", "xpc", "prefpane", "qlgenerator",
    "mdimporter", "saver", "component", "vst", "vst3", "aaxplugin", "wdgt", "xcarchive", "xcodeproj",
    "xcworkspace", "playground", "xcassets", "dsym", "docarchive", "mlmodelc", "mlpackage", "scnassets",
    "rcproject", "nib", "storyboardc", "photoslibrary", "photolibrary", "aplibrary", "musiclibrary",
    "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band", "lrdata", "lrlibrary", "pages", "numbers",
    "key", "rtfd", "sketch", "dtbase2", "sparsebundle", "pkg", "mpkg", "download", "localized-library",
    "theater", "dvdmedia", "pvm", "vmwarevm", "utm", "vbox", "cleanshotvideo", "screenflow", "cmproj",
    "dtbase", "graffle", "scriv", "nosync",
  ]

  /// Dependency and build folders, never entered wherever they appear.
  static let alwaysPruned: Set<String> = [
    "node_modules", "DerivedData", "Pods", "Carthage", "bower_components", "__pycache__",
    "site-packages", "jspm_packages", "elm-stuff", "_build", "deps", "zig-cache", "zig-out",
  ]

  /// Folder names that are build output only when a project file sits beside them.
  static let projectOutputs: [String: [String]] = [
    "build": ["build.gradle", "build.gradle.kts", "CMakeLists.txt", "package.json", "Package.swift",
              "setup.py", "pyproject.toml", "Makefile", "meson.build", "pubspec.yaml", "build.xml"],
    "Build": ["Products", "Intermediates.noindex"],
    "target": ["Cargo.toml", "pom.xml", "build.sbt", "project.clj"],
    "dist": ["package.json", "pyproject.toml", "setup.py"],
    "out": ["package.json", "build.gradle", "build.gradle.kts"],
    "vendor": ["composer.json", "go.mod", "Gemfile"],
    "obj": ["Directory.Build.props", "global.json"],
  ]

  /// Folders inside the personal areas that a media app manages. Removing a file
  /// inside breaks that app’s library.
  static let managedMediaFolders = [
    "Music/Music", "Music/iTunes", "Music/Audio Music Apps", "Music/GarageBand", "Movies/TV",
    "Movies/Final Cut Backups.localized", "Movies/Motion Templates.localized", "Pictures/Photo Booth Library",
  ]

  /// Whether to step around a folder met during the walk. `depth` is the walk’s own.
  func shouldPrune(_ entry: WalkEntry) -> Bool {
    shouldPrune(name: entry.name, path: entry.path, depth: entry.depth, isDataless: entry.isDataless, isClear: false)
  }

  /// Whether to step around a folder met during a bulk walk. When `isClear` is true,
  /// no protected path prefix lies beneath this directory, so only name rules apply.
  func shouldPrune(name: String, path: String, depth: Int, isDataless: Bool, isClear: Bool) -> Bool {
    if depth == 0 { return false }
    // Listing a cloud folder that isn’t on this Mac would fetch it.
    if isDataless { return true }
    if name.hasPrefix(".") { return true }
    if protection.isProtectedName(name) { return true }
    if PersonalWalk.alwaysPruned.contains(name) { return true }
    let ext = (name as NSString).pathExtension.lowercased()
    if !ext.isEmpty, PersonalWalk.packageExtensions.contains(ext) { return true }
    // Bare repositories ("Project.git", or any folder holding HEAD, objects and refs)
    // are commit history, protected like a .git folder.
    if name.lowercased().hasSuffix(".git") { return true }
    if name == "objects" || name == "refs" {
      let parent = (path as NSString).deletingLastPathComponent
      if PersonalWalk.exists("\(parent)/HEAD") { return true }
    }
    if let markers = PersonalWalk.projectOutputs[name] {
      let parent = (path as NSString).deletingLastPathComponent
      let base = name == "Build" ? path : parent
      for marker in markers where PersonalWalk.exists("\(base)/\(marker)") { return true }
    }
    if PersonalWalk.exists("\(path)/pyvenv.cfg") { return true }
    if path.hasPrefix(home + "/") {
      let relative = String(path.dropFirst(home.count + 1))
      if !relative.contains("/") {
        // Directly in the home folder: Library and Applications belong to other scanners.
        if name == "Library" || name == "Applications" { return true }
      }
      if PersonalWalk.managedMediaFolders.contains(relative) { return true }
    }
    return isClear ? false : !protection.canScan(path)
  }

  /// Whether a file that passed the size test may be reported.
  func allowsFile(_ entry: WalkEntry) -> Bool {
    allowsFile(name: entry.name, path: entry.path, isDataless: entry.isDataless, isSymlink: entry.isSymlink, isClear: false)
  }

  /// Whether a file met during a bulk walk may be reported.
  func allowsFile(name: String, path: String, isDataless: Bool, isSymlink: Bool, isClear: Bool) -> Bool {
    if isDataless || isSymlink { return false }
    if name.hasPrefix(".") || protection.isProtectedName(name) { return false }
    return isClear ? true : protection.canScan(path)
  }

  static func exists(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0
  }

  /// A plain word for what a file is, judged from its extension.
  static func kind(of path: String) -> String {
    let lower = path.lowercased()
    if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tar.xz") || lower.hasSuffix(".tar.zst") { return "archive" }
    switch (lower as NSString).pathExtension {
    case "mov", "mp4", "m4v", "mkv", "avi", "webm", "wmv", "flv", "mpg", "mpeg", "mts", "m2ts", "mxf", "braw", "r3d", "insv", "360":
      return "video"
    case "dmg", "iso", "img", "sparseimage", "toast", "cdr":
      return "disk image"
    case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst", "xip", "lz4":
      return "archive"
    case "vdi", "vhd", "vhdx", "hdd", "qcow", "raw", "vmem", "nvram":
      return "virtual disk"
    case "gguf", "ggml", "safetensors", "ckpt", "pt", "pth", "onnx", "mlmodel", "h5", "tflite", "mlx", "npz":
      return "model weights"
    case "wav", "aif", "aiff", "flac", "mp3", "m4a", "caf", "alac", "w64":
      return "audio"
    case "pkg", "mpkg", "ipa", "apk", "aab", "msi", "exe":
      return "installer"
    case "psd", "psb", "tif", "tiff", "dng", "cr2", "cr3", "nef", "arw", "heic", "exr":
      return "image"
    case "sqlite", "sqlite3", "db", "realm":
      return "database"
    case "log", "csv", "json", "jsonl", "parquet", "txt":
      return "data"
    case "pdf":
      return "document"
    default:
      return "file"
    }
  }
}

/// Big files anywhere in the home folder, outside Library and the places other
/// scanners cover.
public struct LargeFileScanner: StorageScanner {
  public let id = "large-files"
  public let title = "Large files"

  /// Files at least this big are always listed.
  static let largeBytes: Int64 = 500_000_000
  /// Files at least this big are listed when nothing has touched them for a while.
  static let staleBytes: Int64 = 100_000_000
  static let staleDays = 180
  static let maximumFindings = 200

  public init() {}

  struct Candidate: Sendable {
    var path: String
    var allocated: Int64
    var modified: Date
    var accessed: Date
    var created: Date
  }

  private struct RawCandidate: Sendable {
    var candidate: Candidate
    var identity: FileIdentity
    var linkCount: UInt32
  }

  public func scan(_ context: ScanContext) async -> [Finding] {
    guard context.protection.canScan(context.home) else { return [] }
    let started = Date()
    let collected = await Self.collectConcurrently(context)
    guard !context.cancel.isCancelled else { return [] }

    let cancel = context.cancel
    let candidates = await forEachConcurrently(collected, limit: 8) { candidate in
      let spotlight = await Task.detached(priority: .utility) {
        cancel.isCancelled ? nil : Spotlight.lastUsed(candidate.path)
      }.value
      return (candidate, spotlight)
    }
    guard !context.cancel.isCancelled else { return [] }

    var findings: [Finding] = []
    for (candidate, spotlight) in candidates {
      let touched = [candidate.modified, candidate.accessed, spotlight].compactMap { $0 }.max() ?? candidate.modified
      let idle = context.days(since: touched) ?? 0
      guard candidate.allocated >= Self.largeBytes || idle >= Self.staleDays else { continue }
      findings.append(make(candidate, spotlight: spotlight, touched: touched, context: context))
    }
    findings.sort { $0.bytes > $1.bytes }
    if findings.count > Self.maximumFindings { findings.removeLast(findings.count - Self.maximumFindings) }
    Log.info(.scan, "Large files: \(findings.count) of \(candidates.count) candidates in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
    return findings
  }

  /// Concurrent top-level `getattrlistbulk` pass over the home folder, preserving
  /// `PersonalWalk` pruning, `isClear`, `SF_DATALESS`, same-device and hard-link checks.
  static func collectConcurrently(_ context: ScanContext) async -> [Candidate] {
    let rules = PersonalWalk(home: context.home, protection: context.protection)
    let cancel = context.cancel
    var homeStat = stat()
    guard lstat(context.home, &homeStat) == 0, (homeStat.st_mode & S_IFMT) == S_IFDIR else { return [] }
    let rootDev = homeStat.st_dev
    let homeClear = context.protection.zoneBeneath(context.home) == nil

    let top = await context.background {
      Self.readTopLevel(home: context.home, rootDev: rootDev, homeClear: homeClear, rules: rules, cancel: cancel)
    }
    guard !cancel.isCancelled else { return [] }

    let batches = await forEachConcurrently(top.directories, limit: 8) { dir in
      await Task.detached(priority: .utility) {
        Self.bulkWalkSubtree(
          startPath: dir.path, startDepth: dir.depth, startClear: dir.isClear,
          rootDev: rootDev, rules: rules, cancel: cancel
        )
      }.value
    }

    var links = Set<FileIdentity>()
    var found: [Candidate] = []
    for raw in top.candidates + batches.flatMap({ $0 }) {
      if raw.linkCount > 1, !links.insert(raw.identity).inserted { continue }
      found.append(raw.candidate)
    }
    return found
  }

  /// Synchronous pass over the home folder, keeping only files over the smaller threshold.
  static func collect(_ context: ScanContext) -> [Candidate] {
    let rules = PersonalWalk(home: context.home, protection: context.protection)
    var homeStat = stat()
    guard lstat(context.home, &homeStat) == 0, (homeStat.st_mode & S_IFMT) == S_IFDIR else { return [] }
    let homeClear = context.protection.zoneBeneath(context.home) == nil
    let raw = bulkWalkSubtree(
      startPath: context.home, startDepth: 0, startClear: homeClear,
      rootDev: homeStat.st_dev, rules: rules, cancel: context.cancel
    )
    return raw.map(\.candidate)
  }

  private struct SubtreeStart: Sendable {
    var path: String
    var depth: Int
    var isClear: Bool
  }

  private static func bulkAttrList() -> attrlist {
    var attrs = attrlist()
    attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    attrs.commonattr =
      attrgroup_t(ATTR_CMN_RETURNED_ATTRS) |
      attrgroup_t(ATTR_CMN_NAME) |
      attrgroup_t(ATTR_CMN_DEVID) |
      attrgroup_t(ATTR_CMN_OBJTYPE) |
      attrgroup_t(ATTR_CMN_CRTIME) |
      attrgroup_t(ATTR_CMN_MODTIME) |
      attrgroup_t(ATTR_CMN_ACCTIME) |
      attrgroup_t(ATTR_CMN_FLAGS) |
      attrgroup_t(ATTR_CMN_FILEID)
    attrs.fileattr =
      attrgroup_t(ATTR_FILE_LINKCOUNT) |
      attrgroup_t(ATTR_FILE_ALLOCSIZE)
    return attrs
  }

  /// Reads the immediate entries of the home folder via `getattrlistbulk` so its
  /// top-level subdirectories can fan out concurrently.
  private static func readTopLevel(
    home: String, rootDev: dev_t, homeClear: Bool, rules: PersonalWalk, cancel: CancelFlag
  ) -> (directories: [SubtreeStart], candidates: [RawCandidate]) {
    let fd = open(home, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return ([], []) }
    defer { close(fd) }
    var dirStat = stat()
    guard fstat(fd, &dirStat) == 0, dirStat.st_dev == rootDev else { return ([], []) }

    let bufferSize = 64 * 1024
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    defer { buffer.deallocate() }
    var attrs = bulkAttrList()
    let prefix = home == "/" ? "/" : home + "/"

    var directories: [SubtreeStart] = []
    var candidates: [RawCandidate] = []
    while !cancel.isCancelled {
      let count = Int(getattrlistbulk(fd, &attrs, buffer, bufferSize, 0))
      if count <= 0 { break }
      var entryPtr = buffer
      for _ in 0..<count {
        let entryLength = Int(entryPtr.loadUnaligned(as: UInt32.self))
        guard entryLength >= 4 else { break }
        let entry = decodeEntry(entryPtr, defaultDevice: rootDev)
        entryPtr += entryLength
        guard entry.dev == rootDev else { continue }
        let isDataless = entry.flags & UInt32(SF_DATALESS) != 0
        if entry.objType == UInt32(VDIR.rawValue) {
          guard !isDataless, let nameCString = entry.name else { continue }
          let name = String(cString: nameCString)
          let childPath = prefix + name
          if rules.shouldPrune(name: name, path: childPath, depth: 1, isDataless: false, isClear: homeClear) {
            continue
          }
          let childClear = homeClear ? true : (rules.protection.zoneBeneath(childPath) == nil)
          directories.append(SubtreeStart(path: childPath, depth: 1, isClear: childClear))
        } else {
          guard entry.allocSize >= staleBytes, !isDataless, let nameCString = entry.name else { continue }
          let name = String(cString: nameCString)
          let childPath = prefix + name
          let isSymlink = entry.objType == UInt32(VLNK.rawValue)
          guard rules.allowsFile(name: name, path: childPath, isDataless: false, isSymlink: isSymlink, isClear: homeClear) else {
            continue
          }
          candidates.append(RawCandidate(
            candidate: Candidate(
              path: childPath, allocated: entry.allocSize,
              modified: Date(timeIntervalSince1970: TimeInterval(entry.modSec)),
              accessed: Date(timeIntervalSince1970: TimeInterval(entry.accSec)),
              created: Date(timeIntervalSince1970: TimeInterval(entry.crSec))
            ),
            identity: FileIdentity(device: entry.dev, inode: entry.fileID),
            linkCount: entry.linkCount
          ))
        }
      }
    }
    return (directories, candidates)
  }

  /// Iterative `getattrlistbulk` walk of one subtree, matching `PersonalWalk` rules.
  private static func bulkWalkSubtree(
    startPath: String, startDepth: Int, startClear: Bool, rootDev: dev_t, rules: PersonalWalk, cancel: CancelFlag
  ) -> [RawCandidate] {
    let bufferSize = 64 * 1024
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    defer { buffer.deallocate() }
    var attrs = bulkAttrList()

    var stack: [SubtreeStart] = [SubtreeStart(path: startPath, depth: startDepth, isClear: startClear)]
    var found: [RawCandidate] = []
    var links = Set<FileIdentity>()
    var counter = 0

    while let frame = stack.popLast() {
      counter += 1
      if counter & 0x3FF == 0, cancel.isCancelled { return found }
      let fd = open(frame.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard fd >= 0 else { continue }
      defer { close(fd) }
      // Confirm the opened directory lives on the same volume (`FTS_XDEV`).
      var dirStat = stat()
      guard fstat(fd, &dirStat) == 0, dirStat.st_dev == rootDev else { continue }

      let childDepth = frame.depth + 1
      let prefix = frame.path == "/" ? "/" : frame.path + "/"

      while true {
        let count = Int(getattrlistbulk(fd, &attrs, buffer, bufferSize, 0))
        if count <= 0 { break }
        var entryPtr = buffer
        for _ in 0..<count {
          counter += 1
          if counter & 0xFFF == 0, cancel.isCancelled { return found }
          let entryLength = Int(entryPtr.loadUnaligned(as: UInt32.self))
          guard entryLength >= 4 else { break }
          let entry = decodeEntry(entryPtr, defaultDevice: rootDev)
          entryPtr += entryLength
          guard entry.dev == rootDev else { continue }

          let isDataless = entry.flags & UInt32(SF_DATALESS) != 0
          if entry.objType == UInt32(VDIR.rawValue) {
            if isDataless { continue }
            guard let nameCString = entry.name else { continue }
            let name = String(cString: nameCString)
            let childPath = prefix + name
            if rules.shouldPrune(name: name, path: childPath, depth: childDepth, isDataless: false, isClear: frame.isClear) {
              continue
            }
            let childClear = frame.isClear ? true : (rules.protection.zoneBeneath(childPath) == nil)
            stack.append(SubtreeStart(path: childPath, depth: childDepth, isClear: childClear))
          } else {
            // Size first: most files are small, and this avoids decoding their names.
            guard entry.allocSize >= staleBytes, !isDataless, let nameCString = entry.name else { continue }
            let name = String(cString: nameCString)
            let childPath = prefix + name
            let isSymlink = entry.objType == UInt32(VLNK.rawValue)
            guard rules.allowsFile(name: name, path: childPath, isDataless: false, isSymlink: isSymlink, isClear: frame.isClear) else {
              continue
            }
            let identity = FileIdentity(device: entry.dev, inode: entry.fileID)
            if entry.linkCount > 1, !links.insert(identity).inserted { continue }
            found.append(RawCandidate(
              candidate: Candidate(
                path: childPath, allocated: entry.allocSize,
                modified: Date(timeIntervalSince1970: TimeInterval(entry.modSec)),
                accessed: Date(timeIntervalSince1970: TimeInterval(entry.accSec)),
                created: Date(timeIntervalSince1970: TimeInterval(entry.crSec))
              ),
              identity: identity,
              linkCount: entry.linkCount
            ))
          }
        }
      }
    }
    return found
  }

  private struct DecodedEntry {
    var name: UnsafePointer<CChar>?
    var dev: dev_t
    var objType: UInt32
    var crSec: Int
    var modSec: Int
    var accSec: Int
    var flags: UInt32
    var fileID: UInt64
    var linkCount: UInt32
    var allocSize: Int64
  }

  private static func decodeEntry(_ entryPtr: UnsafeMutableRawPointer, defaultDevice: dev_t) -> DecodedEntry {
    var cursor = entryPtr + 4
    let returned = cursor.loadUnaligned(as: attribute_set_t.self)
    cursor += MemoryLayout<attribute_set_t>.size

    var name: UnsafePointer<CChar>?
    var dev = defaultDevice
    var objType: UInt32 = 0
    var crSec: Int = 0
    var modSec: Int = 0
    var accSec: Int = 0
    var flags: UInt32 = 0
    var fileID: UInt64 = 0
    var linkCount: UInt32 = 1
    var allocSize: Int64 = 0

    if returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 {
      let ref = cursor.loadUnaligned(as: attrreference_t.self)
      name = UnsafePointer((cursor + Int(ref.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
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
    if returned.commonattr & attrgroup_t(ATTR_CMN_CRTIME) != 0 {
      crSec = cursor.loadUnaligned(as: timespec.self).tv_sec
      cursor += MemoryLayout<timespec>.size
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
      fileID = cursor.loadUnaligned(as: UInt64.self)
      cursor += MemoryLayout<UInt64>.size
    }
    if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 {
      linkCount = cursor.loadUnaligned(as: UInt32.self)
      cursor += MemoryLayout<UInt32>.size
    }
    if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
      allocSize = Int64(cursor.loadUnaligned(as: off_t.self))
      cursor += MemoryLayout<off_t>.size
    }

    return DecodedEntry(
      name: name, dev: dev, objType: objType, crSec: crSec, modSec: modSec, accSec: accSec,
      flags: flags, fileID: fileID, linkCount: linkCount, allocSize: allocSize
    )
  }

  private func make(_ candidate: Candidate, spotlight: Date?, touched: Date, context: ScanContext) -> Finding {
    let name = (candidate.path as NSString).lastPathComponent
    let kind = PersonalWalk.kind(of: candidate.path)
    var evidence = ["\(Format.bytes(candidate.allocated)) on disk.", "Kind: \(kind)."]
    if let spotlight {
      evidence.append("Last opened \(Format.age(spotlight, now: context.now)) (\(Self.day(spotlight))).")
    } else {
      evidence.append("No record of being opened; last read or changed \(Format.age(touched, now: context.now)) (\(Self.day(touched))).")
    }
    evidence.append("Created \(Self.day(candidate.created)); last modified \(Self.day(candidate.modified)).")
    let folder = context.tilde((candidate.path as NSString).deletingLastPathComponent)
    return Finding(
      id: Finding.makeID(rule: "large.file", path: candidate.path),
      ruleID: "large.file", category: .largeFiles, title: name,
      detail: "A large \(kind) in \(folder). Moving it to the Trash frees the space once the Trash is emptied; nothing recreates it.",
      paths: [candidate.path], bytes: candidate.allocated, fileCount: 1, lastUsed: touched,
      recovery: .permanent, risk: .personal, method: .trash, evidence: evidence,
      autoLevel: nil, idleDaysRequired: 0
    )
  }

  static func day(_ date: Date) -> String {
    date.formatted(.dateTime.year().month(.abbreviated).day())
  }
}

/// A file’s identity on disk. Hard links share one.
struct FileIdentity: Hashable, Sendable {
  var device: Int32
  var inode: UInt64
}
