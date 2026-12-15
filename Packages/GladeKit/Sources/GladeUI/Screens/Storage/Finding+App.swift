import Foundation
import GladeKit

/// Words for showing an installed app.
extension Finding {
  var isApp: Bool { category == .installedApps }

  /// The app comes with its own uninstaller, which Glade opens instead.
  var hasOwnUninstaller: Bool { blockers.contains { $0.kind == .ownUninstaller } }

  /// It belongs to the system, so Finder moves it and asks for the person’s password.
  var needsPassword: Bool { isApp && !hasOwnUninstaller && app?.needsAdministrator == true }

  var isAppOpen: Bool { isApp && blockers.contains { $0.kind == .appRunning } }

  /// "Opened 8 months ago", "Open now", or nothing when macOS never recorded it.
  var openedText: String? {
    if isAppOpen { return "Open now" }
    return lastUsed.map { "Opened \(Format.age($0))" }
  }
}
