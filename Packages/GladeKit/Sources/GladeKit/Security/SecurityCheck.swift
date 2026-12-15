import Foundation

/// One of macOS’s own protections, read without changing it.
public struct SecurityCheck: Codable, Sendable, Identifiable, Hashable {
  public enum Status: String, Codable, Sendable {
    /// On and working.
    case enabled
    /// Off, which is an ordinary choice for this protection.
    case disabled
    /// Off or only partly on, and worth a look.
    case warning
    /// Glade couldn’t tell.
    case unknown
  }

  public var id: String
  public var title: String
  public var status: Status
  /// The reading in a few words, such as "On" or "Off".
  public var summary: String
  /// What the protection does, in a sentence.
  public var detail: String
  /// The System Settings pane where it is changed, when there is one.
  public var settingsURL: String?

  public init(id: String, title: String, status: Status, summary: String, detail: String, settingsURL: String? = nil) {
    self.id = id
    self.title = title
    self.status = status
    self.summary = summary
    self.detail = detail
    self.settingsURL = settingsURL
  }
}
