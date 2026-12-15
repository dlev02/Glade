import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Pictures in the person’s own folders that look almost the same, bursts shot within
/// seconds of each other, and old screenshots.
///
/// Each picture is read once, the careful way (`SafeRead`), shrunk in memory and
/// described by Vision on this Mac; only that description, its size and its dates are
/// kept. The Photos library is a protected zone and is never entered: that is
/// `PhotoLibraryScanner`’s job, through Photos itself.
public struct SimilarPhotoScanner: StorageScanner {
  public let id = "similar-photos"
  public let title = "Similar photos & screenshots"
  public let isDeep = true

  public static let similarRule = "photos.similar"
  public static let burstRule = "photos.burst"
  public static let screenshotRule = "photos.screenshots"
  public static let rules: Set<String> = [similarRule, burstRule, screenshotRule]

  static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "gif"]
  /// Smaller files are icons and thumbnails, not photos.
  static let minimumLength: Int64 = 30_000
  static let maximumLength: Int64 = 80_000_000
  static let minimumSide = 200
  /// The most pictures one scan looks at, newest first.
  static let maximumPhotos = 12_000
  /// The most pictures rated for which is the best shot.
  static let maximumRated = 3_000

  /// Folders to search instead of the usual ones.
  let roots: [String]?

  public init(roots: [String]? = nil) {
    self.roots = roots
  }

  struct File: Sendable {
    var path: String
    var name: String
    var length: Int64
    var allocated: Int64
    var created: Date
    var modified: Date
  }

  static func roots(_ context: ScanContext, explicit: [String]?) -> [String] {
    let roots = explicit ?? [
      "\(context.home)/Pictures", "\(context.home)/Desktop", "\(context.home)/Downloads",
      "\(context.home)/Library/Application Support/CleanShot",
    ]
    return roots.filter { PersonalWalk.exists($0) && context.protection.canScan($0) }
  }

  public func scan(_ context: ScanContext) async -> [Finding] {
    let started = Date()
    let roots = Self.roots(context, explicit: roots)
    guard !roots.isEmpty else { return [] }
    var files = await context.background { Self.collect(roots, context) }
    guard !context.cancel.isCancelled else { return [] }
    if files.count > Self.maximumPhotos {
      Log.info(.scan, "Similar photos: \(files.count) pictures found, looking at the newest \(Self.maximumPhotos)")
      files = Array(files.sorted { $0.modified > $1.modified }.prefix(Self.maximumPhotos))
    }
    let samples = await Self.samples(of: files, context)
    guard !context.cancel.isCancelled else { return [] }
    var groups = await context.background {
      PhotoGrouping.groups(samples, now: context.now) { context.cancel.isCancelled }
    }
    guard !context.cancel.isCancelled else { return [] }
    groups = await Self.rated(groups, context)
    let findings = groups.compactMap { Self.finding(for: $0, context) }.sorted { $0.bytes > $1.bytes }
    Log.info(.scan, "Similar photos: \(files.count) pictures, \(samples.count) read, \(findings.count) sets in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
    return findings
  }

  /// Every picture in the folders, one path per file on disk.
  static func collect(_ roots: [String], _ context: ScanContext) -> [File] {
    let rules = PersonalWalk(home: context.home, protection: context.protection)
    var files: [File] = []
    var seen = Set<FileIdentity>()
    var counter = 0
    DiskWalk.walk(roots) { entry in
      counter += 1
      if counter & 0xFFF == 0, context.cancel.isCancelled { return .stop }
      if entry.isDirectory { return rules.shouldPrune(entry) ? .skip : .proceed }
      guard !entry.isSymlink, entry.length >= minimumLength, entry.length <= maximumLength else { return .proceed }
      let name = entry.name
      guard extensions.contains((name as NSString).pathExtension.lowercased()), rules.allowsFile(entry) else { return .proceed }
      guard seen.insert(FileIdentity(device: entry.device, inode: entry.inode)).inserted else { return .proceed }
      files.append(File(
        path: entry.path, name: name, length: entry.length, allocated: entry.allocated,
        created: entry.created, modified: entry.modified
      ))
      return .proceed
    }
    return files
  }

  // MARK: Reading pictures

  static func samples(of files: [File], _ context: ScanContext) async -> [PhotoSample] {
    let width = min(6, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
    let embedder = ImageEmbedder()
    var samples: [PhotoSample] = []
    samples.reserveCapacity(files.count)
    await withTaskGroup(of: PhotoSample?.self) { group in
      var next = files.startIndex
      func add() {
        guard next < files.endIndex, !context.cancel.isCancelled else { return }
        let file = files[next]
        next += 1
        group.addTask(priority: .utility) { await sample(file, home: context.home, embedder: embedder) }
      }
      for _ in 0..<width { add() }
      for await sample in group {
        if let sample { samples.append(sample) }
        add()
      }
    }
    return samples
  }

  /// Reads one picture and describes it. `nil` for anything that isn’t a readable
  /// picture of some size.
  static func sample(_ file: File, home: String, embedder: ImageEmbedder) async -> PhotoSample? {
    guard let data = try? SafeRead.data(file.path, limit: maximumLength),
          let facts = facts(of: data), facts.width >= minimumSide, facts.height >= minimumSide,
          let image = TextExtractor.decodeImage(data, maxPixels: 512) else { return nil }
    let vector: [Float]
    do {
      vector = try await embedder.featurePrint(image)
    } catch {
      Log.warning(.scan, "Couldn’t describe a picture for comparison: \(error)")
      return nil
    }
    let managed = file.path.hasPrefix(home + "/Library/")
    return PhotoSample(
      path: file.path, bytes: file.allocated, length: file.length, created: file.created, modified: file.modified,
      taken: facts.taken ?? min(file.created, file.modified), width: facts.width, height: facts.height,
      vector: vector, fingerprint: SafeRead.fingerprint(data),
      isScreenshot: PhotoSample.isScreenshotName(file.name) || PhotoSample.hasScreenCaptureMark(file.path),
      managedBy: managed ? DuplicateScanner.managingApp(file.path, home: home) ?? "an app" : nil
    )
  }

  /// A picture’s size as it is shown (turned the way the camera was held) and when the
  /// camera says it was taken.
  static func facts(of data: Data) -> (width: Int, height: Int, taken: Date?)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          var width = properties[kCGImagePropertyPixelWidth] as? Int,
          var height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
    if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 { swap(&width, &height) }
    var taken: Date?
    if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
       let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
      taken = formatter.date(from: text)
      if let date = taken, let fraction = exif[kCGImagePropertyExifSubsecTimeOriginal] as? String,
         let part = Double("0." + fraction) {
        taken = date.addingTimeInterval(part)
      }
    }
    return (width, height, taken)
  }

  // MARK: The best shot

  /// Asks macOS how good each shot in a set is, then puts the best first. Only the
  /// pictures in a set are read again.
  static func rated(_ groups: [PhotoGrouping.Group], _ context: ScanContext) async -> [PhotoGrouping.Group] {
    var budget = maximumRated
    var result: [PhotoGrouping.Group] = []
    for var group in groups {
      guard group.kind != .screenshots else {
        result.append(group)
        continue
      }
      let own = group.members.filter { $0.managedBy == nil }
      if own.count <= budget, !context.cancel.isCancelled {
        budget -= own.count
        var scored: [PhotoSample] = []
        for var photo in own {
          photo.score = await score(photo.path)
          scored.append(photo)
        }
        group.members = PhotoGrouping.ranked(scored) + group.members.filter { $0.managedBy != nil }
      }
      result.append(group)
    }
    return result
  }

  static func score(_ path: String) async -> Double? {
    guard let data = try? SafeRead.data(path, limit: maximumLength),
          let image = TextExtractor.decodeImage(data, maxPixels: 1024) else { return nil }
    guard let observation = try? await CalculateImageAestheticsScoresRequest().perform(on: image) else { return nil }
    // Vision rates from -1 to 1.
    return Double(min(1, max(0, (observation.overallScore + 1) / 2)))
  }

  // MARK: Findings

  static func finding(for group: PhotoGrouping.Group, _ context: ScanContext) -> Finding? {
    let own = group.members.filter { $0.managedBy == nil }
    switch group.kind {
    case .screenshots:
      guard !own.isEmpty, let month = group.month else { return nil }
      let name = PhotoGrouping.monthName(month)
      var finding = Finding(
        id: Finding.makeID(rule: screenshotRule, path: month),
        ruleID: screenshotRule, category: .screenshots, title: screenshotTitle(month: name, count: own.count),
        detail: "Screenshots more than 90 days old. The ones you choose go to the Trash.",
        paths: own.map(\.path), bytes: own.reduce(0) { $0 + $1.bytes }, fileCount: own.count,
        lastUsed: own.map(\.modified).max(), recovery: .permanent, risk: .personal, method: .trash,
        evidence: ["Named or marked by macOS as screenshots, taken in \(name)."], autoLevel: nil, idleDaysRequired: 0
      )
      finding.duplicateCopies = own.map { $0.copy(with: nil) }
      return finding
    case .similar, .burst:
      guard own.count >= 2, let keeper = own.first else { return nil }
      let removable = own.dropFirst()
      let rule = group.kind == .burst ? burstRule : similarRule
      let name = (keeper.path as NSString).lastPathComponent
      var evidence = ["Keeps \(context.tilde(keeper.path))."]
      evidence += removable.map { "Copy: \(context.tilde($0.path))" }
      evidence += group.members.filter { $0.managedBy != nil }.map { "Also kept by \($0.managedBy ?? "an app"): \(context.tilde($0.path))" }
      evidence.append(group.kind == .burst
        ? "Taken within seconds of each other and nearly alike, compared on this Mac."
        : "They look almost the same, compared on this Mac. They are not identical files.")
      var finding = Finding(
        id: Finding.makeID(rule: rule, path: keeper.path),
        ruleID: rule, category: .similarPhotos, title: title(kind: group.kind, name: name, count: own.count),
        detail: detail(kind: group.kind),
        paths: removable.map(\.path), bytes: removable.reduce(0) { $0 + $1.bytes }, fileCount: removable.count,
        lastUsed: own.map(\.modified).max(), recovery: .permanent, risk: .personal, method: .trash,
        evidence: evidence, keeps: keeper.path, autoLevel: nil, idleDaysRequired: 0
      )
      finding.duplicateCopies = group.members.map { $0.copy(with: keeper.path) }
      return finding
    }
  }

  static func title(kind: PhotoGrouping.Kind, name: String, count: Int) -> String {
    kind == .burst ? "Burst of \(count) – \(name)" : "\(name) – \(count) alike"
  }

  static func screenshotTitle(month: String, count: Int) -> String {
    "\(month) – \(count) \(count == 1 ? "screenshot" : "screenshots")"
  }

  static func detail(kind: PhotoGrouping.Kind) -> String {
    kind == .burst
      ? "Photos taken in one burst. The best shot stays; the others you choose go to the Trash."
      : "Photos that look almost the same. The best one stays; the others you choose go to the Trash."
  }

  /// The set without the copies another finding already offers, so nothing is offered
  /// twice. `nil` when that leaves nothing to remove.
  static func without(_ claimed: Set<String>, in finding: Finding) -> Finding? {
    guard !claimed.isEmpty, let copies = finding.duplicateCopies else { return finding }
    if let keeper = finding.keeps, claimed.contains(keeper) { return nil }
    var next = finding
    let left = copies.filter { !claimed.contains($0.path) }
    next.duplicateCopies = left
    next.paths = finding.paths.filter { !claimed.contains($0) }
    guard !next.paths.isEmpty else { return nil }
    let going = Set(next.paths)
    next.bytes = left.filter { going.contains($0.path) }.reduce(0) { $0 + $1.bytes }
    next.fileCount = next.paths.count
    next.evidence = finding.evidence.filter { line in !claimed.contains { line.hasSuffix(Redactor.tilde($0)) } }
    let own = left.filter { $0.managedBy == nil }.count
    switch finding.ruleID {
    case screenshotRule:
      if let month = finding.title.components(separatedBy: " – ").first {
        next.title = screenshotTitle(month: month, count: own)
      }
    default:
      if let keeper = finding.keeps {
        next.title = title(
          kind: finding.ruleID == burstRule ? .burst : .similar, name: (keeper as NSString).lastPathComponent, count: own
        )
      }
    }
    return next
  }
}
