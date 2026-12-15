import AppKit
import Foundation
import GladeKit

/// The Photos library: looked at only when the person asks, with macOS’s own
/// permission, and changed only by asking Photos to delete, which shows its own
/// confirmation and keeps what goes in Recently Deleted for 30 days.
extension AppModel {
  /// Whether Glade may look, read without asking for anything.
  var photoAccess: PhotoLibraryAccess {
    isDemo ? .allowed : PhotoLibraryScanner.access()
  }

  /// Asks for permission if the person hasn’t been asked, then looks for sets worth
  /// reviewing. Only ever started by a press of Scan Photos Library.
  public func scanPhotoLibrary() {
    guard !extras.isScanningPhotos, !extras.isRemovingPhotos else { return }
    extras.photoNote = nil
    if isDemo {
      extras.photoGroups = SampleData.samplePhotoLibrary()
      extras.photosScanned = Date()
      return
    }
    let cancel = CancelFlag()
    extras.photoCancel = cancel
    extras.isScanningPhotos = true
    Task { [weak self] in
      var access = PhotoLibraryScanner.access()
      if access == .notAsked { access = await PhotoLibraryScanner.requestAccess() }
      guard access == .allowed || access == .limited else {
        Log.info(.scan, "Photos library scan not started: access is \(access.rawValue)")
        self?.extras.isScanningPhotos = false
        return
      }
      let groups = await PhotoLibraryScanner.scan(cancel: cancel)
      guard let self else { return }
      if !cancel.isCancelled {
        self.extras.photoGroups = groups
        self.extras.photosScanned = Date()
      }
      self.extras.isScanningPhotos = false
    }
  }

  public func cancelPhotoLibraryScan() {
    extras.photoCancel?.cancel()
  }

  /// Asks Photos to delete the chosen photos and takes them out of the sets shown.
  public func removeFromPhotoLibrary(_ ids: [String]) async -> Cleaner.PhotoRemoval {
    guard !extras.isRemovingPhotos, !extras.isScanningPhotos else {
      return .refused("Wait for the current Photos request to finish.")
    }
    extras.isRemovingPhotos = true
    defer { extras.isRemovingPhotos = false }
    let groups = extras.photoGroups ?? []
    let outcome: Cleaner.PhotoRemoval
    if isDemo {
      // Sample photos aren’t in anyone’s library; the same rule decides, and nothing is asked of Photos.
      outcome = Cleaner.photoLibraryRefusal(ids, in: groups).map { .refused($0) } ?? .removed(Set(ids).count)
    } else {
      outcome = await Cleaner.removeFromPhotoLibrary(ids, in: groups)
    }
    switch outcome {
    case .removed(let count):
      let gone = Set(ids)
      extras.photoGroups = groups.compactMap { group in
        var next = group
        next.items.removeAll { gone.contains($0.id) }
        return next.items.count >= (group.keepsOne ? 2 : 1) ? next : nil
      }
      extras.photoNote = count == 1
        ? "1 photo is in Photos’ Recently Deleted for 30 days."
        : "\(count) photos are in Photos’ Recently Deleted for 30 days."
    case .cancelled:
      extras.photoNote = nil
    case .refused(let reason):
      extras.photoNote = reason
    }
    return outcome
  }

  /// Whether the window may be shown a small copy of this photo: only ones in the sets
  /// the last library scan found.
  func mayShowPhoto(_ id: String) -> Bool {
    extras.photoGroups?.contains { $0.items.contains { $0.id == id } } ?? false
  }

  public func openPhotosPrivacySettings() {
    guard !isDemo, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") else { return }
    NSWorkspace.shared.open(url)
  }
}
