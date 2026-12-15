import Foundation
import GladeKit

/// Made-up upkeep, disk health and connected devices for snapshots and screenshots.
/// Nothing here is read from the Mac it runs on.
extension SampleData {
  public static func sampleUpkeep(now: Date = Date()) -> UpkeepState {
    var state = UpkeepState()
    state.diskHealth = DiskHealth(
      status: .verified, model: "APPLE SSD AP0512Z", interface: "Apple Fabric", temperatureC: 34,
      percentUsed: 4, availableSpare: 100, powerOnHours: 1_842
    )
    state.accessories = [
      AccessoryBattery(id: "sample-airpods", name: "AirPods Pro", kind: .airpods, percent: 84, leftPercent: 84, rightPercent: 88, casePercent: 62),
      AccessoryBattery(id: "sample-mouse", name: "Magic Mouse", kind: .mouse, percent: 71),
      AccessoryBattery(id: "sample-keyboard", name: "Magic Keyboard", kind: .keyboard, percent: 100, isCharging: true),
      AccessoryBattery(id: "sample-trackpad", name: "Magic Trackpad", kind: .trackpad, percent: 16),
    ]
    state.trashBytes = 3_420_000_000
    state.volumes = [EjectableVolume(path: "/Volumes/Backup", name: "Backup")]
    state.report = sampleMaintenance(now: now)
    return state
  }

  public static func sampleMaintenance(now: Date = Date()) -> MaintenanceReport {
    let findings = [
      DiagnosisFinding(
        area: .memory, severity: .warning, title: "A macOS helper is using unusually high memory",
        detail: "Wi-Fi (2.1 GB) is far above its usual size.", nextStep: "Restarting it gives the memory back."
      ),
      DiagnosisFinding(
        area: .spotlight, severity: .warning, title: "Spotlight is indexing 61,400 files in folders that change all day",
        detail: "~/Developer (48,200 files) and ~/.gradle (13,200 files) are re-read every time something in them changes.",
        nextStep: "Keep them out of Spotlight."
      ),
      DiagnosisFinding(
        area: .memory, severity: .info, title: "2 idle simulators holding 3.4 GB",
        detail: "Booted simulators hold memory even when unused.", nextStep: "Shut down the idle ones."
      ),
    ]
    let tasks = [
      MaintenanceTask(
        id: .diagnose, title: "Diagnose This Mac", state: .attention, badge: "3 to look at",
        detail: "A macOS helper is using unusually high memory",
        items: findings.enumerated().map { MaintenanceTask.Item(id: "finding-\($0.offset)", title: $0.element.title, detail: $0.element.detail) },
        action: "Diagnose", lastRun: now.addingTimeInterval(-40)
      ),
      MaintenanceTask(
        id: .helpers, title: "Restart Leaking macOS Helpers", state: .attention, badge: "1 to restart",
        detail: "macOS opens each one again by itself, at its usual size.",
        bytes: 1_700_000_000, measure: "1.7 GB to give back",
        items: [MaintenanceTask.Item(id: "com.apple.wifi.wifiagent", title: "Wi-Fi", detail: "2.1 GB, usually under 400 MB", bytes: 2_100_000_000)],
        action: "Restart", lastRun: now.addingTimeInterval(-9 * 86_400), lastResult: "Restarted Wi-Fi; macOS opens it again."
      ),
      MaintenanceTask(
        id: .dns, title: "Flush DNS Cache", state: .ready, badge: "Ready",
        detail: "Forgets saved website addresses, which helps when a site won’t load or has moved.",
        action: "Flush", lastRun: now.addingTimeInterval(-3 * 86_400), lastResult: "Saved website addresses were cleared."
      ),
      MaintenanceTask(
        id: .spotlight, title: "Spotlight Indexing Hotspots", state: .attention, badge: "2 folders",
        detail: "Search keeps re-reading 61,400 files in folders that change all day. Keeping them out of Spotlight stops that.",
        measure: "61,400 files",
        items: [
          MaintenanceTask.Item(id: "~/Developer", title: "Developer repositories", detail: "~/Developer · 48,200 files"),
          MaintenanceTask.Item(id: "~/.gradle", title: "Gradle cache", detail: "~/.gradle · 13,200 files"),
        ],
        action: "Open Spotlight Privacy…"
      ),
      MaintenanceTask(
        id: .snapshots, title: "Local Snapshots & Purgeable Space", state: .ready, badge: "4 snapshots",
        detail: "Time Machine keeps recent copies on this disk and gives the space back when it’s needed. Thinning asks for it now.",
        bytes: 18_600_000_000, measure: "18.6 GB purgeable",
        items: [
          MaintenanceTask.Item(id: "tm-1", title: "Time Machine local snapshot", detail: "Today, 09:12"),
          MaintenanceTask.Item(id: "tm-2", title: "Time Machine local snapshot", detail: "Today, 08:12"),
          MaintenanceTask.Item(id: "tm-3", title: "Time Machine local snapshot", detail: "Yesterday, 22:40"),
          MaintenanceTask.Item(id: "os-1", title: "macOS system snapshot", detail: "Looked after by macOS"),
        ],
        action: "Thin Local Snapshots…", confirms: true
      ),
      MaintenanceTask(
        id: .trash, title: "Empty Trash", state: .ready, badge: "3.42 GB",
        detail: "Things you’ve already thrown away. Emptying it removes them for good.",
        bytes: 3_420_000_000, action: "Empty Trash…", confirms: true,
        lastRun: now.addingTimeInterval(-21 * 86_400), lastResult: "The Trash was emptied: 5.1 GB given back."
      ),
    ]
    return MaintenanceReport(date: now.addingTimeInterval(-40), tasks: tasks, findings: findings)
  }
}
