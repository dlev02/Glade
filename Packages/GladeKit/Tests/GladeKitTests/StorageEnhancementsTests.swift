import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import GladeKit

/// The parts of the storage additions that can lose data or quietly go wrong: which
/// copy of a set stays, what the photo scan may look at, what counts as grown or
/// unused, and what resetting an app may move. All of it runs in a fake home folder.
extension DiskFixtureTests {
  @Suite struct StorageEnhancementsTests {
    let base: String
    let home: String
    let protection: Protection

    init() throws {
      base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/glade-storage-\(UUID().uuidString.prefix(8))"
      home = base + "/home"
      GladePaths.supportOverride = URL(fileURLWithPath: base + "/support", isDirectory: true)
      for folder in ["Desktop", "Downloads", "Documents", "Pictures", "Library/Application Support", ".ssh"] {
        try FileManager.default.createDirectory(atPath: home + "/" + folder, withIntermediateDirectories: true)
      }
      try Data("key".utf8).write(to: URL(fileURLWithPath: home + "/.ssh/id_ed25519"))
      protection = Protection(config: GladeConfig(), home: home, extraScopes: [])
    }

    private var context: ScanContext {
      ScanContext(config: GladeConfig(), protection: protection, home: home, running: RunningApps())
    }
  }
}

extension DiskFixtureTests.StorageEnhancementsTests {
  private func scan(_ findings: [Finding]) -> ScanResult {
    ScanResult(started: Date(), finished: Date(), volume: .current(), findings: findings, skipped: [], timings: [:], hasFullDiskAccess: false)
  }

  private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

  @discardableResult
  private func write(_ relative: String, _ data: Data) throws -> String {
    let path = home + "/" + relative
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: path))
    return path
  }

  private func clean(_ findings: [Finding], dryRun: Bool = false, running: RunningApps = RunningApps()) async throws -> Receipt {
    let result = scan(findings)
    return try await Cleaner.clean(
      ids: findings.map(\.id), from: result, config: GladeConfig(), options: CleanOptions(dryRun: dryRun),
      protection: protection, running: running
    )
  }

  // MARK: Duplicates

  @Test func duplicateSetsOfYourOwnAreOfferedAndOneCopyAlwaysStays() async throws {
    var bytes = Data(count: 1_200_000)
    for index in stride(from: 0, to: bytes.count, by: 97) { bytes[index] = UInt8(truncatingIfNeeded: index &* 31) }
    let desktop = try write("Desktop/capture.png", bytes)
    let download = try write("Downloads/capture copy.png", bytes)
    let managed = try write("Library/Application Support/CleanShot/media/capture.png", bytes)
    // A file of yours whose only twin is the app’s own copy.
    var other = bytes
    other[0] = 9
    let lone = try write("Documents/note.png", other)
    try write("Library/Application Support/CleanShot/media/note.png", other)

    let findings = await DuplicateScanner().scan(context)
    let set = try #require(findings.first { $0.paths.contains(download) })
    // Two copies of your own: the extra can go even though an app keeps a third.
    #expect(set.blockers.isEmpty)
    #expect(set.keeps == desktop)
    #expect(set.paths == [download])
    #expect(set.duplicateCopies?.count == 3)
    #expect(set.duplicateCopies?.first { $0.path == managed }?.managedBy == "CleanShot")
    #expect(!Planner.mayAutoSelect(set))
    // Your only copy against an app’s: reported, and the fix is in the app.
    let report = try #require(findings.first { $0.paths == [lone] })
    #expect(report.blockers.contains { $0.kind == .reportOnly })

    // Swapping which one stays.
    let swapped = try CopyChoice.apply(set, keep: download).get()
    #expect(swapped.keeps == download && swapped.paths == [desktop] && swapped.id == set.id)
    // The app’s copy can’t be the keeper, and nothing may take every copy.
    #expect(throws: CopyChoice.Refusal.self) { try CopyChoice.apply(set, keep: managed).get() }
    #expect(throws: CopyChoice.Refusal.self) { try CopyChoice.apply(set, keep: desktop, remove: [desktop, download]).get() }
    #expect(throws: CopyChoice.Refusal.self) { try CopyChoice.apply(set, remove: [managed]).get() }
    #expect(throws: CopyChoice.Refusal.self) { try CopyChoice.apply(set, remove: [home + "/.ssh/id_ed25519"]).get() }

    // A finding that names every copy, however it was made, is refused by the plan and the cleaner.
    var everything = set
    everything.paths = [desktop, download]
    var noKeeper = set
    noKeeper.keeps = nil
    var hidden = set
    hidden.duplicateCopies = nil
    hidden.paths = [desktop, download]
    var goneKeeper = set
    goneKeeper.keeps = home + "/Desktop/never-there.png"
    goneKeeper.duplicateCopies?.append(DuplicateCopy(
      path: home + "/Desktop/never-there.png", bytes: 1, length: 1, modified: Date(), created: Date(), isDefaultKeeper: false
    ))
    for (index, hostile) in [everything, noKeeper, hidden, goneKeeper].enumerated() {
      var hostile = hostile
      hostile.id = "hostile-\(index)"
      if index < 3 {
        #expect(CopyChoice.refusal(for: hostile) != nil, "hostile \(index) must be refused")
        for level in CleanLevel.allCases { #expect(Planner.decide(hostile, level: level).0 == false) }
      }
      let receipt = try await clean([hostile])
      guard case .skipped = try #require(receipt.entries.first).outcome else {
        Issue.record("hostile \(index) must be skipped, got \(String(describing: receipt.entries.first?.outcome))")
        continue
      }
    }
    #expect(exists(desktop) && exists(download) && exists(managed))

    // The swapped choice for real: the Desktop copy goes to the Trash, the other stays.
    let receipt = try await clean([swapped])
    guard case .trashed = try #require(receipt.entries.first).outcome else {
      Issue.record("the extra copy should go to the Trash, got \(String(describing: receipt.entries.first?.outcome))")
      return
    }
    #expect(!exists(desktop) && exists(download) && exists(managed))
    let restored = await Cleaner.restore(receipt)
    #expect(restored.restored.count == 1 && exists(desktop))
  }

  // MARK: Similar photos

  private func sample(
    _ name: String, vector: [Float], taken: Date, pixels: (Int, Int) = (4000, 3000), score: Double? = nil,
    screenshot: Bool = false, length: Int64 = 2_000_000
  ) -> PhotoSample {
    PhotoSample(
      path: home + "/Pictures/" + name, bytes: length, length: length, created: taken, modified: taken, taken: taken,
      width: pixels.0, height: pixels.1, vector: vector, fingerprint: name, isScreenshot: screenshot, score: score
    )
  }

  /// A vector `distance` away from the corner the index names.
  private func vector(_ corner: Int, offset: Float = 0) -> [Float] {
    var vector = [Float](repeating: 0, count: 8)
    vector[corner] = 1
    vector[7] = offset
    return vector
  }

  @Test func photosAreGroupedByLookTimingAndAge() {
    let now = Date()
    let day: TimeInterval = 86_400
    let samples = [
      // Two that look the same, a week apart, and one that doesn’t.
      sample("beach.jpg", vector: vector(0), taken: now - 30 * day),
      sample("beach copy.jpg", vector: vector(0, offset: 0.1), taken: now - 23 * day),
      sample("mountain.jpg", vector: vector(1), taken: now - 30 * day + 60),
      // Four shots two seconds apart, a little further apart in look than "the same".
      sample("jump-1.jpg", vector: vector(2), taken: now - 10 * day),
      sample("jump-2.jpg", vector: vector(2, offset: 0.3), taken: now - 10 * day + 2),
      sample("jump-3.jpg", vector: vector(2, offset: 0.6), taken: now - 10 * day + 4),
      sample("jump-4.jpg", vector: vector(2, offset: 0.9), taken: now - 10 * day + 6),
      // The same spacing in look, but minutes apart: neither a burst nor the same.
      sample("walk-1.jpg", vector: vector(3), taken: now - 5 * day),
      sample("walk-2.jpg", vector: vector(3, offset: 0.3), taken: now - 5 * day + 300),
      sample("walk-3.jpg", vector: vector(3, offset: 0.6), taken: now - 5 * day + 600),
      // Screenshots: two old ones in one month, one in another, one recent.
      sample("Screenshot 2025-01-05 at 10.00.00.png", vector: vector(4), taken: date(2025, 1, 5), screenshot: true),
      sample("Screenshot 2025-01-09 at 10.00.00.png", vector: vector(4), taken: date(2025, 1, 9), screenshot: true),
      sample("Screenshot 2025-03-02 at 10.00.00.png", vector: vector(4), taken: date(2025, 3, 2), screenshot: true),
      sample("Screenshot recent.png", vector: vector(4), taken: now - 3 * day, screenshot: true),
    ]
    let groups = PhotoGrouping.groups(samples, now: now)
    func names(_ group: PhotoGrouping.Group) -> [String] { group.members.map { ($0.path as NSString).lastPathComponent } }

    let similar = groups.filter { $0.kind == .similar }
    #expect(similar.count == 1)
    #expect(similar.first.map(names) == ["beach.jpg", "beach copy.jpg"])

    let bursts = groups.filter { $0.kind == .burst }
    #expect(bursts.count == 1)
    #expect(bursts.first.map { Set(names($0)) } == ["jump-1.jpg", "jump-2.jpg", "jump-3.jpg", "jump-4.jpg"])

    let screenshots = groups.filter { $0.kind == .screenshots }
    #expect(screenshots.map(\.month) == ["2025-03", "2025-01"])
    #expect(screenshots.last.map { names($0).count } == 2)
    // Nothing is in two groups, and the photos that only resemble each other are in none.
    let all = groups.flatMap(names)
    #expect(Set(all).count == all.count)
    #expect(!all.contains { $0.hasPrefix("walk") || $0 == "mountain.jpg" || $0 == "Screenshot recent.png" })
  }

  @Test func theBestShotIsTheOneKept() {
    let taken = Date(timeIntervalSince1970: 1_700_000_000)
    // More detail wins over a better rating; with the same detail, the rating decides;
    // with the same rating, the original beats a copy and the bigger file the smaller.
    let big = sample("small-score.jpg", vector: vector(0), taken: taken, pixels: (4000, 3000), score: 0.2)
    let small = sample("great-score.jpg", vector: vector(0), taken: taken, pixels: (2000, 1500), score: 0.9)
    #expect(PhotoGrouping.ranked([small, big]).first?.path == big.path)

    let sharp = sample("sharp.jpg", vector: vector(0), taken: taken, score: 0.8)
    let blurred = sample("blurred.jpg", vector: vector(0), taken: taken, score: 0.3)
    #expect(PhotoGrouping.ranked([blurred, sharp]).first?.path == sharp.path)

    let original = sample("IMG_0042.jpg", vector: vector(0), taken: taken)
    let copy = sample("IMG_0042 copy.jpg", vector: vector(0), taken: taken, length: 3_000_000)
    #expect(PhotoGrouping.ranked([copy, original]).first?.path == original.path)

    let heavier = sample("b.jpg", vector: vector(0), taken: taken, length: 3_000_000)
    let lighter = sample("a.jpg", vector: vector(0), taken: taken, length: 1_000_000)
    #expect(PhotoGrouping.ranked([lighter, heavier]).first?.path == heavier.path)
  }

  @Test func thePhotoScanFindsLookalikesAndNeverEntersProtectedPlaces() async throws {
    let scene = try picture(seed: 1, width: 1600, height: 1200)
    let other = try picture(seed: 2, width: 1600, height: 1200)
    let original = try write("Pictures/Trip/harbour.jpg", try jpeg(scene, quality: 0.92))
    let lookalike = try write("Pictures/Trip/harbour copy.jpg", try jpeg(try resized(scene, width: 1200, height: 900), quality: 0.7))
    try write("Pictures/Trip/market.jpg", try jpeg(other, quality: 0.92))
    // Things the scan must never look at or offer.
    let inLibrary = try write("Pictures/Photos Library.photoslibrary/originals/harbour.jpg", try jpeg(scene, quality: 0.8))
    let hidden = try write("Pictures/Trip/.hidden/harbour.jpg", try jpeg(scene, quality: 0.75))
    try FileManager.default.createSymbolicLink(atPath: home + "/Pictures/Trip/linked.jpg", withDestinationPath: original)
    // An old screenshot and a new one.
    let old = try write("Desktop/Screenshot 2025-01-05 at 10.00.00.png", try jpeg(other, quality: 0.9))
    try FileManager.default.setAttributes(
      [.creationDate: date(2025, 1, 5), .modificationDate: date(2025, 1, 5)], ofItemAtPath: old
    )
    let recent = try write("Desktop/Screenshot recent 2026-12-01 at 09.00.00.png", try jpeg(scene, quality: 0.6))
    try FileManager.default.setAttributes([.creationDate: Date(), .modificationDate: Date()], ofItemAtPath: recent)

    let findings = await SimilarPhotoScanner().scan(context)
    let everyPath = findings.flatMap { $0.paths + ($0.duplicateCopies ?? []).map(\.path) + [$0.keeps].compactMap { $0 } }
    #expect(!everyPath.contains { $0.contains(".photoslibrary") || $0.contains("/.hidden/") || $0.hasSuffix("linked.jpg") })
    #expect(!everyPath.contains(inLibrary) && !everyPath.contains(hidden))

    let alike = try #require(findings.first { $0.ruleID == SimilarPhotoScanner.similarRule })
    #expect(findings.filter { $0.ruleID == SimilarPhotoScanner.similarRule }.count == 1)
    // The bigger original stays; the smaller, softer copy is the one offered.
    #expect(alike.keeps == original)
    #expect(alike.paths == [lookalike])
    #expect(alike.category == .similarPhotos && alike.method == .trash && alike.risk == .personal)
    #expect(alike.duplicateCopies?.first?.pixelWidth == 1600)
    #expect(!Planner.mayAutoSelect(alike))
    for level in CleanLevel.allCases { #expect(Planner.decide(alike, level: level).0 == false) }

    let shots = findings.filter { $0.ruleID == SimilarPhotoScanner.screenshotRule }
    #expect(shots.count == 1)
    #expect(shots.first?.paths == [old])
    #expect(shots.first?.keeps == nil && shots.first?.autoLevel == nil)
    #expect(shots.first.map(Planner.mayAutoSelect) == false)

    // Pointed straight at a protected place, the scan looks at nothing.
    #expect(await SimilarPhotoScanner(roots: [home + "/Pictures/Photos Library.photoslibrary"]).scan(context).isEmpty)
    #expect(await SimilarPhotoScanner(roots: [home + "/.ssh"]).scan(context).isEmpty)
    #expect(PhotoThumbnail.png(path: inLibrary, side: 240, protection: protection) == nil)
    #expect(PhotoThumbnail.png(path: home + "/.ssh/id_ed25519", side: 240, protection: protection) == nil)
    #expect(PhotoThumbnail.png(path: home + "/Pictures/Trip/linked.jpg", side: 240, protection: protection) == nil)
    #expect(PhotoThumbnail.png(path: original, side: 240, protection: protection) != nil)

    // Removing the lookalike: to the Trash, the original untouched, and back again.
    let receipt = try await clean([alike])
    guard case .trashed = try #require(receipt.entries.first).outcome else {
      Issue.record("the lookalike should go to the Trash, got \(String(describing: receipt.entries.first?.outcome))")
      return
    }
    #expect(exists(original) && !exists(lookalike))
    #expect(await Cleaner.restore(receipt).restored.count == 1)
    #expect(exists(lookalike))

    // The Photos library, through Photos: never the last shot of a set, never a stranger.
    let library = [
      PhotoLibraryGroup(id: "burst:1", kind: .burst, title: "", items: ["a", "b", "c"].map {
        PhotoLibraryGroup.Item(id: $0, taken: nil, pixelWidth: 1, pixelHeight: 1)
      }),
      PhotoLibraryGroup(id: "screenshots:2025-01", kind: .screenshots, title: "", items: [
        PhotoLibraryGroup.Item(id: "s", taken: nil, pixelWidth: 1, pixelHeight: 1),
      ]),
    ]
    #expect(Cleaner.photoLibraryRefusal(["a", "b", "c"], in: library) != nil)
    #expect(Cleaner.photoLibraryRefusal(["a", "x"], in: library) != nil)
    #expect(Cleaner.photoLibraryRefusal([], in: library) != nil)
    #expect(Cleaner.photoLibraryRefusal(["b", "c", "s"], in: library) == nil)
  }

  // MARK: What grew, and what hasn’t been touched

  @Test func growthAndUnusedFoldersComeFromTheKeptHistory() throws {
    let url = URL(fileURLWithPath: base + "/history.json")
    let start = Date(timeIntervalSince1970: 1_780_000_000)
    let twoYears: TimeInterval = 2 * 365 * 86_400
    func usage(at date: Date, caches: Int64, projects: Int64, extra: [UsageNode] = []) -> DiskUsage {
      let children = [
        UsageNode(id: "/h/Library/Caches", title: "Caches", path: "/h/Library/Caches", bytes: caches, lastUsed: date),
        UsageNode(id: "/h/Projects", title: "Projects", path: "/h/Projects", bytes: projects, lastUsed: date),
        UsageNode(id: "/h/Archive", title: "Archive", path: "/h/Archive", bytes: 900_000_000, children: [
          UsageNode(id: "/h/Archive/2019", title: "2019", path: "/h/Archive/2019", bytes: 600_000_000, lastUsed: date - twoYears),
        ], lastUsed: date - twoYears),
        UsageNode(id: "/h/Tiny", title: "Tiny", path: "/h/Tiny", bytes: 60_000_000, lastUsed: date - twoYears),
      ] + extra
      let home = UsageNode(
        id: "/h", title: "Home Folder", path: "/h", bytes: children.reduce(1_000_000_000) { $0 + $1.bytes },
        children: children, lastUsed: date
      )
      return DiskUsage(
        measured: date, seconds: 1, volume: VolumeInfo(name: "Test", totalBytes: 100_000_000_000, freeBytes: 1, availableBytes: 2),
        areas: [home], unmeasuredBytes: 0, protectedSkipped: 0, unreadable: 0
      )
    }

    // The first measurement has nothing to compare with.
    var first = usage(at: start, caches: 1_000_000_000, projects: 2_000_000_000)
    DiskUsageHistory.annotate(&first, from: url)
    #expect(first.comparedWith == nil && first.growingFolders().isEmpty)
    DiskUsageHistory.record(first, to: url)

    // A week later: caches grew 3 GB, projects shrank, and a new 400 MB folder appeared.
    let fresh = UsageNode(id: "/h/Renders", title: "Renders", path: "/h/Renders", bytes: 400_000_000, lastUsed: start)
    var second = usage(at: start + 7 * 86_400, caches: 4_000_000_000, projects: 1_990_000_000, extra: [fresh])
    DiskUsageHistory.annotate(&second, from: url)
    #expect(second.comparedWith == start)
    let home = try #require(second.areas.first)
    func child(_ id: String) -> UsageNode? { home.children.first { $0.id == id } }
    #expect(child("/h/Library/Caches")?.previousBytes == 1_000_000_000)
    #expect(child("/h/Library/Caches")?.deltaBytes == 3_000_000_000)
    #expect(child("/h/Projects")?.deltaBytes == -10_000_000)
    // New since last time: no earlier size, and growth counted from the most it could have been.
    #expect(child("/h/Renders")?.previousBytes == nil)
    #expect(child("/h/Renders")?.deltaBytes == 350_000_000)

    let grew = second.growingFolders().map(\.id)
    // Biggest first; the home folder isn’t named because its growth is the caches’.
    #expect(grew == ["/h/Library/Caches", "/h/Renders"])

    // Unused for a year and big enough: the topmost such folder, once.
    #expect(second.unusedFolders(asOf: start + 7 * 86_400).map(\.id) == ["/h/Archive"])
    #expect(home.isUnusedOneYear(asOf: start + 7 * 86_400) == false)

    // Measuring again minutes later neither replaces the week-old baseline nor compares with itself.
    DiskUsageHistory.record(second, to: url)
    var third = usage(at: start + 7 * 86_400 + 300, caches: 4_100_000_000, projects: 1_990_000_000, extra: [fresh])
    DiskUsageHistory.annotate(&third, from: url)
    #expect(third.comparedWith == start)
    DiskUsageHistory.record(third, to: url)
    #expect(DiskUsageHistory.load(from: url).count == 2)
    // Only the last five are kept.
    for week in 2...8 {
      DiskUsageHistory.record(usage(at: start + Double(week) * 7 * 86_400, caches: 1, projects: 1), to: url)
    }
    #expect(DiskUsageHistory.load(from: url).count == DiskUsageHistory.maximumBaselines)

    // On a real folder: the newest change anywhere inside is what counts.
    let old = try write("Archive/2019/report.bin", Data(repeating: 1, count: 8192))
    let past = Date() - twoYears
    for path in [old, home2("Archive/2019"), home2("Archive")] {
      try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: path)
    }
    let root = DiskUsageMeter.Root(path: home2("Archive"), title: "Archive", depth: 2)
    let quiet = try #require(DiskUsageMeter.walk(root, protection: protection) { false })
    #expect(quiet.node.isUnusedOneYear())
    try write("Archive/2019/new.bin", Data(repeating: 2, count: 8192))
    let touched = try #require(DiskUsageMeter.walk(root, protection: protection) { false })
    #expect(!touched.node.isUnusedOneYear())
    // Measurements saved before dates were recorded still load.
    let legacy = #"{"id":"/x","title":"X","path":"/x","bytes":5,"children":[]}"#
    #expect(try JSONDecoder().decode(UsageNode.self, from: Data(legacy.utf8)).lastUsed == nil)
  }

  private func home2(_ relative: String) -> String { home + "/" + relative }

  // MARK: Resetting an app

  @Test func resettingAnAppMovesOnlyItsOwnDataAndPutsItBack() async throws {
    let bundle = home + "/Applications/Lantern.app"
    try FileManager.default.createDirectory(atPath: bundle + "/Contents/MacOS", withIntermediateDirectories: true)
    let info: [String: Any] = ["CFBundleName": "Lantern", "CFBundleExecutable": "app", "CFBundleIdentifier": "com.lanternco.lantern"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
      .write(to: URL(fileURLWithPath: bundle + "/Contents/Info.plist"))
    try Data(repeating: 1, count: 4096).write(to: URL(fileURLWithPath: bundle + "/Contents/MacOS/app"))
    let support = (try write("Library/Application Support/com.lanternco.lantern/state.db", Data(repeating: 2, count: 4096)) as NSString).deletingLastPathComponent
    let caches = (try write("Library/Caches/com.lanternco.lantern/cache.bin", Data(repeating: 3, count: 4096)) as NSString).deletingLastPathComponent
    let cloud = (try write("Library/Mobile Documents/com~apple~CloudDocs/Lantern/doc.txt", Data("mine".utf8)) as NSString).deletingLastPathComponent
    let unrelated = (try write("Library/Application Support/com.example.other/state.db", Data(repeating: 4, count: 4096)) as NSString).deletingLastPathComponent

    func appFinding(parts: [String]) -> Finding {
      var finding = Finding(
        id: "lantern", ruleID: "apps.installed", category: .installedApps, title: "Lantern", detail: "",
        paths: [bundle] + parts, bytes: 12_288, recovery: .reinstall, risk: .personal,
        owner: Owner("Lantern", bundleIDs: ["com.lanternco.lantern"]),
        method: .uninstallApp(bundleID: "com.lanternco.lantern"), autoLevel: nil, needsOwnerClosed: true
      )
      finding.app = AppDetails(
        bundleID: "com.lanternco.lantern", name: "Lantern", version: "1.0", source: .other, bundlePath: bundle,
        bundleBytes: 4096, parts: parts.map { AppDetails.Part(path: $0, label: "Data", bytes: 4096) },
        kept: [AppDetails.Kept(path: cloud, label: "iCloud Drive", reason: "Your documents")],
        lastOpened: nil, uninstaller: nil, needsAdministrator: false
      )
      return finding
    }
    // The scan’s own list, plus places a broken or hostile list might name.
    let app = appFinding(parts: [support, caches, cloud, home + "/.ssh", bundle, bundle + "/Contents", home + "/Library/Application Support"])
    let reset = try #require(Cleaner.resetFinding(for: app))
    #expect(reset.ruleID == Cleaner.resetRuleID && reset.method == .resetApp(bundleID: "com.lanternco.lantern"))
    #expect(!Planner.mayAutoSelect(reset))
    #expect(ScanEngine.windowOnlyRules.contains(reset.ruleID))

    // While the app is open, nothing moves.
    var open = reset
    open.id = "open"
    let held = try await clean([open], running: RunningApps(bundleIDs: ["com.lanternco.lantern"]))
    guard case .skipped = try #require(held.entries.first).outcome else {
      Issue.record("an open app’s data must stay, got \(String(describing: held.entries.first?.outcome))")
      return
    }
    // A path the app’s list never named is refused even if the finding names it.
    var widened = reset
    widened.id = "widened"
    widened.paths = [unrelated]
    _ = try await clean([widened])
    #expect(exists(unrelated + "/state.db"))

    let dry = try await Cleaner.resetApp("lantern", from: scan([app]), config: GladeConfig(), options: CleanOptions(dryRun: true), protection: protection, running: RunningApps())
    #expect(dry.entries.first?.outcome == .wouldRemove)
    #expect(exists(support + "/state.db"))

    let receipt = try await Cleaner.resetApp("lantern", from: scan([app]), config: GladeConfig(), options: CleanOptions(dryRun: false), protection: protection, running: RunningApps())
    let entry = try #require(receipt.entries.first)
    guard case .trashed(let locations) = entry.outcome else {
      Issue.record("the app’s data should go to the Trash, got \(entry.outcome)")
      return
    }
    #expect(Set(locations.keys.map(Protection.clean)) == Set([support, caches].map(Protection.clean)))
    #expect(!exists(support) && !exists(caches))
    // The app, the protected places and everything else are where they were.
    #expect(exists(bundle + "/Contents/Info.plist") && exists(bundle + "/Contents/MacOS/app"))
    #expect(exists(cloud + "/doc.txt") && exists(home + "/.ssh/id_ed25519") && exists(unrelated + "/state.db"))
    for path in [cloud, home + "/.ssh", bundle, bundle + "/Contents", home + "/Library/Application Support"] {
      #expect(entry.leftInPlace?[Protection.clean(path)] != nil, "\(path) should be named as left in place")
    }

    let restored = await Cleaner.restore(receipt)
    #expect(restored.restored.count == 2)
    #expect(exists(support + "/state.db") && exists(caches + "/cache.bin"))
    // An app with nothing of its own to reset has no reset to offer.
    #expect(Cleaner.resetFinding(for: appFinding(parts: [])) == nil)
  }

  // MARK: Pictures for the scan

  private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
  }

  /// A made-up picture: a sky, a few big shapes and some texture, different for each seed.
  private func picture(seed: UInt64, width: Int, height: Int) throws -> CGImage {
    var state = seed &* 0x9E37_79B9_7F4A_7C15
    func next() -> CGFloat {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return CGFloat((state >> 33) % 10_000) / 10_000
    }
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    let w = CGFloat(width), h = CGFloat(height)
    let top = CGColor(red: next(), green: next(), blue: next(), alpha: 1)
    let bottom = CGColor(red: next(), green: next(), blue: next(), alpha: 1)
    let gradient = try #require(CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1]))
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: seed == 1 ? 0 : w, y: h), options: [])
    for _ in 0..<(seed == 1 ? 6 : 14) {
      context.setFillColor(CGColor(red: next(), green: next(), blue: next(), alpha: 1))
      let rect = CGRect(x: next() * w * 0.8, y: next() * h * 0.8, width: next() * w * 0.4 + 40, height: next() * h * 0.4 + 40)
      if seed == 1 { context.fillEllipse(in: rect) } else { context.fill(rect) }
    }
    for _ in 0..<6000 {
      context.setFillColor(CGColor(red: next(), green: next(), blue: next(), alpha: 0.5))
      context.fill(CGRect(x: next() * w, y: next() * h, width: 3, height: 3))
    }
    return try #require(context.makeImage())
  }

  private func resized(_ image: CGImage, width: Int, height: Int) throws -> CGImage {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }

  private func jpeg(_ image: CGImage, quality: Double) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
