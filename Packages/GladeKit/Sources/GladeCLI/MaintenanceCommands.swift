import ArgumentParser
import Foundation
import GladeKit

struct Maintenance: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Upkeep: restart leaking macOS helpers, flush the DNS cache, thin local snapshots, empty the Trash.",
    discussion: """
      `list` checks everything and changes nothing. Every job runs as you, with no \
      administrator password. Jobs that stop or remove something are dry runs unless \
      --confirm is given.
      """,
    subcommands: [MaintenanceList.self, FlushDNS.self, ThinSnapshots.self, RestartHelpers.self, EmptyTrash.self],
    defaultSubcommand: MaintenanceList.self
  )
}

struct MaintenanceList: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "list",
    abstract: "Check every upkeep job and say what each found (the default). Changes nothing."
  )

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let report = await MaintenanceRunner.report()
    emit(report, json: output.json) {
      for task in report.tasks {
        let mark = task.state == .attention ? "!" : task.state == .good ? "✓" : "·"
        print("\(mark) \(task.title): \(task.badge)\(task.measure.map { " (\($0))" } ?? "")")
        print("    \(task.detail)")
        for item in task.items.prefix(6) { print("    • \(item.title): \(item.detail)") }
        if let command = Self.command(for: task) { print("    Run: \(command)") }
        if let last = task.lastRun, task.id != .diagnose {
          print("    Last run \(Format.age(last))\(task.lastResult.map { ": \($0)" } ?? "")")
        }
      }
    }
  }

  /// The command that carries a job out, when there’s something for it to do.
  static func command(for task: MaintenanceTask) -> String? {
    switch task.id {
    case .diagnose: "\(Brand.cli) diagnose"
    case .helpers: task.action == nil ? nil : "\(Brand.cli) maintenance restart-helpers --confirm"
    case .dns: "\(Brand.cli) maintenance flush-dns"
    case .spotlight: task.action == nil ? nil : "open '\(MaintenanceRunner.spotlightSettingsURL.absoluteString)' and add the folders under Search Privacy"
    case .snapshots: task.action == nil ? nil : "\(Brand.cli) maintenance thin-snapshots --confirm"
    case .trash: task.action == nil ? nil : "\(Brand.cli) maintenance empty-trash --confirm"
    }
  }
}

struct FlushDNS: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "flush-dns",
    abstract: "Forget saved website addresses (dscacheutil -flushcache). Removes no files.",
    discussion: "Runs as you. The system-wide lookup service keeps its own cache until an administrator resets it; Glade never asks for a password to do that."
  )

  @Flag(name: .long, help: "Show what would run without running it.")
  var dryRun = false

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let result = await MaintenanceRunner.flushDNS(dryRun: dryRun)
    emit(result, json: output.json) { print(result.message) }
    if !result.succeeded { throw ExitCode.failure }
  }
}

struct ThinSnapshots: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "thin-snapshots",
    abstract: "Ask Time Machine to give back up to 10 GB of its local snapshots. A dry run unless --confirm is given.",
    discussion: "Runs `tmutil thinlocalsnapshots / 10000000000 1` as you. macOS chooses which snapshots go; its own update snapshots are never touched."
  )

  @Flag(name: .long, help: "Actually thin the snapshots.")
  var confirm = false

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let result = await MaintenanceRunner.thinSnapshots(dryRun: !confirm)
    emit(result, json: output.json) {
      print(result.message)
      if result.dryRun, result.message.hasPrefix("Would") { print("Dry run: nothing was changed. Add --confirm to do it.") }
    }
    if !result.succeeded { throw ExitCode.failure }
  }
}

struct RestartHelpers: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "restart-helpers",
    abstract: "Restart macOS helpers that have grown far past their usual size. A dry run unless --confirm is given.",
    discussion: "Only the helpers Glade knows leak, only while they’re over their usual size. macOS opens each again by itself."
  )

  @Flag(name: .long, help: "Actually restart them.")
  var confirm = false

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let result = await MaintenanceRunner.restartHelpers(dryRun: !confirm)
    emit(result, json: output.json) {
      print(result.message)
      if result.dryRun, result.message.hasPrefix("Would") { print("Dry run: nothing was changed. Add --confirm to do it.") }
    }
    if !result.succeeded { throw ExitCode.failure }
  }
}

struct EmptyTrash: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "empty-trash",
    abstract: "Empty the Trash for good. A dry run unless --confirm is given.",
    discussion: "Goes through the same checks as `\(Brand.cli) clean` and leaves a receipt. What’s emptied can’t be put back."
  )

  @Flag(name: .long, help: "Actually empty the Trash.")
  var confirm = false

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let result = await MaintenanceRunner.emptyTrash(dryRun: !confirm, initiator: .commandLine)
    emit(result, json: output.json) {
      print(result.message)
      if result.dryRun, result.message.hasPrefix("Would") { print("Dry run: nothing was changed. Add --confirm to do it.") }
    }
    if !result.succeeded { throw ExitCode.failure }
  }
}

struct Devices: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show the battery of connected mice, keyboards, trackpads and earbuds.",
    discussion: "Read from what macOS already knows about connected devices; nothing is paired, scanned for or changed."
  )

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let devices = await AccessoryBatteryReader.current()
    emit(devices, json: output.json) {
      if devices.isEmpty {
        print("No connected device is reporting a battery.")
        return
      }
      for device in devices {
        var parts = ["\(device.percent)%"]
        if let left = device.leftPercent { parts.append("left \(left)%") }
        if let right = device.rightPercent { parts.append("right \(right)%") }
        if let box = device.casePercent { parts.append("case \(box)%") }
        if device.isCharging { parts.append("charging") }
        if device.isLow { parts.append("low") }
        print("\(device.name): \(parts.joined(separator: " · "))")
      }
    }
  }
}

struct DiskHealthCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "disk-health",
    abstract: "Show what the startup disk reports about its own condition.",
    discussion: "Read from diskutil with no administrator password. Some disks, and most connected by USB, don’t report."
  )

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let health = await DiskHealthReader.current()
    emit(health, json: output.json) {
      print(health.summary)
      let name = [health.model, health.interface].filter { !$0.isEmpty }.joined(separator: " · ")
      if !name.isEmpty { print("Disk         \(name)") }
      if let used = health.percentUsed { print("Life used    \(used)%") }
      if let spare = health.availableSpare { print("Spare        \(spare)%") }
      if let temperature = health.temperatureC { print("Temperature  \(temperature) °C") }
      if let hours = health.powerOnHours { print("Powered on   \(hours.formatted()) hours") }
    }
  }
}
