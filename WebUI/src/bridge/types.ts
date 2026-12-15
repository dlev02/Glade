export type SectionId =
  'overview' | 'storage' | 'performance' | 'battery' | 'network' | 'security' | 'assistant' | 'history'

export type CleanLevel = 'careful' | 'balanced' | 'aggressive'
export type ActionMode = 'ask' | 'auto' | 'full'
export type Effort = 'automatic' | 'low' | 'medium' | 'high' | 'max'
export type EnergyPeriod = 'now' | 'hour' | '12h' | 'unplugged'
export type CategoryFamily =
  'developer' | 'simulators' | 'agents' | 'models' | 'apps' | 'files' | 'system'

export interface AppStateSnapshot {
  section: SectionId
  batteryTitle: string // "Battery" | "Energy"
  isDemo: boolean
  showsSetup: boolean
  showsRelief: boolean

  appearance: {
    mode: 'system' | 'light' | 'dark'
    resolvedDark: boolean
    accent: 'glade' | 'blue' | 'indigo' | 'purple' | 'pink' | 'orange' | 'graphite' | 'custom'
    customAccent: string
    menuBarShowsFreeSpace: boolean
  }

  permissions: {
    hasFullDiskAccess: boolean
    notificationsAllowed: boolean
    locationStatus: 'notDetermined' | 'authorized' | 'denied' | 'restricted'
  }

  snapshot: SystemSnapshotDTO | null
  history: HistoryPointDTO[]
  apps: AppUsageDTO[]
  simulators: SimulatorUsageDTO[]
  suggestions: SuggestionDTO[]
  alerts: AlertDTO[]

  storageSegments: StorageSegmentDTO[]
  scan: ScanResultDTO | null
  scanState: {
    status: 'idle' | 'scanning'
    done: number
    total: number
    activityTitle?: string
    activityBytes?: number
  }
  cleanSelection: {
    selectedIDs: string[]
    overrideIDs: string[]
    count: number
    selectedBytes: number
    immediateBytes: number
    trashBytes: number
    hasManualChoices: boolean
    hasFocus: boolean
    cleanItemIDs: string[]
  }
  cleanState: {
    status: 'idle' | 'cleaning' | 'finished' | 'failed'
    done?: number
    total?: number
    title?: string
    receiptID?: string
    error?: string
  }
  receipts: ReceiptDTO[]

  relief: ReliefSessionDTO | null
  battery: BatterySectionDTO
  network: NetworkSectionDTO
  security: SecuritySectionDTO
  assistant: AssistantSectionDTO
  config: ConfigSectionDTO
  upkeep: UpkeepDTO

  demo: {
    highlightTitle?: string
    settingsTab?: string
    securityTab?: string
    openUsage?: boolean
    openClean?: boolean
    openInspector?: boolean
    /** Which Storage tab to open on, such as `map:grew`. */
    storageTab?: string
    openQuickOpen?: boolean
    quickOpenQuery?: string
    performanceTab?: string
  }
}

export type SecurityRisk = 'clean' | 'review' | 'suspicious'

export interface SecurityCheckDTO {
  id: string
  title: string
  status: 'enabled' | 'disabled' | 'warning' | 'unknown'
  summary: string
  detail: string
  settingsURL?: string
}

export interface XProtectDTO {
  version?: string
  installed?: string
  launchScans?: boolean
  backgroundScans?: boolean
  log?: {
    entries: number
    from?: string
    to?: string
    filesChecked: number
    backgroundScans: number
    lastBackgroundScan?: string
    lastUpdateCheck?: string
    updateResult?: string
    detections: { id: string; date?: string; text: string }[]
  }
}

export interface StartupItemDTO {
  id: string
  source: string
  sourceTitle: string
  name: string
  developer?: string
  path?: string
  executable?: string
  arguments: string[]
  signing?: { kind: string; title: string; teamID?: string; authority?: string }
  enabled?: boolean
  risk: SecurityRisk
  reasons: string[]
  settingsURL: string
}

export interface SecurityFindingDTO {
  id: string
  kind: 'app' | 'download' | 'hiddenProgram' | 'startupItem' | 'xprotect' | 'ruleMatch'
  risk: SecurityRisk
  title: string
  detail: string
  path?: string
  actions: ('reveal' | 'loginItems' | 'profiles' | 'softwareUpdate')[]
  mayTrash: boolean
}

export interface PermissionGroupDTO {
  id: string
  title: string
  detail: string
  settingsURL: string
  keptPerUser: boolean
  grants: {
    id: string
    name: string
    bundleID?: string
    path?: string
    access: 'allowed' | 'limited'
    detail?: string
    modified?: string
  }[]
}

export interface SecuritySectionDTO {
  loaded: boolean
  refreshing: boolean
  scanning: boolean
  summary?: string
  checks: SecurityCheckDTO[]
  limits: string
  littleSnitchInstalled: boolean
  scanners: { id: string; title: string; installed: boolean; readsAppleRules: boolean }[]
  xprotect?: XProtectDTO
  startup?: {
    read: string
    summary: string
    loginItemsRead: boolean
    skippedProtected: number
    loginItemsURL: string
    items: StartupItemDTO[]
  }
  permissions?: {
    read: string
    needsFullDiskAccess: boolean
    fullDiskAccessURL: string
    groups: PermissionGroupDTO[]
  }
  scan?: {
    started: string
    finished: string
    summary: string
    suspicious: number
    review: number
    findings: SecurityFindingDTO[]
    checked: { apps: number; downloads: number; otherFiles: number; startupItems: number; skippedProtected: number }
    deep?: { scanner: string; filesScanned: number; matches: number; seconds: number; problem?: string }
    unsignedApps: string[]
    loginItemsURL: string
    profilesURL: string
    softwareUpdateURL: string
  }
}

export type MaintenanceKind = 'diagnose' | 'helpers' | 'dns' | 'spotlight' | 'snapshots' | 'trash'

export interface MaintenanceTaskDTO {
  id: MaintenanceKind
  title: string
  state: 'good' | 'attention' | 'ready'
  badge: string
  detail: string
  bytes?: number
  measure?: string
  items: { id: string; title: string; detail: string; bytes?: number }[]
  action?: string
  confirms: boolean
  lastRun?: string
  lastResult?: string
}

export interface DiskHealthDTO {
  status: 'verified' | 'failing' | 'unsupported' | 'unknown'
  model: string
  interface: string
  temperatureC?: number
  percentUsed?: number
  availableSpare?: number
  powerOnHours?: number
  summary: string
  label: string
  isWorn: boolean
}

export interface AccessoryBatteryDTO {
  id: string
  name: string
  kind: 'airpods' | 'headphones' | 'mouse' | 'trackpad' | 'keyboard' | 'other'
  percent: number
  leftPercent?: number
  rightPercent?: number
  casePercent?: number
  isCharging: boolean
  isLow: boolean
}

export interface UpkeepDTO {
  tasks: MaintenanceTaskDTO[]
  checked: boolean
  checkedAt?: string
  checking: boolean
  running?: string | null
  result?: { task: MaintenanceKind; dryRun: boolean; succeeded: boolean; message: string; date: string } | null
  diskHealth?: DiskHealthDTO | null
  accessories: AccessoryBatteryDTO[]
  trashBytes: number
}

export interface HotkeyDTO {
  key: string
  command: boolean
  option: boolean
  control: boolean
  shift: boolean
}

export interface SystemSnapshotDTO {
  date: string
  uptimeSeconds: number
  statusLine: string
  thermal: 'nominal' | 'fair' | 'serious' | 'critical'
  disk: {
    name: string
    totalBytes: number
    freeBytes: number
    availableBytes: number
    usedBytes: number
    purgeableBytes: number
    freeFraction: number
  }
  memory: {
    totalBytes: number
    usedBytes: number
    appBytes: number
    wiredBytes: number
    compressedBytes: number
    cachedFilesBytes: number
    freeBytes: number
    swapUsedBytes: number
    swapTotalBytes: number
    pressure: 'normal' | 'warning' | 'critical'
    pressureTitle: string
    freePercent?: number
  }
  cpu: {
    totalPercent: number
    userPercent: number
    systemPercent: number
    perCorePercent: number[]
    logicalCores: number
    performanceCores?: number
    efficiencyCores?: number
    loadAverage: number[]
  }
  gpu?: {
    name?: string
    coreCount?: number
    utilizationPercent?: number
    inUseMemoryBytes?: number
    allocatedMemoryBytes?: number
  }
  power: {
    onBattery: boolean
    hasBattery: boolean
    batteryPercent?: number
    isCharging?: boolean
    lowPowerMode: boolean
  }
}

export interface HistoryPointDTO {
  date: string
  cpuPercent: number
  memoryPercent: number
  gpuPercent: number
}

export interface AppUsageDTO {
  id: string
  kind: 'app' | 'process'
  name: string
  bundleIdentifier?: string
  bundlePath?: string
  cpuPercent: number
  memoryBytes: number
  gpuPercent?: number
  threadCount: number
  isFrontmost: boolean
  isHidden: boolean
  isPlayingAudio: boolean
  isCapturingAudio: boolean
  preventingSleep?: string
  isGame: boolean
  isSystem: boolean
  isGlade: boolean
  lastActive?: string
  energyWatts?: number
  startedBy?: string[]
  note?: string
  keepRunning: boolean
}

export interface SimulatorUsageDTO {
  udid: string
  name: string
  system?: string
  deviceSet: string
  setPath: string
  state: string
  memoryBytes: number
  cpuPercent: number
  gpuPercent?: number
  processCount: number
  bootedAt?: string
  lastActivity?: string
  isShownInSimulatorApp: boolean
  runningApps: string[]
  attachedTools: string[]
  inUse: boolean
  inUseReasons: string[]
  isIdle: boolean
  note?: string
}

export interface SuggestionDTO {
  id: string
  kind: string
  appID: string
  appName: string
  bundlePath?: string
  title: string
  reason: string
  facts?: string
  caveat?: string
  confidence: 'low' | 'medium' | 'high'
  actionable: boolean
  simulatorUDID?: string
  memoryBytes: number
  cpuPercent: number
  gpuPercent?: number
  isWarning: boolean
  actionTitle?: string
}

export interface AlertDTO {
  id: string
  kind: string
  date: string
  title: string
  body: string
  isBattery: boolean
}

export interface StorageSegmentDTO {
  id: CategoryFamily | 'installedApps' | 'macos' | 'personal' | 'other'
  title: string
  bytes: number
}

export interface FindingDTO {
  id: string
  ruleID: string
  category: string
  categoryTitle: string
  family: CategoryFamily
  title: string
  detail: string
  paths: string[]
  locationText?: string
  lastUsed?: string
  lastUsedText?: string
  bytes: number
  fileCount: number
  recovery: 'automatic' | 'redownload' | 'reinstall' | 'permanent'
  recoveryTitle: string
  recoveryExplanation: string
  risk: 'safe' | 'caution' | 'personal'
  riskTitle: string
  isBlocked: boolean
  blockers: { kind: string; detail: string }[]
  evidence: string[]
  project?: string
  keeps?: string
  autoLevel?: CleanLevel
  within?: string
  newerVersion?: string
  needsOwnerClosed: boolean
  goesToTrash: boolean
  removalText: string
  selected: boolean
  reason?: string
  isApp: boolean
  hasOwnUninstaller: boolean
  isAppOpen: boolean
  needsPassword: boolean
  app?: {
    bundleID: string
    name: string
    version?: string
    source: string
    sourceTitle: string
    bundlePath: string
    bundleBytes: number
    dataBytes: number
    parts: { path: string; label: string; bytes: number }[]
    kept: { path: string; label: string; reason: string }[]
    lastOpened?: string
    uninstaller?: string
    needsAdministrator: boolean
  }
  /** Every file in a set of copies: identical files, photos that look alike, a burst, a month of screenshots. */
  copies?: CopyDTO[]
  /** Made by the window for one clean (an app reset, a chosen folder or plug-in), not found by a scan. */
  windowOnly?: boolean
}

export interface CopyDTO {
  path: string
  name: string
  folder: string
  bytes: number
  modified: string
  created: string
  isDefaultKeeper: boolean
  managedBy?: string
  pixelWidth?: number
  pixelHeight?: number
  score?: number
}

export interface ScanResultDTO {
  id: string
  started: string
  finished: string
  hasFullDiskAccess: boolean
  volume: { name: string; totalBytes: number; availableBytes: number; usedBytes: number }
  totalBytes: number
  skippedCount: number
  findings: FindingDTO[]
}

export interface ReceiptEntryDTO {
  id: string
  title: string
  category: string
  categoryTitle: string
  paths: string[]
  bytes: number
  outcome: 'deleted' | 'trashed' | 'skipped' | 'failed' | 'wouldRemove'
  outcomeDetail?: string
  trashedCount?: number
}

export interface ReceiptDTO {
  id: string
  date: string
  initiatorTitle: string
  dryRun: boolean
  removedBytes: number
  freedBytes: number
  trashedBytes: number
  freeBefore: number
  freeAfter: number
  entries: ReceiptEntryDTO[]
}

export interface ReliefSessionDTO {
  plan: {
    actions: {
      id: string
      kind: 'quit' | 'relaunch' | 'shutDown'
      appID: string
      name: string
      bundlePath?: string
      simulatorUDID?: string
      memoryBytes: number
      cpuPercent: number
      gpuPercent?: number
      facts: string
      why: string
      caveat?: string
      selectedByDefault: boolean
    }[]
    leftAlone: { name: string; memoryBytes: number; reason: string }[]
    heavyFrontApp?: string
    leftAloneSummary?: string
  }
  chosenIDs: string[]
  step: {
    status: 'confirm' | 'running' | 'finished'
    done?: number
    total?: number
    name?: string
    result?: {
      date: string
      memoryBefore: number
      memoryAfter: number
      measuredFreedBytes: number
      entries: {
        id: string
        name: string
        kind: 'quit' | 'relaunch' | 'shutDown'
        outcome: string
        memoryBytes: number
        detail?: string
      }[]
    }
  }
}

export interface EnergyReportDTO {
  period: EnergyPeriod
  since?: string
  seconds: number
  totalWatts: number
  note?: string
  measures: string
  apps: {
    id: string
    name: string
    bundlePath?: string
    kind: 'app' | 'process'
    joules: number
    watts: number
    share: number
    notes: string[]
    isSystem: boolean
    isGlade: boolean
    isRunning: boolean
  }[]
}

export interface BatterySectionDTO {
  title: string
  hasBattery: boolean
  detailMode: 'simple' | 'technical'
  status?: {
    sentence: string
    healthSentence?: string
    canChangeLimit: boolean
    limitPercent?: number
    reading: {
      state: 'charging' | 'onBattery' | 'notCharging' | 'charged' | 'noBattery'
      percent?: number
      notChargingReason?: string
      minutesToFull?: number
      minutesToEmpty?: number
      adapter?: { watts?: number; name: string; rawDescription?: string; isWireless: boolean }
      batteryWatts?: number
      systemWatts?: number
      adapterWatts?: number
      temperatureCelsius?: number
      voltage?: number
      amperage?: number
      cycleCount?: number
      designCycleCount?: number
      capacitymAh?: number
      designCapacitymAh?: number
      rawMaxCapacitymAh?: number
      currentCapacitymAh?: number
      healthPercent?: number
      healthTitle: string
      condition?: string
      lowPowerMode: boolean
    }
    estimates: {
      minutesToFull?: number
      minutesToTarget?: number
      target?: number
      minutesLeft?: number
      averageDrawWatts?: number
      secondsOnCharger?: number
      secondsHeldFull?: number
    }
  }
  history: {
    samples: {
      date: string
      percent: number
      state: string
      batteryWatts?: number
      systemWatts?: number
      temperature?: number
    }[]
    health: {
      date: string
      percent: number
      capacitymAh?: number
      designCapacitymAh?: number
      cycles?: number
    }[]
  }
  awake?: {
    date: string
    summary: string
    sleepDisabled: boolean
    neverSleepsOnThisPower: boolean
    onBattery: boolean
    holders: {
      id: string
      kind: 'app' | 'simulator' | 'process' | 'system'
      name: string
      appID?: string
      bundlePath?: string
      simulatorUDID?: string
      holdsDisplay: boolean
      since?: string
      reason: string
      sentence: string
      startedBy?: string
      heldBy?: string
      rawNames: string[]
      rawTypes: string[]
      count: number
      timeoutSeconds?: number
      actionTitle?: string
    }[]
  }
  sleeps: {
    id: string
    start: string
    end: string
    seconds: number
    reason: string
    rawReason: string
    chargeBefore?: number
    chargeAfter?: number
    drain?: number
    drainPerHour?: number
    onBattery: boolean
    wokeBy?: string
    rawWokeBy?: string
    wakeSummary: string
    wakeCounts: { reason: string; count: number }[]
  }[]
  sleepsLoaded: boolean
  suggestions: SuggestionDTO[]
  initialEnergy: EnergyReportDTO
}

export interface NetworkSectionDTO {
  enabled: boolean
  locationStatus: 'notDetermined' | 'authorized' | 'denied' | 'restricted'
  setupAsked: boolean
  loadingRouter: boolean
  testing: boolean
  testProblem?: string
  testStarted?: string
  speedTestEstimate?: number
  signal: { date: string; value: number }[]
  live: {
    date: string
    routerMs?: number
    providerMs?: number
    internetMs?: number
    busiestApp?: string
    sendingBytesPerSecond: number
    receivingBytesPerSecond: number
  }[]
  traffic: {
    id: string
    name: string
    bundlePath?: string
    isSystem: boolean
    received: number
    sent: number
    total: number
  }[]
  verdicts: {
    id: string
    severity: 'good' | 'notice' | 'problem'
    title: string
    detail: string
    evidence: string[]
    nextStep?: string
  }[]
  tests: {
    id: string
    date: string
    seconds: number
    downloadMbps: number
    uploadMbps: number
    idleLatency?: number
    busyLatency?: number
    addedWhenBusy?: number
    busySentence: string
    responsiveness?: number
    dataUsedBytes: number
    medium?: string
    throughVPN?: string
    activities: { name: string; rating: 'good' | 'okay' | 'poor'; sentence: string }[]
  }[]
  status?: {
    connected: boolean
    medium: 'wifi' | 'ethernet' | 'cellular' | 'other' | 'none'
    mediumTitle: string
    interface?: string
    isLimited: boolean
    isExpensive: boolean
    isConstrained: boolean
    routerHost?: string
    vpnCarriesEverything: boolean
    vpns: { name: string; connected: boolean }[]
    proxy: boolean
    wifi?: {
      interface: string
      rssi: number
      noise?: number
      signalToNoise?: number
      band?: string
      channel?: number
      widthMHz?: number
      generation?: string
      linkRateMbps?: number
      security?: string
      networkName?: string
      accessPoint?: string
      quality: 'excellent' | 'good' | 'fair' | 'weak'
      qualityTitle: string
      sentence: string
    }
    latency: {
      kind: 'router' | 'provider' | 'internet'
      host?: string
      stats?: {
        sent: number
        received: number
        typical?: number
        slow?: number
        worst?: number
        best?: number
        jitter?: number
        lossPercent: number
        reachable: boolean
        sentence: string
      }
    }[]
    router?: {
      kind: string
      title: string
      maker?: string
      model?: string
      firmware?: string
      serial?: string
      line?: {
        connected?: boolean
        source?: string
        portMbps?: number
        received?: number
        sent?: number
        errors?: number
        drops?: number
      }
      devices?: {
        id: string
        name?: string
        online: boolean
        connection: string
        signalBars?: number
        throughMesh?: boolean
        lastActive?: string
      }[]
      onlineCount: number
      weakDevices: number
      onlineByConnection: { connection: string; count: number }[]
      accessSaved: boolean
    }
  }
  historySummary: {
    since?: string
    coverage7Days: number
    todayTotal: number
    weekTotal: number
    monthTotal: number
    byDay: { day: string; label: string; received: number; sent: number; total: number }[]
    byApp7Days: { name: string; received: number; sent: number; total: number }[]
    byNetwork7Days: { name: string; received: number; sent: number; total: number }[]
  }
  littleSnitchInstalled: boolean
  littleSnitch?: {
    imported: string
    source: string
    name?: string
    sourcePath?: string
    rulesCount: number
    allowCount: number
    denyCount: number
    blocklistEntries: number
    unreadable: number
    findings: { id: string; kind: string; ruleIDs: string[]; sentence: string }[]
    hasReviewRemovals: boolean
  }
}

export interface StorageAdviceDTO {
  summary: string
  select: { id: string; why: string }[]
  deselect: { id: string; why: string }[]
  review: { id: string; why: string }[]
  rejected: { id: string; why: string }[]
  provider: string
  model?: string
  escalated: boolean
  runID: string
}

export interface AssistantMessageDTO {
  id: string
  role: 'person' | 'assistant' | 'problem'
  text: string
  date: string
  provider?: string
  providerName?: string
  providerCaption?: string
  model?: string
  suggestedNote?: string
  hasRulesFile: boolean
  offersCleanedBackup: boolean
  advice?: StorageAdviceDTO
  proposal?: {
    request: string
    answer: string
    provider: string
    model?: string
    reviewer?: string
    reviewerModel?: string
    runID: string
    scanID: string
    ticks: string[]
    awaitingClean: boolean
    ranByThemselves?: ActionMode
    heldBack?: string
    outcome?: {
      receiptID: string
      removed: Record<string, boolean>
      stayed: Record<string, string>
      bytes: number
      putBack: boolean
    }
    items: {
      id: string
      title: string
      category: string
      bytes: number
      appPath?: string
      why: string
      named: boolean
      startsTicked: boolean
      action: string
      currentAction?: string
      canTick: boolean
      blocked?: string
      review?: { verdict: 'ok' | 'caution'; note: string }
    }[]
    rejected: { id: string; why: string }[]
  }
  actions?: {
    request: string
    proposer: string
    mode: ActionMode
    reviewer?: string
    reviews: Record<string, { verdict: 'approve' | 'hold'; reason?: string }>
    ranByThemselves: string[]
    receipts: Record<string, string>
    putBack: string[]
    followedUp: boolean
    isBusy: boolean
    actions: {
      id: string
      kind: string
      title: string
      detail: string
      tier: 'look' | 'undoable' | 'harder' | 'alwaysAsks'
      eligible: boolean
      heldBecause?: string
      bytes: number
      host?: string
    }[]
    status: Record<
      string,
      { state: 'checking' | 'waiting' | 'running' | 'done' | 'failed' | 'declined'; message?: string }
    >
  }
}

export interface AssistantSectionDTO {
  state: { status: 'idle' | 'thinking' | 'failed'; message?: string }
  conversationID: string
  activeConversationTitle?: string
  canSwitchConversation: boolean
  providers: {
    id: string
    name: string
    state: 'ready' | 'notInstalled' | 'needsSignIn' | 'unavailable'
    stateDetail?: string
    signInCommand?: string
    version?: string
    isLocal: boolean
    takesModel: boolean
    supportsEffort: boolean
    models: string[]
  }[]
  activeProviderID?: string
  messages: AssistantMessageDTO[]
  savedConversations: {
    id: string
    title: string
    pinned: boolean
    unread: boolean
    updated: string
    turnCount: number
  }[]
  advice?: StorageAdviceDTO
}

export type AssistantRunSummaryDTO = Omit<AssistantRunDTO, 'system' | 'prompt' | 'reply'>

export interface AssistantRunDTO {
  id: string
  date: string
  purpose: string
  provider: string
  providerName: string
  model?: string
  system: string
  prompt: string
  reply?: string
  error?: string
  duration: number
  inputTokens?: number
  outputTokens?: number
  costUSD?: number
  rejected: string[]
  proactive: boolean
}

export interface UsageNodeDTO {
  id: string
  title: string
  path?: string
  bytes: number
  unlistedBytes: number
  /** When anything inside last changed. */
  lastUsed?: string
  /** How much it has grown since the measurement it is compared with. */
  deltaBytes?: number
  previousBytes?: number
  /** Nothing inside has changed for a year. */
  unused?: boolean
  children: UsageNodeDTO[]
}

export interface UsageBriefDTO {
  id: string
  title: string
  path?: string
  location?: string
  bytes: number
  deltaBytes?: number
  lastUsed?: string
}

export interface UsageRowActionDTO {
  appFindingId?: string
  appOpenedText?: string
  appHasOwnUninstaller?: boolean
  appCanOpenUninstaller?: boolean
  appBlockerDetail?: string
  listedFindingId?: string
  listedBytes: number
  removalAllowed?: boolean
  removalRefusal?: string
  owner?: string
  unscannedApp: boolean
}

export interface UsageSnapshotDTO {
  state: { status: 'idle' | 'measuring'; done: number; total: number }
  measured?: string
  volume?: { name: string; totalBytes: number; usedBytes: number; availableBytes: number }
  unmeasuredBytes: number
  areas: UsageNodeDTO[]
  actionsByNodeId: Record<string, UsageRowActionDTO>
  /** Space macOS clears by itself when something needs it. */
  purgeableBytes?: number
  snapshots?: { name: string; kind: string; purgeable?: boolean }[]
  /** When the measurement the growth figures compare with was made. */
  comparedWith?: string
  growing?: UsageBriefDTO[]
  unusedFolders?: UsageBriefDTO[]
}

export interface PhotoGroupDTO {
  id: string
  kind: 'similar' | 'burst' | 'screenshots'
  title: string
  keepsOne: boolean
  items: { id: string; taken?: string; pixelWidth: number; pixelHeight: number; isFavourite: boolean }[]
}

export interface PhotoLibraryDTO {
  access: 'notAsked' | 'allowed' | 'limited' | 'denied' | 'unavailable'
  canAsk: boolean
  scanning: boolean
  hasScanned: boolean
  scanned?: string
  note?: string
  groups: PhotoGroupDTO[]
  outcome?: 'removed' | 'cancelled' | 'refused'
  removed?: number
}

export interface ExtensionDTO {
  id: string
  name: string
  kind: string
  kindTitle: string
  detail: string
  path?: string
  bytes?: number
  scope: 'user' | 'everyone' | 'insideApp'
  enabled?: boolean
  isOldVersion: boolean
  removable: boolean
  /** The Cleanup item that offers this old version. */
  findingId?: string
}

export interface AppUpdateDTO {
  id: string
  name: string
  bundlePath?: string
  channel: 'homebrew' | 'appStore' | 'itself'
  installed?: string
  latest?: string
  cask?: string
  command?: string
}

export interface AppUpdatesDTO {
  checking: boolean
  hasChecked: boolean
  checked?: string
  hasHomebrew: boolean
  problem?: string
  outdated: AppUpdateDTO[]
  appStore: AppUpdateDTO[]
  selfUpdating: AppUpdateDTO[]
}

export interface ConfigSectionDTO {
  level: CleanLevel
  trashEverything: boolean
  protectedPaths: string[]
  unlockedZones: string[]
  alwaysClear: string[]
  alwaysClearMatches: Record<string, number>
  keepRunning: string[]
  protectedZones: { id: string; title: string; reason: string; locked: boolean; unlocked: boolean }[]
  notes: { id: string; text: string; source: string; date: string }[]
  assistant: {
    order: string[]
    models: Record<string, string>
    deepModels: Record<string, string>
    deepProvider?: string
    effort: Effort
    efforts: Record<string, Effort>
    deepEfforts: Record<string, Effort>
    shareExcerpts: boolean
    proactive: boolean
    runsPerDay?: number
    useNotes: boolean
    actionMode: ActionMode
  }
  automation: {
    enabled: boolean
    storageFreeGB: number
    storageAlerts: boolean
    autoCleanOnLowStorage: boolean
    memoryAlerts: boolean
    cpuPercent: number
    cpuMinutes: number
    cpuAlerts: boolean
    gpuPercent: number
    gpuMinutes: number
    gpuAlerts: boolean
    quietMinutes: number
    batteryPastLimitAlerts: boolean
    chargeLimitOffAlerts: boolean
    batteryHotAlerts: boolean
    batteryHealthAlerts: boolean
    awakeOnBatteryAlerts: boolean
    sleepDrainAlerts: boolean
    scheduledCare: { schedule: 'off' | 'weekly' | 'monthly'; lastScheduledScan?: string | number; notifyMinGB: number }
  }
  shortcuts: { quickOpen: HotkeyDTO; scan: HotkeyDTO; deepScan: HotkeyDTO; menuBarGlobal?: HotkeyDTO | null }
  shortcutKeys: {
    quickOpen: string
    scan: string
    deepScan: string
    menuBarGlobal?: string | null
    suggestedGlobal: string
    conflict?: string | null
    globalRefused: boolean
    isDefault: boolean
  }
  battery: { detail: 'simple' | 'technical' }
  network: {
    enabled: boolean
    readRouter: boolean
    internetHost: string
    testSeconds: number
    agentTestsWhenLimited: boolean
  }
  index: {
    enabled: boolean
    folders: string[]
    readTextInImages: boolean
  }
}

export interface SystemIntegrationsDTO {
  loginItemAvailable: boolean
  loginItemEnabled: boolean
  commandLine: {
    status: 'unavailable' | 'notInstalled' | 'installed' | 'otherCopy' | 'occupied'
    summary: string
    path?: string
    onPath?: boolean
  }
  agents: {
    id: string
    title: string
    state: 'notInstalled' | 'notConnected' | 'connected' | 'connectedElsewhere' | 'unavailable'
    summary: string
    commandLine: string
    canConnect: boolean
  }[]
  updaterAvailable: boolean
  updaterAutoCheck: boolean
  appVersion: string
  appBuild: string
  repositoryURL: string
}

export type CommandName =
  | 'quickOpen'
  | 'maintenance'
  | 'find'
  | 'newConversation'
  | 'focusComposer'
  | 'navigateBack'
  | 'navigateForward'
  | 'toggleInspector'
  | 'toggleSidebar'
  | 'openSettings'
  | 'openReport'
  | 'revealFinding'
export interface RPC {
  'app.ready': [Record<string, never>, AppStateSnapshot]
  'window.startDrag': [Record<string, never>, {}]
  'window.toggleZoom': [Record<string, never>, {}]
  'nav.setSection': [{ section: SectionId }, {}]
  'system.openExternal': [{ url: string }, {}]
  'system.showInFinder': [{ paths: string[] }, {}]
  'system.copyText': [{ text: string }, {}]
  'system.pickFolder': [{ prompt?: string }, { path: string | null }]
  'system.openFullDiskAccess': [Record<string, never>, {}]
  'system.openNotificationSettings': [Record<string, never>, {}]
  'system.requestNotifications': [Record<string, never>, { allowed: boolean }]
  'system.openChargeLimitSettings': [Record<string, never>, {}]
  'system.showLogsInFinder': [Record<string, never>, {}]
  'system.signInProvider': [{ providerId: string }, { opened: boolean }]
  'system.refreshPermissions': [Record<string, never>, {}]
  'storage.scan': [{ deep?: boolean }, {}]
  'storage.cancelScan': [Record<string, never>, {}]
  'storage.setLevel': [{ level: CleanLevel }, {}]
  'storage.setSelected': [{ ids: string[]; selected: boolean }, {}]
  'storage.resetSelection': [Record<string, never>, {}]
  'storage.focusClean': [{ ids: string[] }, {}]
  'storage.endCleanFocus': [Record<string, never>, {}]
  'storage.clean': [Record<string, never>, {}]
  'storage.dismissCleanResult': [Record<string, never>, {}]
  'storage.openUninstaller': [{ id: string }, {}]
  'storage.protectPath': [{ path: string }, {}]
  'storage.advise': [{ goal?: string }, {}]
  'usage.open': [Record<string, never>, UsageSnapshotDTO]
  'usage.measure': [Record<string, never>, UsageSnapshotDTO]
  'usage.cancel': [Record<string, never>, {}]
  'usage.pickForRemoval': [{ path: string; bytes: number }, { refusal: string | null }]
  'usage.cleanClosed': [{ sinceISO: string }, UsageSnapshotDTO]
  'storage.cleanClosed': [Record<string, never>, {}]
  'copies.choose': [{ id: string; keep?: string; remove?: string[] }, { refusal: string | null }]
  'photos.state': [Record<string, never>, PhotoLibraryDTO]
  'photos.scan': [Record<string, never>, PhotoLibraryDTO]
  'photos.cancel': [Record<string, never>, PhotoLibraryDTO]
  'photos.remove': [{ ids: string[] }, PhotoLibraryDTO]
  'photos.openSettings': [Record<string, never>, {}]
  'apps.reset': [{ id: string }, { refusal: string | null }]
  'extensions.list': [Record<string, never>, { items: ExtensionDTO[] }]
  'extensions.remove': [{ path: string }, { refusal: string | null }]
  'extensions.openSettings': [Record<string, never>, {}]
  'updates.state': [Record<string, never>, AppUpdatesDTO]
  'updates.check': [Record<string, never>, AppUpdatesDTO]
  'updates.openAppStore': [Record<string, never>, {}]
  'perf.quitApp': [{ id: string; force?: boolean }, { message: string }]
  'perf.relaunchApp': [{ id: string }, { message: string }]
  'perf.setKeepRunning': [{ id: string; keep: boolean }, {}]
  'perf.shutDownSimulator': [{ udid: string }, { message: string }]
  'perf.performSuggestion': [{ id: string }, { message: string }]
  'relief.open': [Record<string, never>, {}]
  'maintenance.refresh': [Record<string, never>, {}]
  'maintenance.run': [
    { task: MaintenanceKind; item?: string },
    { succeeded: boolean; message: string; dryRun: boolean },
  ]
  'relief.setChosen': [{ id: string; chosen: boolean }, {}]
  'relief.perform': [Record<string, never>, {}]
  'relief.dismiss': [Record<string, never>, {}]
  'battery.energyReport': [{ period: EnergyPeriod }, EnergyReportDTO]
  'battery.quitEnergyApp': [{ id: string; force?: boolean }, { message: string }]
  'battery.performAwakeHolder': [{ id: string }, { message: string }]
  'network.runSpeedTest': [Record<string, never>, {}]
  'network.requestLocation': [Record<string, never>, {}]
  'network.dismissSetup': [Record<string, never>, {}]
  'network.saveRouterAccess': [{ host: string; code: string }, {}]
  'network.forgetRouterAccess': [{ host: string }, {}]
  'network.importLittleSnitch': [Record<string, never>, { error: string | null }]
  'network.reviewLittleSnitch': [Record<string, never>, {}]
  'security.refresh': [Record<string, never>, {}]
  'security.scan': [{ deep?: boolean; loginItems?: boolean }, {}]
  'security.openSettingsPane': [{ url: string }, {}]
  'security.revealPath': [{ path: string }, {}]
  'assistant.ask': [{ question: string }, {}]
  'assistant.askEdited': [{ messageId: string; question: string }, {}]
  'assistant.clearConversation': [Record<string, never>, {}]
  'assistant.openConversation': [{ id: string }, {}]
  'assistant.renameConversation': [{ id: string; name: string }, {}]
  'assistant.setPinned': [{ id: string; pinned: boolean }, {}]
  'assistant.setUnread': [{ id: string; unread: boolean }, {}]
  'assistant.deleteConversation': [{ id: string }, {}]
  'assistant.deleteConversations': [{ ids: string[] }, {}]
  'assistant.preferProvider': [{ id: string }, {}]
  'assistant.approveAction': [{ messageId: string; actionId: string }, {}]
  'assistant.approveAllActions': [{ messageId: string }, {}]
  'assistant.declineAction': [{ messageId: string; actionId: string }, {}]
  'assistant.putBackAction': [{ messageId: string; actionId: string }, {}]
  'assistant.setProposalTicked': [{ messageId: string; itemId: string; ticked: boolean }, {}]
  'assistant.reviewRemoval': [{ messageId: string }, { opened: boolean }]
  'assistant.endRemovalReview': [Record<string, never>, {}]
  'assistant.putBackRemoval': [{ messageId: string }, {}]
  'assistant.resolveSuggestedNote': [{ messageId: string; keep: boolean }, { error: string | null }]
  'assistant.saveRulesFile': [{ messageId: string }, { saved: boolean }]
  'assistant.saveCleanedBackup': [
    Record<string, never>,
    { saved: boolean; removed?: number; error?: string },
  ]
  'assistant.listRuns': [Record<string, never>, { runs: AssistantRunSummaryDTO[] }]
  'assistant.getRun': [{ id: string }, { run: AssistantRunDTO | null }]
  'assistant.refreshProviders': [Record<string, never>, {}]
  'history.putBack': [{ receiptId: string }, { restored: number; missing: number; blocked: number }]
  'settings.updateAppearance': [
    { mode?: string; accent?: string; customAccent?: string; menuBarShowsFreeSpace?: boolean },
    {},
  ]
  'settings.updateConfig': [{ patch: Record<string, unknown> }, {}]
  'settings.addNote': [{ text: string }, { error: string | null }]
  'settings.removeNote': [{ id: string }, {}]
  'settings.setOpenAtLogin': [
    { enabled: boolean },
    { enabled: boolean; needsApproval: boolean; error?: string },
  ]
  'settings.getSystemIntegrations': [Record<string, never>, SystemIntegrationsDTO]
  'settings.installCLI': [Record<string, never>, SystemIntegrationsDTO['commandLine']]
  'settings.removeCLI': [Record<string, never>, SystemIntegrationsDTO['commandLine']]
  'settings.connectAgent': [{ agent: string }, SystemIntegrationsDTO['agents'][number]]
  'settings.disconnectAgent': [{ agent: string }, SystemIntegrationsDTO['agents'][number]]
  'settings.checkForUpdates': [Record<string, never>, {}]
  'settings.setAutoUpdates': [{ enabled: boolean }, {}]
  'settings.finishSetup': [Record<string, never>, {}]
  'report.build': [{ includeNames: boolean }, { text: string }]
  'report.save': [{ text: string }, { filename?: string; error?: string }]
  'report.openIssue': [Record<string, never>, {}]
}
