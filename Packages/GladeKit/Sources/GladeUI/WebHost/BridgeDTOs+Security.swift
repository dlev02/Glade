import Foundation
import GladeKit

/// The Security section as the web interface receives it. It is small and changes
/// rarely, so it is sent whole whenever anything in it changes.
extension AppModel {
  var securityFields: Fields {
    let state = security
    var out: Fields = [
      "loaded": state.posture != nil, "refreshing": state.isRefreshing, "scanning": state.isScanning,
      "summary": state.posture?.sentence, "checks": state.posture?.checks ?? [],
      "limits": MalwareScanner.limits,
      "littleSnitchInstalled": LittleSnitchRules.isInstalled,
      "scanners": state.scanners.map { scanner -> Fields in
        ["id": scanner.id, "title": scanner.title, "installed": scanner.installed, "readsAppleRules": scanner.readsAppleRules]
      },
    ]
    // The log comes with a malware check; the version and switches with every reading.
    if let xprotect = state.report?.xprotect.log == nil ? state.posture?.xprotect : state.report?.xprotect {
      out.set("xprotect", xprotect)
    }
    if let audit = state.persistence {
      out.set("startup", [
        "read": audit.read, "summary": audit.sentence, "loginItemsRead": audit.loginItemsRead,
        "skippedProtected": audit.skippedProtected, "loginItemsURL": SettingsPane.loginItems.url,
        "items": audit.items.map { item in
          Fields(item, adding: ["sourceTitle": item.source.title, "settingsURL": (item.settings ?? .loginItems).url])
        },
      ] as Fields)
    }
    if let permissions = state.permissions {
      out.set("permissions", permissions)
    }
    if let report = state.report {
      out.set("scan", [
        "started": report.started, "finished": report.finished, "summary": report.sentence,
        "suspicious": report.suspicious, "review": report.review, "findings": report.findings,
        "checked": report.checked, "deep": report.deep, "unsignedApps": report.unsignedApps,
        "loginItemsURL": SettingsPane.loginItems.url, "profilesURL": SettingsPane.profiles.url,
        "softwareUpdateURL": SettingsPane.softwareUpdate.url,
      ] as Fields)
    }
    return out
  }
}
