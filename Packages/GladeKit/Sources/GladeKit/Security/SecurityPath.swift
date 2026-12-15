import Foundation

/// Security tools receive one absolute path per line. Check both the spelling
/// supplied by a startup item and the actual location before opening anything.
enum SecurityPath {
  static func allowed(_ path: String, by protection: Protection) -> Bool {
    guard path.hasPrefix("/"), !path.utf8.contains(where: { $0 == 0 || $0 == 10 || $0 == 13 }),
          !path.split(separator: "/").contains(".."), protection.canScan(path) else { return false }
    let resolved = URL(fileURLWithPath: path, isDirectory: false).resolvingSymlinksInPath().path
    return protection.canScan(resolved) && Protection.clean(path) == Protection.clean(resolved)
  }

  static func local(_ path: String, by protection: Protection) -> stat? {
    guard allowed(path, by: protection) else { return nil }
    var info = stat()
    guard lstat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
          [S_IFDIR, S_IFREG].contains(info.st_mode & S_IFMT) else { return nil }
    return info
  }
}
