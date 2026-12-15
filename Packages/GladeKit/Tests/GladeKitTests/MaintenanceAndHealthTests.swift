import Foundation
import Testing
@testable import GladeKit

/// The readers that turn what macOS prints into disk health and accessory batteries,
/// settings written by older versions, and the upkeep jobs’ promise to change nothing
/// on a dry run. Every name and number here is made up.
extension DiskFixtureTests {
  @Suite struct MaintenanceAndHealthTests {
    // MARK: Disk health

    private let volume: [String: Any] = [
      "DeviceIdentifier": "disk3s1s1",
      "BusProtocol": "Apple Fabric",
      "MediaName": "",
      "SMARTStatus": "Verified",
      "APFSPhysicalStores": [["APFSPhysicalStore": "disk0s2"]],
    ]
  }
}

extension DiskFixtureTests.MaintenanceAndHealthTests {
  @Test func diskHealthReadsAnAppleSolidStateDisk() {
    let physical: [String: Any] = [
      "MediaName": "EXAMPLE SSD 1024",
      "BusProtocol": "Apple Fabric",
      "SMARTStatus": "Verified",
      "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": [
        "TEMPERATURE": 309, "PERCENTAGE_USED": 12, "AVAILABLE_SPARE": 100, "POWER_ON_HOURS_0": 4047, "POWER_ON_HOURS_1": 0,
      ],
    ]
    #expect(DiskHealthReader.physicalDisk(volume) == "disk0")
    let health = DiskHealthReader.parse(volume: volume, physical: physical)
    #expect(health.status == .verified)
    #expect(health.model == "EXAMPLE SSD 1024")
    #expect(health.interface == "Apple Fabric")
    #expect(health.temperatureC == 36)
    #expect(health.percentUsed == 12)
    #expect(health.availableSpare == 100)
    #expect(health.powerOnHours == 4047)
    #expect(health.summary == "Healthy · 12% of its life used")
    #expect(!health.isWorn)
  }

  @Test func diskHealthSurvivesMissingAndOddAnswers() {
    // Nothing at all.
    #expect(DiskHealthReader.parse(volume: nil, physical: nil).status == .unknown)
    // An external disk that doesn’t report: no status key, no details.
    let silent = DiskHealthReader.parse(volume: ["BusProtocol": "USB", "MediaName": "Example Portable"], physical: nil)
    #expect(silent.status == .unsupported)
    #expect(silent.temperatureC == nil && silent.percentUsed == nil && silent.powerOnHours == nil)
    #expect(DiskHealthReader.parse(volume: ["SMARTStatus": "Not Supported"], physical: nil).status == .unsupported)
    // A word this version doesn’t know is unknown, not healthy.
    #expect(DiskHealthReader.parse(volume: ["SMARTStatus": "Mostly Fine"], physical: nil).status == .unknown)
    // Failing says so plainly.
    let failing = DiskHealthReader.parse(volume: ["SMARTStatus": "Failing"], physical: nil)
    #expect(failing.status == .failing && failing.label == "Failing" && failing.summary.contains("Back up"))
    // Details of the wrong type or out of range are dropped, not trusted.
    let odd = DiskHealthReader.parse(
      volume: ["SMARTStatus": "Verified", "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": ["TEMPERATURE": "warm", "AVAILABLE_SPARE": 250, "PERCENTAGE_USED": -4, "POWER_ON_HOURS_0": -1]],
      physical: nil
    )
    #expect(odd.status == .verified)
    #expect(odd.temperatureC == nil && odd.availableSpare == nil && odd.percentUsed == nil && odd.powerOnHours == nil)
    // Kelvin, Celsius and nonsense.
    #expect(DiskHealthReader.celsius(311) == 38)
    #expect(DiskHealthReader.celsius(41) == 41)
    #expect(DiskHealthReader.celsius(9000) == nil)
    // A worn disk is still verified, but flagged.
    let worn = DiskHealthReader.parse(
      volume: ["SMARTStatus": "Verified", "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": ["PERCENTAGE_USED": 97, "AVAILABLE_SPARE": 60]], physical: nil
    )
    #expect(worn.isWorn && worn.label == "Worn")
    // Property lists that aren’t dictionaries don’t crash.
    #expect(DiskHealthReader.dictionary(Data("not a plist".utf8)) == nil)
  }

  @Test func onlyDiskIdentifiersAreHandedBackToDiskutil() {
    #expect(DiskHealthReader.wholeDisk("disk0s2") == "disk0")
    #expect(DiskHealthReader.wholeDisk("disk12") == "disk12")
    #expect(DiskHealthReader.wholeDisk("disk3s1s1") == "disk3")
    #expect(DiskHealthReader.wholeDisk("/Volumes/Example") == nil)
    #expect(DiskHealthReader.wholeDisk("disk0; rm") == nil)
    #expect(DiskHealthReader.wholeDisk("disk") == nil)
    #expect(DiskHealthReader.physicalDisk(["APFSPhysicalStores": [["APFSPhysicalStore": "-plist"]]]) == nil)
    #expect(DiskHealthReader.physicalDisk([:]) == nil)
  }

  // MARK: Accessory batteries

  @Test func registryBatteriesCoverAppleMouseTrackpadAndKeyboard() {
    let entries: [[String: Any]] = [
      ["Product": "Example Magic Mouse", "BatteryPercent": 82, "Transport": "Bluetooth", "DeviceAddress": "00-11-22-33-44-55"],
      ["Product": "Example Magic Trackpad", "BatteryPercent": 15, "Transport": "Bluetooth Low Energy", "DeviceAddress": "00-11-22-33-44-66"],
      ["Product": "Example Magic Keyboard", "BatteryPercent": 100, "Transport": "USB", "DeviceAddress": "00-11-22-33-44-77"],
      // The built-in keyboard and anything without a charge are left out.
      ["Product": "Apple Internal Keyboard / Trackpad", "Transport": "FIFO"],
      ["Product": "Apple Internal Keyboard / Trackpad", "BatteryPercent": 50, "Transport": "FIFO"],
      ["Product": "Example Receiver", "Transport": "USB"],
      ["Product": "Example Broken", "BatteryPercent": 400, "Transport": "Bluetooth"],
      ["BatteryPercent": 40],
    ]
    let found = AccessoryBatteryReader.parse(registry: entries)
    #expect(found.map(\.kind) == [.mouse, .trackpad, .keyboard])
    #expect(found.map(\.percent) == [82, 15, 100])
    #expect(found[1].isLow)
    // Plugged in over USB means charging, and a charging device is never "low".
    #expect(found[2].isCharging && !found[0].isCharging)
    // Identifiers never carry the address.
    #expect(found.allSatisfy { !$0.id.contains("00-11-22") && $0.id.hasPrefix("hid:") })
    #expect(Set(found.map(\.id)).count == 3)
  }

  @Test func bluetoothProfileGivesEarbudsLeftRightAndCase() {
    let json = """
      {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[
        {"Example AirPods Pro":{"device_address":"AA:BB:CC:00:00:01","device_batteryLevelCase":"71%","device_batteryLevelLeft":"67%","device_batteryLevelRight":"77%","device_minorType":"Headphones"}},
        {"Example Headset":{"device_address":"AA:BB:CC:00:00:02","device_batteryLevelMain":"48%","device_minorType":"Headset"}},
        {"Example Keys":{"device_address":"AA:BB:CC:00:00:03","device_minorType":"Keyboard"}},
        {"Example Magic Mouse":{"device_address":"AA:BB:CC:00:00:04","device_batteryLevelMain":"80%","device_minorType":"Mouse"}}
      ],
      "device_not_connected":[
        {"Example Old Buds":{"device_address":"AA:BB:CC:00:00:05","device_batteryLevelLeft":"100%","device_batteryLevelRight":"100%"}}
      ]}]}
      """
    let found = AccessoryBatteryReader.parse(bluetoothJSON: json)
    #expect(found.map(\.name) == ["Example AirPods Pro", "Example Headset", "Example Magic Mouse"])
    let pods = found[0]
    #expect(pods.kind == .airpods)
    #expect(pods.leftPercent == 67 && pods.rightPercent == 77 && pods.casePercent == 71)
    // The lower earbud is the one that runs out first.
    #expect(pods.percent == 67)
    #expect(found[1].kind == .headphones && found[1].percent == 48 && found[1].leftPercent == nil)
    #expect(found.allSatisfy { !$0.id.contains("AA:BB") })

    // A mouse the registry already reported isn’t listed twice; the earbuds are added.
    let registry = AccessoryBatteryReader.parse(registry: [["Product": "Example Magic Mouse", "BatteryPercent": 82, "Transport": "Bluetooth", "DeviceAddress": "aa-bb-cc-00-00-04"]])
    let merged = AccessoryBatteryReader.merge(registry, found)
    #expect(merged.map(\.name) == ["Example Magic Mouse", "Example AirPods Pro", "Example Headset"])
    #expect(merged[0].percent == 82)

    // Anything that isn’t the expected shape gives nothing, quietly.
    #expect(AccessoryBatteryReader.parse(bluetoothJSON: "").isEmpty)
    #expect(AccessoryBatteryReader.parse(bluetoothJSON: "{\"SPBluetoothDataType\":\"off\"}").isEmpty)
    #expect(AccessoryBatteryReader.parse(bluetoothJSON: "{\"SPBluetoothDataType\":[{\"device_connected\":[{\"Example\":\"text\"}]}]}").isEmpty)
    #expect(AccessoryBatteryReader.percent("n/a") == nil && AccessoryBatteryReader.percent("101%") == nil)
  }

  // MARK: Settings from older versions

  @Test func settingsWrittenBeforeShortcutsAndScheduledScansStillLoad() throws {
    // A settings file from a version that had neither.
    let old = """
      {"level":"careful","keepRunning":["Example App"],"trashEverything":true,
       "automation":{"enabled":true,"storageFreeGB":35,"autoCleanOnLowStorage":true,"quietMinutes":90}}
      """
    let config = try JSONDecoder().decode(GladeConfig.self, from: Data(old.utf8))
    #expect(config.level == .careful && config.keepRunning == ["Example App"] && config.trashEverything)
    #expect(config.automation.storageFreeGB == 35 && config.automation.autoCleanOnLowStorage && config.automation.quietMinutes == 90)
    // The new settings take their defaults: nothing scheduled, nothing global.
    #expect(config.automation.scheduledCare == ScheduledCareSettings())
    #expect(config.automation.scheduledCare.schedule == .off && config.automation.scheduledCare.notifyMinGB == 5)
    #expect(config.shortcuts == ShortcutSettings())
    #expect(config.shortcuts.menuBarGlobal == nil)
    #expect(config.shortcuts.quickOpen.display == "⌘K" && config.shortcuts.scan.display == "⌘R" && config.shortcuts.deepScan.display == "⇧⌘R")

    // What’s written now reads back the same, with either date style.
    var changed = config
    changed.shortcuts.menuBarGlobal = ShortcutSettings.suggestedGlobal
    changed.automation.scheduledCare = ScheduledCareSettings(schedule: .weekly, lastScheduledScan: Date(timeIntervalSince1970: 1_780_000_000), notifyMinGB: 12)
    let plain = try JSONDecoder().decode(GladeConfig.self, from: JSONEncoder().encode(changed))
    #expect(plain == changed)
    let dated = try JSONFiles.decoder().decode(GladeConfig.self, from: JSONFiles.encoder().encode(changed))
    #expect(dated == changed)
    #expect(plain.shortcuts.menuBarGlobal?.display == "⌥⌘G")

    // A damaged shortcut or schedule falls back by itself and keeps everything else.
    let damaged = """
      {"level":"aggressive","shortcuts":{"quickOpen":{"key":"£"},"scan":"⌘R","menuBarGlobal":{"key":"g","shift":true}},
       "automation":{"storageFreeGB":12,"scheduledCare":{"schedule":"fortnightly","lastScheduledScan":"soon","notifyMinGB":-3}}}
      """
    let repaired = try JSONDecoder().decode(GladeConfig.self, from: Data(damaged.utf8))
    #expect(repaired.level == .aggressive && repaired.automation.storageFreeGB == 12)
    #expect(repaired.shortcuts == ShortcutSettings())
    #expect(repaired.automation.scheduledCare.schedule == .off)
    #expect(repaired.automation.scheduledCare.lastScheduledScan == nil)
    #expect(repaired.automation.scheduledCare.notifyMinGB == 1)
  }

  @Test func shortcutsNoticeClashesAndScheduledScansKnowWhenTheyAreDue() {
    var shortcuts = ShortcutSettings()
    #expect(shortcuts.conflict == nil)
    shortcuts.menuBarGlobal = ShortcutSettings.suggestedGlobal
    #expect(shortcuts.conflict == nil)
    // ⌥⌘S shows and hides the sidebar, so it’s called out.
    shortcuts.menuBarGlobal = HotkeySpec(key: "s", command: true, option: true)
    #expect(shortcuts.conflict?.contains("Sidebar") == true)
    shortcuts.menuBarGlobal = nil
    shortcuts.scan = shortcuts.quickOpen
    #expect(shortcuts.conflict?.contains("both use ⌘K") == true)
    // A bare letter, or Shift and Option alone, would take over typing.
    #expect(!HotkeySpec(key: "G").isUsable && !HotkeySpec(key: "G", option: true, shift: true).isUsable)
    #expect(HotkeySpec(key: "g", control: true).isUsable && HotkeySpec(key: "F5", command: true).keyCode == 96)

    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400
    #expect(!ScheduledCareSettings().isDue(now: now, lastScan: nil))
    var weekly = ScheduledCareSettings(schedule: .weekly)
    #expect(weekly.isDue(now: now, lastScan: nil))
    // A scan the person ran themselves three days ago counts.
    #expect(!weekly.isDue(now: now, lastScan: now.addingTimeInterval(-3 * day)))
    #expect(weekly.isDue(now: now, lastScan: now.addingTimeInterval(-8 * day)))
    weekly.lastScheduledScan = now.addingTimeInterval(-2 * day)
    #expect(!weekly.isDue(now: now, lastScan: now.addingTimeInterval(-40 * day)))
    let monthly = ScheduledCareSettings(schedule: .monthly, lastScheduledScan: now.addingTimeInterval(-29 * day))
    #expect(!monthly.isDue(now: now) && monthly.isDue(now: now.addingTimeInterval(2 * day)))
    // Quiet below the amount the person asked for, and always quiet when it’s off.
    #expect(!weekly.shouldNotify(reclaimableBytes: 4_900_000_000) && weekly.shouldNotify(reclaimableBytes: 5_000_000_000))
    #expect(!ScheduledCareSettings().shouldNotify(reclaimableBytes: 900_000_000_000))
  }

  // MARK: Upkeep

  @Test func upkeepJobsAreBuiltFromReadingsAndOfferOnlyWhatIsNeeded() {
    let quiet = MaintenanceRunner.build(
      date: Date(), findings: [], helpers: [], hotspots: [], snapshots: [], purgeableBytes: 0, trashBytes: 0,
      history: MaintenanceRunner.History()
    )
    #expect(quiet.tasks.map(\.id) == MaintenanceTask.Kind.allCases)
    // With nothing wrong, only the two jobs that are always available have a button.
    #expect(quiet.tasks.filter { $0.action != nil }.map(\.id) == [.diagnose, .dns])
    #expect(quiet.tasks.allSatisfy { $0.state != .attention })

    let helper = ResourceDriver(
      id: "com.apple.wifi.wifiagent", name: "Wi-Fi", kind: .app, isSystem: true, cpuPercent: 0, gpuPercent: nil,
      memoryBytes: 2_400_000_000, energyWatts: nil, pids: 1, explanation: nil, startedBy: nil, unusual: nil
    )
    let busy = MaintenanceRunner.build(
      date: Date(),
      findings: [DiagnosisFinding(area: .memory, severity: .warning, title: "A helper is large", detail: "Detail", nextStep: "Restart it")],
      helpers: [helper],
      hotspots: [SpotlightHotspot(path: "/Users/example/Projects", title: "Projects folder", indexedFiles: 48_000, hasNoIndexMarker: false, why: "", advice: "")],
      snapshots: [
        LocalSnapshot(name: "com.apple.TimeMachine.2026-01-01-000000.local", kind: "Time Machine local snapshot", purgeable: true),
        LocalSnapshot(name: "com.apple.os.update-EXAMPLE", kind: "macOS system snapshot", purgeable: false),
      ],
      purgeableBytes: 21_000_000_000, trashBytes: 3_000_000_000, history: MaintenanceRunner.History()
    )
    #expect(busy.task(.helpers)?.state == .attention)
    // What comes back is what’s over the usual size, not the helper’s whole footprint.
    #expect(busy.task(.helpers)?.bytes == 2_000_000_000)
    #expect(busy.task(.spotlight)?.action == "Open Spotlight Privacy…")
    // The two jobs that can’t be taken back ask first.
    #expect(busy.task(.snapshots)?.confirms == true && busy.task(.trash)?.confirms == true)
    #expect(busy.task(.snapshots)?.action == "Thin Local Snapshots…" && busy.task(.trash)?.action == "Empty Trash…")
    #expect(busy.task(.trash)?.bytes == 3_000_000_000)
  }

  @Test func upkeepCommandsAskForNoPasswordAndNameOnlyAppleTools() {
    #expect(MaintenanceRunner.flushCommand.path == "/usr/bin/dscacheutil" && MaintenanceRunner.flushCommand.arguments == ["-flushcache"])
    #expect(MaintenanceRunner.thinCommand.path == "/usr/bin/tmutil")
    #expect(MaintenanceRunner.thinCommand.arguments == ["thinlocalsnapshots", "/", "10000000000", "1"])
    let all = [MaintenanceRunner.flushCommand.path, MaintenanceRunner.thinCommand.path] + MaintenanceRunner.flushCommand.arguments + MaintenanceRunner.thinCommand.arguments
    #expect(!all.contains { $0.contains("sudo") || $0.contains("osascript") || $0.contains("killall") })
    #expect(MaintenanceRunner.spotlightSettingsURL.scheme == "x-apple.systempreferences")
  }

  @Test func dryRunsChangeNothingAndLeaveNoRecord() async throws {
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/glade-upkeep-\(UUID().uuidString.prefix(8))"
    GladePaths.supportOverride = URL(fileURLWithPath: base + "/support", isDirectory: true)
    defer { try? FileManager.default.removeItem(atPath: base) }
    let home = base + "/home"
    try FileManager.default.createDirectory(atPath: home + "/.Trash/old-folder", withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: home + "/Documents", withIntermediateDirectories: true)
    try Data(repeating: 3, count: 2_500_000).write(to: URL(fileURLWithPath: home + "/.Trash/old-folder/big.bin"))
    try Data("keep".utf8).write(to: URL(fileURLWithPath: home + "/Documents/keep.txt"))
    let protection = Protection(config: GladeConfig(), home: home, extraScopes: [])

    let flush = await MaintenanceRunner.flushDNS(dryRun: true)
    #expect(flush.dryRun && flush.succeeded && flush.message.hasPrefix("Would"))

    let rehearsal = await MaintenanceRunner.emptyTrash(dryRun: true, initiator: .user, config: GladeConfig(), home: home, protection: protection)
    #expect(rehearsal.dryRun && rehearsal.succeeded, "\(rehearsal.message)")
    #expect(rehearsal.message.hasPrefix("Would"))
    #expect((rehearsal.bytes ?? 0) >= 2_500_000)
    #expect(FileManager.default.fileExists(atPath: home + "/.Trash/old-folder/big.bin"))
    // No dry run is remembered as having run.
    #expect(MaintenanceRunner.History.load().entries.isEmpty)

    // For real, it goes through Cleaner: the Trash empties and nothing else moves.
    let real = await MaintenanceRunner.emptyTrash(dryRun: false, initiator: .user, config: GladeConfig(), home: home, protection: protection)
    #expect(real.succeeded && !real.dryRun)
    #expect(!FileManager.default.fileExists(atPath: home + "/.Trash/old-folder"))
    #expect(FileManager.default.fileExists(atPath: home + "/.Trash"))
    #expect(FileManager.default.fileExists(atPath: home + "/Documents/keep.txt"))

    // And an empty Trash is simply reported as empty.
    let again = await MaintenanceRunner.emptyTrash(dryRun: false, initiator: .user, config: GladeConfig(), home: home, protection: protection)
    #expect(again.succeeded && again.bytes == 0)
  }
}
