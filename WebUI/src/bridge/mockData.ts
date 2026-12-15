import type {
  AppStateSnapshot,
  AppUsageDTO,
  CategoryFamily,
  EnergyPeriod,
  EnergyReportDTO,
  RPC,
  SectionId,
  UsageSnapshotDTO,
  SystemIntegrationsDTO,
} from './types'
const gb = 1e9
const date = (minutes = 0) => new Date(Date.now() - minutes * 60000).toISOString()
const series = <T>(n: number, f: (i: number) => T) => Array.from({ length: n }, (_, i) => f(i))
const wave = (i: number) => Math.sin(i * 0.47) + 0.5 * Math.cos(i * 1.74) + Math.sin(i * 0.19) * 0.8
const disk = {
  name: 'Macintosh HD',
  totalBytes: 995 * gb,
  usedBytes: 976.2 * gb,
  availableBytes: 18.8 * gb,
  freeBytes: 18.8 * gb,
  purgeableBytes: 0,
  freeFraction: 18.8 / 995,
}
const families: CategoryFamily[] = [
  'developer',
  'simulators',
  'agents',
  'models',
  'apps',
  'files',
  'system',
]
const segments = [...families, ...(['installedApps', 'macos', 'personal', 'other'] as const)].map((id, i) => ({
  id,
  title: ['Developer', 'Simulators', 'Agents', 'AI Models', 'Apps', 'Files & Media', 'System', 'Installed Apps', 'macOS', 'Personal Files', 'Other'][
    i
  ],
  bytes: [32, 25, 9, 16, 12, 8, 4, 148, 32, 572, 118.2][i] * gb,
}))
const apps: AppUsageDTO[] = ['Safari', 'Xcode', 'Figma', 'Slack', 'Music', 'WindowServer'].map(
  (name, i) => ({
    id: name,
    kind: i === 5 ? 'process' : 'app',
    name,
    bundleIdentifier: 'com.example.' + name,
    bundlePath: '/Applications/' + name + '.app',
    cpuPercent: [22, 14, 5, 3, 2, 4][i],
    memoryBytes: [4.1, 3.6, 2.4, 1.1, 0.4, 0.28][i] * gb,
    gpuPercent: [9, 2, 12, 0, 0, 3][i],
    threadCount: 20,
    isFrontmost: !i,
    isHidden: i === 2 || i === 3,
    isPlayingAudio: i === 4,
    isCapturingAudio: false,
    preventingSleep: i === 4 ? 'Playing music' : undefined,
    isGame: false,
    isSystem: i === 5,
    isGlade: false,
    lastActive: date([0, 9, 160, 87, 3, 2][i]),
    keepRunning: false,
  }),
)
const suggestions = ['iPhone 17 Pro', 'Figma', 'Slack'].map((appName, i) => ({
  id: appName,
  appName,
  appID: appName,
  kind: i ? 'quitIdleApp' : 'shutDownIdleSimulator',
  simulatorUDID: i ? undefined : 'phone',
  title: appName,
  reason: ['Simulator idle for 3 hours', 'Last used 2 hours ago', 'In the background for 87 minutes'][i],
  confidence: 'high' as const,
  actionable: true,
  memoryBytes: [3.5, 2.4, 1.1][i] * gb,
  cpuPercent: 1,
  isWarning: false,
  actionTitle: i ? 'Quit' : 'Shut Down',
  facts: ['3.5 GB', '2.4 GB', '1.1 GB'][i],
}))
function energy(period: EnergyPeriod): EnergyReportDTO {
  const weights = { now: [5, 3, 2], hour: [4, 4, 2], '12h': [3, 5, 2], unplugged: [6, 2, 2] }[period]
  return {
    period,
    seconds: 3600,
    totalWatts: 10,
    measures: 'Average power used by apps',
    apps: apps
      .slice(0, 3)
      .map((a, i) => ({
        ...a,
        joules: weights[i] * 3600,
        watts: weights[i],
        share: weights[i] / 10,
        notes: [],
        isRunning: true,
      })),
  }
}
const samples = series(1441, (i) => {
  const hour = (i % 48) / 2
  return {
    date: date((1440 - i) * 30),
    percent: Math.round(
      hour < 6
        ? 72 - hour * 4
        : hour < 9
          ? 48 + (hour - 6) * 10.67
          : hour < 13
            ? 80
            : hour < 21
              ? 80 - (hour - 13) * 4
              : 48 + (hour - 21) * 8,
    ),
    state: (hour >= 6 && hour < 13) || hour >= 21 ? 'charging' : 'onBattery',
    temperature: 32 + wave(i),
    systemWatts: 12 + wave(i) * 3,
  }
})
const traffic = apps
  .slice(0, 3)
  .map((a, i) => ({ ...a, received: 1.2e6 / (i + 1), sent: 1e5 / (i + 1), total: 1.3e6 / (i + 1) }))
const s: AppStateSnapshot = {
  section: 'overview',
  isDemo: true,
  batteryTitle: 'Battery',
  showsSetup: false,
  showsRelief: false,
  demo: {},
  upkeep: {
    checked: true,
    checkedAt: date(1),
    checking: false,
    running: null,
    result: null,
    trashBytes: 3.42 * gb,
    diskHealth: {
      status: 'verified',
      model: 'APPLE SSD AP0512Z',
      interface: 'Apple Fabric',
      temperatureC: 34,
      percentUsed: 4,
      availableSpare: 100,
      powerOnHours: 1842,
      summary: 'Healthy · 4% of its life used',
      label: 'Healthy',
      isWorn: false,
    },
    accessories: [
      { id: 'sample-airpods', name: 'AirPods Pro', kind: 'airpods', percent: 84, leftPercent: 84, rightPercent: 88, casePercent: 62, isCharging: false, isLow: false },
      { id: 'sample-mouse', name: 'Magic Mouse', kind: 'mouse', percent: 71, isCharging: false, isLow: false },
      { id: 'sample-keyboard', name: 'Magic Keyboard', kind: 'keyboard', percent: 100, isCharging: true, isLow: false },
      { id: 'sample-trackpad', name: 'Magic Trackpad', kind: 'trackpad', percent: 16, isCharging: false, isLow: true },
    ],
    tasks: [
      {
        id: 'diagnose', title: 'Diagnose This Mac', state: 'attention', badge: '3 to look at',
        detail: 'A macOS helper is using unusually high memory', confirms: false, action: 'Diagnose', lastRun: date(1),
        items: [
          { id: 'finding-0', title: 'A macOS helper is using unusually high memory', detail: 'Wi-Fi (2.1 GB) is far above its usual size.' },
          { id: 'finding-1', title: 'Spotlight is indexing 61,400 files in folders that change all day', detail: '~/Developer (48,200 files) and ~/.gradle (13,200 files) are re-read every time something in them changes.' },
          { id: 'finding-2', title: '2 idle simulators holding 3.4 GB', detail: 'Booted simulators hold memory even when unused.' },
        ],
      },
      {
        id: 'helpers', title: 'Restart Leaking macOS Helpers', state: 'attention', badge: '1 to restart',
        detail: 'macOS opens each one again by itself, at its usual size.', bytes: 1.7 * gb, measure: '1.7 GB to give back',
        items: [{ id: 'com.apple.wifi.wifiagent', title: 'Wi-Fi', detail: '2.1 GB, usually under 400 MB', bytes: 2.1 * gb }],
        action: 'Restart', confirms: false, lastRun: date(9 * 1440), lastResult: 'Restarted Wi-Fi; macOS opens it again.',
      },
      {
        id: 'dns', title: 'Flush DNS Cache', state: 'ready', badge: 'Ready',
        detail: 'Forgets saved website addresses, which helps when a site won’t load or has moved.',
        items: [], action: 'Flush', confirms: false, lastRun: date(3 * 1440), lastResult: 'Saved website addresses were cleared.',
      },
      {
        id: 'spotlight', title: 'Spotlight Indexing Hotspots', state: 'attention', badge: '2 folders',
        detail: 'Search keeps re-reading 61,400 files in folders that change all day. Keeping them out of Spotlight stops that.',
        measure: '61,400 files', confirms: false, action: 'Open Spotlight Privacy…',
        items: [
          { id: '~/Developer', title: 'Developer repositories', detail: '~/Developer · 48,200 files' },
          { id: '~/.gradle', title: 'Gradle cache', detail: '~/.gradle · 13,200 files' },
        ],
      },
      {
        id: 'snapshots', title: 'Local Snapshots & Purgeable Space', state: 'ready', badge: '4 snapshots',
        detail: 'Time Machine keeps recent copies on this disk and gives the space back when it’s needed. Thinning asks for it now.',
        bytes: 18.6 * gb, measure: '18.6 GB purgeable', action: 'Thin Local Snapshots…', confirms: true,
        items: [
          { id: 'tm-1', title: 'Time Machine local snapshot', detail: 'Today, 09:12' },
          { id: 'tm-2', title: 'Time Machine local snapshot', detail: 'Today, 08:12' },
          { id: 'tm-3', title: 'Time Machine local snapshot', detail: 'Yesterday, 22:40' },
          { id: 'os-1', title: 'macOS system snapshot', detail: 'Looked after by macOS' },
        ],
      },
      {
        id: 'trash', title: 'Empty Trash', state: 'ready', badge: '3.42 GB',
        detail: 'Things you’ve already thrown away. Emptying it removes them for good.',
        bytes: 3.42 * gb, items: [], action: 'Empty Trash…', confirms: true,
        lastRun: date(21 * 1440), lastResult: 'The Trash was emptied: 5.1 GB given back.',
      },
    ],
  },
  appearance: {
    mode: 'system',
    resolvedDark: matchMedia('(prefers-color-scheme: dark)').matches,
    accent: 'glade',
    customAccent: '#2277dd',
    menuBarShowsFreeSpace: true,
  },
  permissions: { hasFullDiskAccess: true, locationStatus: 'authorized', notificationsAllowed: true },
  snapshot: {
    date: date(),
    uptimeSeconds: 7200,
    statusLine: 'Up for 2 hours',
    thermal: 'nominal',
    disk,
    memory: {
      totalBytes: 32 * gb,
      usedBytes: 21.4 * gb,
      appBytes: 14 * gb,
      wiredBytes: 4 * gb,
      compressedBytes: 3.4 * gb,
      cachedFilesBytes: 6 * gb,
      freeBytes: 4.6 * gb,
      swapUsedBytes: 1.2 * gb,
      swapTotalBytes: 2 * gb,
      pressure: 'normal',
      pressureTitle: 'Normal',
    },
    cpu: {
      totalPercent: 32,
      userPercent: 24,
      systemPercent: 8,
      perCorePercent: series(12, (i) => 32 + wave(i) * 14),
      logicalCores: 12,
      performanceCores: 8,
      efficiencyCores: 4,
      loadAverage: [2, 1, 1],
    },
    gpu: {
      name: 'Apple M4 Pro',
      coreCount: 16,
      utilizationPercent: 24,
      inUseMemoryBytes: 2.3 * gb,
      allocatedMemoryBytes: 4 * gb,
    },
    power: { onBattery: true, hasBattery: true, batteryPercent: 72, lowPowerMode: false },
  },
  history: series(54, (i) => ({
    date: date((54 - i) / 60),
    cpuPercent: 32 + wave(i) * 11,
    memoryPercent: 63 + wave(i / 2) * 6,
    gpuPercent: 21 + wave(i + 22) * 8,
  })),
  apps,
  simulators: [
    {
      udid: 'phone',
      name: 'iPhone 17 Pro',
      deviceSet: 'Default',
      setPath: '',
      state: 'Booted',
      memoryBytes: 3.5 * gb,
      cpuPercent: 1,
      processCount: 33,
      isShownInSimulatorApp: false,
      runningApps: [],
      attachedTools: [],
      inUse: false,
      inUseReasons: [],
      isIdle: true,
      lastActivity: date(180),
    },
  ],
  suggestions,
  alerts: [
    {
      id: 'low',
      date: date(15),
      kind: 'disk',
      title: 'Low disk space',
      body: '18.8 GB available',
      isBattery: false,
    },
  ],
  storageSegments: segments,
  scanState: { status: 'idle', done: 0, total: 0 },
  scan: {
    id: 'scan',
    started: date(22),
    finished: date(20),
    hasFullDiskAccess: true,
    volume: disk,
    totalBytes: 106 * gb,
    skippedCount: 0,
    findings: families.map((family, i) => ({
      id: family,
      ruleID: family,
      category: family,
      categoryTitle: segments[i].title,
      family,
      title: [
        'Xcode Derived Data',
        'Test simulators',
        'Agent caches',
        'Downloaded models',
        'Application caches',
        'Large downloads',
        'System logs',
      ][i],
      detail: 'Glade found these items during the last scan.',
      paths: ['~/Library/' + family],
      bytes: [32, 25, 9, 16, 12, 8, 4][i] * gb,
      fileCount: 100,
      recovery: 'automatic',
      recoveryTitle: 'Recreated automatically',
      recoveryExplanation: 'The app rebuilds these files when needed.',
      risk: i < 3 ? 'safe' : 'caution',
      riskTitle: i < 3 ? 'Safe' : 'Review',
      isBlocked: false,
      blockers: [],
      evidence: [],
      needsOwnerClosed: false,
      goesToTrash: i > 1,
      removalText: 'Move to Trash',
      selected: i < 2,
      isApp: false,
      hasOwnUninstaller: false,
      isAppOpen: false,
      needsPassword: false,
    })),
  },
  cleanSelection: {
    selectedIDs: ['developer', 'simulators'],
    overrideIDs: [],
    count: 2,
    selectedBytes: 57 * gb,
    immediateBytes: 57 * gb,
    trashBytes: 0,
    hasManualChoices: false,
    hasFocus: false,
    cleanItemIDs: ['developer', 'simulators'],
  },
  cleanState: { status: 'idle' },
  receipts: [
    {
      id: 'run',
      date: date(750),
      initiatorTitle: 'Manual',
      dryRun: false,
      removedBytes: 12 * gb,
      freedBytes: 10 * gb,
      trashedBytes: 2 * gb,
      freeBefore: 5 * gb,
      freeAfter: 15 * gb,
      entries: [
        {
          id: 'cache',
          title: 'Safari caches',
          category: 'cache',
          categoryTitle: 'Caches',
          paths: [],
          bytes: 10 * gb,
          outcome: 'deleted',
        },
      ],
    },
  ],
  relief: null,
  battery: {
    title: 'Battery',
    hasBattery: true,
    detailMode: 'simple',
    status: {
      sentence: 'About 5 hours left',
      canChangeLimit: true,
      limitPercent: 80,
      reading: {
        state: 'onBattery',
        percent: 72,
        systemWatts: 12.6,
        temperatureCelsius: 32.4,
        voltage: 12.4,
        amperage: 1020,
        cycleCount: 123,
        capacitymAh: 5830,
        currentCapacitymAh: 4198,
        designCapacitymAh: 6100,
        healthPercent: 96,
        healthTitle: 'Normal',
        lowPowerMode: false,
      },
      estimates: { minutesLeft: 300 },
    },
    history: {
      samples,
      health: series(30, (i) => ({ date: date((29 - i) * 1440), percent: 98 - Math.floor(i / 10) })),
    },
    awake: {
      date: date(),
      summary: 'One app is preventing sleep.',
      sleepDisabled: false,
      neverSleepsOnThisPower: false,
      onBattery: true,
      holders: [
        {
          id: 'Music',
          kind: 'app',
          name: 'Music',
          holdsDisplay: false,
          reason: 'Audio',
          sentence: 'Playing audio',
          rawNames: [],
          rawTypes: ['Audio'],
          count: 1,
          actionTitle: 'Quit',
        },
      ],
    },
    sleeps: [
      {
        id: 'nap',
        start: date(1090),
        end: date(720),
        seconds: 22200,
        reason: 'Lid closed',
        rawReason: 'Clamshell',
        drain: 2,
        onBattery: true,
        wakeSummary: '3 wakes',
        wakeCounts: [{ reason: 'Maintenance', count: 3 }],
      },
    ],
    sleepsLoaded: true,
    suggestions: [],
    initialEnergy: energy('now'),
  },
  network: {
    enabled: true,
    setupAsked: true,
    locationStatus: 'authorized',
    loadingRouter: false,
    testing: false,
    speedTestEstimate: 420e6,
    signal: series(50, (i) => ({ date: date(50 - i), value: Math.round(70 + wave(i) * 6) })),
    live: series(50, (i) => ({
      date: date(50 - i),
      routerMs: 2 + 0.6 * wave(i),
      providerMs: 7 + wave(i + 6),
      internetMs: 17 + wave(i) * 4,
      sendingBytesPerSecond: 1e5,
      receivingBytesPerSecond: 1e6,
    })),
    traffic,
    verdicts: [
      {
        id: 'ok',
        severity: 'good',
        title: 'Your connection looks good',
        detail: 'No packet loss in the last minute.',
        evidence: [],
      },
    ],
    tests: [
      {
        id: 'speed',
        date: date(60),
        seconds: 12,
        downloadMbps: 865,
        uploadMbps: 512,
        busySentence: 'Responsive',
        responsiveness: 920,
        dataUsedBytes: 420e6,
        activities: ['Video calls', 'Streaming'].map((name) => ({
          name,
          rating: 'good',
          sentence: 'Plenty of bandwidth',
        })),
      },
    ],
    status: {
      connected: true,
      medium: 'wifi',
      mediumTitle: 'Wi-Fi',
      isLimited: false,
      isExpensive: false,
      isConstrained: false,
      routerHost: '192.168.1.254',
      vpnCarriesEverything: false,
      vpns: [],
      proxy: false,
      wifi: {
        interface: 'en0',
        rssi: -48,
        signalToNoise: 42,
        band: '5 GHz',
        channel: 44,
        linkRateMbps: 1200,
        networkName: 'Home',
        quality: 'excellent',
        qualityTitle: 'Excellent',
        sentence: 'Strong signal',
      },
      latency: [],
      router: {
        kind: 'AT&T gateway',
        title: 'AT&T Gateway',
        model: 'BGW320',
        onlineCount: 3,
        weakDevices: 0,
        onlineByConnection: [],
        accessSaved: false,
        devices: ['MacBook Pro', 'iPhone', 'Living Room'].map((name, i) => ({
          id: name,
          name,
          online: true,
          connection: 'Wi-Fi',
          signalBars: 4 - i,
        })),
      },
    },
    historySummary: {
      coverage7Days: 1,
      todayTotal: 7 * gb,
      weekTotal: 67 * gb,
      monthTotal: 214 * gb,
      byDay: [8, 15, 4, 11, 9, 13, 7].map((n, i) => ({
        day: date((6 - i) * 1440),
        label: new Date(date((6 - i) * 1440)).toLocaleDateString('en', { weekday: 'short' }),
        received: (n - 1) * gb,
        sent: gb,
        total: n * gb,
      })),
      byApp7Days: traffic.map((a) => ({ ...a, total: a.total * 20000 })),
      byNetwork7Days: [{ name: 'Home', total: 67 * gb, received: 60 * gb, sent: 7 * gb }],
    },
    littleSnitchInstalled: true,
  },
  security: {
    loaded: true,
    refreshing: false,
    scanning: false,
    summary: 'macOS’s protections are on.',
    limits:
      'Glade checks Apple’s XProtect, what starts by itself and who signed your apps, all on this Mac. It isn’t an antivirus and can’t promise a Mac is clean.',
    littleSnitchInstalled: true,
    checks: [
      { id: 'filevault', title: 'FileVault', status: 'enabled', summary: 'On', detail: 'Encrypts everything on this Mac’s disk, so nobody can read it without your password.', settingsURL: 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault' },
      { id: 'gatekeeper', title: 'Gatekeeper', status: 'enabled', summary: 'On', detail: 'Checks that apps come from the App Store or a developer Apple knows.', settingsURL: 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security' },
      { id: 'xprotect', title: 'XProtect', status: 'enabled', summary: 'On · definitions 5377', detail: 'Apple’s built-in malware protection.' },
      { id: 'firewall', title: 'Firewall', status: 'disabled', summary: 'Off', detail: 'Blocks incoming connections you didn’t ask for.', settingsURL: 'x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall' },
    ],
    scanners: [
      { id: 'yr', title: 'YARA-X', installed: false, readsAppleRules: true },
      { id: 'clamscan', title: 'ClamAV', installed: false, readsAppleRules: false },
    ],
    xprotect: { version: '5377', installed: date(60 * 24 * 12), launchScans: true, backgroundScans: true },
    startup: {
      read: date(),
      summary: '1 of 3 startup items is worth a look.',
      loginItemsRead: false,
      skippedProtected: 0,
      loginItemsURL: 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension',
      items: [
        { id: 'launchAgent:com.example.printhelper', source: 'launchAgent', sourceTitle: 'Launch Agent', name: 'com.example.printhelper', path: '/Library/LaunchAgents/com.example.printhelper.plist', executable: '/Library/Application Support/Example Print/PrintHelper', arguments: [], signing: { kind: 'missingBinary', title: 'Program missing' }, enabled: true, risk: 'review', reasons: ['The program it starts is no longer on this Mac. It is probably left over from something you removed.'], settingsURL: 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension' },
        { id: 'launchDaemon:com.docker.vmnetd', source: 'launchDaemon', sourceTitle: 'Launch Daemon', name: 'com.docker.vmnetd', developer: 'Docker Inc', path: '/Library/LaunchDaemons/com.docker.vmnetd.plist', arguments: [], enabled: true, risk: 'clean', reasons: [], settingsURL: 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension' },
        { id: 'loginItem:Raycast', source: 'loginItem', sourceTitle: 'Login Item', name: 'Raycast', developer: 'Raycast Technologies Inc.', path: '/Applications/Raycast.app', arguments: [], enabled: true, risk: 'clean', reasons: [], settingsURL: 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension' },
      ],
    },
    permissions: {
      read: date(),
      needsFullDiskAccess: false,
      fullDiskAccessURL: 'x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles',
      groups: [
        { id: 'fullDiskAccess', title: 'Full Disk Access', detail: 'Can read every file on this Mac, including Mail, Messages and other apps’ data.', settingsURL: 'x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles', keptPerUser: false, grants: [{ id: 'fullDiskAccess:com.apple.Terminal', name: 'Terminal', bundleID: 'com.apple.Terminal', path: '/System/Applications/Utilities/Terminal.app', access: 'allowed', modified: date(60 * 24 * 270) }] },
        { id: 'screenRecording', title: 'Screen Recording', detail: 'Can see and record what is on your screen.', settingsURL: 'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture', keptPerUser: false, grants: [{ id: 'screenRecording:us.zoom.xos', name: 'zoom.us', bundleID: 'us.zoom.xos', path: '/Applications/zoom.us.app', access: 'limited', modified: date(60 * 24 * 90) }] },
        { id: 'camera', title: 'Camera', detail: 'Can use the camera.', settingsURL: 'x-apple.systempreferences:com.apple.preference.security?Privacy_Camera', keptPerUser: true, grants: [] },
      ],
    },
  },
  assistant: {
    state: { status: 'idle' },
    conversationID: '0',
    canSwitchConversation: true,
    providers: [
      {
        id: 'local',
        name: 'Local model',
        state: 'ready',
        isLocal: true,
        takesModel: true,
        supportsEffort: true,
        models: ['local'],
      },
    ],
    activeProviderID: 'local',
    messages: [],
    savedConversations: [
      'What can I clear safely?',
      'Battery health',
      'Why is my Mac slow?',
      'Review network activity',
    ].map((title, i) => ({
      id: String(i),
      title,
      pinned: i === 0,
      unread: i === 2,
      updated: date(120 * i),
      turnCount: 2,
    })),
  },
  config: {
    level: 'careful',
    trashEverything: false,
    protectedPaths: [],
    unlockedZones: [],
    alwaysClear: [],
    alwaysClearMatches: {},
    keepRunning: [],
    protectedZones: [],
    notes: [],
    assistant: {
      order: ['local'],
      models: {},
      deepModels: {},
      effort: 'automatic',
      efforts: {},
      deepEfforts: {},
      shareExcerpts: false,
      proactive: false,
      useNotes: true,
      actionMode: 'ask',
    },
    automation: {
      enabled: true,
      storageFreeGB: 20,
      storageAlerts: true,
      autoCleanOnLowStorage: false,
      memoryAlerts: true,
      cpuPercent: 90,
      cpuMinutes: 5,
      cpuAlerts: true,
      gpuPercent: 90,
      gpuMinutes: 5,
      gpuAlerts: true,
      quietMinutes: 30,
      batteryPastLimitAlerts: true,
      chargeLimitOffAlerts: true,
      batteryHotAlerts: true,
      batteryHealthAlerts: true,
      awakeOnBatteryAlerts: true,
      sleepDrainAlerts: true,
      scheduledCare: { schedule: 'off', notifyMinGB: 5 },
    },
    shortcuts: {
      quickOpen: { key: 'K', command: true, option: false, control: false, shift: false },
      scan: { key: 'R', command: true, option: false, control: false, shift: false },
      deepScan: { key: 'R', command: true, option: false, control: false, shift: true },
      menuBarGlobal: null,
    },
    shortcutKeys: {
      quickOpen: '⌘K',
      scan: '⌘R',
      deepScan: '⇧⌘R',
      menuBarGlobal: null,
      suggestedGlobal: '⌥⌘G',
      conflict: null,
      globalRefused: false,
      isDefault: true,
    },
    battery: { detail: 'simple' },
    network: {
      enabled: true,
      readRouter: true,
      internetHost: 'example.com',
      testSeconds: 10,
      agentTestsWhenLimited: false,
    },
    index: { enabled: false, folders: [], readTextInImages: false },
  },
}
const usage: UsageSnapshotDTO = {
  state: { status: 'idle', done: 0, total: 3 },
  volume: disk,
  unmeasuredBytes: 118.2 * gb,
  areas: segments.slice(0, -1).map(({ id }, i) => ({
    id,
    title: segments[i].title,
    path: '/Library/' + id,
    bytes: segments[i].bytes,
    unlistedBytes: 0,
    children: [
      {
        id: id + '1',
        title: 'Resources',
        path: '/Library/' + id + '/Resources',
        bytes: segments[i].bytes,
        unlistedBytes: 0,
        children: [],
      },
    ],
  })),
  actionsByNodeId: Object.fromEntries(
    families.map((id) => [
      id,
      {
        listedFindingId: id,
        owner: 'Library',
        listedBytes: 1e9,
        removalAllowed: true,
        unscannedApp: false,
      },
    ]),
  ),
}
const sampleRun = {
  id: 'preview', date: date(12), purpose: 'Storage advice', provider: 'codex',
  providerName: 'Codex', duration: 2.4, rejected: [], proactive: false,
}
const integrations: SystemIntegrationsDTO = {
  loginItemAvailable: true,
  loginItemEnabled: false,
  commandLine: { status: 'notInstalled', summary: 'Not installed', path: '/usr/local/bin/glade' },
  agents: [],
  updaterAvailable: true,
  updaterAutoCheck: true,
  appVersion: '1.0',
  appBuild: '1',
  repositoryURL: '',
}
let focusedIDs: Set<string> | undefined

function emit() {
  window.__gladeDispatch?.({ type: 'state', payload: structuredClone(s) })
}
function later(fn: () => void) {
  setTimeout(() => {
    fn()
    emit()
  }, 1100)
}
function remove(id: string) {
  s.apps = s.apps.filter((a) => a.id !== id)
  s.simulators = s.simulators.filter((a) => a.udid !== id)
  s.suggestions = s.suggestions.filter((a) => a.id !== id && a.simulatorUDID !== id)
  s.battery.initialEnergy.apps = s.battery.initialEnergy.apps.filter((a) => a.id !== id)
  if (s.battery.awake) {
    s.battery.awake.holders = s.battery.awake.holders.filter((a) => a.id !== id)
    if (!s.battery.awake.holders.length) s.battery.awake.summary = 'Nothing is preventing sleep.'
  }
}
export function mock(method: keyof RPC, p: Record<string, unknown>): unknown {
  const a = s.assistant,
    n = s.network,
    id = String(p.id),
    chat = a.savedConversations.find((c) => c.id === id),
    r = s.relief,
    router = n.status?.router
  let result: unknown = {}
  switch (method) {
    case 'app.ready':
      return structuredClone(s)
    case 'nav.setSection':
      s.section = p.section as SectionId
      window.__gladeDispatch?.({ type: 'patch', payload: { section: s.section } })
      return result
    case 'storage.scan':
      s.scanState = { status: 'scanning', done: 3, total: 7, activityTitle: 'Measuring caches…' }
      later(() => (s.scanState.status = 'idle'))
      break
    case 'storage.cancelScan':
      s.scanState.status = 'idle'
      break
    case 'storage.setLevel':
    case 'storage.resetSelection':
      s.cleanSelection.overrideIDs = []
      if (p.level) s.config.level = p.level as typeof s.config.level
      s.scan?.findings.forEach(
        (f, i) => (f.selected = i < { careful: 2, balanced: 3, aggressive: 5 }[s.config.level]),
      )
      break
    case 'storage.focusClean':
      focusedIDs = new Set(p.ids as string[])
      break
    case 'storage.endCleanFocus':
      focusedIDs = undefined
      break
    case 'storage.setSelected': {
      const ids = new Set(p.ids as string[])
      s.cleanSelection.overrideIDs = [...new Set([...s.cleanSelection.overrideIDs, ...ids])]
      s.scan?.findings.forEach(f => {
        if (ids.has(f.id)) f.selected = p.selected === true
      })
      break
    }
    case 'usage.open':
    case 'usage.cleanClosed':
      return structuredClone(usage)
    case 'usage.measure':
      usage.state.status = 'measuring'
      later(() => (usage.state.status = 'idle'))
      return structuredClone(usage)
    case 'usage.cancel':
      usage.state.status = 'idle'
      break
    case 'usage.pickForRemoval':
      return { refusal: null }
    case 'perf.setKeepRunning': {
      const app = s.apps.find((app) => app.id === id)
      if (app) app.keepRunning = !!p.keep
      break
    }
    case 'perf.relaunchApp':
      return { message: id + ' relaunched' }
    case 'battery.performAwakeHolder':
    case 'battery.quitEnergyApp':
    case 'perf.performSuggestion':
    case 'perf.quitApp':
    case 'perf.shutDownSimulator': {
      const target = s.suggestions.find((a) => a.id === id)?.simulatorUDID ?? String(p.udid ?? id)
      remove(target)
      result = { message: target === 'phone' ? 'Simulator shut down' : id + ' quit' }
      break
    }
    case 'relief.open':
      s.showsRelief = true
      s.relief = {
        plan: {
          actions: s.suggestions.map((a) => ({
            ...a,
            why: a.reason,
            facts: a.facts ?? '',
            kind: a.simulatorUDID ? 'shutDown' : 'quit',
            name: a.appName,
            selectedByDefault: true,
          })),
          leftAlone: s.apps
            .filter((a) => !a.isHidden)
            .map((a) => ({ name: a.name, memoryBytes: a.memoryBytes, reason: 'In use' })),
        },
        chosenIDs: s.suggestions.map((a) => a.id),
        step: { status: 'confirm' },
      }
      break
    case 'relief.dismiss':
      s.showsRelief = false
      s.relief = null
      break
    case 'relief.setChosen':
      if (r) r.chosenIDs = p.chosen ? [...r.chosenIDs, id] : r.chosenIDs.filter((i) => i !== id)
      break
    case 'relief.perform':
      if (r) {
        r.step = { status: 'running', done: 1, total: r.chosenIDs.length }
        later(() => {
          const entries = r.plan.actions
            .filter((a) => r.chosenIDs.includes(a.id))
            .map((a) => ({ ...a, outcome: 'Finished' }))
          entries.forEach((a) => remove(a.simulatorUDID ?? a.id))
          const memoryBefore = s.snapshot!.memory.usedBytes,
            measuredFreedBytes = entries.reduce((sum, a) => sum + a.memoryBytes, 0),
            memoryAfter = memoryBefore - measuredFreedBytes
          s.snapshot!.memory.usedBytes = memoryAfter
          r.step = {
            status: 'finished',
            result: { date: date(), memoryBefore, memoryAfter, measuredFreedBytes, entries },
          }
        })
      }
      break
    case 'battery.energyReport':
      return energy(p.period as EnergyPeriod)
    case 'network.dismissSetup':
      n.setupAsked = true
      break
    case 'network.requestLocation':
      n.locationStatus = 'authorized'
      break
    case 'network.runSpeedTest':
      n.testing = true
      later(() => {
        n.testing = false
        n.tests[0].downloadMbps += 6
      })
      break
    case 'network.saveRouterAccess':
    case 'network.forgetRouterAccess':
      if (router) router.accessSaved = method === 'network.saveRouterAccess'
      break
    case 'network.importLittleSnitch':
      n.littleSnitch = {
        imported: date(),
        source: 'Sample',
        rulesCount: 34,
        allowCount: 32,
        denyCount: 2,
        blocklistEntries: 0,
        unreadable: 0,
        findings: [],
        hasReviewRemovals: false,
      }
      result = { error: null }
      break
    case 'network.reviewLittleSnitch':
      s.section = 'assistant'
      break
    case 'security.scan':
      s.security.scanning = true
      later(() => {
        s.security.scanning = false
        s.security.scan = {
          started: date(), finished: date(), summary: 'Nothing looks like malware.', suspicious: 0, review: 0, findings: [],
          checked: { apps: 86, downloads: 214, otherFiles: 37, startupItems: 3, skippedProtected: 3 }, unsignedApps: [],
          loginItemsURL: '', profilesURL: '', softwareUpdateURL: '',
        }
        if (p.loginItems && s.security.startup) s.security.startup.loginItemsRead = true
      })
      break
    case 'security.refresh':
    case 'security.openSettingsPane':
    case 'security.revealPath':
      break
    case 'assistant.setPinned':
      if (chat) chat.pinned = !!p.pinned
      break
    case 'assistant.setUnread':
      if (chat) chat.unread = !!p.unread
      break
    case 'assistant.renameConversation':
      if (chat) chat.title = String(p.name)
      break
    case 'assistant.deleteConversation':
      a.savedConversations = a.savedConversations.filter((c) => c.id !== id)
      break
    case 'assistant.deleteConversations': {
      const ids = new Set(p.ids as string[])
      a.savedConversations = a.savedConversations.filter((c) => !ids.has(c.id))
      if (ids.has(a.conversationID)) {
        a.conversationID = crypto.randomUUID()
        a.activeConversationTitle = undefined
        a.messages = []
      }
      break
    }
    case 'assistant.clearConversation':
      a.conversationID = crypto.randomUUID()
      a.activeConversationTitle = undefined
      a.messages = []
      break
    case 'assistant.openConversation':
      if (chat) {
        a.conversationID = id
        chat.unread = false
        a.activeConversationTitle = chat.title
        a.messages = [
          {
            id,
            role: 'person',
            text: chat.title,
            date: chat.updated,
            hasRulesFile: false,
            offersCleanedBackup: false,
          },
        ]
      }
      break
    case 'assistant.ask':
      a.messages.push({
        id: crypto.randomUUID(),
        role: 'person',
        text: String(p.question),
        date: date(),
        hasRulesFile: false,
        offersCleanedBackup: false,
      })
      a.state.status = 'thinking'
      later(() => {
        a.state.status = 'idle'
        a.messages.push({
          id: crypto.randomUUID(),
          role: 'assistant',
          text: 'Your last scan found 57 GB of rebuildable files. Review the selection in Storage.',
          date: date(),
          hasRulesFile: false,
          offersCleanedBackup: false,
        })
      })
      break
    case 'assistant.listRuns':
      return { runs: [sampleRun] }
    case 'assistant.getRun':
      return { run: p.id === sampleRun.id ? {
        ...sampleRun,
        system: 'Explain storage use in plain language.',
        prompt: 'What can I safely free up?',
        reply: 'Review the selected caches in Storage.',
      } : null }
    case 'settings.getSystemIntegrations':
      return integrations
    case 'settings.updateAppearance':
      Object.assign(s.appearance, p)
      s.appearance.resolvedDark =
        s.appearance.mode === 'dark' ||
        (s.appearance.mode === 'system' && matchMedia('(prefers-color-scheme: dark)').matches)
      break
    case 'maintenance.refresh':
      break
    case 'maintenance.run': {
      const task = s.upkeep.tasks.find((t) => t.id === p.task)
      const reply = { succeeded: true, dryRun: true, message: 'Sample data: nothing was changed.' }
      if (task) s.upkeep.result = { ...reply, task: task.id, date: date() }
      result = reply
      break
    }
    case 'settings.updateConfig':
      for (const [key, value] of Object.entries(p.patch as Record<string, unknown>)) {
        const old = s.config[key as keyof typeof s.config]
        const care = (value as { scheduledCare?: object } | null)?.scheduledCare
        if (key === 'automation' && care) {
          Object.assign(s.config.automation.scheduledCare, care)
        } else if (typeof old === 'object' && !Array.isArray(old)) Object.assign(old, value)
        else Object.assign(s.config, { [key]: value })
      }
      {
        const show = (k?: { key: string; command: boolean; option: boolean; control: boolean; shift: boolean } | null) =>
          k ? (k.control ? '⌃' : '') + (k.option ? '⌥' : '') + (k.shift ? '⇧' : '') + (k.command ? '⌘' : '') + k.key : null
        const keys = s.config.shortcuts
        Object.assign(s.config.shortcutKeys, {
          quickOpen: show(keys.quickOpen),
          scan: show(keys.scan),
          deepScan: show(keys.deepScan),
          menuBarGlobal: show(keys.menuBarGlobal),
          isDefault: show(keys.quickOpen) === '⌘K' && show(keys.scan) === '⌘R' && show(keys.deepScan) === '⇧⌘R' && !keys.menuBarGlobal,
        })
      }
      s.battery.detailMode = s.config.battery.detail
      s.network.enabled = s.config.network.enabled
      break
    case 'settings.finishSetup':
      s.showsSetup = false
      break
    case 'report.build':
      return { text: 'Glade sample report' }
    case 'report.save':
      return { filename: 'Glade.txt' }
    case 'system.copyText':
      return navigator.clipboard.writeText(String(p.text))
    case 'system.showInFinder':
      throw Error('Finder is available in the Mac app.')
  }
  const selected = s.scan?.findings.filter(f => focusedIDs?.has(f.id) ?? f.selected) ?? []
  const c = s.cleanSelection
  c.hasFocus = !!focusedIDs
  c.selectedIDs = selected.map(f => f.id)
  c.hasManualChoices = c.overrideIDs.length > 0
  c.count = selected.length
  c.cleanItemIDs = c.selectedIDs
  c.selectedBytes = selected.reduce((n, f) => n + f.bytes, 0)
  c.trashBytes = selected.reduce((n, f) => n + (f.goesToTrash ? f.bytes : 0), 0)
  c.immediateBytes = c.selectedBytes - c.trashBytes
  if (method === 'storage.setSelected' || method === 'storage.resetSelection' ||
      method === 'storage.focusClean' || method === 'storage.endCleanFocus') {
    window.__gladeDispatch?.({ type: 'patch', payload: { cleanSelection: structuredClone(c) } })
  } else emit()
  return result
}
