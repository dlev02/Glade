import Foundation

/// One add-on found on this Mac: an app’s extension, a plug-in in a Library folder,
/// or an editor’s extension.
public struct ExtensionItem: Codable, Sendable, Identifiable, Hashable {
  public enum Kind: String, Codable, Sendable, CaseIterable {
    case safari, app, quickLook, spotlight, audio, preferencePane, screenSaver, editor

    public var title: String {
      switch self {
      case .safari: "Safari Extensions"
      case .app: "App Extensions"
      case .quickLook: "Quick Look Plug-ins"
      case .spotlight: "Spotlight Importers"
      case .audio: "Audio Plug-ins"
      case .preferencePane: "Settings Panes"
      case .screenSaver: "Screen Savers"
      case .editor: "Editor Extensions"
      }
    }
  }

  /// Who it is installed for.
  public enum Scope: String, Codable, Sendable {
    /// In this account’s Library.
    case user
    /// In the Library every account shares; changing it needs an administrator.
    case everyone
    /// Inside an app, and removed with it.
    case insideApp
  }

  /// The path, or the extension’s identifier when it has none.
  public var id: String
  public var name: String
  public var kind: Kind
  /// What it does or belongs to: "Share Menu · CleanShot X", "Cursor · 1.4.2".
  public var detail: String
  public var path: String?
  public var bytes: Int64?
  public var scope: Scope
  /// Whether macOS has it switched on, when macOS says.
  public var enabled: Bool?
  /// A newer version of the same editor extension is installed and this one isn’t loaded.
  public var isOldVersion: Bool
  /// A plug-in of this account’s that Glade may move to the Trash.
  public var removable: Bool

  public init(
    id: String, name: String, kind: Kind, detail: String, path: String? = nil, bytes: Int64? = nil,
    scope: Scope, enabled: Bool? = nil, isOldVersion: Bool = false, removable: Bool = false
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.detail = detail
    self.path = path
    self.bytes = bytes
    self.scope = scope
    self.enabled = enabled
    self.isOldVersion = isOldVersion
    self.removable = removable
  }
}
