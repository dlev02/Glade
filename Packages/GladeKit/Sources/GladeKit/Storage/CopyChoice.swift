import Foundation

/// Choosing which copy of a set stays and which go, and the one rule nothing may
/// break: a set of copies never loses every copy. `Cleaner` asks `refusal` again at the
/// moment of removal, whatever the window or a command chose.
public enum CopyChoice {
  public struct Refusal: Error, Sendable, Equatable {
    public var reason: String
  }

  /// Rules whose findings are a set where one copy always stays.
  static let keepsOneRules: Set<String> = [
    DuplicateScanner.ruleID, SimilarPhotoScanner.similarRule, SimilarPhotoScanner.burstRule,
  ]

  /// Whether one copy of this finding’s set must always stay.
  public static func keepsOne(_ finding: Finding) -> Bool {
    keepsOneRules.contains(finding.ruleID) || finding.category == .duplicates || finding.keeps != nil
  }

  /// The finding with a different copy kept, or a different choice of what goes.
  /// - Parameters:
  ///   - keep: The copy that stays. `nil` keeps the one already chosen.
  ///   - remove: The copies that go. `nil` means every other copy of the person’s own.
  public static func apply(_ finding: Finding, keep: String? = nil, remove: [String]? = nil) -> Result<Finding, Refusal> {
    guard let copies = finding.duplicateCopies, !copies.isEmpty else {
      return .failure(Refusal(reason: "This item has no copies to choose between."))
    }
    let own = copies.filter { $0.managedBy == nil }
    let ownPaths = Set(own.map(\.path))
    var next = finding
    if keepsOne(finding) {
      guard let keeper = keep ?? finding.keeps else { return .failure(Refusal(reason: "One copy has to stay.")) }
      guard copies.contains(where: { $0.path == keeper }) else {
        return .failure(Refusal(reason: "That isn’t one of this item’s copies."))
      }
      if keep != nil {
        guard ownPaths.contains(keeper) else {
          return .failure(Refusal(reason: "That copy belongs to an app, so it can’t be the one you keep."))
        }
      }
      let wanted = remove.map(Set.init) ?? ownPaths.subtracting([keeper])
      guard !wanted.contains(keeper) else { return .failure(Refusal(reason: "The copy you keep can’t also be removed.")) }
      guard wanted.isSubset(of: ownPaths) else { return .failure(Refusal(reason: "That isn’t one of this item’s copies.")) }
      guard !wanted.isEmpty else { return .failure(Refusal(reason: "Nothing would be removed.")) }
      next.keeps = keeper
      next.paths = own.map(\.path).filter(wanted.contains)
    } else {
      guard keep == nil else { return .failure(Refusal(reason: "Nothing is kept in this group.")) }
      let wanted = remove.map(Set.init) ?? ownPaths
      guard wanted.isSubset(of: ownPaths) else { return .failure(Refusal(reason: "That isn’t one of this item’s files.")) }
      guard !wanted.isEmpty else { return .failure(Refusal(reason: "Nothing would be removed.")) }
      next.paths = own.map(\.path).filter(wanted.contains)
    }
    let going = Set(next.paths)
    next.bytes = own.filter { going.contains($0.path) }.reduce(0) { $0 + $1.bytes }
    next.fileCount = next.paths.count
    if let keeper = next.keeps {
      let kept = Redactor.tilde(keeper)
      next.evidence = ["Keeps \(kept)."] + next.paths.map { "Copy: \(Redactor.tilde($0))" }
        + finding.evidence.filter { !$0.hasPrefix("Keeps ") && !$0.hasPrefix("Copy: ") }
      if finding.ruleID == DuplicateScanner.ruleID {
        next.detail = DuplicateScanner.detail(keeper: kept, removing: next.paths.count)
      }
    }
    if let refusal = refusal(for: next) { return .failure(Refusal(reason: refusal)) }
    return .success(next)
  }

  /// Why removing this finding’s paths would break the rule, judged from the finding
  /// alone. `nil` when a copy stays.
  public static func refusal(for finding: Finding) -> String? {
    guard keepsOne(finding) else { return nil }
    let going = Set(finding.paths.map(Protection.clean))
    if let keeper = finding.keeps, going.contains(Protection.clean(keeper)) {
      return "That would remove the copy that stays."
    }
    if let copies = finding.duplicateCopies {
      guard copies.contains(where: { !going.contains(Protection.clean($0.path)) }) else {
        return "That would remove every copy."
      }
      guard let keeper = finding.keeps, copies.contains(where: { Protection.clean($0.path) == Protection.clean(keeper) }) else {
        return "The copy to keep isn’t in this set. Scan again."
      }
    } else if finding.keeps == nil {
      return "No copy is marked to keep. Scan again."
    }
    return nil
  }

  /// Also protect the folders that contain a keeper. Disk identities catch aliases
  /// through linked parents and differences in spelling on case-insensitive volumes.
  struct KeptPaths {
    private static func identity(_ path: String) -> FileIdentity? {
      var info = stat()
      guard lstat(path, &info) == 0 else { return nil }
      return FileIdentity(device: info.st_dev, inode: UInt64(info.st_ino))
    }

    private var paths = Set<String>()
    private var identities = Set<FileIdentity>()

    init(_ findings: [Finding]) {
      for path in findings.compactMap(\.keeps) {
        let clean = Protection.clean(path)
        paths.insert(clean)
        PathContainment.forEachStrictAncestor(of: clean) { paths.insert($0).inserted }
      }
      identities = Set(paths.compactMap(Self.identity))
    }

    func contains(_ path: String) -> Bool {
      guard !paths.isEmpty else { return false }
      return paths.contains(Protection.clean(path)) || Self.identity(path).map(identities.contains) == true
    }
  }

  /// The same question asked of the disk, right now: the copy that stays must still be
  /// there, a plain file of the length the scan saw.
  static func refusalOnDisk(for finding: Finding) -> String? {
    if let refusal = refusal(for: finding) { return refusal }
    guard keepsOne(finding), let keeper = finding.keeps else { return nil }
    var info = stat()
    guard lstat(keeper, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
      return "The copy that was going to stay is gone. Scan again."
    }
    guard info.st_flags & UInt32(SF_DATALESS) == 0 else {
      return "The copy to keep isn’t downloaded. Download it and scan again."
    }
    if let recorded = finding.duplicateCopies?.first(where: { Protection.clean($0.path) == Protection.clean(keeper) }), recorded.length > 0,
       Int64(info.st_size) != recorded.length {
      return "The copy that was going to stay has changed. Scan again."
    }
    return nil
  }
}
