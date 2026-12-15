import AppKit
import GladeKit

/// Storage’s other tabs: sets of copies, the Photos library, resetting an app, add-ons
/// and app updates. Each asks and gets an answer; none of it is pushed.
extension GladeBridge {
  func storageExtras(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "copies.choose":
      let refusal = await model.chooseCopies(
        of: try p.id, keep: p.values["keep"] as? String, remove: p.values["remove"] as? [String]
      )
      return ["refusal": refusal]
    case "photos.state":
      return model.photoLibraryFields
    case "photos.scan":
      model.scanPhotoLibrary()
      return model.photoLibraryFields
    case "photos.cancel":
      model.cancelPhotoLibraryScan()
      return model.photoLibraryFields
    case "photos.remove":
      let outcome = await model.removeFromPhotoLibrary(try p.require("ids"))
      var fields = model.photoLibraryFields
      switch outcome {
      case .removed(let count):
        fields.set("outcome", "removed")
        fields.set("removed", count)
      case .cancelled: fields.set("outcome", "cancelled")
      case .refused: fields.set("outcome", "refused")
      }
      return fields
    case "photos.openSettings":
      model.openPhotosPrivacySettings()
    case "apps.reset":
      return ["refusal": model.resetApp(try p.id)]
    case "extensions.list":
      return model.extensionFields(await model.loadExtensions())
    case "extensions.remove":
      return ["refusal": await model.pickPlugin(try p.require("path"))]
    case "extensions.openSettings":
      model.openExtensionSettings()
    case "updates.state":
      return model.updateFields
    case "updates.check":
      model.checkAppUpdates()
      return model.updateFields
    case "updates.openAppStore":
      model.openAppStoreUpdates()
    default: throw RequestError.invalid
    }
    return [:]
  }
}
