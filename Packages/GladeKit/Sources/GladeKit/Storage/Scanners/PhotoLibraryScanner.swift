import AppKit
import Foundation
import Photos

/// Looks for bursts, old screenshots and near-identical photos in the Photos library,
/// through Photos itself (PhotoKit) and only after the person allows it.
///
/// The library’s folder on disk stays a protected zone: nothing here reads or touches
/// it. Photos hands over small previews of what is already on this Mac (nothing is
/// fetched from iCloud), and removing a photo is Photos’ own delete, with Photos’ own
/// confirmation and Recently Deleted (`Cleaner.removeFromPhotoLibrary`).
public enum PhotoLibraryScanner {
  /// The most photos compared for near-identical ones, newest first.
  static let maximumCompared = 6_000
  static let previewSide = 256

  /// Whether this copy of Glade can ask for the library at all. Asking without the
  /// app’s explanation in its Info.plist ends the program, so the command line never asks.
  public static var canAsk: Bool {
    Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") != nil
  }

  /// What the person has decided so far. Never shows a prompt.
  public static func access() -> PhotoLibraryAccess {
    guard canAsk else { return .unavailable }
    return access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
  }

  static func access(_ status: PHAuthorizationStatus) -> PhotoLibraryAccess {
    switch status {
    case .authorized: .allowed
    case .limited: .limited
    case .denied: .denied
    case .restricted: .unavailable
    case .notDetermined: .notAsked
    @unknown default: .unavailable
    }
  }

  /// Shows macOS’s question. Only ever called when the person presses Scan Photos Library.
  public static func requestAccess() async -> PhotoLibraryAccess {
    guard canAsk else { return .unavailable }
    let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    Log.info(.scan, "Photos library access: \(access(status).rawValue)")
    return access(status)
  }

  public static func scan(now: Date = Date(), cancel: CancelFlag = CancelFlag()) async -> [PhotoLibraryGroup] {
    guard [.allowed, .limited].contains(access()) else { return [] }
    let started = Date()
    let listing = await Task.detached(priority: .utility) { list(now: now) }.value
    var groups = listing.bursts + listing.screenshots

    // Near-identical: describe a small preview of each remaining photo and compare.
    let embedder = ImageEmbedder()
    var samples: [PhotoSample] = []
    for item in listing.others.prefix(maximumCompared) {
      if cancel.isCancelled { return [] }
      guard let image = await Task.detached(priority: .utility, operation: { preview(of: item.id, side: previewSide) }).value,
            let vector = try? await embedder.featurePrint(image) else { continue }
      let taken = item.taken ?? .distantPast
      samples.append(PhotoSample(
        path: item.id, bytes: 0, length: 0, created: taken, modified: taken, taken: taken,
        width: item.pixelWidth, height: item.pixelHeight, vector: vector, fingerprint: item.id, isScreenshot: false
      ))
    }
    let byID = Dictionary(listing.others.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for group in PhotoGrouping.groups(samples, now: now, isCancelled: { cancel.isCancelled }) where group.kind != .screenshots {
      // A favourite is the one the person already chose.
      let items = group.members.compactMap { byID[$0.path] }
      let ordered = items.filter(\.isFavourite) + items.filter { !$0.isFavourite }
      guard let first = ordered.first, ordered.count >= 2 else { continue }
      let isBurst = group.kind == .burst
      groups.append(PhotoLibraryGroup(
        id: (isBurst ? "burst:" : "similar:") + first.id, kind: isBurst ? .burst : .similar,
        title: isBurst ? "Burst of \(ordered.count)" : "\(ordered.count) alike", items: ordered
      ))
    }
    Log.info(.scan, "Photos library: \(listing.total) photos, \(groups.count) sets in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
    return groups
  }

  struct Listing: Sendable {
    var total = 0
    var bursts: [PhotoLibraryGroup] = []
    var screenshots: [PhotoLibraryGroup] = []
    /// Everything else, newest first.
    var others: [PhotoLibraryGroup.Item] = []
  }

  /// Reads what Photos knows about each photo: dates, sizes and the marks Photos
  /// itself puts on bursts and screenshots. No picture is opened here.
  static func list(now: Date) -> Listing {
    var listing = Listing()
    let options = PHFetchOptions()
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    let assets = PHAsset.fetchAssets(with: .image, options: options)
    listing.total = assets.count
    var oldScreenshots: [String: [PhotoLibraryGroup.Item]] = [:]
    var seenBursts = Set<String>()
    assets.enumerateObjects { asset, _, _ in
      let item = item(asset)
      if let burst = asset.burstIdentifier {
        guard seenBursts.insert(burst).inserted else { return }
        let all = PHFetchOptions()
        all.includeAllBurstAssets = true
        var members: [PhotoLibraryGroup.Item] = []
        PHAsset.fetchAssets(withBurstIdentifier: burst, options: all).enumerateObjects { member, _, _ in
          if member.localIdentifier != asset.localIdentifier { members.append(self.item(member)) }
        }
        // The shot Photos itself picked comes first, and is the one that stays.
        if !members.isEmpty {
          listing.bursts.append(PhotoLibraryGroup(
            id: "burst:" + burst, kind: .burst, title: "Burst of \(members.count + 1)", items: [item] + members
          ))
        }
      } else if asset.mediaSubtypes.contains(.photoScreenshot) {
        if let taken = asset.creationDate, now.timeIntervalSince(taken) >= PhotoGrouping.screenshotAge {
          oldScreenshots[PhotoGrouping.monthKey(taken), default: []].append(item)
        }
      } else {
        listing.others.append(item)
      }
    }
    for (month, items) in oldScreenshots.sorted(by: { $0.key > $1.key }) {
      listing.screenshots.append(PhotoLibraryGroup(
        id: "screenshots:" + month, kind: .screenshots,
        title: SimilarPhotoScanner.screenshotTitle(month: PhotoGrouping.monthName(month), count: items.count), items: items
      ))
    }
    return listing
  }

  private static func item(_ asset: PHAsset) -> PhotoLibraryGroup.Item {
    PhotoLibraryGroup.Item(
      id: asset.localIdentifier, taken: asset.creationDate, pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
      isFavourite: asset.isFavorite
    )
  }

  /// A small preview from Photos, when one is on this Mac. Never fetched from iCloud.
  static func preview(of id: String, side: Int) -> CGImage? {
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
    let options = PHImageRequestOptions()
    options.isSynchronous = true
    options.isNetworkAccessAllowed = false
    options.deliveryMode = .highQualityFormat
    options.resizeMode = .fast
    var result: CGImage?
    PHImageManager.default().requestImage(
      for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options
    ) { image, _ in
      result = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    return result
  }

  /// PNG bytes of a small preview, for the window.
  public static func thumbnail(id: String, side: Int) async -> Data? {
    guard [.allowed, .limited].contains(access()) else { return nil }
    let side = min(PhotoThumbnail.maximumSide, max(32, side))
    return await Task.detached(priority: .userInitiated) {
      preview(of: id, side: side).flatMap(PhotoThumbnail.png)
    }.value
  }
}
