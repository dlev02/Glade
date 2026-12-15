import Foundation
import Photos

/// Removing photos from the Photos library. Glade never touches the library’s files:
/// it asks Photos to delete, Photos shows its own confirmation, and what goes sits in
/// Recently Deleted for 30 days.
extension Cleaner {
  public enum PhotoRemoval: Sendable, Equatable {
    case removed(Int)
    /// The person said no in Photos’ own confirmation.
    case cancelled
    case refused(String)
  }

  /// Why these photos can’t be removed, judged against the sets the scan found: only
  /// photos from those sets, and never every photo of a set where one has to stay.
  public static func photoLibraryRefusal(_ ids: [String], in groups: [PhotoLibraryGroup]) -> String? {
    let wanted = Set(ids)
    guard !wanted.isEmpty else { return "Nothing was chosen." }
    let known = Set(groups.flatMap { $0.items.map(\.id) })
    guard wanted.isSubset(of: known) else { return "That photo isn’t in one of the sets Glade found. Scan again." }
    for group in groups where group.keepsOne {
      let members = Set(group.items.map(\.id))
      if !members.isEmpty, members.isSubset(of: wanted) { return "One photo in each set has to stay." }
    }
    return nil
  }

  /// Asks Photos to delete the chosen photos.
  public static func removeFromPhotoLibrary(_ ids: [String], in groups: [PhotoLibraryGroup]) async -> PhotoRemoval {
    if let refusal = photoLibraryRefusal(ids, in: groups) {
      Log.error(.safety, "Photos library removal refused: \(refusal)")
      return .refused(refusal)
    }
    guard [.allowed, .limited].contains(PhotoLibraryScanner.access()) else {
      return .refused("Glade isn’t allowed to change the Photos library.")
    }
    // Recheck every member of affected sets, including the intended survivors.
    // A sync or a change in limited access can invalidate the review.
    let unique = Set(ids)
    var expected = unique
    for group in groups where group.keepsOne && group.items.contains(where: { unique.contains($0.id) }) {
      expected.formUnion(group.items.map(\.id))
    }
    let options = PHFetchOptions()
    options.includeAllBurstAssets = true
    let live = PHAsset.fetchAssets(withLocalIdentifiers: Array(expected), options: options)
    guard live.count == expected.count else {
      Log.warning(.safety, "Photos selection changed since review")
      return .refused("The photos available to Glade have changed. Scan the library again.")
    }
    var selected: [PHAsset] = []
    for index in 0..<live.count {
      let asset = live.object(at: index)
      if unique.contains(asset.localIdentifier) { selected.append(asset) }
    }
    guard selected.count == unique.count else { return .refused("Scan the library again.") }
    let assets = selected
    do {
      try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.deleteAssets(assets as NSArray)
      }
      Log.info(.clean, "Photos moved \(unique.count) photos to Recently Deleted")
      return .removed(unique.count)
    } catch {
      let code = (error as NSError).code
      if code == PHPhotosError.userCancelled.rawValue {
        Log.info(.clean, "Photos library removal cancelled in Photos’ confirmation")
        return .cancelled
      }
      Log.error(.clean, "Photos couldn’t delete \(unique.count) photos (error \(code))")
      return .refused("Photos couldn’t delete them.")
    }
  }
}
