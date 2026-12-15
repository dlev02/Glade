import Foundation

/// Sorts pictures into sets worth showing: ones that look almost the same, bursts shot
/// within seconds of each other, and old screenshots by month. Works on what the scan
/// recorded about each picture and never touches a file.
enum PhotoGrouping {
  enum Kind: Sendable, Equatable {
    case similar
    case burst
    case screenshots
  }

  struct Group: Sendable {
    var kind: Kind
    /// For similar pictures and bursts: the person’s own copies, best first, then any
    /// an app keeps. For screenshots: newest first.
    var members: [PhotoSample]
    /// "2026-03", for a month of screenshots.
    var month: String?
  }

  /// Pictures closer than this look the same to a person.
  static let similarDistance: Float = 0.28
  /// Shots in a burst may differ a little more: something in them is moving.
  static let burstDistance: Float = 0.35
  static let burstGap: TimeInterval = 5
  static let burstMinimum = 3
  static let screenshotAge: TimeInterval = 90 * 86_400
  /// Up to this many pictures are each compared with every other. Beyond it they are
  /// compared with pictures of the same shape taken around the same time.
  static let pairwiseLimit = 2500
  static let window = 300

  static func groups(_ samples: [PhotoSample], now: Date, isCancelled: () -> Bool = { false }) -> [Group] {
    var groups: [Group] = []
    let ordered = samples.sorted { $0.path < $1.path }

    // Old screenshots, a month at a time. Screenshots of the same window look alike
    // on purpose, so they are never compared with each other.
    let old = ordered.filter { $0.isScreenshot && $0.managedBy == nil && now.timeIntervalSince($0.taken) >= screenshotAge }
    for (month, members) in Dictionary(grouping: old, by: { monthKey($0.taken) }).sorted(by: { $0.key > $1.key }) {
      groups.append(Group(kind: .screenshots, members: members.sorted { $0.taken > $1.taken }, month: month))
    }

    // Byte-for-byte copies are the duplicate scan’s business: one stands for them all.
    var photos: [PhotoSample] = []
    for (_, same) in Dictionary(grouping: ordered.filter { !$0.isScreenshot }, by: \.fingerprint) {
      if let first = same.sorted(by: representativeFirst).first { photos.append(first) }
    }
    photos.sort { ($0.taken, $0.path) < ($1.taken, $1.path) }

    // Bursts: runs of the person’s own shots a few seconds apart that look alike.
    var inBurst = Set<String>()
    var run: [PhotoSample] = []
    func closeRun() {
      if run.count >= burstMinimum {
        groups.append(Group(kind: .burst, members: ranked(run)))
        inBurst.formUnion(run.map(\.path))
      }
      run = []
    }
    for photo in photos where photo.managedBy == nil {
      if let last = run.last,
         photo.taken.timeIntervalSince(last.taken) <= burstGap,
         VectorMath.distance(photo.vector, last.vector) < burstDistance {
        run.append(photo)
      } else {
        closeRun()
        run = [photo]
      }
    }
    closeRun()

    // Everything else: sets of pictures that look almost the same.
    let rest = photos.filter { !inBurst.contains($0.path) && !$0.vector.isEmpty }
    var parent = Array(rest.indices)
    func find(_ index: Int) -> Int {
      var root = index
      while parent[root] != root { root = parent[root] }
      var node = index
      while parent[node] != root { (node, parent[node]) = (parent[node], root) }
      return root
    }
    forEachPair(rest, isCancelled: isCancelled) { a, b in
      guard rest[a].vector.count == rest[b].vector.count,
            VectorMath.distance(rest[a].vector, rest[b].vector) < similarDistance else { return }
      let ra = find(a), rb = find(b)
      if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
    }
    if isCancelled() { return [] }
    var sets: [Int: [PhotoSample]] = [:]
    for index in rest.indices { sets[find(index), default: []].append(rest[index]) }
    for (_, set) in sets.sorted(by: { $0.key < $1.key }) where set.count >= 2 {
      let close = aroundCentre(set)
      let own = close.filter { $0.managedBy == nil }
      guard own.count >= 2 else { continue }
      groups.append(Group(kind: .similar, members: ranked(own) + close.filter { $0.managedBy != nil }))
    }
    return groups
  }

  /// The best shot first: the most detail, then the one macOS rates highest, then the
  /// original rather than a copy, then the bigger file, then the earlier one.
  static func ranked(_ photos: [PhotoSample]) -> [PhotoSample] {
    photos.sorted { a, b in
      let ka = key(a), kb = key(b)
      if ka.detail != kb.detail { return ka.detail > kb.detail }
      if ka.score != kb.score { return ka.score > kb.score }
      if ka.isCopy != kb.isCopy { return !ka.isCopy }
      if a.length != b.length { return a.length > b.length }
      if a.taken != b.taken { return a.taken < b.taken }
      return a.path < b.path
    }
  }

  /// Resolution in steps of about a tenth, so a pixel or two’s difference doesn’t
  /// decide, and the score in steps of a fiftieth.
  private static func key(_ photo: PhotoSample) -> (detail: Int, score: Int, isCopy: Bool) {
    let detail = photo.pixels > 0 ? Int((log(Double(photo.pixels)) / log(1.1)).rounded()) : 0
    let score = photo.score.map { Int(($0 * 50).rounded()) } ?? Int.min
    return (detail, score, DuplicateScanner.isCopyName(photo.path))
  }

  private static func representativeFirst(_ a: PhotoSample, _ b: PhotoSample) -> Bool {
    if (a.managedBy == nil) != (b.managedBy == nil) { return a.managedBy == nil }
    let ca = DuplicateScanner.isCopyName(a.path), cb = DuplicateScanner.isCopyName(b.path)
    if ca != cb { return !ca }
    if a.created != b.created { return a.created < b.created }
    if a.path.count != b.path.count { return a.path.count < b.path.count }
    return a.path < b.path
  }

  /// A chain of near matches can drift: A like B, B like C, but A nothing like C.
  /// Keeps the pictures close to the one in the middle of the set.
  private static func aroundCentre(_ set: [PhotoSample]) -> [PhotoSample] {
    guard set.count > 2 else { return set }
    var best = 0
    var bestTotal = Float.greatestFiniteMagnitude
    for index in set.indices {
      let total = set.reduce(Float(0)) { $0 + VectorMath.distance(set[index].vector, $1.vector) }
      if total < bestTotal { (best, bestTotal) = (index, total) }
    }
    let centre = set[best]
    return set.filter { VectorMath.distance(centre.vector, $0.vector) < similarDistance * 1.25 }
  }

  /// Which pictures to compare. Every pair when there are few; otherwise pictures of
  /// the same shape (or nearly) that were taken near each other in time.
  private static func forEachPair(_ photos: [PhotoSample], isCancelled: () -> Bool, _ body: (Int, Int) -> Void) {
    let count = photos.count
    guard count > pairwiseLimit else {
      for a in 0..<count {
        if a & 0x3F == 0, isCancelled() { return }
        for b in (a + 1)..<count { body(a, b) }
      }
      return
    }
    var byShape: [Int: [Int]] = [:]
    for index in photos.indices { byShape[shapeKey(photos[index]), default: []].append(index) }
    for shape in byShape.keys.sorted() {
      let indices = ((byShape[shape] ?? []) + (byShape[shape + 1] ?? []))
        .sorted { (photos[$0].taken, photos[$0].path) < (photos[$1].taken, photos[$1].path) }
      let reach = indices.count <= pairwiseLimit ? indices.count : window
      for position in indices.indices {
        if position & 0x3F == 0, isCancelled() { return }
        let end = min(indices.count, position + 1 + reach)
        guard position + 1 < end else { continue }
        for other in (position + 1)..<end { body(indices[position], indices[other]) }
      }
    }
  }

  private static func shapeKey(_ photo: PhotoSample) -> Int {
    Int((min(4, max(0.25, photo.aspect)) * 10).rounded())
  }

  static func monthKey(_ date: Date) -> String {
    let parts = Calendar.current.dateComponents([.year, .month], from: date)
    return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
  }

  /// "March 2026" for "2026-03".
  static func monthName(_ key: String) -> String {
    let parts = key.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)) else {
      return key
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_GB")
    formatter.dateFormat = "MMMM yyyy"
    return formatter.string(from: date)
  }
}
