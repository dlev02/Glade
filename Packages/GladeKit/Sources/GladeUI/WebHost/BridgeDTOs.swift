import AppKit
import CoreLocation
import GladeKit

typealias WireValue = Encodable & Sendable

/// Values are captured on the main actor. Encoding never reads the live model.
/// Use the engine's Codable types directly only where the wire shape agrees.
nonisolated struct Fields: Encodable, Sendable, ExpressibleByDictionaryLiteral {
  private let base: (any WireValue)?
  private let values: [(String, any WireValue)]

  init(dictionaryLiteral elements: (String, any WireValue)...) {
    base = nil
    values = elements
  }

  init(_ base: any WireValue, adding extras: Fields) {
    self.base = base
    values = extras.values
  }

  func encode(to encoder: Encoder) throws {
    try base?.encode(to: encoder)
    var container = encoder.container(keyedBy: FieldKey.self)
    for (name, value) in values {
      try container.encode(value, forKey: FieldKey(stringValue: name))
    }
  }

  private struct FieldKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }
}

nonisolated struct AppStateSnapshot: Encodable, Sendable {
  let section, batteryTitle: String
  let isDemo, showsSetup, showsRelief: Bool
  let appearance, permissions: Fields
  let snapshot: NullableFields
  let history, apps, simulators, suggestions, alerts, storageSegments: [Fields]
  let scan: NullableFields
  let scanState, cleanSelection, cleanState: Fields
  let receipts: [Fields]
  let relief: NullableFields
  let battery, network, assistant, config, demo: Fields
}

extension AppModel {
  func webState(dark: Bool, screen: String?) -> AppStateSnapshot {
    let appearanceFields: Fields = [
      "mode": appearance.rawValue, "resolvedDark": dark, "accent": accent.rawValue,
      "customAccent": customAccent, "menuBarShowsFreeSpace": menuBarShowsFreeSpace,
    ]
    let permissions: Fields = [
      "hasFullDiskAccess": hasFullDiskAccess, "notificationsAllowed": notificationsAllowed,
      "locationStatus": webLocation,
    ]
    let selected: Fields = [
      "count": cleanItems.count, "selectedBytes": selectedBytes, "immediateBytes": immediateBytes,
      "trashBytes": trashBytes, "hasManualChoices": hasManualChoices, "hasFocus": cleanFocus != nil,
      "cleanItemIDs": cleanItems.map(\.id),
    ]
    var settings = DemoState.value("demoSettingsTab")
    if let screen, screen.hasPrefix("settings"), screen != "settings-report" {
      settings = screen == "settings" ? "general" : String(screen.dropFirst("settings-".count))
    }
    let demo: Fields = [
      "highlightTitle": DemoState.value("demoHighlight"), "settingsTab": settings,
      "openUsage": DemoState.value("demoUsage") != nil || screen?.hasPrefix("overview-usage") == true,
      "openClean": DemoState.value("demoClean") != nil || screen?.contains("confirm") == true,
      "openInspector": DemoState.value("demoInspector") != nil || screen?.contains("inspector") == true,
    ]
    return AppStateSnapshot(
      section: section.rawValue, batteryTitle: batteryTitle, isDemo: isDemo, showsSetup: showsSetup,
      showsRelief: showsRelief, appearance: appearanceFields, permissions: permissions,
      snapshot: NullableFields(value: snapshot.map(systemFields)), history: history.suffix(180).map(historyFields),
      apps: apps.map(appFields), simulators: simulators.map(simulatorFields),
      suggestions: suggestions.map(suggestionFields), alerts: alerts.map { Fields($0, adding: ["isBattery": $0.kind.isBattery]) },
      storageSegments: storageSegments.map { ["id": $0.id, "title": $0.title, "bytes": $0.bytes] },
      scan: NullableFields(value: scan.map(scanFields)), scanState: scanProgress, cleanSelection: selected, cleanState: cleanProgress,
      receipts: receipts.map(receiptFields), relief: NullableFields(value: relief.map(reliefFields)),
      battery: batteryFields, network: networkFields, assistant: assistantFields, config: configFields, demo: demo)
  }

  private var webLocation: String {
    switch locationStatus {
    case .notDetermined: "notDetermined"
    case .restricted: "restricted"
    case .denied: "denied"
    default: "authorized"
    }
  }

  private func systemFields(_ s: SystemSnapshot) -> Fields {
    let disk = Fields(s.disk, adding: ["usedBytes": s.disk.usedBytes, "purgeableBytes": s.disk.purgeableBytes,
                                     "freeFraction": s.disk.freeFraction])
    let memory = Fields(s.memory, adding: ["pressureTitle": s.memory.pressure.title])
    return ["date": s.date, "uptimeSeconds": s.uptimeSeconds, "thermal": s.thermal, "cpu": s.cpu, "gpu": s.gpu, "power": s.power, "disk": disk,
            "memory": memory, "statusLine": StatusLine.text(s)]
  }

  private func historyFields(_ s: SystemSnapshot) -> Fields {
    ["date": s.date, "cpuPercent": s.cpu.totalPercent, "gpuPercent": s.gpu?.utilizationPercent ?? 0,
     "memoryPercent": Double(s.memory.usedBytes) * 100 / Double(max(1, s.memory.totalBytes))]
  }

  private func appFields(_ a: AppUsage) -> Fields {
    let note = ProcessGuide.note(for: a)
    return [
      "id": a.id, "kind": a.kind, "name": a.name, "bundleIdentifier": a.bundleIdentifier, "bundlePath": a.bundlePath,
      "cpuPercent": a.cpuPercent, "memoryBytes": a.memoryBytes, "gpuPercent": a.gpuPercent, "threadCount": a.threadCount,
      "isFrontmost": a.isFrontmost, "isHidden": a.isHidden, "isPlayingAudio": a.isPlayingAudio, "isCapturingAudio": a.isCapturingAudio,
      "preventingSleep": a.preventingSleep, "isGame": a.isGame, "isSystem": a.isSystem, "isGlade": a.isGlade, "lastActive": a.lastActive,
      "energyWatts": a.energyWatts, "startedBy": a.startedBy, "note": note?.unusual ?? note?.caption, "keepRunning": keepsRunning(a),
    ]
  }

  private func simulatorFields(_ s: SimulatorUsage) -> Fields {
    [
      "udid": s.udid, "name": s.name, "system": s.system, "deviceSet": s.deviceSet, "setPath": s.setPath, "state": s.state,
      "memoryBytes": s.memoryBytes, "cpuPercent": s.cpuPercent, "gpuPercent": s.gpuPercent, "processCount": s.processCount,
      "bootedAt": s.bootedAt, "lastActivity": s.lastActivity, "isShownInSimulatorApp": s.isShownInSimulatorApp,
      "runningApps": s.runningApps, "attachedTools": s.attachedTools, "inUse": s.inUse, "inUseReasons": s.inUseReasons, "isIdle": s.isIdle, "note": s.note,
    ]
  }

  private func suggestionFields(_ s: PerformanceSuggestion) -> Fields {
    let frees = s.frees
    return [
      "id": s.id, "kind": s.kind, "appID": s.appID, "appName": s.appName, "title": s.title, "reason": s.reason, "facts": s.facts, "caveat": s.caveat,
      "confidence": s.confidence, "actionable": s.actionable, "simulatorUDID": s.simulatorUDID, "memoryBytes": frees.memoryBytes, "cpuPercent": frees.cpuPercent, "gpuPercent": frees.gpuPercent,
      "bundlePath": apps.first { $0.id == s.appID }?.bundlePath,
      "isWarning": isWarning(s), "actionTitle": actionTitle(for: s),
    ]
  }

  private var scanProgress: Fields {
    switch scanState {
    case .idle: ["status": "idle", "done": 0, "total": 0]
    case .scanning(let done, let total):
      ["status": "scanning", "done": done, "total": total,
       "activityTitle": scanActivity?.title, "activityBytes": scanActivity?.found]
    }
  }

  private var cleanProgress: Fields {
    switch cleanState {
    case .idle: ["status": "idle"]
    case .cleaning(let done, let total, let title): ["status": "cleaning", "done": done, "total": total, "title": title]
    case .finished(let id): ["status": "finished", "receiptID": id]
    case .failed(let error): ["status": "failed", "error": error]
    }
  }

  private func volumeFields(_ v: VolumeInfo) -> Fields {
    ["name": v.name, "totalBytes": v.totalBytes, "availableBytes": v.availableBytes, "usedBytes": v.usedBytes]
  }

  private func scanFields(_ s: ScanResult) -> Fields {
    ["id": s.id, "started": s.started, "finished": s.finished, "hasFullDiskAccess": s.hasFullDiskAccess, "totalBytes": s.totalBytes,
     "volume": volumeFields(s.volume), "skippedCount": s.skipped.count, "findings": s.findings.map(findingFields)]
  }

  private func findingFields(_ f: Finding) -> Fields {
    let app = f.app.map { Fields($0, adding: ["sourceTitle": $0.source.title, "dataBytes": $0.dataBytes]) }
    return [
      "id": f.id, "ruleID": f.ruleID, "category": f.category, "title": f.title, "detail": f.detail, "paths": f.paths,
      "locationText": f.locationText, "lastUsed": f.lastUsed, "lastUsedText": f.lastUsedText, "bytes": f.bytes, "fileCount": f.fileCount,
      "recovery": f.recovery, "risk": f.risk, "isBlocked": f.isBlocked, "blockers": f.blockers, "evidence": f.evidence, "project": f.project, "keeps": f.keeps,
      "autoLevel": f.autoLevel, "within": f.within, "newerVersion": f.newerVersion, "needsOwnerClosed": f.needsOwnerClosed,
      "isApp": f.isApp, "hasOwnUninstaller": f.hasOwnUninstaller, "isAppOpen": f.isAppOpen, "needsPassword": f.needsPassword,
      "categoryTitle": f.category.title, "family": f.category.family.rawValue, "riskTitle": f.risk.title,
      "recoveryTitle": f.recovery.title, "recoveryExplanation": f.recovery.explanation,
      "goesToTrash": f.goesToTrash(config), "removalText": f.removalText(config),
      "selected": isSelected(f.id), "reason": reason(for: f.id), "app": app,
    ]
  }

  private func receiptFields(_ r: Receipt) -> Fields {
    let entries = r.entries.map { e -> Fields in
      let outcome: String
      var detail: String?
      var count: Int?
      switch e.outcome {
      case .deleted: outcome = "deleted"
      case .trashed(let paths): outcome = "trashed"; count = paths.count
      case .skipped(let reason): outcome = "skipped"; detail = reason
      case .failed(let reason): outcome = "failed"; detail = reason
      case .wouldRemove: outcome = "wouldRemove"
      }
      return ["id": e.id, "title": e.title, "category": e.category, "paths": e.paths, "bytes": e.bytes, "categoryTitle": e.category.title,
              "outcome": outcome, "outcomeDetail": detail, "trashedCount": count]
    }
    return ["id": r.id, "date": r.date, "dryRun": r.dryRun, "removedBytes": r.removedBytes, "freedBytes": r.freedBytes, "trashedBytes": r.trashedBytes,
            "freeBefore": r.freeBefore, "freeAfter": r.freeAfter, "entries": entries, "initiatorTitle": r.initiator.name(providerName: providerName)]
  }

  private func reliefFields(_ session: ReliefSession) -> Fields {
    let p = session.plan
    let actions = p.actions.map { a -> Fields in
      ["id": a.id, "kind": a.kind, "appID": a.appID, "name": a.name, "bundlePath": a.bundlePath, "simulatorUDID": a.simulatorUDID,
       "memoryBytes": a.memoryBytes, "cpuPercent": a.cpuPercent, "gpuPercent": a.gpuPercent, "facts": a.facts, "why": a.why, "caveat": a.caveat, "selectedByDefault": a.selectedByDefault]
    }
    let plan: Fields = ["actions": actions, "leftAlone": p.leftAlone, "heavyFrontApp": p.heavyFrontApp, "leftAloneSummary": p.leftAloneSummary]
    let step: Fields
    switch session.step {
    case .confirm: step = ["status": "confirm"]
    case .running(let done, let total, let name):
      step = ["status": "running", "done": done, "total": total, "name": name]
    case .finished(let result):
      step = ["status": "finished", "result": Fields(result, adding: ["measuredFreedBytes": result.measuredFreedBytes])]
    }
    return ["plan": plan, "chosenIDs": session.chosen.sorted(), "step": step]
  }
}

// MARK: Battery and network

extension AppModel {
  private var batteryFields: Fields {
    let status = battery.status.map { s -> Fields in
      let reading = Fields(s.reading, adding: ["healthTitle": s.reading.healthTitle])
      return ["sentence": s.sentence, "healthSentence": s.healthSentence, "canChangeLimit": s.canChangeLimit, "estimates": s.estimates, "limitPercent": s.limit?.percent, "reading": reading]
    }
    let samples = battery.history.samples.map { sample -> Fields in
      ["date": sample.date, "percent": sample.percent, "state": sample.state,
       "batteryWatts": sample.batteryWatts, "systemWatts": sample.systemWatts, "temperature": sample.temperature]
    }
    let health = battery.history.health.map { point -> Fields in
      ["date": point.date, "percent": point.percent, "capacitymAh": point.capacitymAh,
       "designCapacitymAh": point.designCapacitymAh, "cycles": point.cycles]
    }
    let history: Fields = ["samples": samples, "health": health]
    let awake = battery.awake.map { a -> Fields in
      let holders = a.holders.map { h -> Fields in
        ["id": h.id, "kind": h.kind, "name": h.name, "appID": h.appID, "bundlePath": h.bundlePath, "simulatorUDID": h.simulatorUDID,
         "holdsDisplay": h.holdsDisplay, "since": h.since, "reason": h.reason, "sentence": h.sentence, "startedBy": h.startedBy, "heldBy": h.heldBy,
         "rawNames": h.rawNames, "rawTypes": h.rawTypes, "count": h.count, "timeoutSeconds": h.timeoutSeconds, "actionTitle": actionTitle(for: h)]
      }
      return ["date": a.date, "summary": a.summary, "sleepDisabled": a.sleepDisabled, "neverSleepsOnThisPower": a.neverSleepsOnThisPower, "onBattery": a.onBattery, "holders": holders]
    }
    let sleeps = battery.sleeps.map { s -> Fields in
      ["id": s.id, "start": s.start, "end": s.end, "seconds": s.seconds, "reason": s.reason, "rawReason": s.rawReason,
       "chargeBefore": s.chargeBefore, "chargeAfter": s.chargeAfter, "drain": s.drain, "drainPerHour": s.drainPerHour, "onBattery": s.onBattery,
       "wokeBy": s.wokeBy, "rawWokeBy": s.rawWokeBy, "wakeSummary": s.wakeSummary, "wakeCounts": s.wakeCounts]
    }
    return [
      "title": batteryTitle, "hasBattery": battery.status?.reading.hasBattery ?? BatteryReader.hasBattery,
      "detailMode": config.battery.detail, "status": status, "history": history, "awake": awake,
      "sleeps": sleeps, "sleepsLoaded": battery.sleepsLoaded, "suggestions": battery.suggestions.map(suggestionFields),
      "initialEnergy": battery.hourEnergy ?? energyReport(.hour),
    ]
  }

  private var networkFields: Fields {
    let n = network
    let tests = n.tests.map { t -> Fields in
      ["id": t.id, "date": t.date, "seconds": t.seconds, "downloadMbps": t.downloadMbps, "uploadMbps": t.uploadMbps,
       "idleLatency": t.idleLatency, "busyLatency": t.busyLatency, "addedWhenBusy": t.addedWhenBusy, "busySentence": t.busySentence,
       "responsiveness": t.responsiveness, "dataUsedBytes": t.dataUsedBytes, "medium": t.medium, "throughVPN": t.throughVPN, "activities": t.activities]
    }
    let rules = n.littleSnitch.map { r -> Fields in
      ["imported": r.imported, "source": r.source, "name": r.name, "sourcePath": r.sourcePath, "allowCount": r.allowCount, "denyCount": r.denyCount,
       "blocklistEntries": r.blocklistEntries, "unreadable": r.unreadable, "rulesCount": r.rules.count, "findings": r.findings().map { Fields($0, adding: ["id": $0.id]) },
       "hasReviewRemovals": r.reviewRemovals?.isEmpty == false]
    }
    return [
      "enabled": config.network.enabled, "locationStatus": webLocation, "setupAsked": networkSetupAsked,
      "loadingRouter": n.loadingRouter, "testing": n.testing, "testProblem": n.testProblem, "testStarted": n.testStarted, "live": n.live, "verdicts": n.verdicts,
      "speedTestEstimate": speedTestEstimate, "signal": n.signal.map { p -> Fields in ["date": p.date, "value": p.value] },
      "traffic": n.traffic.map { Fields($0, adding: ["total": $0.total]) }, "tests": tests,
      "status": n.status.map(connectionFields), "historySummary": historySummary(n.history),
      "littleSnitchInstalled": LittleSnitchRules.isInstalled, "littleSnitch": rules,
    ]
  }

  private func connectionFields(_ status: NetworkStatus) -> Fields {
    let p = status.path
    let wifi = (network.wifi ?? status.wifi).map { w in
      Fields(w, adding: ["signalToNoise": w.signalToNoise, "quality": w.quality, "sentence": w.sentence, "qualityTitle": w.quality.title])
    }
    // A live status deliberately skips burst pings. Its timings come from the watch.
    let latency = NetworkTargets.Kind.allCases.map { kind -> Fields in
      let host = network.targets?.host(kind) ?? status.latency.first { $0.kind == kind }?.host
      let stats = network.stats(kind).map { s in
        Fields(s, adding: ["lossPercent": s.lossPercent, "reachable": s.reachable, "sentence": s.sentence])
      }
      return ["kind": kind, "host": host, "stats": stats]
    }
    let router = status.router.map { r -> Fields in
      let connections = r.onlineByConnection.map { c -> Fields in ["connection": c.connection, "count": c.count] }
      return ["kind": r.kind, "title": r.title, "maker": r.maker, "model": r.model, "firmware": r.firmware, "serial": r.serial, "line": r.line, "devices": r.devices?.map { Fields($0, adding: ["id": $0.id]) },
              "onlineCount": r.online.count, "weakDevices": r.weakDevices,
              "onlineByConnection": connections, "accessSaved": r.accessSaved ?? false]
    }
    return [
      "connected": p.connected, "medium": p.medium, "interface": p.interface, "isLimited": p.isLimited, "isExpensive": p.isExpensive, "isConstrained": p.isConstrained,
      "vpnCarriesEverything": p.vpnCarriesEverything, "vpns": p.vpns, "proxy": p.proxy, "mediumTitle": p.medium.title,
      "routerHost": p.router, "wifi": wifi, "latency": latency, "router": router,
    ]
  }

  private func historySummary(_ h: NetworkHistory) -> Fields {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
    let month = calendar.date(byAdding: .day, value: -29, to: today) ?? today
    func total(_ t: NetworkHistory.Total) -> Fields { Fields(t, adding: ["total": t.total]) }
    let days = h.byDay(since: month).map { day, t -> Fields in
      ["day": day, "label": day.formatted(.dateTime.month(.abbreviated).day()), "received": t.received, "sent": t.sent, "total": t.total]
    }
    return [
      "since": h.since, "coverage7Days": h.coverage(since: week), "todayTotal": h.total(since: today).total,
      "weekTotal": h.total(since: week).total, "monthTotal": h.total(since: month).total, "byDay": days,
      "byApp7Days": h.byApp(since: week).map(total), "byNetwork7Days": h.byNetwork(since: week).map(total),
    ]
  }
}

// MARK: Assistant

extension AppModel {
  private var assistantFields: Fields {
    let state: Fields = switch assistantState {
    case .idle: ["status": "idle"]
    case .thinking(let message): ["status": "thinking", "message": message]
    case .failed(let message): ["status": "failed", "message": message]
    }
    let saved = savedConversations.map { c -> Fields in
      ["id": c.id, "title": c.title, "pinned": c.pinned, "unread": c.unread, "updated": c.updated, "turnCount": c.turns.count]
    }
    return [
      "state": state, "conversationID": conversationID, "activeConversationTitle": activeConversationTitle,
      "canSwitchConversation": canSwitchConversation, "providers": providers.map(providerFields),
      "activeProviderID": activeProvider?.id, "messages": messages.map(messageFields),
      "savedConversations": saved, "advice": advice,
    ]
  }

  private func providerFields(_ p: ProviderStatus) -> Fields {
    let state: String
    var detail: String?
    switch p.state {
    case .ready: state = "ready"
    case .notInstalled: state = "notInstalled"
    case .needsSignIn(let hint): state = "needsSignIn"; detail = hint
    case .unavailable(let reason): state = "unavailable"; detail = reason
    }
    return ["id": p.id, "name": p.name, "signInCommand": p.signInCommand, "version": p.version, "isLocal": p.isLocal, "takesModel": p.takesModel, "supportsEffort": p.supportsEffort, "models": p.models,
            "state": state, "stateDetail": detail]
  }

  private func messageFields(_ m: Message) -> Fields {
    ["id": m.id, "text": m.text, "date": m.date, "provider": m.provider, "model": m.model, "suggestedNote": m.suggestedNote, "offersCleanedBackup": m.offersCleanedBackup, "advice": m.advice,
     "role": String(describing: m.role), "providerName": m.provider.map { providerName($0) },
     "providerCaption": m.provider.map { providerCaption($0) }, "hasRulesFile": m.rulesFile != nil,
     "proposal": m.proposal.map(proposalFields), "actions": m.actions.map(actionFields)]
  }

  private func proposalFields(_ c: ProposalState) -> Fields {
    let p = c.proposal
    let items = p.items.map { Fields($0, adding: ["canTick": canTick($0), "currentAction": currentAction(of: $0)]) }
    let outcome = c.outcome.map { o -> Fields in ["receiptID": o.receiptID, "removed": o.removed, "stayed": o.stayed, "bytes": o.bytes, "putBack": o.putBack] }
    return [
      "request": p.request, "answer": p.answer, "provider": p.provider, "model": p.model, "reviewer": p.reviewer, "reviewerModel": p.reviewerModel, "runID": p.runID, "scanID": p.scanID, "rejected": p.rejected,
      "awaitingClean": c.awaitingClean, "ranByThemselves": c.ranByThemselves, "heldBack": c.heldBack, "ticks": c.ticks.sorted(), "outcome": outcome, "items": items,
    ]
  }

  private func actionFields(_ c: ActionCardState) -> Fields {
    let status = c.status.mapValues { s -> Fields in
      switch s {
      case .checking: ["state": "checking"]
      case .waiting(let text): ["state": "waiting", "message": text]
      case .running: ["state": "running"]
      case .done(let text): ["state": "done", "message": text]
      case .failed(let text): ["state": "failed", "message": text]
      case .declined: ["state": "declined"]
      }
    }
    let reviews = c.reviews.mapValues { review -> Fields in
      switch review {
      case .approve: ["verdict": "approve"]
      case .hold(let reason): ["verdict": "hold", "reason": reason]
      }
    }
    let actions = c.actions.map { a -> Fields in ["id": a.id, "kind": a.kind, "title": a.title, "detail": a.detail, "tier": a.tier, "eligible": a.eligible, "heldBecause": a.heldBecause, "bytes": a.bytes, "host": a.host] }
    return [
      "request": c.request, "proposer": c.proposer, "mode": c.mode, "reviewer": c.reviewer, "receipts": c.receipts, "followedUp": c.followedUp, "isBusy": c.isBusy,
      "ranByThemselves": c.ranByThemselves.sorted(), "putBack": c.putBack.sorted(),
      "actions": actions, "reviews": reviews, "status": status,
    ]
  }

  var webZones: [ProtectedZone] {
    var all = config
    all.unlockedZones = []
    all.protectedPaths = []
    return Protection(config: all).zones
  }

  private var configFields: Fields {
    let zones = webZones.map { z -> Fields in
      ["id": z.id, "title": z.title, "reason": z.reason, "locked": z.locked, "unlocked": !z.locked && config.unlockedZones.contains(z.id)]
    }
    let notes = (isDemo ? [] : notes).map { n -> Fields in ["id": n.id, "text": n.text, "source": n.source, "date": n.added] }
    var matches = [String: Int]()
    if let scan {
      for rule in config.alwaysClear {
        matches[rule] = scan.findings.count { AlwaysClear.rule(for: $0, rules: [rule]) != nil }
      }
    }
    return Fields(config, adding: ["protectedZones": zones, "notes": notes, "alwaysClearMatches": matches])
  }

  func usageFields(apps: InstalledApps) -> Fields {
    let state: Fields = switch usageState {
    case .idle: ["status": "idle", "done": 0, "total": 0]
    case .measuring(let done, let total): ["status": "measuring", "done": done, "total": total]
    }
    var actions = [String: Fields]()
    let listed = usageListed
    func visit(_ n: UsageNode) -> Fields {
      let a = usageActions(for: n, apps: apps)
      var refusal: String?
      if case .refused(let reason) = a.removal { refusal = reason }
      actions[n.id] = [
        "appFindingId": a.app?.id, "appOpenedText": a.app?.openedText,
        "appHasOwnUninstaller": a.app?.hasOwnUninstaller, "appCanOpenUninstaller": a.app?.app?.uninstaller != nil,
        "appBlockerDetail": a.app?.blockers.first?.detail, "listedFindingId": a.listed?.id,
        "listedBytes": listed[n.path ?? ""] ?? 0, "removalAllowed": a.removal.map { $0 == .allowed },
        "removalRefusal": refusal, "owner": a.owner, "unscannedApp": a.unscannedApp,
      ]
      return ["id": n.id, "title": n.title, "path": n.path, "bytes": n.bytes, "unlistedBytes": n.unlistedBytes, "children": n.children.map(visit)]
    }
    let areas = (isMeasuringUsage ? usagePartial : usage?.areas ?? []).map(visit)
    return ["state": state, "measured": usage?.measured, "volume": (usage?.volume ?? snapshot?.disk).map(volumeFields),
            "unmeasuredBytes": usage?.unmeasuredBytes ?? 0, "areas": areas, "actionsByNodeId": actions]
  }
}

/// These top-level keys must be present even before the first reading.
nonisolated struct NullableFields: Encodable, Sendable {
  let value: Fields?
  func encode(to encoder: Encoder) throws {
    var single = encoder.singleValueContainer()
    try single.encode(value)
  }
}
