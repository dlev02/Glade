import Foundation
import GladeKit

/// Sets of copies (identical files, photos that look alike, bursts, old screenshots):
/// choosing which one stays and which go. The choice changes the finding in the scan
/// held in memory, and `Cleaner` checks it again when the clean runs.
extension AppModel {
  /// Keeps a different copy, or changes which of the others go. Returns why it can’t.
  public func chooseCopies(of id: String, keep: String?, remove: [String]?) async -> String? {
    guard !isCleaning else { return "A clean is already running." }
    guard var current = scan, let index = current.findings.firstIndex(where: { $0.id == id }) else {
      return "That item is no longer in the list. Scan again."
    }
    switch CopyChoice.apply(current.findings[index], keep: keep, remove: remove) {
    case .failure(let refusal):
      Log.info(.safety, "Copy choice refused: \(refusal.reason)")
      return refusal.reason
    case .success(let finding):
      current.findings[index] = finding
      scan = current
      if isLive { await PersistenceWriter.shared.saveScan(current) }
      return nil
    }
  }

  /// Whether the window may be shown a small copy of this picture: only ones the
  /// current scan lists in a set.
  func mayShowPicture(_ path: String) -> Bool {
    if extras.shownPictures?.revision != scanRevision {
      let paths = Set((scan?.findings ?? []).flatMap { $0.duplicateCopies?.map(\.path) ?? [] })
      extras.shownPictures = (scanRevision, paths)
    }
    return extras.shownPictures?.paths.contains(path) ?? false
  }

  /// A drawn stand-in for a sample picture; sample paths are never read from the disk.
  func samplePicture(path: String, side: Int) -> Data? {
    for finding in scan?.findings ?? [] {
      guard let copies = finding.duplicateCopies, let index = copies.firstIndex(where: { $0.path == path }) else { continue }
      let copy = copies[index]
      let isScreenshot = finding.category == .screenshots
      let size = Self.fitted(width: copy.pixelWidth ?? 4, height: copy.pixelHeight ?? 3, side: side)
      return SamplePicture.png(
        scene: isScreenshot ? path : finding.id, variant: index, screenshot: isScreenshot, width: size.width, height: size.height
      )
    }
    return nil
  }

  func samplePicture(asset id: String, side: Int) -> Data? {
    for group in extras.photoGroups ?? [] {
      guard let index = group.items.firstIndex(where: { $0.id == id }) else { continue }
      let item = group.items[index]
      let isScreenshot = group.kind == .screenshots
      let size = Self.fitted(width: item.pixelWidth, height: item.pixelHeight, side: side)
      return SamplePicture.png(
        scene: isScreenshot ? id : group.id, variant: index, screenshot: isScreenshot, width: size.width, height: size.height
      )
    }
    return nil
  }

  private static func fitted(width: Int, height: Int, side: Int) -> (width: Int, height: Int) {
    let long = Double(max(width, height, 1))
    return (max(16, Int(Double(width) / long * Double(side))), max(16, Int(Double(height) / long * Double(side))))
  }

  /// Adds a finding only the window can make (resetting an app, a chosen plug-in) to
  /// the scan held in memory and points the next clean at it.
  func focusClean(onWindowOnly finding: Finding) -> String? {
    if let blocker = finding.blockers.first { return blocker.detail }
    var base = scan ?? ScanResult(
      id: PickedFolder.scanPrefix + UUID().uuidString, started: Date(), finished: Date(), volume: .current(),
      findings: [], skipped: [], timings: [:], hasFullDiskAccess: hasFullDiskAccess
    )
    base.findings.removeAll { $0.id == finding.id }
    base.findings.append(finding)
    scan = base
    if plan == nil { rebuildPlan() }
    focusClean(on: [finding.id])
    return nil
  }

  /// Offers to reset an installed app: its data goes to the Trash and the app stays.
  /// Returns why it can’t, or `nil` when the clean sheet can open.
  public func resetApp(_ id: String) -> String? {
    guard !isCleaning else { return "A clean is already running." }
    guard let app = scan?.finding(id), app.isApp else { return "That app is no longer in the list. Scan again." }
    guard let finding = Cleaner.resetFinding(for: app) else { return "\(app.title) keeps nothing in your home folder to reset." }
    return focusClean(onWindowOnly: finding)
  }

  /// Offers to move a plug-in the person chose to the Trash.
  public func pickPlugin(_ path: String) async -> String? {
    guard !isCleaning else { return "A clean is already running." }
    guard let item = extras.extensions?.first(where: { $0.path == path }), item.removable else {
      return "Glade can only remove plug-ins in your own Library."
    }
    if isDemo {
      return focusClean(onWindowOnly: Finding(
        id: Finding.makeID(rule: ExtensionsScanner.pluginRuleID, path: path), ruleID: ExtensionsScanner.pluginRuleID,
        category: .extensions, title: item.name, detail: "A plug-in you chose. It goes to the Trash, so you can put it back.",
        paths: [path], bytes: item.bytes ?? 0, recovery: .reinstall, risk: .personal, method: .trash, autoLevel: nil
      ))
    }
    let config = config
    let result = await Task.detached(priority: .userInitiated) {
      ExtensionsScanner.finding(for: path, protection: Protection(config: config))
    }.value
    switch result {
    case .failure(let error): return error.reason
    case .success(let finding): return focusClean(onWindowOnly: finding)
    }
  }
}
