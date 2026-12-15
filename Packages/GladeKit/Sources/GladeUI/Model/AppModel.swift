import AppKit
import GladeKit
import Observation
import SwiftUI

/// Everything the interface shows and every action it can take. Screens read from
/// here and call its methods; none of them talk to the engine directly, so the
/// window, the menu bar and the command line all go through the same code.
@Observable
public final class AppModel {
  public enum Section: String, CaseIterable, Identifiable, Sendable {
    case overview, storage, performance, battery, network, security, assistant, history

    public var id: String { rawValue }

    public var title: String {
      switch self {
      case .overview: "Overview"
      case .storage: "Storage"
      case .performance: "Performance"
      // A Mac without a battery still has energy to show.
      case .battery: BatteryReader.hasBattery ? "Battery" : "Energy"
      case .network: "Network"
      case .security: "Security"
      case .assistant: "Assistant"
      case .history: "History"
      }
    }

    public var symbol: String {
      switch self {
      case .overview: "gauge.with.dots.needle.33percent"
      case .storage: "internaldrive"
      case .performance: "waveform.path.ecg"
      case .battery: BatteryReader.hasBattery ? "battery.75percent" : "bolt"
      case .network: "wifi"
      case .security: "lock.shield"
      case .assistant: "sparkles"
      case .history: "clock.arrow.trianglehead.counterclockwise.rotate.90"
      }
    }
  }

  public enum ScanState: Equatable, Sendable {
    case idle
    case scanning(done: Int, total: Int)
  }

  public enum CleanState: Equatable, Sendable {
    case idle
    case cleaning(done: Int, total: Int, title: String)
    case finished(receiptID: String)
    case failed(String)
  }

  public enum AssistantState: Equatable, Sendable {
    case idle
    /// What it’s doing, for a progress label.
    case thinking(String)
    case failed(String)
  }

  /// One turn in the conversation with the assistant.
  public struct Message: Identifiable, Sendable {
    public enum Role: Sendable { case person, assistant, problem }

    public var id = UUID()
    public var role: Role
    public var text: String
    public var date = Date()
    /// Which AI answered.
    public var provider: String?
    /// The model it used, when one was chosen.
    public var model: String?
    /// Set when the answer changed the storage plan.
    public var advice: StorageAdvice?
    /// Set when the answer proposed things to remove.
    public var proposal: ProposalState?
    /// A lasting fact the answer suggests remembering, until it’s saved or dismissed.
    public var suggestedNote: String?
    /// Suggested Little Snitch rules, as an `.lsrules` file to save.
    public var rulesFile: Data?
    /// A cleaned copy of the Little Snitch backup can be saved from this answer.
    public var offersCleanedBackup = false
    /// Actions the answer proposed, and what became of them.
    public var actions: ActionCardState?
  }

  // MARK: Settings

  public var config: GladeConfig {
    didSet {
      guard config != oldValue else { return }
      configRevision += 1
      if config.level != oldValue.level || config.trashEverything != oldValue.trashEverything ||
         config.alwaysClear != oldValue.alwaysClear || config.protectedPaths != oldValue.protectedPaths ||
         config.unlockedZones != oldValue.unlockedZones {
        selectionRevision += 1
      }
      // Sample data never writes the person’s own settings.
      if !isDemo {
        let nextConfig = config
        Task { await PersistenceWriter.shared.saveConfig(nextConfig) }
      }
      if config.level != oldValue.level || config.trashEverything != oldValue.trashEverything { rebuildPlan() }
      let automation = config.automation
      Task { await monitor.update(automation) }
      if config.shortcuts.menuBarGlobal != oldValue.shortcuts.menuBarGlobal { applyGlobalShortcut() }
    }
  }

  public var appearance: Appearance {
    didSet { defaults.set(appearance.rawValue, forKey: "appearance") }
  }

  public var accent: Accent {
    didSet { defaults.set(accent.rawValue, forKey: "accent") }
  }

  /// The person’s own accent colour as `#RRGGBB`, used when `accent` is `.custom`.
  public var customAccent: String {
    didSet { defaults.set(customAccent, forKey: "customAccent") }
  }

  /// Show free space next to the menu bar icon.
  public var menuBarShowsFreeSpace: Bool {
    didSet { defaults.set(menuBarShowsFreeSpace, forKey: "menuBarShowsFreeSpace") }
  }

  public var tint: Color { accent.color(custom: customAccent) }

  // MARK: Navigation

  public var section: Section = .overview
  /// Setup is showing (first launch, or reopened from the menu).
  public var showsSetup: Bool

  // MARK: Live readings

  public private(set) var snapshot: SystemSnapshot? {
    didSet { snapshotRevision += 1 }
  }
  /// Recent snapshots, oldest first, for the charts.
  public private(set) var history: [SystemSnapshot] = [] {
    didSet { snapshotRevision += 1 }
  }
  public private(set) var apps: [AppUsage] = [] {
    didSet { appsRevision += 1 }
  }
  public private(set) var context: ActivityContext?
  public private(set) var suggestions: [PerformanceSuggestion] = [] {
    didSet { appsRevision += 1 }
  }
  /// Running simulators, each with the memory it holds.
  public private(set) var simulators: [SimulatorUsage] = [] {
    didSet { appsRevision += 1 }
  }
  public internal(set) var alerts: [ThresholdAlert] = [] {
    didSet { appsRevision += 1 }
  }

  // MARK: Battery

  /// The battery, its history, what keeps the Mac awake and recent sleeps; kept up to
  /// date in AppModel+Battery.
  public internal(set) var battery = BatteryState()
  @ObservationIgnored let batteryWork = BatteryWork()
  /// The connection, latency, traffic, data used and speed tests, while Network shows.
  public internal(set) var network = NetworkState()
  /// macOS’s protections, startup items, app permissions and the last malware check;
  /// kept up to date in AppModel+Security.
  public internal(set) var security = SecurityState()
  /// Set when the section shows sample readings, so nothing real is read over them.
  @ObservationIgnored var securityFrozen = false
  @ObservationIgnored let networkWork = NetworkWork()
  /// Upkeep jobs, disk health and connected devices; kept up to date in AppModel+Upkeep.
  public internal(set) var upkeep = UpkeepState()
  @ObservationIgnored let upkeepWork = UpkeepWork()
  /// Bytes a second this Mac is receiving and sending, while the menu bar popover is open.
  public internal(set) var throughput: (down: Double, up: Double)?
  /// Bumped when the Assistant’s notes change, so lists of them redraw.
  var notesRevision = 0
  @ObservationIgnored var cachedNotes: [AssistantNote] = []
  @ObservationIgnored var notesLoaded = false

  // MARK: Free Up Memory

  /// The Free Up Memory sheet is showing.
  public var showsRelief = false {
    didSet { scanProgressRevision += 1 }
  }
  /// What the sheet shows; set while it’s open.
  public internal(set) var relief: ReliefSession? {
    didSet { scanProgressRevision += 1 }
  }

  // MARK: Storage

  public internal(set) var scan: ScanResult? {
    didSet {
      findingsByID = Dictionary((scan?.findings ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      scanRevision += 1
      selectionRevision += 1
    }
  }
  public private(set) var scanState: ScanState = .idle {
    didSet { scanProgressRevision += 1 }
  }
  /// While scanning: what was just looked at, and how much has been found so far.
  public private(set) var scanActivity: (title: String, found: Int64)? {
    didSet { scanProgressRevision += 1 }
  }
  public private(set) var plan: CleanPlan? {
    didSet {
      planItems = Dictionary((plan?.items ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      planRevision += 1
      selectionRevision += 1
    }
  }
  public private(set) var cleanState: CleanState = .idle {
    didSet {
      scanProgressRevision += 1
      if case .finished(let id) = cleanState, oldValue != cleanState { proposalCleanFinished(id) }
    }
  }
  public private(set) var receipts: [Receipt] = [] {
    didSet { receiptsRevision += 1 }
  }
  /// Choices the person made by hand, which win over the plan.
  private var overrides: [String: Bool] = [:] {
    didSet { selectionRevision += 1 }
  }
  /// Set while the clean sheet works through only the rows the person picked in the
  /// list, whatever is ticked. The ticks themselves are left as they were.
  public private(set) var cleanFocus: Set<String>? {
    didSet { selectionRevision += 1 }
  }
  /// The plan's items and the scan's findings by identifier, so a row asking whether
  /// it is selected costs a lookup rather than a walk through hundreds of items.
  @ObservationIgnored private var planItems: [String: PlanItem] = [:]
  @ObservationIgnored private var findingsByID: [String: Finding] = [:]
  /// Bumped whenever the scan, plan, hand-made choices or settings change, so the
  /// selection's items and totals are worked out once per change rather than on every
  /// screen that shows them.
  var selectionRevision = 0
  @ObservationIgnored var configRevision = 0
  @ObservationIgnored var scanRevision = 0
  @ObservationIgnored var planRevision = 0
  @ObservationIgnored var usageRevision = 0
  @ObservationIgnored var receiptsRevision = 0
  @ObservationIgnored var snapshotRevision = 0
  @ObservationIgnored var appsRevision = 0
  @ObservationIgnored var scanProgressRevision = 0
  @ObservationIgnored var assistantRevision = 0
  @ObservationIgnored private var cachedSelection: (revision: Int, summary: SelectionSummary)?
  @ObservationIgnored private var cachedSegmentTotals: (revision: Int, totals: SegmentTotals)?

  // MARK: Disk usage

  public enum UsageState: Equatable, Sendable {
    case idle
    case measuring(done: Int, total: Int)
  }

  /// What the whole disk holds, folder by folder, from the last time it was measured.
  public internal(set) var usage: DiskUsage? {
    didSet { usageRevision += 1 }
  }
  /// Total size of macOS's own APFS volumes (System, Preboot, Recovery, VM) before a full disk walk runs.
  public internal(set) var systemVolumesBytes: Int64 = 0 {
    didSet { usageRevision += 1 }
  }
  public internal(set) var usageState: UsageState = .idle
  /// The places measured so far, while a measurement runs.
  public internal(set) var usagePartial: [UsageNode] = []
  @ObservationIgnored var usageCancel: CancelFlag?
  /// The Photos library, add-ons and app updates, as the window last asked for them.
  @ObservationIgnored var extras = StorageExtras()

  // MARK: Assistant

  public private(set) var providers: [ProviderStatus] = [] {
    didSet { assistantRevision += 1 }
  }
  public internal(set) var assistantState: AssistantState = .idle {
    didSet { assistantRevision += 1 }
  }
  public private(set) var advice: StorageAdvice? {
    didSet { assistantRevision += 1 }
  }
  public internal(set) var messages: [Message] = [] {
    didSet {
      assistantRevision += 1
      keepConversation()
    }
  }
  /// The conversation on screen, as it’s saved.
  public internal(set) var conversationID = UUID() {
    didSet { assistantRevision += 1 }
  }
  /// Saved conversations, pinned first, then the latest first.
  public internal(set) var savedConversations: [SavedConversation] = [] {
    didSet { assistantRevision += 1 }
  }

  // MARK: Permissions

  public private(set) var hasFullDiskAccess = FullDiskAccess.isGranted
  public private(set) var notificationsAllowed = false

  // MARK: Internals

  let defaults = UserDefaults.standard
  private let sampler = SystemSampler()
  let monitor: ThresholdMonitor
  private var samplingTask: Task<Void, Never>?
  private var scanCancel: CancelFlag?
  /// How many windows or popovers are showing live readings.
  private var surfaces = 0
  /// How many of them need the per-app breakdown, which costs more.
  private var detailWatchers = 0
  private var tick = 0
  var isLive = false
  /// Showing made-up findings and suggestions (`-demo YES`). Acting on a sample
  /// suggestion changes nothing.
  public private(set) var isDemo = false

  public init(live: Bool = true) {
    let loaded = live ? ConfigStore.load() : GladeConfig()
    config = loaded
    appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
    accent = Accent(rawValue: defaults.string(forKey: "accent") ?? "") ?? .glade
    customAccent = defaults.string(forKey: "customAccent") ?? "#1C9A68"
    menuBarShowsFreeSpace = defaults.object(forKey: "menuBarShowsFreeSpace") as? Bool ?? false
    showsSetup = live && !defaults.bool(forKey: "setupComplete")
    // `-startSection storage` on the command line opens the window on that section,
    // which is how screenshots of each screen are taken.
    if let wanted = defaults.string(forKey: "startSection"), let start = Section(rawValue: wanted) {
      section = start
    }
    monitor = ThresholdMonitor(settings: loaded.automation, stateFile: live ? GladePaths.support.appendingPathComponent("alerts.json") : nil)
    // Sample data is decided here, not in `start()`: a window can appear first, and
    // must not start reading the real network or apps.
    isLive = live && !defaults.bool(forKey: "demo")
  }

  /// Starts background work. Call once when the app launches.
  public func start() {
    // `-demo YES` shows made-up findings and only well-known apps, for screenshots
    // that don’t reveal anyone’s own files.
    if defaults.bool(forKey: "demo") {
      isLive = false
      isDemo = true
      // `-demoTrashEverything YES|NO` and `-demoLevel careful|balanced|aggressive` set
      // up a clean’s three outcomes (all to the Trash, all removed, mixed) for
      // screenshots, in memory only.
      if defaults.object(forKey: "demoTrashEverything") != nil { config.trashEverything = defaults.bool(forKey: "demoTrashEverything") }
      if let wanted = defaults.string(forKey: "demoLevel"), let level = CleanLevel(rawValue: wanted) { config.level = level }
      Task {
        var sample = await SampleData.capture()
        sample.apps = Self.demoApps(sample.apps)
        sample.suggestions = SampleData.sampleSuggestions(apps: sample.apps)
        loadSample(sample)
        loadNetworkSample(SampleData.sampleNetwork(.healthy))
        loadBatterySample(SampleData.sampleBattery(.charging))
        // `-demoSecurity attention` shows the section with something suspicious found.
        loadSecuritySample(SampleData.sampleSecurity(DemoState.value("demoSecurity") == "attention" ? .attention : .healthy))
        // `-demoSetup YES` shows Setup over the sample data.
        if DemoState.value("demoSetup") != nil { showsSetup = true }
        // `-demoSetup signin` shows it with no AI ready yet, only one to sign in to.
        if DemoState.value("demoSetup") == "signin" {
          providers = [ProviderStatus(id: "claude", name: "Claude Code", state: .needsSignIn(hint: "Run `claude` in Terminal and sign in."))]
        }
        // `-demoConversation empty` starts the Assistant with nothing asked yet.
        if DemoState.value("demoConversation") == "empty" { messages = [] }
        // `-demoConversation link` adds an answer with a web address, to check it opens.
        if DemoState.value("demoConversation") == "link" {
          messages = [
            Message(role: .person, text: "Where are my router’s settings?"),
            Message(role: .assistant, text: "Open **https://example.com/router** in your browser.", provider: "claude"),
          ]
        }
        // `-demoActions ask|auto|full` asks a sample question whose answer proposes
        // actions, under that mode (in memory only).
        if let mode = DemoState.value("demoActions").flatMap(ActionMode.init(rawValue:)) {
          config.assistant.actionMode = mode
          messages = []
          Task { await ask("My Mac feels slow. Quit what you can and run a speed test.") }
        }
        // `-demoRouter att` makes the sample router an AT&T gateway, so its access code
        // row shows. Its Keychain account is "BGW-TEST GLADE-TEST-0001".
        if DemoState.value("demoRouter") == "att", var report = network.status?.router {
          report.kind = "AT&T gateway"
          report.model = "BGW-TEST"
          report.serial = "GLADE-TEST-0001"
          network.status?.router = report
        }
        // `-demoProvider claude` puts that AI first, in memory only.
        if let first = DemoState.value("demoProvider") {
          config.assistant.order = [first] + config.assistant.order.filter { $0 != first }
        }
        // `-demoTrashOnly YES` unticks what never goes to the Trash (simulators and
        // worktrees are removed by their own tools), as a person might, so a clean can
        // be all Trash.
        if DemoState.value("demoTrashOnly") != nil {
          setSelected(cleanItems.filter { !$0.goesToTrash(config) }.map(\.id), false)
        }
        // `-demoAsking YES` shows the assistant at work on the selection.
        if DemoState.value("demoAsking") != nil { assistantState = .thinking("Looking at what’s safe to clear…") }
        // `-demoScan YES` starts a (made-up) scan straight away.
        if DemoState.value("demoScan") != nil { startScan() }
        // `-demoRelief confirm|result|partial` opens Free Up Memory at that step;
        // `partial` ends with one app still open.
        if let step = DemoState.value("demoRelief") {
          openRelief()
          if step != "confirm" { await performRelief() }
        }
        // `-demoAdvice short|long` starts with the assistant’s advice showing.
        if let length = defaults.string(forKey: "demoAdvice"), let scan {
          applySampleAdvice(SampleData.sampleAdvice(scan: scan, short: length == "short"))
          // `-demoAdvice earlier` then changes the selection by hand, so the advice
          // becomes an earlier selection.
          if length == "earlier", let first = cleanItems.first { setSelected(first.id, false) }
        }
      }
      return
    }
    guard isLive, samplingTask == nil else { return }
    // Clicking a notification opens the window where it can be acted on.
    Notifier.handleClicks { kind in
      Log.info(.app, "Opened from a \(kind) notification")
      NSWorkspace.shared.open(Self.link(forNotification: kind))
    }
    Log.info(.app, "\(Brand.name) \(Brand.version) (\(Brand.build)) started; Full Disk Access \(hasFullDiskAccess ? "on" : "off")")
    Task { [weak self] in
      let loaded = await Task.detached(priority: .userInitiated) {
        (ScanEngine.loadLast(), Cleaner.receipts(), DiskUsageMeter.loadLast())
      }.value
      guard let self else { return }
      if self.scan == nil, let last = loaded.0, Date().timeIntervalSince(last.finished) < Cleaner.maximumScanAge {
        self.scan = last
        self.rebuildPlan()
      }
      if self.receipts.isEmpty {
        self.receipts = loaded.1
      }
      if let savedUsage = loaded.2 {
        if self.usage == nil { self.usage = savedUsage }
      } else if self.usage == nil {
        let volumes = await DiskUsageMeter.systemVolumes()
        let total = volumes.reduce(Int64(0)) { $0 + $1.bytes }
        if self.usage == nil, total > 0 { self.systemVolumesBytes = total }
      }
    }
    Task { [weak self] in await self?.loadConversations() }
    Task { [weak self] in await self?.loadNotes() }
    applyGlobalShortcut()
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { note in
      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      ActivityLog.noteActivation(bundleID: app?.bundleIdentifier)
    }
    samplingTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let self else { return }
        await self.sample()
        // Brisk while someone is looking, quiet in the background so idle CPU stays near zero.
        try? await Task.sleep(for: .seconds(self.surfaces > 0 ? 2.5 : 30))
      }
    }
    Task {
      await refreshProviders()
      notificationsAllowed = await Notifier.isAllowed()
    }
  }

  public func finishSetup() {
    defaults.set(true, forKey: "setupComplete")
    showsSetup = false
  }

  // MARK: Live readings

  /// A window or popover showing live readings appeared. Pair with `surfaceDisappeared`.
  /// - Parameter detail: It shows the per-app breakdown too.
  public func surfaceAppeared(detail: Bool = false) {
    surfaces += 1
    if detail { detailWatchers += 1 }
    // Avoid an extra spike when switching rapidly between sections if readings are already fresh.
    let stale = snapshot.map { Date().timeIntervalSince($0.date) >= 2.0 } ?? true
    if stale || (detail && apps.isEmpty) {
      Task { await sample() }
    }
  }

  public func surfaceDisappeared(detail: Bool = false) {
    surfaces = max(0, surfaces - 1)
    if detail { detailWatchers = max(0, detailWatchers - 1) }
  }

  /// Someone has a window or the popover open on live readings.
  var isWatched: Bool { surfaces > 0 }
  /// The window is open on live readings, not just the menu bar popover.
  var isWindowWatched: Bool { surfaces > upkeepWork.menuWatchers }

  /// Takes on a scan that ran by itself, as a scan the person started would be.
  func adopt(_ result: ScanResult) {
    scan = result
    overrides = [:]
    advice = nil
    rebuildPlan()
  }

  func refreshReceipts() {
    Task { receipts = await Task.detached(priority: .utility) { Cleaner.receipts() }.value }
  }

  private func sample() async {
    let reading = await sampler.snapshot()
    snapshot = reading
    history.append(reading)
    if history.count > 180 { history.removeFirst(history.count - 180) }
    tick += 1

    // The per-app breakdown costs a few milliseconds, so only do it when it’s on
    // screen, and then every other reading.
    if detailWatchers > 0, tick % 2 == 0 || apps.isEmpty {
      await refreshApps()
    }
    Task { [weak self] in await self?.sampleBattery() }
    Task { [weak self] in await self?.sampleNetwork() }
    Task { [weak self] in await self?.sampleUpkeep() }
    for alert in await monitor.ingest(reading) {
      alerts.insert(alert, at: 0)
      if alerts.count > 20 { alerts.removeLast() }
      await handle(alert)
    }
  }

  /// Sample data shows only well-known apps, never the person’s own.
  static func demoApps(_ apps: [AppUsage]) -> [AppUsage] {
    let known = ["Xcode", "Safari", "Mail", "Messages", "Music", "Finder", "Simulator", "Simulator devices", "Docker", "Notes", "Photos", "Terminal", "Calendar", "Preview", "TV", "Podcasts", "Maps", "Reminders", "Glade"]
    var shown = apps.filter { app in known.contains(app.name) || app.bundleIdentifier?.hasPrefix("com.apple.") == true }
    // `-demoGraphics YES` gives a few apps a share of the graphics chip, so the
    // Graphics column shows.
    if DemoState.value("demoGraphics") != nil {
      let shares: [String: Double] = ["Safari": 6.4, "Simulator": 12.8, "Xcode": 3.1, "Music": 0.8]
      for index in shown.indices { if let share = shares[shown[index].name] { shown[index].gpuPercent = share } }
    }
    return shown
  }

  public func refreshApps() async {
    // Run process reading, app grouping, simulator breakdown and advisor rules off the main actor.
    let sampler = self.sampler
    let isDemo = self.isDemo
    let power = snapshot?.power
    let currentSnapshot = snapshot
    let currentConfig = config
    let outcome = await Task.detached(priority: .utility) { () -> (apps: [AppUsage], context: ActivityContext, simulators: [SimulatorUsage], suggestions: [PerformanceSuggestion]?) in
      let reading = await sampler.appsAndSimulators()
      let listing = reading.apps
      let devices = reading.simulators
      let current = ActivityContext.current(apps: listing, power: power)
      let advice: [PerformanceSuggestion]? = if let currentSnapshot, !isDemo {
        PerformanceAdvisor.suggestions(
          snapshot: currentSnapshot, apps: listing, context: current, simulators: devices, config: currentConfig
        )
      } else {
        nil
      }
      return (listing, current, devices, advice)
    }.value
    let listing = isDemo ? Self.demoApps(outcome.apps) : outcome.apps
    apps = listing
    context = isDemo ? ActivityContext.current(apps: listing, power: power) : outcome.context
    simulators = outcome.simulators
    if let advice = outcome.suggestions { suggestions = advice }
  }

  /// Shuts a simulator down, as turning a phone off would: its apps stop, its data stays.
  @discardableResult
  public func shutDown(_ simulator: SimulatorUsage) async -> String {
    do {
      let result = try await SimulatorControl.shutdown(simulator)
      await refreshApps()
      return result.message
    } catch {
      return error.localizedDescription
    }
  }

  private func handle(_ alert: ThresholdAlert) async {
    var body = alert.body
    if alert.kind == .lowStorage, config.automation.autoCleanOnLowStorage {
      if let freed = await automaticClean(), freed > 0 { body += " Glade freed \(Format.bytes(freed)) of caches." }
    } else if alert.kind == .lowStorage, let scan {
      let plan = Planner.plan(scan: scan, level: config.level, config: config)
      if let hint = Planner.bolderLevelHint(scan: scan, plan: plan, config: config) {
        // Names this level's figure too, so it replaces the sentence below.
        body += " \(hint)"
      } else if plan.immediateBytes > 0 {
        body += " A \(config.level.title) clean would free \(Format.bytes(plan.immediateBytes))."
      } else if plan.selectedBytes > 0 {
        body += " A \(config.level.title) clean would move \(Format.bytes(plan.selectedBytes)) to the Trash."
      }
    } else if alert.kind == .memoryPressure {
      await refreshApps()
      // Names what Free Up Memory would give back; clicking the notification opens it.
      let plan = reliefPlan
      let bytes = plan.memoryBytes(of: plan.defaultSelection)
      if bytes > 0 {
        body += " Free Up Memory would give back about \(Format.bytes(bytes))."
      } else if let top = suggestions.first(where: \.actionable) {
        body += " \(top.title)."
      }
    } else if alert.kind == .sustainedCPU {
      await refreshApps()
      if let top = suggestions.first(where: \.actionable) { body += " \(top.title)." }
    }
    await Notifier.post(title: alert.title, body: body, kind: alert.kind.rawValue)
    if config.assistant.proactive { await checkIn(about: alert) }
  }

  /// Has the assistant look at what set off an alert, when the person has switched
  /// that on. Counted against the runs-a-day limit they chose.
  private func checkIn(about alert: ThresholdAlert) async {
    do {
      if alert.kind == .lowStorage {
        if scan == nil || Date().timeIntervalSince(scan?.finished ?? .distantPast) > 6 * 3600 {
          let fresh = await ScanEngine.run(config: config)
          Task { await PersistenceWriter.shared.saveScan(fresh) }
          scan = fresh
          rebuildPlan()
        }
        guard let scan else { return }
        if apps.isEmpty { await refreshApps() }
        let base = Planner.plan(scan: scan, level: config.level, config: config, includeRules: true)
        let result = try await Assistant.advise(
          scan: scan, plan: base, goal: "Free space is low (\(alert.body)) Suggest what to clear.",
          activity: MacDescription.activity(context: context, apps: apps), config: config, proactive: true,
          providers: AgentProviders.all
        )
        plan = result.plan
        advice = result.advice
        overrides = [:]
        messages.append(Message(role: .assistant, text: result.advice.summary, provider: result.advice.provider, model: result.advice.model, advice: result.advice))
        await Notifier.post(title: "\(Brand.name) has a plan", body: result.advice.summary, kind: "assistant")
      } else {
        await refreshApps()
        let description = MacDescription.build(
          snapshot: snapshot, apps: apps, context: context, suggestions: suggestions, scan: scan, plan: plan,
          battery: batteryBrief
        )
        let reply = try await Assistant.ask(
          "\(alert.title). \(alert.body) What is the cause, and what would you quit or shut down?",
          snapshot: description, config: config, proactive: true, providers: AgentProviders.all
        )
        messages.append(Message(role: .assistant, text: reply.answer, provider: reply.provider, model: reply.model))
        await Notifier.post(title: alert.title, body: String(reply.answer.prefix(220)), kind: "assistant")
      }
    } catch {
      Log.info(.agent, "Proactive check-in skipped: \(error.localizedDescription)")
    }
  }

  /// The Careful clean, run unattended because the person switched that on.
  private func automaticClean() async -> Int64? {
    let result = await ScanEngine.run(config: config)
    Task { await PersistenceWriter.shared.saveScan(result) }
    let ids = Planner.plan(scan: result, level: .careful, config: config).selectedIDs
    guard !ids.isEmpty, let receipt = try? await Cleaner.clean(
      ids: ids, from: result, config: config,
      options: CleanOptions(dryRun: false, initiator: .automation(rule: "low storage"))
    ) else { return nil }
    let remaining = result.removing(receipt)
    scan = remaining
    Task { await PersistenceWriter.shared.saveScan(remaining) }
    rebuildPlan()
    receipts = await Task.detached(priority: .utility) { Cleaner.receipts() }.value
    return receipt.freedBytes
  }

  // MARK: Scanning

  public var isScanning: Bool { scanState != .idle }

  public func startScan(deep: Bool = false) {
    guard !isScanning else { return }
    let cancel = CancelFlag()
    scanCancel = cancel
    scanState = .scanning(done: 0, total: 1)
    scanActivity = nil
    hasFullDiskAccess = FullDiskAccess.isGranted
    let config = config
    // Sample data never scans the real disk: a made-up scan walks through the same
    // steps and ends where it started.
    if isDemo, let sample = scan {
      Task { await simulateScan(sample, cancel: cancel) }
      return
    }
    Task { [weak self] in
      let result = await ScanEngine.run(config: config, deep: deep, cancel: cancel) { [weak self] progress in
        Task { @MainActor in
          guard let self, self.isScanning else { return }
          self.scanState = .scanning(done: progress.finished, total: progress.total)
          self.scanActivity = (progress.message, progress.foundBytes)
        }
      }
      guard let self else { return }
      if !cancel.isCancelled {
        Task { await PersistenceWriter.shared.saveScan(result) }
        self.scan = result
        self.overrides = [:]
        self.advice = nil
        self.rebuildPlan()
      }
      self.scanState = .idle
    }
  }

  /// Demo mode only: shows a scan’s progress over the sample findings.
  private func simulateScan(_ sample: ScanResult, cancel: CancelFlag) async {
    let steps = ["Xcode build data", "Simulators", "Package caches", "AI models", "Agent sessions", "Worktrees", "App caches", "Downloads & installers", "Large files", "Logs"]
    let total = sample.findings.filter { $0.within == nil }.reduce(Int64(0)) { $0 + $1.bytes }
    for (index, title) in steps.enumerated() {
      try? await Task.sleep(for: .milliseconds(900))
      if cancel.isCancelled { break }
      scanState = .scanning(done: index + 1, total: steps.count)
      scanActivity = (title, total * Int64(index + 1) / Int64(steps.count))
    }
    scanState = .idle
  }

  public func cancelScan() {
    scanCancel?.cancel()
  }

  // MARK: The plan and selection

  public var level: CleanLevel {
    get { config.level }
    set { config.level = newValue }
  }

  func rebuildPlan() {
    guard let scan else {
      plan = nil
      return
    }
    plan = Planner.plan(scan: scan, level: config.level, config: config, includeRules: true)
    advice = nil
  }

  public func isSelected(_ id: String) -> Bool {
    if let choice = overrides[id] { return choice }
    // Read so a row showing this redraws when the plan changes; the lookup is untracked.
    _ = plan
    return planItems[id]?.selected ?? false
  }

  /// Why the plan did or didn’t select a finding.
  public func reason(for id: String) -> String? {
    if overrides[id] != nil { return "You chose this." }
    _ = plan
    return planItems[id]?.reason
  }

  /// Selects or deselects a finding by hand. Blocked findings can’t be selected.
  public func setSelected(_ id: String, _ selected: Bool) {
    guard let finding = findingsByID[id], !(selected && finding.isBlocked) else { return }
    overrides[id] = selected
  }

  public func setSelected(_ ids: [String], _ selected: Bool) {
    var next = overrides
    for id in ids {
      guard let finding = findingsByID[id], !(selected && finding.isBlocked) else { continue }
      next[id] = selected
    }
    if next != overrides { overrides = next }
  }

  /// Makes the next clean about these findings only, for freeing the rows picked in
  /// the list without changing what is ticked. Ones that can’t be removed are left out.
  public func focusClean(on ids: [String]) {
    cleanFocus = Set(ids.filter { findingsByID[$0].map { !$0.isBlocked } ?? false })
  }

  /// Goes back to cleaning what is ticked.
  public func endCleanFocus() {
    if cleanFocus != nil { cleanFocus = nil }
  }

  /// Drops hand-made choices and goes back to what the level selects.
  public func resetSelection() {
    overrides = [:]
  }

  public var hasManualChoices: Bool { !overrides.isEmpty }

  public var selectedIDs: [String] { selection.ids }

  /// Every ticked finding regardless of clean focus, sorted for stable wire diffs.
  var tickedIDs: [String] {
    if cleanFocus == nil { return selection.ids.sorted() }
    return (scan?.findings.filter { isSelected($0.id) }.map(\.id) ?? []).sorted()
  }

  /// Findings whose selection was set by hand, sorted for stable wire diffs.
  var overrideIDs: [String] { overrides.keys.sorted() }

  /// What a clean of the selection works through, biggest first: each finding once,
  /// leaving out any inside another selected one (it goes with it). Every count of
  /// items, in the clean bar, the inspector, the confirmation and the result, is this.
  public var cleanItems: [Finding] { selection.items }

  /// The selection’s total, with nested folders counted once.
  public var selectedBytes: Int64 { selection.selected }
  /// How much of it is freed straight away.
  public var immediateBytes: Int64 { selection.immediate }
  /// How much of it goes to the Trash, which frees nothing until it is emptied.
  public var trashBytes: Int64 { max(0, selection.selected - selection.immediate) }

  /// The selection worked out once per change of scan, plan, choices or settings.
  private var selection: SelectionSummary {
    let revision = selectionRevision
    if let cachedSelection, cachedSelection.revision == revision { return cachedSelection.summary }
    let focus = cleanFocus
    let summary = SelectionSummary(scan: scan, plan: plan, config: config) { focus?.contains($0) ?? isSelected($0) }
    cachedSelection = (revision, summary)
    return summary
  }

  // MARK: Cleaning

  public var isCleaning: Bool {
    if case .cleaning = cleanState { return true }
    return false
  }

  /// Removes everything selected.
  public func clean() async {
    guard let scan, !isCleaning else { return }
    // Only the outermost of nested findings: the rest go with them.
    let ids = cleanItems.map(\.id)
    guard !ids.isEmpty else { return }
    cleanState = .cleaning(done: 0, total: ids.count, title: "")
    // Sample findings point at real places in the home folder, so a demo clean only
    // pretends: nothing is removed and the real last scan is left alone.
    if isDemo {
      await simulateClean(ids: ids, scan: scan)
      return
    }
    do {
      let receipt = try await Cleaner.clean(
        ids: ids, from: scan, config: config, options: CleanOptions(dryRun: false, initiator: .user, askFinder: true)
      ) { [weak self] done, total, title in
        Task { @MainActor in
          guard let self, self.isCleaning else { return }
          self.cleanState = .cleaning(done: done, total: total, title: title)
        }
      }
      let remaining = scan.removing(receipt)
      Task { await PersistenceWriter.shared.saveScan(remaining) }
      self.scan = remaining
      // A clean of picked rows leaves the ticks on everything else as they were.
      if cleanFocus == nil { overrides = [:] }
      rebuildPlan()
      receipts = await Task.detached(priority: .utility) { Cleaner.receipts() }.value
      cleanState = .finished(receiptID: receipt.id)
    } catch {
      cleanState = .failed(error.localizedDescription)
    }
  }

  /// Removes findings the Assistant chose under Auto or Full Access, outside the
  /// selection and without the confirmation sheet. `Cleaner` checks each one again as
  /// it always does; the receipt says the Assistant started it.
  func assistantClean(ids: [String], provider: String) async -> Receipt? {
    guard let scan, !isCleaning, !ids.isEmpty, !isDemo else { return nil }
    do {
      let receipt = try await Cleaner.clean(
        ids: ids, from: scan, config: config, options: CleanOptions(dryRun: false, initiator: .assistant(provider: provider))
      )
      let remaining = scan.removing(receipt)
      Task { await PersistenceWriter.shared.saveScan(remaining) }
      self.scan = remaining
      rebuildPlan()
      receipts = await Task.detached(priority: .utility) { Cleaner.receipts() }.value
      Log.info(.agent, "The Assistant’s clean removed \(receipt.entries.filter { $0.outcome.freedSpace }.count) of \(ids.count) items")
      return receipt
    } catch {
      Log.warning(.agent, "The Assistant’s clean failed: \(error.localizedDescription)")
      return nil
    }
  }

  /// Demo mode only: walks through the selection as a clean would and records what
  /// it would have done, without touching the disk.
  private func simulateClean(ids: [String], scan: ScanResult) async {
    var entries: [ReceiptEntry] = []
    for (index, id) in ids.enumerated() {
      guard let finding = scan.finding(id) else { continue }
      cleanState = .cleaning(done: index, total: ids.count, title: finding.title)
      try? await Task.sleep(for: .milliseconds(120))
      let trashed = finding.goesToTrash(config)
      let outcome: RemovalOutcome = trashed
        ? .trashed(locations: Dictionary(uniqueKeysWithValues: finding.paths.map { ($0, "~/.Trash/" + ($0 as NSString).lastPathComponent) }))
        : .deleted
      entries.append(ReceiptEntry(
        id: finding.id, title: finding.title, category: finding.category, paths: finding.paths,
        bytes: finding.bytes, outcome: outcome
      ))
    }
    // Only what was deleted frees space; the Trash holds on to the rest.
    let freed = entries.reduce(Int64(0)) { $0 + ($1.outcome == .deleted ? $1.bytes : 0) }
    let receipt = Receipt(
      id: UUID().uuidString, date: Date(), initiator: .user, dryRun: false, entries: entries,
      freeBefore: scan.volume.availableBytes, freeAfter: scan.volume.availableBytes + freed
    )
    self.scan = scan.removing(receipt)
    receipts.insert(receipt, at: 0)
    if cleanFocus == nil { resetSelection() }
    cleanState = .finished(receiptID: receipt.id)
  }

  public func dismissCleanResult() {
    cleanState = .idle
  }

  public func receipt(_ id: String) -> Receipt? {
    receipts.first { $0.id == id }
  }

  /// Moves a clean’s Trash items back where they were.
  @discardableResult
  public func putBack(_ receipt: Receipt) async -> Cleaner.RestoreResult {
    if isDemo { return Self.pretendRestore(receipt) }
    return await Cleaner.restore(receipt, askFinder: true)
  }

  // MARK: Assistant

  public func refreshProviders() async {
    providers = await AgentProviders.statuses()
  }

  /// The provider that would answer right now, in the person’s preferred order.
  public var activeProvider: ProviderStatus? {
    let ordered = config.assistant.order.compactMap { id in providers.first { $0.id == id } }
      + providers.filter { !config.assistant.order.contains($0.id) }
    return ordered.first(where: \.isReady)
  }

  /// Asks the assistant to refine the plan at the current level.
  public func adviseStorage(goal: String? = nil) async {
    guard let scan else { return }
    assistantState = .thinking("Looking at what’s safe to clear…")
    // Sample data is never sent to a real AI; a made-up answer arrives instead.
    if isDemo {
      try? await Task.sleep(for: .seconds(2.5))
      applySampleAdvice(SampleData.sampleAdvice(scan: scan))
      assistantState = .idle
      return
    }
    let base = Planner.plan(scan: scan, level: config.level, config: config, includeRules: true)
    if apps.isEmpty { await refreshApps() }
    do {
      let result = try await Assistant.advise(
        scan: scan, plan: base, goal: goal, activity: MacDescription.activity(context: context, apps: apps),
        config: config, providers: AgentProviders.all
      )
      plan = result.plan
      advice = result.advice
      overrides = [:]
      messages.append(Message(role: .assistant, text: result.advice.summary, provider: result.advice.provider, model: result.advice.model, advice: result.advice))
      assistantState = .idle
    } catch {
      messages.append(Message(role: .problem, text: error.localizedDescription))
      assistantState = .failed(error.localizedDescription)
    }
  }

  /// Sends a question. Requests to free space change the plan; anything else gets a
  /// written answer.
  public func ask(_ question: String) async {
    let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    let earlier = conversationSoFar
    messages.append(Message(role: .person, text: text))
    // Removing something named gets a proposal to confirm, not a plan.
    if RemovalRequest.wantsProposal(QuestionTopic.withoutPaths(text), scan: scan) {
      await proposeRemoval(text)
      return
    }
    let lowered = text.lowercased()
    // Little Snitch questions get a review of the imported rules.
    if lowered.contains("little snitch") {
      var hasRules = network.littleSnitch != nil
      if !hasRules {
        hasRules = await Task.detached(priority: .utility) { LittleSnitchRules.load() != nil }.value
      }
      if hasRules {
        await reviewLittleSnitch(goal: text, asked: true)
        return
      }
    }
    // Whole words only, and never a pasted file's name: "CleanShot" isn't "clean".
    if QuestionTopic.wantsSpace(text), scan != nil {
      await adviseStorage(goal: text)
      return
    }
    assistantState = .thinking("Thinking…")
    if isDemo {
      try? await Task.sleep(for: .seconds(2.5))
      var answer = Message(role: .assistant, text: SampleData.formattedAnswer(snapshot: snapshot, apps: apps), provider: "claude")
      // `-demoActions YES`: the sample answer proposes the first actions offered.
      if DemoState.value("demoActions") != nil {
        let offered = await offeredActions(for: text)
        let picked = Array(offered.filter { $0.kind != .putBack }.prefix(2)) + offered.filter { $0.kind == .speedTest }
        answer.actions = ActionCardState(actions: Array(picked.prefix(ActionPolicy.perAnswer)), request: text, proposer: "claude", mode: config.assistant.actionMode)
      }
      messages.append(answer)
      assistantState = .idle
      if answer.actions != nil { await settleActions(in: answer.id) }
      return
    }
    await refreshApps()
    await refreshBatteryForAssistant()
    let networkBrief = await networkForAssistant(text, earlier: earlier)
    let netHistory: NetworkHistory? = if networkBrief == nil {
      nil
    } else if network.history.since != nil {
      network.history
    } else {
      await Task.detached(priority: .utility) { NetworkHistoryStore.load() }.value
    }
    let description = MacDescription.build(
      snapshot: snapshot, apps: apps, context: context, suggestions: suggestions, scan: scan, plan: plan,
      battery: batteryBrief, network: networkBrief, networkHistory: netHistory
    )
    let offered = await offeredActions(for: text)
    do {
      let reply = try await Assistant.ask(
        text, snapshot: description, earlier: earlier, actions: offered, config: config, providers: AgentProviders.all
      )
      var answer = Message(role: .assistant, text: reply.answer, provider: reply.provider, model: reply.model)
      answer.suggestedNote = reply.remember
      if !reply.actions.isEmpty {
        answer.actions = ActionCardState(actions: reply.actions, request: text, proposer: reply.provider, mode: config.assistant.actionMode)
      }
      messages.append(answer)
      assistantState = .idle
      if answer.actions != nil { await settleActions(in: answer.id) }
    } catch {
      messages.append(Message(role: .problem, text: error.localizedDescription))
      assistantState = .failed(error.localizedDescription)
    }
  }

  /// Demo mode only: applies made-up advice the way a real run’s would be.
  private func applySampleAdvice(_ sample: StorageAdvice?) {
    guard let sample, let scan, var updated = plan else { return }
    for note in sample.select { if let index = updated.items.firstIndex(where: { $0.id == note.id }) { updated.items[index].selected = true } }
    for note in sample.deselect { if let index = updated.items.firstIndex(where: { $0.id == note.id }) { updated.items[index].selected = false } }
    Planner.total(&updated, scan: scan, config: config)
    plan = updated
    overrides = [:]
    // The answer names the total the clean bar now shows.
    var answer = sample
    answer.summary = answer.summary.replacingOccurrences(of: "{total}", with: Format.bytes(immediateBytes))
    advice = answer
    messages.append(Message(role: .assistant, text: answer.summary, provider: answer.provider, model: answer.model, advice: answer))
  }

  /// The conversation on screen as the Assistant sees it: what was asked and answered,
  /// without problems Glade reported.
  var conversationSoFar: [ConversationTurn] {
    messages.compactMap { message in
      switch message.role {
      case .person: ConversationTurn(role: .person, text: message.text)
      case .assistant:
        // What Glade did about the answer, in its own words, so the next answer knows.
        ConversationTurn(role: .assistant, text: message.actions.map { card in
          card.outcomeLines.isEmpty ? message.text : message.text + "\n\n(Glade: " + card.outcomeLines.joined(separator: " ") + ")"
        } ?? message.text)
      case .problem: nil
      }
    }
  }

  /// Starts a new conversation. The one on screen is already saved.
  public func clearConversation() {
    conversationID = UUID()
    messages = []
    assistantState = .idle
  }

  // MARK: Apps

  /// Asks an app to quit. Returns a sentence describing what happened.
  @discardableResult
  public func quit(_ app: AppUsage, force: Bool = false) async -> String {
    do {
      let result = force ? try await AppControl.forceQuit(app.id) : try await AppControl.quit(app.id)
      await refreshApps()
      return result.message
    } catch {
      return error.localizedDescription
    }
  }

  @discardableResult
  public func relaunch(_ app: AppUsage) async -> String {
    do {
      let result = try await AppControl.relaunch(app.id)
      await refreshApps()
      return result.message
    } catch {
      return error.localizedDescription
    }
  }

  /// Adds or removes an app from the list the assistant never suggests quitting.
  public func setKeepRunning(_ app: AppUsage, _ keep: Bool) {
    let key = app.bundleIdentifier ?? app.name
    config.keepRunning.removeAll { $0 == key }
    if keep { config.keepRunning.append(key) }
  }

  public func keepsRunning(_ app: AppUsage) -> Bool {
    config.keepRunning.contains(app.bundleIdentifier ?? app.name)
  }

  // MARK: Permissions

  public func refreshPermissions() async {
    // Sample data stands for a Mac with access on, so every screen agrees.
    if !isDemo { hasFullDiskAccess = FullDiskAccess.isGranted }
    notificationsAllowed = await Notifier.isAllowed()
  }

  public func requestNotifications() async {
    notificationsAllowed = await Notifier.request()
  }

  public func openFullDiskAccessSettings() {
    NSWorkspace.shared.open(FullDiskAccess.settingsURL)
  }

  // MARK: Derived values for display

  private struct SegmentTotals {
    var familyTotals: [CategoryFamily: Int64] = [:]
    var installedAppBundles: Int64 = 0
    var homeAppBundles: Int64 = 0
    var reclaimableUnderHome: Int64 = 0
    var reclaimableUnderSystem: Int64 = 0
    var simRuntimeBytes: Int64 = 0
  }

  private var segmentTotals: SegmentTotals {
    if let cachedSegmentTotals, cachedSegmentTotals.revision == scanRevision {
      return cachedSegmentTotals.totals
    }
    var totals = SegmentTotals()
    if let scan {
      let home = Protection.clean(NSHomeDirectory())
      let homePrefix = home + "/"
      let homeApps = home + "/Applications"
      let homeAppsPrefix = homeApps + "/"
      let systemPrefixes = ["/private", "/Library", "/opt", "/usr"]
      for finding in scan.findings where finding.within == nil {
        if finding.category == .installedApps {
          let bundle = finding.app?.bundleBytes ?? 0
          totals.installedAppBundles += bundle
          if let raw = finding.app?.bundlePath ?? finding.paths.first {
            let path = Protection.clean(raw)
            if path == homeApps || path.hasPrefix(homeAppsPrefix) {
              totals.homeAppBundles += bundle
            }
          }
          continue
        }
        guard finding.category.countsAsReclaimable else { continue }
        totals.familyTotals[finding.category.family, default: 0] += finding.bytes
        if case .simulatorRuntime = finding.method {
          totals.simRuntimeBytes += finding.bytes
        } else if finding.ruleID == "sim.runtime" {
          totals.simRuntimeBytes += finding.bytes
        }
        if let first = finding.paths.first {
          let path = Protection.clean(first)
          if path == home || path.hasPrefix(homePrefix) {
            totals.reclaimableUnderHome += finding.bytes
          } else if systemPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            totals.reclaimableUnderSystem += finding.bytes
          }
        }
      }
    }
    cachedSegmentTotals = (scanRevision, totals)
    return totals
  }

  /// The disk drawn as a bar: reclaimable space by family, installed apps, macOS,
  /// personal files, and whatever remains.
  public var storageSegments: [BarSegment] {
    guard let volume = snapshot?.disk ?? scan?.volume else { return [] }
    let totals = segmentTotals
    let home = Protection.clean(NSHomeDirectory())
    let dataRoot = "/System/Volumes/Data"

    var homeAreaBytes: Int64 = 0
    var applicationsAreaBytes: Int64 = 0
    var macosAreaBytes: Int64 = 0
    if let usage {
      for area in usage.areas {
        let key = area.path.map(Protection.clean) ?? area.id
        if key == home {
          homeAreaBytes += area.bytes
        } else if key == "/Applications" || key == dataRoot + "/Applications" {
          applicationsAreaBytes += area.bytes
        } else if area.id == "volume:macos" || area.id == "sample:macOS" ||
                  area.id == "volume:swap" || area.id == "sample:Memory Swap" ||
                  key == "/private" || key == dataRoot + "/private" || area.id == "sample:System Data" ||
                  key == "/Library" || key == dataRoot + "/Library" || area.id == "sample:Library (Shared by All Accounts)" ||
                  key == "/opt" || key == dataRoot + "/opt" ||
                  key == "/usr" || key == dataRoot + "/usr" ||
                  key == "/usr/local" || key == dataRoot + "/usr/local" ||
                  area.id == "small" {
          macosAreaBytes += area.bytes
        } else if key == dataRoot + "/System" || area.id == "sample:macOS Downloads & Assets" {
          macosAreaBytes += max(0, area.bytes - totals.simRuntimeBytes)
        }
      }
    }

    let rawInstalledApps = scan != nil ? totals.installedAppBundles : applicationsAreaBytes
    let rawMacOS = usage != nil ? max(0, macosAreaBytes - totals.reclaimableUnderSystem) : systemVolumesBytes
    let rawPersonal = usage != nil ? max(0, homeAreaBytes - totals.reclaimableUnderHome - totals.homeAppBundles) : 0

    var reclaimable: Int64 = 0
    for family in CategoryFamily.allCases {
      reclaimable += totals.familyTotals[family] ?? 0
    }
    var remaining = max(0, volume.usedBytes - reclaimable)
    let installedApps = min(rawInstalledApps, remaining)
    remaining -= installedApps
    let macos = min(rawMacOS, remaining)
    remaining -= macos
    let personal = min(rawPersonal, remaining)
    remaining -= personal

    var segments: [BarSegment] = []
    for family in CategoryFamily.allCases {
      let bytes = totals.familyTotals[family] ?? 0
      guard bytes > 0 else { continue }
      let title: String = switch family {
      case .apps where installedApps > 0: "App Caches"
      case .system where macos > 0: "Temp & Logs"
      default: family.title
      }
      segments.append(BarSegment(id: family.rawValue, title: title, bytes: bytes, color: family.color))
    }
    if installedApps > 0 {
      segments.append(BarSegment(id: "installedApps", title: "Installed Apps", bytes: installedApps, color: Color(nsColor: .systemIndigo)))
    }
    if macos > 0 {
      segments.append(BarSegment(id: "macos", title: usage != nil ? "macOS & System" : "macOS", bytes: macos, color: Color(nsColor: .systemGray)))
    }
    if personal > 0 {
      segments.append(BarSegment(id: "personal", title: "Home & App Data", bytes: personal, color: Color(nsColor: .systemCyan)))
    }
    if remaining > 0 || segments.isEmpty {
      let otherTitle: String = if scan == nil && usage == nil {
        "Used"
      } else if usage != nil {
        hasFullDiskAccess ? "Protected & Other" : "Protected & Unmeasured"
      } else {
        "Everything Else"
      }
      segments.append(BarSegment(id: "other", title: otherTitle, bytes: remaining, color: Color.primary.opacity(0.16)))
    }
    return segments
  }

  /// Fills the model with made-up data for rendering screens without touching the Mac.
  public func loadSample(_ sample: SampleData) {
    snapshot = sample.snapshot
    history = sample.history
    apps = sample.apps
    context = sample.context
    suggestions = sample.suggestions
    scan = sample.scan
    receipts = sample.receipts
    providers = sample.providers
    messages = sample.messages
    savedConversations = Self.sampleConversations()
    upkeep = SampleData.sampleUpkeep()
    throughput = (4_200_000, 312_000)
    hasFullDiskAccess = true
    notificationsAllowed = true
    showsSetup = false
    // Sample suggestions get their buttons, and pressing one changes nothing.
    isDemo = true
    rebuildPlan()
  }
}
