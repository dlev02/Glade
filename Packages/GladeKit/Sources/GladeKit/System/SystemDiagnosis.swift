import Foundation

/// A single root-cause item explaining why the Mac is slow, hot, draining power or low on space.
public struct DiagnosisFinding: Codable, Sendable, Hashable {
  public enum Area: String, Codable, Sendable {
    case cpu, gpu, memory, spotlight, battery, storage
  }

  public enum Severity: String, Codable, Sendable {
    case info, warning, high
  }

  public var area: Area
  public var severity: Severity
  public var title: String
  public var detail: String
  public var nextStep: String

  public init(area: Area, severity: Severity, title: String, detail: String, nextStep: String) {
    self.area = area
    self.severity = severity
    self.title = title
    self.detail = detail
    self.nextStep = nextStep
  }
}

/// One top resource driver (app, command-line tool or macOS daemon) with plain-English context.
public struct ResourceDriver: Codable, Sendable, Hashable {
  public var id: String
  public var name: String
  public var kind: AppUsage.Kind
  public var isSystem: Bool
  public var cpuPercent: Double
  public var gpuPercent: Double?
  public var memoryBytes: Int64
  public var energyWatts: Double?
  public var pids: Int
  public var explanation: String?
  public var startedBy: [String]?
  public var unusual: String?
}

/// Complete root-cause diagnosis of this Mac: CPU, GPU, memory, Spotlight indexing thrash,
/// battery/sleep blockers, APFS snapshots and storage hotspots in one call.
public struct SystemDiagnosis: Codable, Sendable {
  public var date: Date
  public var snapshot: SystemSnapshot
  public var topCPU: [ResourceDriver]
  public var topGPU: [ResourceDriver]
  public var topMemory: [ResourceDriver]
  public var leakingHelpers: [ResourceDriver]
  public var idleSimulators: [SimulatorUsage]
  public var spotlight: SpotlightAudit
  public var awakeHolders: [AwakeHolder]
  public var apfsSnapshots: [LocalSnapshot]
  public var storage: StorageBrief
  public var findings: [DiagnosisFinding]

  public struct StorageBrief: Codable, Sendable {
    public var availableBytes: Int64
    public var freeBytes: Int64
    public var purgeableBytes: Int64
    public var totalBytes: Int64
    public var lastScanDate: Date?
    public var reclaimableBytes: Int64?
    public var topCategories: [CategoryBrief]
    public var diskUsageDate: Date?
    public var unmeasuredBytes: Int64?
    public var topFolders: [FolderBrief]
  }

  public struct CategoryBrief: Codable, Sendable {
    public var category: String
    public var title: String
    public var bytes: Int64
    public var size: String
  }

  public struct FolderBrief: Codable, Sendable {
    public var title: String
    public var path: String?
    public var bytes: Int64
    public var size: String
  }

  public static func collect(config: GladeConfig = ConfigStore.load()) async -> SystemDiagnosis {
    let sampler = SystemSampler()
    async let snapshotTask = sampler.snapshot()
    // `full: true` includes root/_windowserver/mds_stores CPU & RSS so high CPU/GPU is never mysterious.
    async let processesTask = sampler.processes(full: true)
    async let snapshotsTask = SnapshotReader.current()

    let (snapshot, processes, apfsSnapshots) = await (snapshotTask, processesTask, snapshotsTask)
    let apps = AppGrouper.group(processes)

    async let simulatorsTask = sampler.simulatorBreakdown(processes: processes)
    async let spotlightTask = SpotlightAudit.run(apps: apps, config: config)
    async let awakeTask = AwakeReport.current(apps: apps, simulators: nil, sampler: sampler)

    let (simBreakdown, spotlight, awake) = await (simulatorsTask, spotlightTask, awakeTask)
    let idleSimulators = simBreakdown.devices.filter(\.isIdle)

    func driver(_ app: AppUsage) -> ResourceDriver {
      let note = ProcessGuide.note(for: app)
      return ResourceDriver(
        id: app.id, name: app.name, kind: app.kind, isSystem: app.isSystem,
        cpuPercent: app.cpuPercent, gpuPercent: app.gpuPercent, memoryBytes: app.memoryBytes,
        energyWatts: app.energyWatts, pids: app.pids.count,
        explanation: note?.caption, startedBy: app.startedBy, unusual: note?.unusual
      )
    }

    let topCPU = apps.filter { $0.cpuPercent >= 1.0 }
      .sorted { $0.cpuPercent > $1.cpuPercent }
      .prefix(10)
      .map(driver)
    let topGPU = apps.filter { ($0.gpuPercent ?? 0) >= 0.5 }
      .sorted { ($0.gpuPercent ?? 0) > ($1.gpuPercent ?? 0) }
      .prefix(8)
      .map(driver)
    let topMemory = apps.sorted { $0.memoryBytes > $1.memoryBytes }
      .prefix(10)
      .map(driver)
    let leakingHelpers = apps.filter { ProcessGuide.isRestartable($0) }
      .sorted { $0.memoryBytes > $1.memoryBytes }
      .map(driver)

    let scan = ScanEngine.loadLast()
    let usage = DiskUsageMeter.loadLast()
    var topCategories: [CategoryBrief] = []
    if let scan {
      var byCat: [StorageCategory: Int64] = [:]
      for f in scan.findings where f.within == nil && f.category.countsAsReclaimable {
        byCat[f.category, default: 0] += f.bytes
      }
      topCategories = byCat.sorted { $0.value > $1.value }.prefix(8).map {
        CategoryBrief(category: $0.key.rawValue, title: $0.key.title, bytes: $0.value, size: Format.bytes($0.value))
      }
    }
    var topFolders: [FolderBrief] = []
    if let usage {
      for area in usage.areas.prefix(6) {
        topFolders.append(FolderBrief(
          title: area.title, path: area.path.map(Redactor.tilde), bytes: area.bytes, size: Format.bytes(area.bytes)
        ))
      }
    }
    let storage = StorageBrief(
      availableBytes: snapshot.disk.availableBytes,
      freeBytes: snapshot.disk.freeBytes,
      purgeableBytes: snapshot.disk.purgeableBytes,
      totalBytes: snapshot.disk.totalBytes,
      lastScanDate: scan?.finished,
      reclaimableBytes: scan?.totalBytes,
      topCategories: topCategories,
      diskUsageDate: usage?.measured,
      unmeasuredBytes: usage?.unmeasuredBytes,
      topFolders: topFolders
    )

    var findings: [DiagnosisFinding] = []
    // CPU root cause
    if snapshot.cpu.totalPercent >= 50, let lead = topCPU.first {
      let share = Int((lead.cpuPercent / Double(max(snapshot.cpu.logicalCores, 1))).rounded())
      findings.append(DiagnosisFinding(
        area: .cpu,
        severity: snapshot.cpu.totalPercent >= 80 ? .high : .warning,
        title: "Processor is \(Int(snapshot.cpu.totalPercent.rounded()))% busy — led by \(lead.name)",
        detail: "\(lead.name)\(lead.explanation.map { " (\($0))" } ?? "") is using \(Int(lead.cpuPercent.rounded()))% of one core (~\(share)% of the whole Mac).",
        nextStep: lead.isSystem ? "Wait for it to finish or inspect what triggered it." : "Check if \(lead.name) is running a build or stuck task, or quit it with `glade quit`."
      ))
    }
    // GPU root cause
    if let gpuUtil = snapshot.gpu?.utilizationPercent, gpuUtil >= 40 {
      if let lead = topGPU.first {
        findings.append(DiagnosisFinding(
          area: .gpu,
          severity: gpuUtil >= 75 ? .high : .warning,
          title: "Graphics is \(Int(gpuUtil.rounded()))% busy — led by \(lead.name)",
          detail: "\(lead.name) is using \(Int((lead.gpuPercent ?? 0).rounded()))% of GPU time.",
          nextStep: lead.isSystem ? "WindowServer GPU load usually comes from high-refresh displays, animated wallpapers, or heavy browser/Electron tabs." : "Check or quit \(lead.name) if it isn’t actively needed."
        ))
      } else {
        findings.append(DiagnosisFinding(
          area: .gpu,
          severity: .warning,
          title: "Graphics is \(Int(gpuUtil.rounded()))% busy",
          detail: "GPU utilisation is elevated without a single dominant user process (often WindowServer compositing, video decoding, or Metal work).",
          nextStep: "Inspect active video players, animated wallpapers, and browser/Electron windows."
        ))
      }
    }
    // Spotlight indexing hotspots
    if !spotlight.hotspots.isEmpty {
      let totalFiles = spotlight.hotspots.reduce(0) { $0 + $1.indexedFiles }
      let names = spotlight.hotspots.prefix(3).map { "\($0.path) (\($0.indexedFiles.formatted()) files)" }.joined(separator: ", ")
      findings.append(DiagnosisFinding(
        area: .spotlight,
        severity: spotlight.isBusy ? .high : .warning,
        title: "Spotlight is indexing \(totalFiles.formatted()) files in volatile folders",
        detail: "Indexed folders that change constantly: \(names).\(spotlight.isBusy ? " Spotlight is actively using \(Int(spotlight.cpuPercent.rounded()))% CPU right now." : "")",
        nextStep: "Add these folders to System Settings › Spotlight › Search Privacy to stop constant background indexing."
      ))
    }
    // Memory pressure / idle simulators / leaking helpers
    if !leakingHelpers.isEmpty {
      let names = leakingHelpers.map { "\($0.name) (\(Format.bytes($0.memoryBytes)))" }.joined(separator: ", ")
      findings.append(DiagnosisFinding(
        area: .memory, severity: .warning,
        title: "macOS helper using unusually high memory",
        detail: "\(names) is far above its normal ceiling.",
        nextStep: "Restarting the helper frees the memory safely; macOS relaunches it automatically."
      ))
    }
    if !idleSimulators.isEmpty {
      let total = idleSimulators.reduce(Int64(0)) { $0 + $1.memoryBytes }
      findings.append(DiagnosisFinding(
        area: .memory,
        severity: total >= 2_000_000_000 ? .warning : .info,
        title: "\(idleSimulators.count) idle \(idleSimulators.count == 1 ? "simulator" : "simulators") holding \(Format.bytes(total))",
        detail: "Booted simulators hold gigabytes of RAM even when unused.",
        nextStep: "Run `glade simulators shutdown --idle` or `glade relieve`."
      ))
    }
    if snapshot.memory.pressure >= .warning || snapshot.memory.swapUsedBytes >= 4_000_000_000 {
      findings.append(DiagnosisFinding(
        area: .memory,
        severity: snapshot.memory.pressure == .critical ? .high : .warning,
        title: "Memory pressure is \(snapshot.memory.pressure.rawValue) (\(Format.bytes(snapshot.memory.swapUsedBytes)) swap)",
        detail: "Using \(Format.bytes(snapshot.memory.usedBytes)) of \(Format.bytes(snapshot.memory.totalBytes)); largest consumer is \(topMemory.first?.name ?? "unknown").",
        nextStep: "Run `glade relieve` to see safe idle apps and simulators to quit."
      ))
    }
    // Storage & APFS snapshots
    if snapshot.disk.freeFraction < 0.12 {
      findings.append(DiagnosisFinding(
        area: .storage,
        severity: snapshot.disk.freeFraction < 0.06 ? .high : .warning,
        title: "Disk space is low: \(Format.bytes(snapshot.disk.availableBytes)) available of \(Format.bytes(snapshot.disk.totalBytes))",
        detail: scan.map { "Last scan found \(Format.bytes($0.totalBytes)) reclaimable (plus \(Format.bytes(snapshot.disk.purgeableBytes)) purgeable)." }
          ?? "Run `glade scan` and `glade usage` to see every large folder and reclaimable item.",
        nextStep: "Run `glade plan --level balanced` or `glade usage` to reclaim space safely."
      ))
    }
    if let updateSnap = apfsSnapshots.first(where: { $0.name.contains("MSUPrepareUpdate") }) {
      findings.append(DiagnosisFinding(
        area: .storage, severity: .info,
        title: "Staged macOS update snapshot present",
        detail: "APFS snapshot `\(updateSnap.name)` is pinned on the startup volume and can hold deleted blocks until the update completes or is cleared.",
        nextStep: "Finish installing the pending macOS update or reboot if already updated."
      ))
    }
    if !awake.notable.isEmpty {
      let names = awake.notable.prefix(3).map(\.name).joined(separator: ", ")
      findings.append(DiagnosisFinding(
        area: .battery, severity: .info,
        title: "\(awake.notable.count) \(awake.notable.count == 1 ? "item" : "items") keeping the Mac awake",
        detail: "Holding sleep assertions: \(names).",
        nextStep: "Check `glade awake` before quitting anything that may be exporting or downloading."
      ))
    }

    return SystemDiagnosis(
      date: Date(),
      snapshot: snapshot,
      topCPU: Array(topCPU),
      topGPU: Array(topGPU),
      topMemory: Array(topMemory),
      leakingHelpers: leakingHelpers,
      idleSimulators: idleSimulators,
      spotlight: spotlight,
      awakeHolders: awake.notable,
      apfsSnapshots: apfsSnapshots,
      storage: storage,
      findings: findings
    )
  }
}
