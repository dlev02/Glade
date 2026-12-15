import Foundation
import GladeKit

/// What Storage’s other tabs are told: plain values, read on the main actor.
extension AppModel {
  var photoLibraryFields: Fields {
    let groups = (extras.photoGroups ?? []).map { Fields($0, adding: ["keepsOne": $0.keepsOne]) }
    return [
      "access": photoAccess, "canAsk": isDemo || PhotoLibraryScanner.canAsk, "scanning": extras.isScanningPhotos,
      "hasScanned": extras.photoGroups != nil, "scanned": extras.photosScanned, "groups": groups, "note": extras.photoNote,
    ]
  }

  func extensionFields(_ items: [ExtensionItem]) -> Fields {
    let old = (scan?.findings ?? []).filter { $0.category == .editorExtensions }
    let rows = items.map { item -> Fields in
      var finding: String?
      if item.isOldVersion, let path = item.path {
        let folder = (path as NSString).deletingLastPathComponent
        finding = old.first { $0.paths.contains(path) || $0.paths.contains(folder) }?.id
      }
      return Fields(item, adding: ["kindTitle": item.kind.title, "findingId": finding])
    }
    return ["items": rows]
  }

  var updateFields: Fields {
    func rows(_ updates: [AppUpdate]) -> [Fields] {
      updates.map { Fields($0, adding: ["command": $0.cask.flatMap(AppUpdates.upgradeCommand)]) }
    }
    let report = extras.updates
    return [
      "checking": extras.isCheckingUpdates, "hasChecked": report != nil, "checked": report?.checked,
      "hasHomebrew": report?.hasHomebrew ?? false, "problem": report?.problem,
      "outdated": rows(report?.outdated ?? []), "appStore": rows(report?.appStore ?? []),
      "selfUpdating": rows(report?.selfUpdating ?? []),
    ]
  }
}
