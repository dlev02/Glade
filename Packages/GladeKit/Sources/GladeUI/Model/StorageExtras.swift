import Foundation
import GladeKit

/// What Storage’s other tabs have asked for: the Photos library, add-ons and app
/// updates. The window asks and reads the answer; nothing here is pushed to it, and
/// nothing here is saved.
struct StorageExtras {
  var photoGroups: [PhotoLibraryGroup]?
  var photosScanned: Date?
  var isScanningPhotos = false
  var isRemovingPhotos = false
  var photoCancel: CancelFlag?
  /// What the last Photos removal did, in a sentence.
  var photoNote: String?
  var extensions: [ExtensionItem]?
  var updates: AppUpdateReport?
  var isCheckingUpdates = false
  /// The pictures the window may ask to see, worked out once per scan.
  var shownPictures: (revision: Int, paths: Set<String>)?
}
