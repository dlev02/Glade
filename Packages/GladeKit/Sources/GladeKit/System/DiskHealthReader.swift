import Foundation
import Synchronization

/// What the startup disk says about its own condition.
public struct DiskHealth: Codable, Sendable, Hashable {
  public enum Status: String, Codable, Sendable {
    /// The disk checks itself and reports no problem.
    case verified
    /// The disk says it’s failing.
    case failing
    /// The disk, or the way it’s connected, doesn’t report its condition.
    case unsupported
    /// Nothing could be read.
    case unknown
  }

  public var status: Status
  /// "APPLE SSD AP0512Z", or empty when the disk doesn’t say.
  public var model: String
  /// How it’s connected: "Apple Fabric", "NVMe", "USB".
  public var interface: String
  public var temperatureC: Int?
  /// How much of its rated life has been used, 0–100 and beyond.
  public var percentUsed: Int?
  /// Spare capacity left for replacing worn cells, 0–100.
  public var availableSpare: Int?
  public var powerOnHours: Int?
  /// One plain line: "Healthy · 12% of its life used".
  public var summary: String

  public init(
    status: Status, model: String = "", interface: String = "", temperatureC: Int? = nil,
    percentUsed: Int? = nil, availableSpare: Int? = nil, powerOnHours: Int? = nil, summary: String? = nil
  ) {
    self.status = status
    self.model = model
    self.interface = interface
    self.temperatureC = temperatureC
    self.percentUsed = percentUsed
    self.availableSpare = availableSpare
    self.powerOnHours = powerOnHours
    self.summary = summary ?? Self.summarise(status: status, percentUsed: percentUsed, availableSpare: availableSpare)
  }

  /// Verified, but most of its rated life is used or its spare capacity is running out.
  public var isWorn: Bool {
    status == .verified && ((percentUsed ?? 0) >= 90 || (availableSpare.map { $0 <= 10 } ?? false))
  }

  /// A short word for a badge.
  public var label: String {
    switch status {
    case .verified: isWorn ? "Worn" : "Healthy"
    case .failing: "Failing"
    case .unsupported: "Not reported"
    case .unknown: "Unknown"
    }
  }

  static func summarise(status: Status, percentUsed: Int?, availableSpare: Int?) -> String {
    switch status {
    case .failing:
      return "This disk reports that it’s failing. Back up now."
    case .unsupported:
      return "This disk doesn’t report its health."
    case .unknown:
      return "Disk health couldn’t be read."
    case .verified:
      if let availableSpare, availableSpare <= 10 { return "Healthy, but only \(availableSpare)% spare capacity is left" }
      if let percentUsed, percentUsed >= 90 { return "Healthy, but \(percentUsed)% of its life is used" }
      if let percentUsed { return "Healthy · \(percentUsed)% of its life used" }
      return "Healthy"
    }
  }
}

/// Reads the startup disk’s own health report from `diskutil`, which needs no
/// administrator and opens nothing. A disk that doesn’t answer gives `unsupported` or
/// `unknown`, never an error.
public enum DiskHealthReader {
  private static let cache = Mutex<(health: DiskHealth, readAt: Date)?>(nil)
  /// Wear moves over months and a failing disk stays failing; ten minutes is fresh.
  static let refresh: TimeInterval = 600

  public static var cached: DiskHealth? { cache.withLock { $0?.health } }

  public static func current(now: Date = Date()) async -> DiskHealth {
    if let held = cache.withLock({ $0 }), now.timeIntervalSince(held.readAt) < refresh { return held.health }
    let volume = await plist(for: "/")
    // The startup volume lives in an APFS container; the health belongs to the
    // physical disk underneath it.
    let store = physicalDisk(volume)
    let physical = store == nil ? nil : await plist(for: store!)
    let health = parse(volume: volume, physical: physical)
    if health.status == .unknown {
      SystemIssues.warn("diskutil.health", "diskutil gave no disk health for the startup disk")
    }
    cache.withLock { $0 = (health, now) }
    return health
  }

  private static func plist(for target: String) async -> [String: Any]? {
    guard let result = try? await Shell.run("/usr/sbin/diskutil", ["info", "-plist", target], timeout: 8, quiet: true),
      result.succeeded
    else { return nil }
    return dictionary(Data(result.stdout.utf8))
  }

  static func dictionary(_ data: Data) -> [String: Any]? {
    (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
  }

  /// The whole disk a volume’s container sits on: `disk0` for a store of `disk0s2`.
  static func physicalDisk(_ volume: [String: Any]?) -> String? {
    guard let volume else { return nil }
    let stores = volume["APFSPhysicalStores"] as? [[String: Any]]
    guard let store = stores?.first?["APFSPhysicalStore"] as? String else { return nil }
    return wholeDisk(store)
  }

  /// `disk0s2` → `disk0`. Anything that isn’t a disk identifier gives `nil`, so only
  /// names `diskutil` itself produced are ever passed back to it.
  static func wholeDisk(_ identifier: String) -> String? {
    guard identifier.hasPrefix("disk") else { return nil }
    let digits = identifier.dropFirst(4).prefix { $0.isNumber }
    guard !digits.isEmpty else { return nil }
    let rest = identifier.dropFirst(4 + digits.count)
    guard rest.isEmpty || (rest.first == "s" && rest.dropFirst().allSatisfy { $0.isNumber || $0 == "s" }) else { return nil }
    return "disk" + digits
  }

  /// Health from `diskutil info -plist` for the volume and, when there is one, the
  /// physical disk beneath it. The physical disk’s answers win; either may be missing.
  static func parse(volume: [String: Any]?, physical: [String: Any]?) -> DiskHealth {
    guard volume != nil || physical != nil else { return DiskHealth(status: .unknown) }
    func value(_ key: String) -> Any? { physical?[key] ?? volume?[key] }

    let status: DiskHealth.Status
    switch (value("SMARTStatus") as? String)?.lowercased() {
    case "verified": status = .verified
    case "failing": status = .failing
    case "not supported": status = .unsupported
    case .some: status = .unknown
    case .none: status = .unsupported
    }

    let smart = (physical?["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] ?? volume?["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"]) as? [String: Any] ?? [:]
    func number(_ keys: String...) -> Int? {
      for key in keys {
        if let found = smart[key] as? NSNumber { return found.intValue }
      }
      return nil
    }

    let model = ((physical?["MediaName"] as? String) ?? (volume?["MediaName"] as? String) ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let interface = (value("BusProtocol") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return DiskHealth(
      status: status,
      model: model,
      interface: interface,
      temperatureC: celsius(number("TEMPERATURE")),
      percentUsed: number("PERCENTAGE_USED").flatMap { (0...255).contains($0) ? $0 : nil },
      availableSpare: number("AVAILABLE_SPARE").flatMap { (0...100).contains($0) ? $0 : nil },
      powerOnHours: number("POWER_ON_HOURS_0", "POWER_ON_HOURS").flatMap { $0 >= 0 ? $0 : nil }
    )
  }

  /// NVMe disks report kelvin; a few report Celsius. Anything implausible is dropped.
  static func celsius(_ raw: Int?) -> Int? {
    guard let raw else { return nil }
    let value = raw > 200 ? raw - 273 : raw
    return (-20...120).contains(value) ? value : nil
  }
}
