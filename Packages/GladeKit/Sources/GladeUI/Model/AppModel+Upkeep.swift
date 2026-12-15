import AppKit
import Foundation
import GladeKit

/// Upkeep jobs, disk health, connected devices, ejecting disks, the scan that runs by
/// itself every week or month, and the shortcut that opens Glade from anywhere.
extension AppModel {
  // MARK: Readings

  /// Called on every reading of the sampling loop; does work only when it’s due.
  func sampleUpkeep() async {
    let work = upkeepWork
    guard isLive else { return }
    if work.menuWatchers > 0 { sampleThroughput() }
    guard !work.busy else { return }
    work.busy = true
    defer { work.busy = false }
    let now = Date()
    // Health moves over months: read it at launch, then twice an hour.
    if work.lastDisk.map({ now.timeIntervalSince($0) > 1800 }) ?? true {
      work.lastDisk = now
      let health = await DiskHealthReader.current(now: now)
      if upkeep.diskHealth != health { upkeep.diskHealth = health }
    }
    // Accessory batteries only while someone is looking, and the slower Bluetooth
    // reading only where they’re shown: the Battery section and the menu bar.
    guard isWatched else { return }
    let shown = batteryWork.watchers > 0 || work.menuWatchers > 0
    if work.lastDevices.map({ now.timeIntervalSince($0) > (shown ? 30 : 180) }) ?? true {
      work.lastDevices = now
      let devices = await AccessoryBatteryReader.current(bluetooth: shown, now: now)
      if upkeep.accessories != devices { upkeep.accessories = devices }
    }
    await scheduledCareIfDue(now: now)
  }

  /// The menu bar popover opened: bring the Trash, the disks and the devices up to date.
  func menuAppeared() {
    upkeepWork.menuWatchers += 1
    surfaceAppeared(detail: true)
    guard isLive else { return }
    upkeep.volumes = Self.ejectableVolumes()
    upkeepWork.lastDevices = nil
    Task { await refreshTrash() }
    // A rate needs two readings; take the second a moment later rather than waiting
    // for the next round of readings.
    sampleThroughput()
    Task {
      try? await Task.sleep(for: .seconds(1))
      if upkeepWork.menuWatchers > 0 { sampleThroughput() }
    }
  }

  func menuDisappeared() {
    upkeepWork.menuWatchers = max(0, upkeepWork.menuWatchers - 1)
    surfaceDisappeared(detail: true)
    if upkeepWork.menuWatchers == 0, isLive {
      upkeepWork.lastCounters = nil
      throughput = nil
    }
  }

  /// How fast this Mac is receiving and sending, from the kernel’s own counters: no
  /// pings and no other program, so it costs next to nothing.
  private func sampleThroughput() {
    let totals = InterfaceCounters.physical().values
    let received = totals.reduce(UInt64(0)) { $0 &+ $1.received }
    let sent = totals.reduce(UInt64(0)) { $0 &+ $1.sent }
    let now = Date()
    if let last = upkeepWork.lastCounters {
      let seconds = now.timeIntervalSince(last.date)
      guard seconds >= 0.5 else { return }
      // A counter that went backwards means an interface came or went.
      if received >= last.received, sent >= last.sent {
        throughput = (Double(received - last.received) / seconds, Double(sent - last.sent) / seconds)
      }
    }
    upkeepWork.lastCounters = (now, received, sent)
  }

  /// Measures the Trash, at most every twenty seconds.
  func refreshTrash(force: Bool = false) async {
    guard isLive else { return }
    let now = Date()
    if !force, let last = upkeepWork.lastTrash, now.timeIntervalSince(last) < 20 { return }
    upkeepWork.lastTrash = now
    let config = config
    let bytes = await Task.detached(priority: .utility) { await MaintenanceRunner.trashBytes(config: config) }.value
    if upkeep.trashBytes != bytes { upkeep.trashBytes = bytes }
  }

  // MARK: Upkeep jobs

  /// Checks every upkeep job. Reads and measures only.
  public func refreshMaintenance() async {
    guard !upkeep.isChecking else { return }
    if isDemo {
      if upkeep.report == nil { upkeep.report = SampleData.sampleMaintenance() }
      return
    }
    guard isLive else { return }
    upkeep.isChecking = true
    let config = config
    let report = await Task.detached(priority: .userInitiated) { await MaintenanceRunner.report(config: config) }.value
    upkeep.report = report
    upkeep.trashBytes = report.task(.trash)?.bytes ?? 0
    upkeepWork.lastTrash = Date()
    upkeep.isChecking = false
  }

  /// Carries out one upkeep job. The window and the menu bar ask the person first for
  /// the two that can’t be taken back.
  @discardableResult
  public func runMaintenance(_ kind: MaintenanceTask.Kind, item: String? = nil) async -> MaintenanceResult {
    if isDemo || !isLive {
      let result = MaintenanceResult(task: kind, dryRun: true, succeeded: true, message: "Sample data: nothing was changed.")
      upkeep.lastResult = result
      return result
    }
    guard upkeep.running == nil else {
      return MaintenanceResult(task: kind, dryRun: true, succeeded: false, message: "Another job is still running.")
    }
    upkeep.running = kind.rawValue
    defer { upkeep.running = nil }
    Log.info(.system, "Upkeep asked for: \(kind.rawValue)")
    let result: MaintenanceResult
    switch kind {
    case .diagnose:
      await refreshMaintenance()
      let notable = upkeep.report?.findings.filter { $0.severity != .info }.count ?? 0
      result = MaintenanceResult(
        task: .diagnose, dryRun: false, succeeded: true,
        message: notable == 0 ? "Nothing unusual was found." : "\(notable) \(notable == 1 ? "thing" : "things") worth a look."
      )
    case .helpers:
      result = await MaintenanceRunner.restartHelpers(dryRun: false, only: item)
      await refreshApps()
    case .dns:
      result = await MaintenanceRunner.flushDNS(dryRun: false)
    case .spotlight:
      let opened = NSWorkspace.shared.open(MaintenanceRunner.spotlightSettingsURL)
      result = MaintenanceResult(
        task: .spotlight, dryRun: false, succeeded: opened,
        message: opened ? "System Settings is open at Spotlight. Add the folders under Search Privacy." : "System Settings couldn’t be opened."
      )
    case .snapshots:
      result = await MaintenanceRunner.thinSnapshots(dryRun: false)
    case .trash:
      let config = config
      result = await MaintenanceRunner.emptyTrash(dryRun: false, initiator: .user, config: config)
      if result.succeeded {
        upkeep.trashBytes = 0
        // The last scan’s Trash finding is gone with it.
        if var remaining = scan, remaining.findings.contains(where: { $0.ruleID == "trash.user" }) {
          remaining.findings.removeAll { $0.ruleID == "trash.user" }
          Task { await PersistenceWriter.shared.saveScan(remaining) }
          scan = remaining
          rebuildPlan()
        }
        refreshReceipts()
      }
    }
    upkeep.lastResult = result
    if kind != .diagnose, kind != .spotlight {
      // Show the outcome on its card straight away, then check everything again.
      if var report = upkeep.report, let index = report.tasks.firstIndex(where: { $0.id == kind }) {
        report.tasks[index].lastRun = result.date
        report.tasks[index].lastResult = result.message
        upkeep.report = report
      }
      Task { await refreshMaintenance() }
    }
    return result
  }

  // MARK: Ejecting

  /// Drives, cards and disk images that can be ejected. The startup disk and anything
  /// that isn’t mounted under /Volumes is never listed.
  static func ejectableVolumes() -> [EjectableVolume] {
    let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsRootFileSystemKey]
    let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
    return urls.compactMap { url in
      guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
      let path = url.standardizedFileURL.path
      guard values.volumeIsRootFileSystem != true, path != "/", path.hasPrefix("/Volumes/") else { return nil }
      guard values.volumeIsEjectable == true || values.volumeIsRemovable == true || values.volumeIsInternal == false else { return nil }
      return EjectableVolume(path: path, name: values.volumeName ?? url.lastPathComponent)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// Ejects a disk the way Finder does. Checked again here, so only something still in
  /// the list can go.
  func eject(_ volume: EjectableVolume) async -> String {
    if isDemo { return "Sample data: nothing was changed." }
    guard Self.ejectableVolumes().contains(volume) else {
      upkeep.volumes = Self.ejectableVolumes()
      return "\(volume.name) is no longer connected."
    }
    let url = URL(fileURLWithPath: volume.path, isDirectory: true)
    let failure: String? = await Task.detached(priority: .userInitiated) {
      do {
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        return nil
      } catch {
        return error.localizedDescription
      }
    }.value
    upkeep.volumes = Self.ejectableVolumes()
    if let failure {
      Log.warning(.system, "Couldn’t eject a disk: \(failure)")
      return "\(volume.name) couldn’t be ejected: \(failure)"
    }
    Log.info(.system, "Ejected a disk from the menu bar")
    return "\(volume.name) was ejected."
  }

  // MARK: The scan that runs by itself

  /// Runs a scan when one is owed and nobody is using Glade, then says so only when
  /// there’s a worthwhile amount to clear. It looks; it never removes anything.
  private func scheduledCareIfDue(now: Date) async {
    let care = config.automation.scheduledCare
    let work = upkeepWork
    guard isLive, !isDemo, config.automation.enabled, !work.scheduledScanRunning, !isScanning, !isCleaning,
      upkeepWork.menuWatchers == 0, now.timeIntervalSince(work.started) > 90,
      care.isDue(now: now, lastScan: scan?.finished)
    else { return }
    // Someone looking at the window would see their list change under them.
    guard !isWindowWatched else { return }
    work.scheduledScanRunning = true
    defer { work.scheduledScanRunning = false }
    Log.info(.automation, "Scheduled scan started (\(care.schedule.rawValue))")
    let config = config
    let result = await ScanEngine.run(config: config)
    Task { await PersistenceWriter.shared.saveScan(result) }
    adopt(result)
    self.config.automation.scheduledCare.lastScheduledScan = Date()
    let plan = Planner.plan(scan: result, level: config.level, config: config)
    let reclaimable = plan.selectedBytes
    Log.info(.automation, "Scheduled scan finished: \(Format.bytes(reclaimable)) could be cleared at \(config.level.rawValue)")
    guard care.shouldNotify(reclaimableBytes: reclaimable) else { return }
    await Notifier.post(
      title: "\(Format.bytes(reclaimable)) can be cleared",
      body: "\(Brand.name)’s \(care.schedule == .weekly ? "weekly" : "monthly") scan found it. Nothing has been removed.",
      kind: "scheduledScan"
    )
  }

  // MARK: The shortcut that works everywhere

  /// Registers the person’s shortcut for opening Glade from any app, or removes it.
  func applyGlobalShortcut() {
    guard isLive, !isDemo else { return }
    let wanted = config.shortcuts.menuBarGlobal
    guard GlobalHotkey.shared.registered != wanted else { return }
    GlobalHotkey.shared.set(wanted) { [weak self] in
      // The menu bar popover when the item is showing; otherwise the window.
      if let button = GlobalHotkey.menuBarButton {
        button.performClick(nil)
      } else if let self {
        NSWorkspace.shared.open(self.section.link)
      }
    }
  }
}
