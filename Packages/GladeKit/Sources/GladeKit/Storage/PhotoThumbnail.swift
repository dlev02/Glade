import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A small copy of a picture for the window to show beside others like it. Made in
/// memory and handed over as PNG bytes; the window never opens the file itself.
public enum PhotoThumbnail {
  public static let maximumSide = 320

  /// PNG bytes of the picture at `path`, no bigger than `side` (and never bigger than
  /// 320) on its long edge. `nil` for anything that isn’t a picture Glade may look at:
  /// a protected place, a link, a cloud file that isn’t on this Mac, another kind of file.
  public static func png(path rawPath: String, side: Int, protection: Protection) -> Data? {
    let path = Protection.clean(rawPath)
    let name = (path as NSString).lastPathComponent
    guard path.hasPrefix("/"), !path.contains("/../"),
          SimilarPhotoScanner.extensions.contains((name as NSString).pathExtension.lowercased()),
          !name.hasPrefix("."), !protection.isProtectedName(name), protection.canScan(path) else {
      Log.info(.safety, "Thumbnail refused for \(Redactor.tilde(path))")
      return nil
    }
    // A folder on the way that is really a link must not lead into a protected place.
    let parent = URL(fileURLWithPath: (path as NSString).deletingLastPathComponent).resolvingSymlinksInPath().path
    guard protection.canScan(parent + "/" + name) else {
      Log.info(.safety, "Thumbnail refused for \(Redactor.tilde(path)): it leads into a protected place")
      return nil
    }
    // `SafeRead` refuses links, cloud placeholders and anything that isn’t a plain file.
    guard let data = try? SafeRead.data(path, limit: SimilarPhotoScanner.maximumLength),
          let image = TextExtractor.decodeImage(data, maxPixels: min(maximumSide, max(32, side))) else { return nil }
    return png(image)
  }

  public static func png(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
