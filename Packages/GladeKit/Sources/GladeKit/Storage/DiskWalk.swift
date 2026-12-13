import Foundation

/// The size of a file or folder as the disk counts it.
public struct Measure: Sendable, Equatable {
  /// Space actually allocated, with hard links counted once.
  public var bytes: Int64 = 0
  public var files: Int = 0
  public var newestModification: Date?
  public var newestAccess: Date?
  /// Entries that couldn’t be read (usually a missing permission).
  public var unreadable: Int = 0
  /// Something inside is a photo library, backup or similar that must not be split up.
  public var containsStrict: Bool = false
  public var cancelled: Bool = false

  public var lastUsed: Date? {
    switch (newestModification, newestAccess) {
    case (let a?, let b?): max(a, b)
    case (let a?, nil): a
    case (nil, let b?): b
    default: nil
    }
  }

  public static func + (lhs: Measure, rhs: Measure) -> Measure {
    var total = lhs
    total.bytes += rhs.bytes
    total.files += rhs.files
    total.unreadable += rhs.unreadable
    total.containsStrict = lhs.containsStrict || rhs.containsStrict
    total.cancelled = lhs.cancelled || rhs.cancelled
    total.newestModification = [lhs.newestModification, rhs.newestModification].compactMap { $0 }.max()
    total.newestAccess = [lhs.newestAccess, rhs.newestAccess].compactMap { $0 }.max()
    return total
  }
}

/// One file or folder met during a walk. Valid only inside the visit callback.
public struct WalkEntry {
  let entry: UnsafeMutablePointer<FTSENT>

  public var name: String {
    withUnsafePointer(to: &entry.pointee.fts_name) {
      String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
    }
  }

  public var path: String { String(cString: entry.pointee.fts_path) }
  /// 0 for the root, 1 for its children, and so on.
  public var depth: Int { Int(entry.pointee.fts_level) }
  public var isDirectory: Bool { Int32(entry.pointee.fts_info) == FTS_D }
  public var isSymlink: Bool {
    let info = Int32(entry.pointee.fts_info)
    return info == FTS_SL || info == FTS_SLNONE
  }

  private var status: stat { entry.pointee.fts_statp.pointee }

  /// Space allocated on disk.
  public var allocated: Int64 { Int64(status.st_blocks) * 512 }
  /// The logical length of the file.
  public var length: Int64 { Int64(status.st_size) }
  public var modified: Date { Date(timeIntervalSince1970: TimeInterval(status.st_mtimespec.tv_sec)) }
  public var accessed: Date { Date(timeIntervalSince1970: TimeInterval(status.st_atimespec.tv_sec)) }
  public var created: Date { Date(timeIntervalSince1970: TimeInterval(status.st_birthtimespec.tv_sec)) }
  public var linkCount: Int { Int(status.st_nlink) }
  public var inode: UInt64 { UInt64(status.st_ino) }
  public var device: Int32 { status.st_dev }
  /// A cloud file whose contents aren’t on this Mac. Reading it would download it.
  public var isDataless: Bool { status.st_flags & UInt32(SF_DATALESS) != 0 }
}

public enum WalkDecision {
  case proceed
  /// Don’t look inside this folder.
  case skip
  case stop
}

/// Walks folder trees without following links or crossing onto other disks.
public enum DiskWalk {
  /// Visits every entry under `roots`, parents before children.
  /// - Parameter unreadable: Called for anything that couldn’t be opened.
  public static func walk(
    _ roots: [String],
    unreadable: ((String) -> Void)? = nil,
    visit: (WalkEntry) -> WalkDecision
  ) {
    let existing = roots.filter { path in
      var info = stat()
      return lstat(path, &info) == 0
    }
    guard !existing.isEmpty else { return }
    var pointers: [UnsafeMutablePointer<CChar>?] = existing.map { strdup($0) }
    pointers.append(nil)
    defer { for pointer in pointers { free(pointer) } }
    guard let stream = fts_open(pointers, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
    defer { fts_close(stream) }

    while let entry = fts_read(stream) {
      switch Int32(entry.pointee.fts_info) {
      case FTS_D, FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
        switch visit(WalkEntry(entry: entry)) {
        case .proceed: break
        case .skip: fts_set(stream, entry, FTS_SKIP)
        case .stop: return
        }
      case FTS_DNR, FTS_ERR, FTS_NS:
        if let unreadable { unreadable(String(cString: entry.pointee.fts_path)) }
      default:
        break
      }
    }
  }

  /// Adds up the space used by files and folders using macOS `getattrlistbulk` so each
  /// directory reads hundreds of entries and their metadata in a single kernel call
  /// instead of one `lstat` per file. Never follows links or crosses onto other disks.
  /// - Parameters:
  ///   - protection: When given, folders that are protected are left out of the total
  ///     and libraries that can’t be split are flagged.
  ///   - isCancelled: Checked every few thousand entries.
  public static func measure(
    _ paths: [String],
    protection: Protection? = nil,
    isCancelled: () -> Bool = { false }
  ) -> Measure {
    var result = Measure()
    var hardLinks = Set<HardLink>()
    var newestModified: Int = 0
    var newestAccessed: Int = 0
    var counter = 0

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

    var stack: [(path: String, device: dev_t)] = []

    for root in paths {
      var info = stat()
      guard lstat(root, &info) == 0 else { continue }
      let mode = info.st_mode & S_IFMT
      if mode == S_IFDIR {
        result.bytes += Int64(info.st_blocks) * 512
        stack.append((root, info.st_dev))
      } else {
        if info.st_nlink > 1 {
          guard hardLinks.insert(HardLink(device: info.st_dev, inode: UInt64(info.st_ino))).inserted else { continue }
        }
        result.bytes += Int64(info.st_blocks) * 512
        result.files += 1
        newestModified = max(newestModified, info.st_mtimespec.tv_sec)
        newestAccessed = max(newestAccessed, info.st_atimespec.tv_sec)
        if let protection, info.st_size > 64_000_000 {
          let name = (root as NSString).lastPathComponent
          if protection.isStrictName(name) { result.containsStrict = true }
        }
      }
    }

    while let current = stack.popLast() {
      counter += 1
      if counter & 0x3FF == 0, isCancelled() {
        result.cancelled = true
        return result
      }
      let fd = open(current.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if fd < 0 {
        result.unreadable += 1
        continue
      }
      defer { close(fd) }
      // `getattrlistbulk` reports the parent volume’s device for a mount-point folder,
      // so verify the opened directory’s own device to preserve `FTS_XDEV`.
      var dirStat = stat()
      guard fstat(fd, &dirStat) == 0, dirStat.st_dev == current.device else { continue }

      while true {
        let count = Int(getattrlistbulk(fd, &attrs, buffer, bufferSize, 0))
        if count == 0 { break }
        if count < 0 {
          result.unreadable += 1
          break
        }
        var entryPtr = buffer
        for _ in 0..<count {
          counter += 1
          if counter & 0xFFF == 0, isCancelled() {
            result.cancelled = true
            return result
          }
          let entryLength = Int(entryPtr.loadUnaligned(as: UInt32.self))
          guard entryLength >= 4 else { break }
          var cursor = entryPtr + 4
          let returned = cursor.loadUnaligned(as: attribute_set_t.self)
          cursor += MemoryLayout<attribute_set_t>.size

          var nameCString: UnsafePointer<CChar>?
          var dev: dev_t = current.device
          var objType: UInt32 = 0
          var modSec: Int = 0
          var accSec: Int = 0
          var flags: UInt32 = 0
          var fileID: UInt64 = 0
          var linkCount: UInt32 = 1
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
          if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
            dataLength = Int64(cursor.loadUnaligned(as: off_t.self))
            cursor += MemoryLayout<off_t>.size
          }

          entryPtr += entryLength

          // Never cross onto another volume (same as FTS_XDEV).
          guard dev == current.device else { continue }

          if objType == UInt32(VDIR.rawValue) {
            if flags & UInt32(SF_DATALESS) != 0 { continue }
            guard let nameCString else { continue }
            let name = String(cString: nameCString)
            if let protection, protection.isStrictName(name) {
              result.containsStrict = true
              continue
            }
            let childPath = current.path == "/" ? "/" + name : current.path + "/" + name
            stack.append((childPath, current.device))
          } else {
            if linkCount > 1 {
              guard hardLinks.insert(HardLink(device: dev, inode: fileID)).inserted else { continue }
            }
            result.bytes += allocSize
            result.files += 1
            if modSec > newestModified { newestModified = modSec }
            if accSec > newestAccessed { newestAccessed = accSec }
            if let protection, dataLength > 64_000_000, let nameCString {
              if protection.isStrictName(String(cString: nameCString)) {
                result.containsStrict = true
              }
            }
          }
        }
      }
    }

    if newestModified > 0 { result.newestModification = Date(timeIntervalSince1970: TimeInterval(newestModified)) }
    if newestAccessed > 0 { result.newestAccess = Date(timeIntervalSince1970: TimeInterval(newestAccessed)) }
    return result
  }

  /// The immediate children of a folder, or an empty list when it can’t be read.
  public static func children(of path: String) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: path))?.map { path + "/" + $0 } ?? []
  }

  /// Expands a pattern such as `~/Library/Caches/com.apple.*` into the paths that
  /// exist. `*` matches within a single path component.
  public static func expand(_ pattern: String, home: String = NSHomeDirectory()) -> [String] {
    let full = Protection.expand(pattern, home: home)
    guard full.contains("*") else {
      var info = stat()
      return lstat(full, &info) == 0 ? [full] : []
    }
    var matches = ["/"]
    for part in Protection.components(full) {
      var next: [String] = []
      for base in matches {
        let prefix = base == "/" ? "/" : base + "/"
        if part.contains("*") {
          let names = (try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []
          for name in names where fnmatch(part, name, 0) == 0 { next.append(prefix + name) }
        } else {
          let candidate = prefix + part
          var info = stat()
          if lstat(candidate, &info) == 0 { next.append(candidate) }
        }
      }
      matches = next
      if matches.isEmpty { break }
    }
    return matches.sorted()
  }

  private struct HardLink: Hashable {
    var device: Int32
    var inode: UInt64
  }
}
