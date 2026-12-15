import Foundation

/// How boldly a plan selects things.
public enum CleanLevel: String, Codable, Sendable, CaseIterable, Identifiable, Comparable {
  /// Only what rebuilds itself and hasn’t been touched lately.
  case careful
  /// Adds things that download or reinstall, when they’ve sat idle.
  case balanced
  /// Everything that can come back, however recently it was used.
  case aggressive

  public var id: String { rawValue }
  public var title: String { rawValue.capitalized }

  private var rank: Int {
    switch self {
    case .careful: 0
    case .balanced: 1
    case .aggressive: 2
    }
  }

  public static func < (lhs: CleanLevel, rhs: CleanLevel) -> Bool { lhs.rank < rhs.rank }
}

public enum Effort: String, Codable, Sendable, CaseIterable, Identifiable {
  case automatic, low, medium, high, max

  public var id: String { rawValue }
  public var title: String { self == .automatic ? "Default" : rawValue.capitalized }
}

/// How much the Assistant may do without asking. Glade's own code decides which
/// actions may ever run without the person (`ActionPolicy`); this only narrows it.
public enum ActionMode: String, Codable, Sendable, CaseIterable, Identifiable {
  /// Every change waits for the person to approve it.
  case ask
  /// A second AI checks each change Glade's rules allow; it runs if that AI approves.
  case auto
  /// Changes Glade's rules allow run straight away.
  case full

  public var id: String { rawValue }
  public var title: String {
    switch self {
    case .ask: "Ask Every Time"
    case .auto: "Auto"
    case .full: "Full Access"
    }
  }
}

public struct AssistantSettings: Codable, Sendable, Equatable {
  /// Providers in the order to try them. The first one that’s ready is used.
  public var order: [String]
  /// The everyday model for each provider. A provider that isn’t listed uses its default.
  public var models: [String: String]
  /// The stronger model to call in when the everyday one asks for a closer look.
  public var deepModels: [String: String]
  /// The provider to call in for a closer look, or `nil` to stay with the same one.
  public var deepProvider: String?
  /// How hard each provider thinks day to day. One that isn’t listed uses `effort`.
  public var efforts: [String: Effort] = [:]
  /// How hard each provider thinks when it gives the second opinion. One that isn’t
  /// listed uses its everyday effort.
  public var deepEfforts: [String: Effort] = [:]
  /// The effort for a provider without its own, which is what every provider used
  /// before effort was chosen for each.
  public var effort: Effort
  /// Let assistants that run in the cloud see short excerpts of file contents.
  /// Off by default: they get names, sizes and dates only.
  public var shareExcerpts: Bool
  /// Let the assistant look at the Mac by itself when a threshold trips.
  public var proactive: Bool
  /// The most assistant runs Glade starts by itself in a day. `nil` means no limit.
  public var runsPerDay: Int?
  /// Seconds before a run is abandoned.
  public var timeout: Double
  /// Include the notes the person kept (`AssistantNotes`) when asking an AI.
  public var useNotes: Bool = true
  /// What the Assistant may do without asking.
  public var actionMode: ActionMode = .ask

  public init() {
    order = ["claude", "codex", "apple"]
    models = [:]
    deepModels = [:]
    deepProvider = nil
    effort = .automatic
    shareExcerpts = false
    proactive = false
    runsPerDay = 6
    timeout = 180
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    order = try c.decodeIfPresent([String].self, forKey: .order) ?? order
    models = try c.decodeIfPresent([String: String].self, forKey: .models) ?? models
    deepModels = try c.decodeIfPresent([String: String].self, forKey: .deepModels) ?? deepModels
    deepProvider = try c.decodeIfPresent(String.self, forKey: .deepProvider)
    effort = try c.decodeIfPresent(Effort.self, forKey: .effort) ?? effort
    efforts = try c.decodeIfPresent([String: Effort].self, forKey: .efforts) ?? efforts
    deepEfforts = try c.decodeIfPresent([String: Effort].self, forKey: .deepEfforts) ?? deepEfforts
    shareExcerpts = try c.decodeIfPresent(Bool.self, forKey: .shareExcerpts) ?? shareExcerpts
    proactive = try c.decodeIfPresent(Bool.self, forKey: .proactive) ?? proactive
    if c.contains(.runsPerDay) { runsPerDay = try c.decodeIfPresent(Int.self, forKey: .runsPerDay) }
    timeout = try c.decodeIfPresent(Double.self, forKey: .timeout) ?? timeout
    useNotes = try c.decodeIfPresent(Bool.self, forKey: .useNotes) ?? useNotes
    actionMode = (try? c.decodeIfPresent(ActionMode.self, forKey: .actionMode)) ?? actionMode
  }

  /// How hard a provider thinks day to day.
  public func effort(for provider: String) -> Effort {
    efforts[provider] ?? effort
  }

  /// How hard a provider thinks when it gives the second opinion.
  public func deepEffort(for provider: String) -> Effort {
    deepEfforts[provider] ?? effort(for: provider)
  }
}

public struct AutomationSettings: Codable, Sendable, Equatable {
  public var enabled: Bool
  /// Notify when free space drops below this many gigabytes.
  public var storageFreeGB: Double
  public var storageAlerts: Bool
  /// Run the Careful clean without asking when storage is low.
  public var autoCleanOnLowStorage: Bool
  public var memoryAlerts: Bool
  /// Notify when total processor use stays above this percentage…
  public var cpuPercent: Double
  /// …for this many minutes.
  public var cpuMinutes: Double
  public var cpuAlerts: Bool
  public var gpuPercent: Double
  public var gpuMinutes: Double
  public var gpuAlerts: Bool
  /// Minutes before the same alert can fire again.
  public var quietMinutes: Double
  /// The battery charged past the limit set in System Settings.
  public var batteryPastLimitAlerts: Bool
  /// The charge limit was turned off.
  public var chargeLimitOffAlerts: Bool
  /// The battery stayed hot while plugged in.
  public var batteryHotAlerts: Bool
  /// Battery health fell below 80%. Said once.
  public var batteryHealthAlerts: Bool
  /// Something kept the Mac awake for a long time on battery.
  public var awakeOnBatteryAlerts: Bool
  /// The battery drained unusually while the Mac slept.
  public var sleepDrainAlerts: Bool
  /// A look for things to clear, every week or month. It only ever looks.
  public var scheduledCare: ScheduledCareSettings

  public init() {
    enabled = true
    storageFreeGB = 20
    storageAlerts = true
    autoCleanOnLowStorage = false
    memoryAlerts = true
    cpuPercent = 90
    cpuMinutes = 5
    cpuAlerts = true
    gpuPercent = 95
    gpuMinutes = 10
    gpuAlerts = false
    quietMinutes = 60
    batteryPastLimitAlerts = true
    chargeLimitOffAlerts = true
    batteryHotAlerts = false
    batteryHealthAlerts = true
    awakeOnBatteryAlerts = false
    sleepDrainAlerts = false
    scheduledCare = ScheduledCareSettings()
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
    storageFreeGB = try c.decodeIfPresent(Double.self, forKey: .storageFreeGB) ?? storageFreeGB
    storageAlerts = try c.decodeIfPresent(Bool.self, forKey: .storageAlerts) ?? storageAlerts
    autoCleanOnLowStorage = try c.decodeIfPresent(Bool.self, forKey: .autoCleanOnLowStorage) ?? autoCleanOnLowStorage
    memoryAlerts = try c.decodeIfPresent(Bool.self, forKey: .memoryAlerts) ?? memoryAlerts
    cpuPercent = try c.decodeIfPresent(Double.self, forKey: .cpuPercent) ?? cpuPercent
    cpuMinutes = try c.decodeIfPresent(Double.self, forKey: .cpuMinutes) ?? cpuMinutes
    cpuAlerts = try c.decodeIfPresent(Bool.self, forKey: .cpuAlerts) ?? cpuAlerts
    gpuPercent = try c.decodeIfPresent(Double.self, forKey: .gpuPercent) ?? gpuPercent
    gpuMinutes = try c.decodeIfPresent(Double.self, forKey: .gpuMinutes) ?? gpuMinutes
    gpuAlerts = try c.decodeIfPresent(Bool.self, forKey: .gpuAlerts) ?? gpuAlerts
    quietMinutes = try c.decodeIfPresent(Double.self, forKey: .quietMinutes) ?? quietMinutes
    batteryPastLimitAlerts = try c.decodeIfPresent(Bool.self, forKey: .batteryPastLimitAlerts) ?? batteryPastLimitAlerts
    chargeLimitOffAlerts = try c.decodeIfPresent(Bool.self, forKey: .chargeLimitOffAlerts) ?? chargeLimitOffAlerts
    batteryHotAlerts = try c.decodeIfPresent(Bool.self, forKey: .batteryHotAlerts) ?? batteryHotAlerts
    batteryHealthAlerts = try c.decodeIfPresent(Bool.self, forKey: .batteryHealthAlerts) ?? batteryHealthAlerts
    awakeOnBatteryAlerts = try c.decodeIfPresent(Bool.self, forKey: .awakeOnBatteryAlerts) ?? awakeOnBatteryAlerts
    sleepDrainAlerts = try c.decodeIfPresent(Bool.self, forKey: .sleepDrainAlerts) ?? sleepDrainAlerts
    scheduledCare = (try? c.decodeIfPresent(ScheduledCareSettings.self, forKey: .scheduledCare)) ?? scheduledCare
  }
}

/// A scan Glade runs by itself every so often, to say when there’s a worthwhile amount
/// to clear. It reads and measures like any scan and removes nothing.
public struct ScheduledCareSettings: Codable, Sendable, Equatable {
  public enum Schedule: String, Codable, Sendable, CaseIterable, Identifiable {
    case off, weekly, monthly

    public var id: String { rawValue }
    public var title: String {
      switch self {
      case .off: "Never"
      case .weekly: "Every week"
      case .monthly: "Every month"
      }
    }

    /// Seconds between scans, or `nil` when it’s off.
    public var interval: TimeInterval? {
      switch self {
      case .off: nil
      case .weekly: 7 * 86_400
      case .monthly: 30 * 86_400
      }
    }
  }

  public var schedule: Schedule
  /// When Glade last ran one of these scans.
  public var lastScheduledScan: Date?
  /// Only say something when at least this many gigabytes could be cleared.
  public var notifyMinGB: Double

  public init(schedule: Schedule = .off, lastScheduledScan: Date? = nil, notifyMinGB: Double = 5) {
    self.schedule = schedule
    self.lastScheduledScan = lastScheduledScan
    self.notifyMinGB = notifyMinGB
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // A schedule or date this version doesn’t understand falls back instead of
    // throwing the rest of the settings away.
    schedule = (try? c.decodeIfPresent(Schedule.self, forKey: .schedule)) ?? schedule
    lastScheduledScan = (try? c.decodeIfPresent(Date.self, forKey: .lastScheduledScan)) ?? nil
    let minimum = (try? c.decodeIfPresent(Double.self, forKey: .notifyMinGB)) ?? notifyMinGB
    notifyMinGB = minimum.isFinite ? min(max(minimum, 1), 500) : notifyMinGB
  }

  /// Whether a scan is owed. A scan the person ran themselves counts, so Glade never
  /// repeats one they’ve just done.
  public func isDue(now: Date = Date(), lastScan: Date? = nil) -> Bool {
    guard let interval = schedule.interval else { return false }
    guard let latest = [lastScheduledScan, lastScan].compactMap({ $0 }).max() else { return true }
    return now.timeIntervalSince(latest) >= interval
  }

  /// Whether what a scan found is worth a notification.
  public func shouldNotify(reclaimableBytes: Int64) -> Bool {
    schedule != .off && Double(reclaimableBytes) >= notifyMinGB * 1_000_000_000
  }
}

public struct BatterySettings: Codable, Sendable, Equatable {
  public enum Detail: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Sentences and percentages.
    case simple
    /// Adds milliamp-hours, watts, volts, cycles and the names macOS uses.
    case technical

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
  }

  public var detail: Detail

  public init() {
    detail = .simple
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    detail = try c.decodeIfPresent(Detail.self, forKey: .detail) ?? detail
  }
}

public struct NetworkSettings: Codable, Sendable, Equatable {
  /// Show the Network section and keep a record of how much data this Mac uses.
  public var enabled: Bool
  /// Read the router’s own status pages (connection, devices) when Glade recognises it.
  public var readRouter: Bool
  /// Where internet latency is measured, beyond the router and the provider’s first
  /// hop. That host sees this Mac’s address and a ping a second while measuring.
  public var internetHost: String
  /// How long a speed test may run, in seconds. Longer is steadier and uses more data.
  public var testSeconds: Int
  /// Let a coding agent run a speed test on a hotspot or in Low Data Mode. Off, so an
  /// agent never spends a limited allowance; a person can always run one.
  public var agentTestsWhenLimited: Bool

  public init() {
    enabled = true
    readRouter = true
    internetHost = "1.1.1.1"
    testSeconds = 15
    agentTestsWhenLimited = false
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
    readRouter = try c.decodeIfPresent(Bool.self, forKey: .readRouter) ?? readRouter
    internetHost = try c.decodeIfPresent(String.self, forKey: .internetHost) ?? internetHost
    testSeconds = try c.decodeIfPresent(Int.self, forKey: .testSeconds) ?? testSeconds
    agentTestsWhenLimited = try c.decodeIfPresent(Bool.self, forKey: .agentTestsWhenLimited) ?? agentTestsWhenLimited
  }
}

public struct IndexSettings: Codable, Sendable, Equatable {
  /// Build and keep a searchable understanding of what files contain. Everything
  /// stays on this Mac.
  public var enabled: Bool
  /// Folders to index.
  public var folders: [String]
  /// Read the text in images and scanned pages.
  public var readTextInImages: Bool

  public init() {
    enabled = false
    folders = ["~/Downloads", "~/Desktop", "~/Documents"]
    readTextInImages = true
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
    folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? folders
    readTextInImages = try c.decodeIfPresent(Bool.self, forKey: .readTextInImages) ?? readTextInImages
  }
}

/// Settings the engine needs. Stored as one JSON file so the app and the command line
/// read the same thing.
public struct GladeConfig: Codable, Sendable, Equatable {
  /// Folders the person has put off limits, on top of the built-in ones.
  public var protectedPaths: [String]
  /// Built-in protections that can be lifted, by zone identifier.
  public var unlockedZones: [String]
  /// Where projects live. Empty means look in the usual places.
  public var projectRoots: [String]
  /// Categories left out of scans.
  public var ignoredCategories: [StorageCategory]
  /// Send everything the Trash can take to it, even things that rebuild themselves.
  /// Simulators and worktrees are always removed by their own tools.
  public var trashEverything: Bool
  public var level: CleanLevel
  /// Apps the assistant must never suggest quitting, by bundle identifier or name.
  public var keepRunning: [String]
  /// Apps and tools whose leftovers and caches are always ticked (`AlwaysClear`).
  public var alwaysClear: [String]
  public var assistant: AssistantSettings
  public var automation: AutomationSettings
  public var index: IndexSettings
  public var battery: BatterySettings
  public var network: NetworkSettings
  public var shortcuts: ShortcutSettings

  public init() {
    protectedPaths = []
    unlockedZones = []
    projectRoots = []
    ignoredCategories = []
    trashEverything = false
    level = .balanced
    keepRunning = []
    alwaysClear = []
    assistant = AssistantSettings()
    automation = AutomationSettings()
    index = IndexSettings()
    battery = BatterySettings()
    network = NetworkSettings()
    shortcuts = ShortcutSettings()
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    protectedPaths = try c.decodeIfPresent([String].self, forKey: .protectedPaths) ?? protectedPaths
    unlockedZones = try c.decodeIfPresent([String].self, forKey: .unlockedZones) ?? unlockedZones
    projectRoots = try c.decodeIfPresent([String].self, forKey: .projectRoots) ?? projectRoots
    ignoredCategories = try c.decodeIfPresent([StorageCategory].self, forKey: .ignoredCategories) ?? ignoredCategories
    trashEverything = try c.decodeIfPresent(Bool.self, forKey: .trashEverything) ?? trashEverything
    level = try c.decodeIfPresent(CleanLevel.self, forKey: .level) ?? level
    keepRunning = try c.decodeIfPresent([String].self, forKey: .keepRunning) ?? keepRunning
    alwaysClear = try c.decodeIfPresent([String].self, forKey: .alwaysClear) ?? alwaysClear
    assistant = try c.decodeIfPresent(AssistantSettings.self, forKey: .assistant) ?? assistant
    automation = try c.decodeIfPresent(AutomationSettings.self, forKey: .automation) ?? automation
    index = try c.decodeIfPresent(IndexSettings.self, forKey: .index) ?? index
    battery = try c.decodeIfPresent(BatterySettings.self, forKey: .battery) ?? battery
    network = try c.decodeIfPresent(NetworkSettings.self, forKey: .network) ?? network
    shortcuts = (try? c.decodeIfPresent(ShortcutSettings.self, forKey: .shortcuts)) ?? shortcuts
  }
}

/// Reads and writes the settings file.
public enum ConfigStore {
  public static func load(from url: URL = GladePaths.config) -> GladeConfig {
    guard let data = try? Data(contentsOf: url) else { return GladeConfig() }
    do {
      return try JSONDecoder().decode(GladeConfig.self, from: data)
    } catch {
      Log.error(.app, "Settings file couldn’t be read, using defaults: \(error)")
      return GladeConfig()
    }
  }

  public static func save(_ config: GladeConfig, to url: URL = GladePaths.config) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
      try encoder.encode(config).write(to: url, options: .atomic)
    } catch {
      Log.error(.app, "Settings couldn’t be saved to \(url.path): \(error)")
    }
  }
}

/// Small shared JSON helpers so every file Glade writes looks the same.
public enum JSONFiles {
  public static func encoder(pretty: Bool = true) -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
    return encoder
  }

  public static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  public static func write<T: Encodable>(_ value: T, to url: URL) throws {
    try encoder().encode(value).write(to: url, options: .atomic)
  }

  public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? decoder().decode(type, from: data)
  }

  public static func string<T: Encodable>(_ value: T, pretty: Bool = true) -> String {
    (try? encoder(pretty: pretty).encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
  }
}

public enum Format {
  /// "12.4 GB", in the decimal units Finder uses, with only as many digits as help:
  /// "995 GB", "20.6 GB", "4.42 GB", "0 KB".
  public static func bytes(_ value: Int64) -> String {
    let units = ["KB", "MB", "GB", "TB"]
    var amount = Double(max(value, 0)) / 1000
    var unit = 0
    while amount >= 999.5, unit < units.count - 1 {
      amount /= 1000
      unit += 1
    }
    let digits = unit < 2 || amount >= 99.95 ? 0 : amount >= 9.995 ? 1 : 2
    return "\(amount.formatted(.number.precision(.fractionLength(0...digits)))) \(units[unit])"
  }

  /// "3 days ago", "5 months ago", or "today".
  public static func age(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "unknown" }
    let days = Int(now.timeIntervalSince(date) / 86_400)
    switch days {
    case ..<1: return "today"
    case 1: return "yesterday"
    case ..<14: return "\(days) days ago"
    case ..<60: return "\(days / 7) weeks ago"
    case ..<730: return "\(days / 30) months ago"
    default: return "\(days / 365) years ago"
    }
  }

  public static func percent(_ fraction: Double) -> String {
    "\(Int((fraction * 100).rounded()))%"
  }
}

extension Format {
  /// "A", "A and B", "A, B and C": a list in words, without the comma before "and".
  public static func listed(_ items: [String]) -> String {
    switch items.count {
    case 0: ""
    case 1: items[0]
    default: items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }
  }
}
