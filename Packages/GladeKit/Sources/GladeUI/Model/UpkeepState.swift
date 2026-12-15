import Foundation
import GladeKit

/// A disk that can be ejected: a drive, a card or a disk image, never the startup disk.
public struct EjectableVolume: Identifiable, Hashable, Sendable {
  public var path: String
  public var name: String

  public var id: String { path }
}

/// Upkeep, disk health and connected devices, refreshed by `AppModel+Upkeep`.
public struct UpkeepState {
  var revision = UUID()

  /// Every upkeep job and what it found, once Maintenance has been opened.
  public var report: MaintenanceReport? { didSet { revision = UUID() } }
  public var isChecking = false { didSet { revision = UUID() } }
  /// The job running now, by name.
  public var running: String? { didSet { revision = UUID() } }
  public var lastResult: MaintenanceResult? { didSet { revision = UUID() } }
  public var diskHealth: DiskHealth? { didSet { revision = UUID() } }
  /// Batteries of connected mice, keyboards, trackpads and earbuds.
  public var accessories: [AccessoryBattery] = [] { didSet { revision = UUID() } }
  /// How much is in the Trash, when it was last measured.
  public var trashBytes: Int64 = 0 { didSet { revision = UUID() } }
  /// Disks the menu bar offers to eject. Never sent to the window.
  public var volumes: [EjectableVolume] = []

  public init() {}
}

/// Bookkeeping for the upkeep readings: when each was last read, and who is looking.
final class UpkeepWork {
  var busy = false
  var lastDisk: Date?
  var lastDevices: Date?
  var lastTrash: Date?
  /// The menu bar popover is open.
  var menuWatchers = 0
  var scheduledScanRunning = false
  /// The network counters when the popover last looked, for a rate.
  var lastCounters: (date: Date, received: UInt64, sent: UInt64)?
  let started = Date()
}
