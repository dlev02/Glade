import Foundation

/// One file in a set of copies: an identical duplicate, a near-identical shot, a photo
/// in a burst or a screenshot in a month’s group.
public struct DuplicateCopy: Codable, Sendable, Hashable, Identifiable {
  public var path: String
  /// Space it takes on disk.
  public var bytes: Int64
  /// Its length when the scan read it, checked again before anything beside it goes.
  public var length: Int64
  public var modified: Date
  public var created: Date
  /// The copy the scan chose to keep.
  public var isDefaultKeeper: Bool
  /// The app that keeps this copy for itself. Such a copy is never removed and can’t
  /// be chosen as the one to keep.
  public var managedBy: String?
  public var pixelWidth: Int?
  public var pixelHeight: Int?
  /// How good the picture looks, from 0 to 1, when the Mac could tell.
  public var score: Double?

  public var id: String { path }

  public init(
    path: String, bytes: Int64, length: Int64, modified: Date, created: Date, isDefaultKeeper: Bool,
    managedBy: String? = nil, pixelWidth: Int? = nil, pixelHeight: Int? = nil, score: Double? = nil
  ) {
    self.path = path
    self.bytes = bytes
    self.length = length
    self.modified = modified
    self.created = created
    self.isDefaultKeeper = isDefaultKeeper
    self.managedBy = managedBy
    self.pixelWidth = pixelWidth
    self.pixelHeight = pixelHeight
    self.score = score
  }
}
