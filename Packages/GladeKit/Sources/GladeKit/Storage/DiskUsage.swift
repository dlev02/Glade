import Foundation

/// One place on the disk and the space it takes, with the biggest things inside it.
public struct UsageNode: Codable, Sendable, Identifiable, Hashable {
  /// The path, or a fixed key for something that has none (macOS's own volumes).
  public var id: String
  public var title: String
  public var path: String?
  public var bytes: Int64
  /// The biggest things inside, largest first. Small ones are left out, so these can
  /// add up to less than `bytes`.
  public var children: [UsageNode]

  public init(id: String, title: String, path: String? = nil, bytes: Int64, children: [UsageNode] = []) {
    self.id = id
    self.title = title
    self.path = path
    self.bytes = bytes
    self.children = children
  }

  /// Space inside that isn't in any of the listed children.
  public var unlistedBytes: Int64 { max(0, bytes - children.reduce(0) { $0 + $1.bytes }) }
}

/// Where the disk's space has gone, folder by folder: the answer to "what is
/// everything else?". Built from names and sizes only; protected folders are stepped
/// around and never measured, so their space is part of `unmeasuredBytes`.
public struct DiskUsage: Codable, Sendable {
  public var measured: Date
  public var seconds: Double
  public var volume: VolumeInfo
  /// The top-level places, largest first.
  public var areas: [UsageNode]
  /// Space in use that no area accounts for: protected folders, folders this account
  /// can't read, and snapshots macOS keeps.
  public var unmeasuredBytes: Int64
  /// How many protected folders and files were stepped around.
  public var protectedSkipped: Int
  /// How many folders couldn't be opened.
  public var unreadable: Int

  public init(
    measured: Date, seconds: Double, volume: VolumeInfo, areas: [UsageNode], unmeasuredBytes: Int64,
    protectedSkipped: Int, unreadable: Int
  ) {
    self.measured = measured
    self.seconds = seconds
    self.volume = volume
    self.areas = areas
    self.unmeasuredBytes = unmeasuredBytes
    self.protectedSkipped = protectedSkipped
    self.unreadable = unreadable
  }

  public var measuredBytes: Int64 { areas.reduce(0) { $0 + $1.bytes } }

  /// For each folder that holds something the scan found, how much of it the scan
  /// lists, with nested findings counted once. Keyed by path.
  public func clearable(in scan: ScanResult) -> [String: Int64] {
    var totals: [String: Int64] = [:]
    for finding in scan.findings where finding.within == nil {
      guard let first = finding.paths.first else { continue }
      var path = Protection.clean(first)
      while path.count > 1 {
        totals[path, default: 0] += finding.bytes
        path = (path as NSString).deletingLastPathComponent
      }
    }
    return totals
  }
}

public struct UsageProgress: Sendable {
  public var finished: Int
  public var total: Int
  /// The area that was just measured.
  public var area: UsageNode?
}

/// Measures the whole disk the home folder is on, a few areas at a time.
public enum DiskUsageMeter {
  /// Where macOS keeps everything that isn't the sealed system: the folders at its
  /// top are what `/Applications`, `/Library`, `/Users` and the rest really are.
  static let dataRoot = "/System/Volumes/Data"

  /// Children smaller than this aren't listed on their own.
  static let minimumChildBytes: Int64 = 50_000_000
  static let maximumChildren = 15
  /// Top-level places smaller than this are gathered into one line.
  static let minimumAreaBytes: Int64 = 100_000_000

  struct Root: Sendable {
    var path: String
    var title: String
    /// How many levels of folders to keep sizes for.
    var depth: Int
  }

  public static func measure(
    config: GladeConfig = ConfigStore.load(),
    home: String = NSHomeDirectory(),
    cancel: CancelFlag = CancelFlag(),
    progress: @escaping @Sendable (UsageProgress) -> Void = { _ in }
  ) async -> DiskUsage? {
    let started = Date()
    let protection = Protection(config: config, home: home)
    let roots = roots(home: Protection.clean(home))
    Log.info(.scan, "Disk usage started: \(roots.count) areas")

    let concurrency = min(12, max(6, ProcessInfo.processInfo.activeProcessorCount))
    let limiter = Limiter(concurrency)
    var areas: [UsageNode] = []
    var skipped = 0, unreadable = 0
    await withTaskGroup(of: Walked?.self) { group in
      for root in roots {
        if root.path == Protection.clean(home), root.depth >= 2 {
          // Fan out the home folder’s immediate children concurrently so a 400+ GB
          // home directory doesn’t bottleneck the entire disk-usage walk on one core.
          group.addTask {
            await walkHomeConcurrently(root, protection: protection, limiter: limiter, cancel: cancel)
          }
        } else {
          group.addTask {
            await limiter.acquire()
            let walked = await Task.detached(priority: .utility) {
              walk(root, protection: protection) { cancel.isCancelled }
            }.value
            await limiter.release()
            return walked
          }
        }
      }
      var finished = 0
      for await walked in group {
        finished += 1
        guard let walked else {
          progress(UsageProgress(finished: finished, total: roots.count + 1, area: nil))
          continue
        }
        skipped += walked.skipped
        unreadable += walked.unreadable
        if walked.node.bytes > 0 { areas.append(walked.node) }
        progress(UsageProgress(finished: finished, total: roots.count + 1, area: walked.node.bytes > 0 ? walked.node : nil))
      }
    }
    guard !cancel.isCancelled else {
      Log.info(.scan, "Disk usage stopped before it finished")
      return nil
    }
    for node in await systemVolumes(home: home) {
      areas.append(node)
      progress(UsageProgress(finished: roots.count, total: roots.count + 1, area: node))
    }
    // Folders too small to matter on their own are shown as one line.
    let small = areas.filter { $0.bytes < minimumAreaBytes }
    if small.count > 1 {
      areas.removeAll { $0.bytes < minimumAreaBytes }
      areas.append(UsageNode(id: "small", title: "Smaller System Folders", bytes: small.reduce(0) { $0 + $1.bytes }))
    }
    areas.sort { $0.bytes > $1.bytes }

    let volume = VolumeInfo.current(path: home)
    let measured = areas.reduce(0) { $0 + $1.bytes }
    let usage = DiskUsage(
      measured: Date(), seconds: Date().timeIntervalSince(started), volume: volume, areas: areas,
      unmeasuredBytes: max(0, volume.usedBytes - measured), protectedSkipped: skipped, unreadable: unreadable
    )
    Log.info(.scan, "Disk usage finished: \(areas.count) areas, \(Format.bytes(measured)) measured, \(Format.bytes(usage.unmeasuredBytes)) not, \(skipped) protected and \(unreadable) unreadable places left out, \(String(format: "%.1f", usage.seconds))s")
    progress(UsageProgress(finished: roots.count + 1, total: roots.count + 1, area: nil))
    return usage
  }

  public static func save(_ usage: DiskUsage) {
    do {
      try JSONFiles.write(usage, to: GladePaths.diskUsage)
    } catch {
      Log.error(.scan, "Couldn’t save disk usage: \(error)")
    }
  }

  public static func loadLast() -> DiskUsage? {
    JSONFiles.read(DiskUsage.self, from: GladePaths.diskUsage)
  }

  // MARK: Areas

  /// The places to measure: the home folder, then everything else at the top of the
  /// disk, each by the path the rest of Glade (and the safety policy) knows it by.
  static func roots(home: String) -> [Root] {
    var roots = [Root(path: home, title: "Home Folder", depth: 3)]
    let names = (try? FileManager.default.contentsOfDirectory(atPath: dataRoot)) ?? []
    guard !names.isEmpty else {
      // No separate data volume to list: the usual places.
      return roots + ["/Applications", "/Library", "/private", "/opt", "/usr/local", "/Users/Shared"]
        .filter(FileFacts.isDirectory).map { Root(path: $0, title: title(for: $0), depth: depth(for: $0)) }
    }
    for name in names.sorted() {
      switch name {
      case "Volumes", "home", ".vol":
        // Other disks and network homes.
        continue
      case "Users":
        // Other accounts, each by its usual path so the safety rules apply as written.
        for user in ((try? FileManager.default.contentsOfDirectory(atPath: "/Users")) ?? []).sorted() {
          let path = "/Users/" + user
          guard path != home, !user.hasPrefix("."), FileFacts.isDirectory(path) else { continue }
          roots.append(Root(path: path, title: user == "Shared" ? "Shared" : "Account: \(user)", depth: 1))
        }
      default:
        let path = canonical(name)
        // Never the home folder by its other name, which the safety rules don't cover.
        guard !path.hasPrefix(dataRoot + "/Users") else { continue }
        roots.append(Root(path: path, title: title(for: path), depth: depth(for: path)))
      }
    }
    return roots
  }

  /// `/Applications` for the data volume's `Applications` when they are the same
  /// folder, otherwise its path on the data volume.
  static func canonical(_ name: String) -> String {
    let direct = "/" + name, onData = dataRoot + "/" + name
    var a = stat(), b = stat()
    if lstat(direct, &a) == 0, lstat(onData, &b) == 0, a.st_dev == b.st_dev, a.st_ino == b.st_ino { return direct }
    return onData
  }

  static func title(for path: String) -> String {
    switch path {
    case "/Applications": "Applications"
    case "/Library": "Library (Shared by All Accounts)"
    case "/private": "System Data"
    case "/opt", "/usr", dataRoot + "/opt", dataRoot + "/usr": "Command-Line Tools (\((path as NSString).lastPathComponent))"
    case dataRoot + "/System": "macOS Downloads & Assets"
    default: (path as NSString).lastPathComponent
    }
  }

  static func depth(for path: String) -> Int {
    switch path {
    case "/Applications": 1
    case "/Library", "/private", dataRoot + "/System": 3
    default: 2
    }
  }

  // MARK: Walking

  struct Walked: Sendable {
    var node: UsageNode
    var skipped: Int
    var unreadable: Int
  }

  private final class Node {
    var name: String
    var path: String
    var own: Int64 = 0
    var children: [Node] = []

    init(name: String, path: String) {
      self.name = name
      self.path = path
    }
  }

  /// Walks a directory by fanning out its immediate subdirectories concurrently (and
  /// recursing one more concurrent fan-out into `~/Library` and `~/Developer`), cutting
  /// whole-disk measurement time 3–5x on multi-core Apple Silicon SSDs.
  static func walkHomeConcurrently(
    _ root: Root, protection: Protection, limiter: Limiter, cancel: CancelFlag, fanOutNested: Bool = true
  ) async -> Walked? {
    guard protection.canScan(root.path) else { return nil }
    var rootStat = stat()
    guard lstat(root.path, &rootStat) == 0 else { return nil }
    let rootDev = rootStat.st_dev
    let entries = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    var ownBytes: Int64 = 0
    var skipped = 0
    var subRoots: [Root] = []
    for name in entries {
      if cancel.isCancelled { return nil }
      let full = root.path + "/" + name
      var info = stat()
      guard lstat(full, &info) == 0 else { continue }
      if info.st_dev != rootDev { continue }
      if info.st_flags & UInt32(SF_DATALESS) != 0 { continue }
      if protection.isProtectedName(name) || !protection.canScan(full) {
        skipped += 1
        continue
      }
      if (info.st_mode & S_IFMT) == S_IFDIR {
        subRoots.append(Root(path: full, title: name, depth: max(0, root.depth - 1)))
      } else {
        ownBytes += Int64(info.st_blocks) * 512
      }
    }
    var childNodes: [UsageNode] = []
    var unreadable = 0
    await withTaskGroup(of: Walked?.self) { group in
      for sub in subRoots {
        let shouldNest = fanOutNested && sub.depth >= 2 && (sub.title == "Library" || sub.title == "Developer")
        group.addTask {
          if shouldNest {
            return await walkHomeConcurrently(sub, protection: protection, limiter: limiter, cancel: cancel, fanOutNested: false)
          }
          await limiter.acquire()
          let walked = await Task.detached(priority: .utility) {
            walk(sub, protection: protection) { cancel.isCancelled }
          }.value
          await limiter.release()
          return walked
        }
      }
      for await walked in group {
        guard let walked else { continue }
        skipped += walked.skipped
        unreadable += walked.unreadable
        if walked.node.bytes > 0 { childNodes.append(walked.node) }
      }
    }
    guard !cancel.isCancelled else { return nil }
    let total = ownBytes + childNodes.reduce(0) { $0 + $1.bytes }
    let listed = childNodes.filter { $0.bytes >= minimumChildBytes }
      .sorted { $0.bytes > $1.bytes }
      .prefix(maximumChildren)
    let node = UsageNode(id: root.path, title: root.title, path: root.path, bytes: total, children: Array(listed))
    return Walked(node: node, skipped: skipped, unreadable: unreadable)
  }

  /// Adds up one area using `getattrlistbulk`, keeping sizes for its folders down to
  /// `root.depth`. Protected folders are never entered: by path while a rule could
  /// still apply beneath, and by name everywhere. Never follows symlinks or crosses disks.
  static func walk(_ root: Root, protection: Protection, isCancelled: () -> Bool) -> Walked? {
    guard protection.canScan(root.path) else { return nil }
    var rootStat = stat()
    guard lstat(root.path, &rootStat) == 0 else { return nil }
    guard (rootStat.st_mode & S_IFMT) == S_IFDIR else { return nil }
    let rootDev = rootStat.st_dev
    let top = Node(name: (root.path as NSString).lastPathComponent, path: root.path)
    top.own = Int64(rootStat.st_blocks) * 512

    var skipped = 0, unreadable = 0, counter = 0
    var links = Set<FileIdentity>()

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
      attrgroup_t(ATTR_CMN_FLAGS) |
      attrgroup_t(ATTR_CMN_FILEID)
    attrs.fileattr =
      attrgroup_t(ATTR_FILE_LINKCOUNT) |
      attrgroup_t(ATTR_FILE_ALLOCSIZE)

    struct Frame {
      var path: String
      var level: Int
      var owner: Node
      var isClear: Bool
    }

    let rootClear = protection.zoneBeneath(root.path) == nil
    var work: [Frame] = [Frame(path: root.path, level: 0, owner: top, isClear: rootClear)]

    while let frame = work.popLast() {
      counter += 1
      if counter & 0x3FF == 0, isCancelled() { return nil }
      let fd = open(frame.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if fd < 0 {
        unreadable += 1
        continue
      }
      defer { close(fd) }
      // `getattrlistbulk` reports the parent’s device for a mount-point entry, so
      // confirm the opened directory lives on the same volume (`FTS_XDEV`).
      var dirStat = stat()
      guard fstat(fd, &dirStat) == 0, dirStat.st_dev == rootDev else { continue }

      let childLevel = frame.level + 1
      let prefix = frame.path == "/" ? "/" : frame.path + "/"

      while true {
        let count = Int(getattrlistbulk(fd, &attrs, buffer, bufferSize, 0))
        if count == 0 { break }
        if count < 0 {
          unreadable += 1
          break
        }
        var entryPtr = buffer
        for _ in 0..<count {
          counter += 1
          if counter & 0xFFF == 0, isCancelled() { return nil }
          let entryLength = Int(entryPtr.loadUnaligned(as: UInt32.self))
          guard entryLength >= 4 else { break }
          var cursor = entryPtr + 4
          let returned = cursor.loadUnaligned(as: attribute_set_t.self)
          cursor += MemoryLayout<attribute_set_t>.size

          var nameCString: UnsafePointer<CChar>?
          var dev: dev_t = rootDev
          var objType: UInt32 = 0
          var flags: UInt32 = 0
          var fileID: UInt64 = 0
          var linkCount: UInt32 = 1
          var allocSize: Int64 = 0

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

          entryPtr += entryLength

          guard dev == rootDev else { continue }

          if objType == UInt32(VDIR.rawValue) {
            // Listing a cloud folder that isn't on this Mac would fetch it.
            if flags & UInt32(SF_DATALESS) != 0 { continue }
            guard let nameCString else { continue }
            let name = String(cString: nameCString)
            if protection.isProtectedName(name) {
              skipped += 1
              continue
            }
            let childPath = prefix + name
            var childClear = frame.isClear
            if !childClear {
              if !protection.canScan(childPath) {
                skipped += 1
                continue
              }
              childClear = protection.zoneBeneath(childPath) == nil
            }
            let childOwner: Node
            if childLevel <= root.depth {
              let childNode = Node(name: name, path: childPath)
              frame.owner.children.append(childNode)
              childOwner = childNode
            } else {
              childOwner = frame.owner
            }
            work.append(Frame(path: childPath, level: childLevel, owner: childOwner, isClear: childClear))
          } else {
            if linkCount > 1, !links.insert(FileIdentity(device: dev, inode: fileID)).inserted {
              continue
            }
            if allocSize > 1_000_000, let nameCString, protection.isProtectedName(String(cString: nameCString)) {
              skipped += 1
              continue
            }
            frame.owner.own += allocSize
          }
        }
      }
    }

    var node = usageNode(top)
    node.title = root.title
    return Walked(node: node, skipped: skipped, unreadable: unreadable)
  }

  private static func usageNode(_ node: Node) -> UsageNode {
    let children = node.children.map(usageNode)
    let total = node.own + children.reduce(0) { $0 + $1.bytes }
    let listed = children.filter { $0.bytes >= minimumChildBytes }.sorted { $0.bytes > $1.bytes }.prefix(maximumChildren)
    return UsageNode(id: node.path, title: displayName(node), path: node.path, bytes: total, children: Array(listed))
  }

  /// A folder's name as a person knows it: an app's name for its container, and
  /// plain words for the downloads macOS files under its own long names.
  private static func displayName(_ node: Node) -> String {
    let parent = ((node.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
    if parent == "Containers" || parent == "Application Scripts", let app = AppNames.name(forBundleID: node.name) {
      return app
    }
    let assetPrefix = "com_apple_MobileAsset_"
    if node.name.hasPrefix(assetPrefix) {
      let name = String(node.name.dropFirst(assetPrefix.count))
      if let known = assetNames[name] { return known }
      if name.hasSuffix("SimulatorRuntime") { return "\(name.dropLast("SimulatorRuntime".count)) Simulator Systems" }
      return name.replacingOccurrences(of: "UAF_", with: "").replacingOccurrences(of: "_", with: " ")
    }
    return node.name
  }

  private static let assetNames = [
    "iOSSimulatorRuntime": "iOS Simulator Systems",
    "xrOSSimulatorRuntime": "visionOS Simulator Systems",
    "appleTVOSSimulatorRuntime": "tvOS Simulator Systems",
    "watchOSSimulatorRuntime": "watchOS Simulator Systems",
    "MetalToolchain": "Metal Toolchain",
    "AppleDeveloperDocumentation": "Developer Documentation",
    "MacSoftwareUpdate": "macOS Update",
  ]

  // MARK: macOS's own volumes

  /// The sealed system, its start-up and recovery volumes, and the swap files, which
  /// share the disk but aren't folders anyone can walk. Sizes come from `diskutil`.
  static func systemVolumes(home: String) async -> [UsageNode] {
    var info = statfs()
    guard statfs(home, &info) == 0 else { return [] }
    let device = withUnsafePointer(to: &info.f_mntfromname) {
      String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
    }.replacingOccurrences(of: "/dev/", with: "")
    guard let result = try? await Shell.run("diskutil", ["apfs", "list", "-plist"], timeout: 20), result.succeeded,
          let plist = try? PropertyListSerialization.propertyList(from: Data(result.stdout.utf8), format: nil) as? [String: Any],
          let containers = plist["Containers"] as? [[String: Any]] else {
      Log.warning(.scan, "Disk usage: couldn’t list the disk’s volumes, so macOS itself isn’t sized")
      return []
    }
    for container in containers {
      guard let volumes = container["Volumes"] as? [[String: Any]],
            volumes.contains(where: { $0["DeviceIdentifier"] as? String == device }) else { continue }
      var system: [UsageNode] = []
      var swap: Int64 = 0
      for volume in volumes {
        let roles = volume["Roles"] as? [String] ?? []
        let used = (volume["CapacityInUse"] as? NSNumber)?.int64Value ?? 0
        let identifier = volume["DeviceIdentifier"] as? String ?? UUID().uuidString
        if roles.contains("VM") {
          swap += used
        } else if !roles.contains("Data"), identifier != device, used > 0 {
          let title = roles.contains("System") ? "System" : (volume["Name"] as? String ?? identifier)
          system.append(UsageNode(id: "volume:" + identifier, title: title, bytes: used))
        }
      }
      var nodes: [UsageNode] = []
      if !system.isEmpty {
        system.sort { $0.bytes > $1.bytes }
        nodes.append(UsageNode(id: "volume:macos", title: "macOS", bytes: system.reduce(0) { $0 + $1.bytes }, children: system))
      }
      if swap > 0 {
        nodes.append(UsageNode(id: "volume:swap", title: "Memory Swap", bytes: swap))
      }
      return nodes
    }
    return []
  }
}
