import Foundation
import IOKit
import Synchronization

/// The charge of something connected to the Mac: a mouse, a keyboard, earbuds.
public struct AccessoryBattery: Codable, Sendable, Hashable, Identifiable {
  public enum Kind: String, Codable, Sendable {
    case airpods, headphones, mouse, trackpad, keyboard, other
  }

  /// Stable for a device, and never its address.
  public var id: String
  public var name: String
  public var kind: Kind
  /// The charge to show first: the device’s own, or the lower of two earbuds.
  public var percent: Int
  public var leftPercent: Int?
  public var rightPercent: Int?
  public var casePercent: Int?
  public var isCharging: Bool

  public init(
    id: String, name: String, kind: Kind, percent: Int, leftPercent: Int? = nil,
    rightPercent: Int? = nil, casePercent: Int? = nil, isCharging: Bool = false
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.percent = percent
    self.leftPercent = leftPercent
    self.rightPercent = rightPercent
    self.casePercent = casePercent
    self.isCharging = isCharging
  }

  /// Low enough to mention.
  public var isLow: Bool { percent <= 20 && !isCharging }
}

/// Reads accessory batteries from what macOS already knows. Apple’s own mice,
/// trackpads and keyboards publish their charge in the I/O registry; earbuds and other
/// Bluetooth devices come from `system_profiler`. Neither asks for Bluetooth access.
public enum AccessoryBatteryReader {
  private static let cache = Mutex<(devices: [AccessoryBattery], readAt: Date)?>(nil)
  /// `system_profiler` takes about half a second; a charge moves a point in minutes.
  static let refresh: TimeInterval = 120

  public static var cached: [AccessoryBattery] { cache.withLock { $0?.devices ?? [] } }

  /// - Parameter bluetooth: also ask `system_profiler` for earbuds and other Bluetooth
  ///   devices. Without it only the instant registry read happens.
  public static func current(bluetooth: Bool = true, now: Date = Date()) async -> [AccessoryBattery] {
    let registry = parse(registry: registryEntries())
    guard bluetooth else { return merge(registry, cached.filter { $0.id.hasPrefix("bt:") }) }
    if let held = cache.withLock({ $0 }), now.timeIntervalSince(held.readAt) < refresh {
      return merge(registry, held.devices.filter { $0.id.hasPrefix("bt:") })
    }
    var profiled: [AccessoryBattery] = []
    do {
      let result = try await Shell.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 8, quiet: true)
      if result.succeeded {
        profiled = parse(bluetoothJSON: result.stdout)
      } else {
        SystemIssues.warn("system_profiler.bluetooth", "system_profiler SPBluetoothDataType gave nothing (exit \(result.status)\(result.timedOut ? ", timed out" : "")); showing registry batteries only")
      }
    } catch {
      SystemIssues.warn("system_profiler.bluetooth.run", "system_profiler couldn’t run: \(error.localizedDescription)")
    }
    let all = merge(registry, profiled)
    cache.withLock { $0 = (all, now) }
    return all
  }

  // MARK: The I/O registry

  /// Properties of every `AppleDeviceManagementHIDEventService`, the service Apple’s
  /// own input devices publish their battery through.
  static func registryEntries() -> [[String: Any]] {
    var iterator: io_iterator_t = 0
    guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService"),
      IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iterator) }
    var entries: [[String: Any]] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      var properties: Unmanaged<CFMutableDictionary>?
      guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
        let dictionary = properties?.takeRetainedValue() as? [String: Any]
      else { continue }
      entries.append(dictionary)
    }
    return entries
  }

  static func parse(registry entries: [[String: Any]]) -> [AccessoryBattery] {
    var found: [AccessoryBattery] = []
    for entry in entries {
      guard let percent = percent(entry["BatteryPercent"]) else { continue }
      let name = (entry["Product"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let transport = (entry["Transport"] as? String ?? "").lowercased()
      // The built-in keyboard and trackpad have no battery of their own.
      guard !name.isEmpty, !name.lowercased().contains("internal") else { continue }
      let address = (entry["DeviceAddress"] as? String) ?? (entry["SerialNumber"] as? String) ?? name
      let flagged = (entry["BatteryIsCharging"] as? Bool) ?? (entry["IsCharging"] as? Bool) ?? false
      found.append(AccessoryBattery(
        id: "hid:" + token(address),
        name: name,
        kind: kind(name: name, minorType: nil),
        percent: percent,
        // Apple’s input devices charge whenever they’re plugged in.
        isCharging: flagged || transport.contains("usb")
      ))
    }
    return unique(found)
  }

  // MARK: system_profiler

  static func parse(bluetoothJSON json: String) -> [AccessoryBattery] {
    guard let data = json.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let controllers = root["SPBluetoothDataType"] as? [[String: Any]]
    else { return [] }
    var found: [AccessoryBattery] = []
    for controller in controllers {
      // Only what’s connected now: a charge remembered from last week isn’t a reading.
      guard let connected = controller["device_connected"] as? [[String: Any]] else { continue }
      for device in connected {
        for (name, raw) in device {
          guard let properties = raw as? [String: Any] else { continue }
          let left = percent(properties["device_batteryLevelLeft"])
          let right = percent(properties["device_batteryLevelRight"])
          let box = percent(properties["device_batteryLevelCase"])
          let main = percent(properties["device_batteryLevelMain"]) ?? percent(properties["device_batteryLevel"])
          let buds = [left, right].compactMap { $0 }
          guard let shown = main ?? buds.min() ?? box else { continue }
          let address = (properties["device_address"] as? String) ?? name
          found.append(AccessoryBattery(
            id: "bt:" + token(address),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind(name: name, minorType: properties["device_minorType"] as? String),
            percent: shown,
            leftPercent: left,
            rightPercent: right,
            casePercent: box,
            isCharging: false
          ))
        }
      }
    }
    return unique(found).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  // MARK: Helpers

  /// Registry readings first, since they’re live; a Bluetooth entry for the same
  /// device (same name) is dropped unless it adds earbud detail.
  static func merge(_ registry: [AccessoryBattery], _ profiled: [AccessoryBattery]) -> [AccessoryBattery] {
    var all = registry
    for device in profiled where !all.contains(where: { $0.name.caseInsensitiveCompare(device.name) == .orderedSame }) {
      all.append(device)
    }
    return all
  }

  private static func unique(_ devices: [AccessoryBattery]) -> [AccessoryBattery] {
    var seen = Set<String>()
    return devices.filter { seen.insert($0.id).inserted }
  }

  /// A whole number from 0 to 100, from a number or text such as "67%".
  static func percent(_ raw: Any?) -> Int? {
    let value: Int?
    switch raw {
    case let number as NSNumber: value = number.intValue
    case let text as String: value = Int(text.filter(\.isNumber))
    default: value = nil
    }
    guard let value, (0...100).contains(value) else { return nil }
    return value
  }

  static func kind(name: String, minorType: String?) -> AccessoryBattery.Kind {
    let lower = name.lowercased()
    let minor = (minorType ?? "").lowercased()
    if lower.contains("airpods") { return .airpods }
    if lower.contains("mouse") || minor.contains("mouse") { return .mouse }
    if lower.contains("trackpad") || minor.contains("trackpad") { return .trackpad }
    if lower.contains("keyboard") || minor.contains("keyboard") { return .keyboard }
    if minor.contains("headphone") || minor.contains("headset") || lower.contains("beats")
      || lower.contains("headphone") || lower.contains("buds")
    {
      return .headphones
    }
    return .other
  }

  /// A short stand-in for an address, so identifiers never carry one.
  static func token(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.lowercased().utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x100_0000_01b3
    }
    return String(hash, radix: 16)
  }
}
