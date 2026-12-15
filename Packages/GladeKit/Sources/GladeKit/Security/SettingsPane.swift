import Foundation

/// The System Settings panes the Security section links to. Glade only opens them;
/// every change is made there by the person.
public enum SettingsPane: String, CaseIterable, Codable, Sendable {
  case fileVault, gatekeeper, firewall, softwareUpdate, loginItems, profiles
  case fullDiskAccess, screenRecording, accessibility, inputMonitoring, camera, microphone, filesAndFolders, automation

  public var url: String {
    switch self {
    case .fileVault: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault"
    case .gatekeeper: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"
    case .firewall: "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall"
    case .softwareUpdate: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"
    case .loginItems: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
    case .profiles: "x-apple.systempreferences:com.apple.Profiles-Settings.extension"
    case .fullDiskAccess: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    case .screenRecording: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    case .accessibility: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    case .inputMonitoring: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    case .camera: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
    case .microphone: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
    case .filesAndFolders: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
    case .automation: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
    }
  }

  /// The pane for a link, if it is one of Glade’s own. The window may only open these.
  public init?(url: String) {
    guard let pane = Self.allCases.first(where: { $0.url == url }) else { return nil }
    self = pane
  }
}
