import Foundation

/// A set of photos in the Photos library worth looking at together: ones that look
/// almost the same, a burst, or a month of old screenshots. Photos are named by the
/// identifier Photos gives them, never by a file.
public struct PhotoLibraryGroup: Codable, Sendable, Identifiable, Hashable {
  public enum Kind: String, Codable, Sendable {
    case similar, burst, screenshots
  }

  public struct Item: Codable, Sendable, Identifiable, Hashable {
    /// Photos’ own identifier for the photo.
    public var id: String
    public var taken: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var isFavourite: Bool

    public init(id: String, taken: Date?, pixelWidth: Int, pixelHeight: Int, isFavourite: Bool = false) {
      self.id = id
      self.taken = taken
      self.pixelWidth = pixelWidth
      self.pixelHeight = pixelHeight
      self.isFavourite = isFavourite
    }
  }

  public var id: String
  public var kind: Kind
  public var title: String
  /// For similar photos and bursts, the best shot first. For screenshots, newest first.
  public var items: [Item]

  public init(id: String, kind: Kind, title: String, items: [Item]) {
    self.id = id
    self.kind = kind
    self.title = title
    self.items = items
  }

  /// Whether one photo of the set always stays.
  public var keepsOne: Bool { kind != .screenshots }
}

/// Whether Glade may look at the Photos library.
public enum PhotoLibraryAccess: String, Codable, Sendable {
  /// The person hasn’t been asked yet.
  case notAsked
  case allowed
  /// The person chose only some photos.
  case limited
  case denied
  /// This copy of Glade can’t ask (the command line, or a Mac that doesn’t allow it).
  case unavailable
}
