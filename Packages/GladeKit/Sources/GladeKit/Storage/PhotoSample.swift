import Foundation

/// What the photo scan keeps about one picture: where it is, when it was taken, how
/// big it is, and a list of numbers describing how it looks so two pictures can be
/// compared. Never the picture itself.
struct PhotoSample: Sendable, Hashable {
  var path: String
  /// Space on disk.
  var bytes: Int64
  var length: Int64
  var created: Date
  var modified: Date
  /// When the camera says it was taken, or failing that the earliest date on the file.
  var taken: Date
  var width: Int
  var height: Int
  /// Vision’s feature print. Close vectors are pictures that look alike.
  var vector: [Float]
  /// Tells byte-for-byte copies apart from pictures that only look the same.
  var fingerprint: String
  var isScreenshot: Bool
  /// The app that keeps this copy, for a picture inside `~/Library`.
  var managedBy: String?
  /// How good the shot is, 0 to 1, when macOS could judge it.
  var score: Double?

  var pixels: Int { width * height }
  var aspect: Double { height > 0 ? Double(width) / Double(height) : 1 }

  /// "Screenshot 2026-03-01 at 10.15.30.png" and the names CleanShot and Simulator use.
  static func isScreenshotName(_ name: String) -> Bool {
    name.range(
      of: #"^(screenshot|screen shot|cleanshot|simulator screenshot|simulator screen shot)\b.*\d{4}-\d{2}-\d{2}"#,
      options: [.regularExpression, .caseInsensitive]
    ) != nil
  }

  /// The mark macOS puts on a screenshot when it saves one. Reads the file’s
  /// attributes only, never its contents.
  static func hasScreenCaptureMark(_ path: String) -> Bool {
    getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, XATTR_NOFOLLOW) > 0
  }

  func copy(with baseline: String?) -> DuplicateCopy {
    DuplicateCopy(
      path: path, bytes: bytes, length: length, modified: modified, created: taken,
      isDefaultKeeper: path == baseline, managedBy: managedBy, pixelWidth: width, pixelHeight: height, score: score
    )
  }
}
