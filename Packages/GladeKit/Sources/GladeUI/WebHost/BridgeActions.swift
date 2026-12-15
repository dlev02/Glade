import AppKit
import GladeKit
import WebKit

struct Parameters {
  let values: [String: Any]
  init(_ values: [String: Any]) { self.values = values }

  func require<T>(_ key: String) throws -> T {
    guard let value = values[key] as? T else { throw RequestError.invalid }
    return value
  }

  func uuid(_ key: String = "id") throws -> UUID {
    guard let id = UUID(uuidString: try require(key)) else { throw RequestError.invalid }
    return id
  }

  func choice<T: RawRepresentable>(_ key: String) throws -> T where T.RawValue == String {
    guard let choice = T(rawValue: try require(key)) else { throw RequestError.invalid }
    return choice
  }

  var id: String { get throws { try require("id") } }
  var message: UUID { get throws { try uuid("messageId") } }
  var force: Bool { values["force"] as? Bool ?? false }
}

enum RequestError: LocalizedError {
  case invalid, stale, sample

  var errorDescription: String? {
    switch self {
    case .invalid: "Glade couldn’t understand that request."
    case .stale: "That item is no longer available. Refresh and try again."
    case .sample: "This action isn’t available with sample data."
    }
  }
}

extension GladeBridge {
  func run(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "window.startDrag":
      if let window = webView?.window, let event = dragEvent ?? NSApp.currentEvent,
         event.window === window, event.type == .leftMouseDown, NSEvent.pressedMouseButtons & 1 != 0 {
        window.performDrag(with: event)
      }
    case "window.toggleZoom": webView?.window?.performZoom(nil)
    case "nav.setSection":
      model.section = try p.choice("section")
      updateWatchers()
    case "history.putBack":
      guard let receipt = model.receipt(try p.require("receiptId")) else { throw RequestError.stale }
      let result = await model.putBack(receipt)
      return ["restored": result.restored.count, "missing": result.missing.count, "blocked": result.blocked.count]
    default:
      switch method.split(separator: ".").first {
      case "system", "report": return try await system(method, p)
      case "storage", "usage": return try await storage(method, p)
      case "copies", "photos", "apps", "extensions", "updates": return try await storageExtras(method, p)
      case "perf", "relief", "battery": return try await performance(method, p)
      case "network": return try await network(method, p)
      case "security": return try await security(method, p)
      case "maintenance": return try await maintenance(method, p)
      case "assistant": return try await assistant(method, p)
      case "settings": return try await settings(method, p)
      default: throw RequestError.invalid
      }
    }
    return [:]
  }

  private func maintenance(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "maintenance.refresh":
      // Checking takes a few seconds; the page hears about it through the state.
      Task { await model.refreshMaintenance() }
    case "maintenance.run":
      let kind: MaintenanceTask.Kind = try p.choice("task")
      let result = await model.runMaintenance(kind, item: p.values["item"] as? String)
      return ["succeeded": result.succeeded, "message": result.message, "dryRun": result.dryRun]
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func system(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "system.openExternal":
      guard let url = URL(string: try p.require("url")), ["http", "https"].contains(url.scheme),
            url.host != nil, NSWorkspace.shared.open(url) else { throw RequestError.invalid }
    case "system.showInFinder":
      let paths: [String] = try p.require("paths")
      if !model.isDemo { NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) }) }
    case "system.copyText":
      let text: String = try p.require("text")
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    case "system.pickFolder":
      let panel = NSOpenPanel()
      panel.canChooseDirectories = true
      panel.canChooseFiles = false
      panel.prompt = p.values["prompt"] as? String ?? "Choose"
      let path = await panel.begin() == .OK ? panel.url?.path : nil
      return ["path": path]
    case "system.openFullDiskAccess": model.openFullDiskAccessSettings()
    case "system.openNotificationSettings":
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    case "system.requestNotifications":
      if !model.isDemo { await model.requestNotifications() }
      return ["allowed": model.notificationsAllowed]
    case "system.openChargeLimitSettings": model.openChargeLimitSettings()
    case "system.showLogsInFinder": NSWorkspace.shared.activateFileViewerSelecting([GladePaths.logs])
    case "system.signInProvider":
      let id: String = try p.require("providerId")
      guard let provider = model.providers.first(where: { $0.id == id }) else { throw RequestError.stale }
      return ["opened": !model.isDemo && SignInTerminal.open(provider)]
    case "system.refreshPermissions":
      if !model.isDemo { await model.refreshPermissions() }
      schedule()
    case "report.build":
      let options = DiagnosticReport.Options(includeFindings: try p.require("includeNames"))
      let summary = model.providers.map { provider in
        let status = switch provider.state {
        case .ready: "ready"
        case .notInstalled: "not installed"
        case .needsSignIn: "needs sign-in"
        case .unavailable: "unavailable"
        }
        return "\(provider.name): \(status)"
      }.joined(separator: "\n")
      let text = await Task.detached { DiagnosticReport.build(options: options, extra: [("Assistants", summary)]) }.value
      return ["text": text]
    case "report.save":
      do {
        let url = try DiagnosticReport.save(p.require("text"))
        NSWorkspace.shared.activateFileViewerSelecting([url])
        return ["filename": url.lastPathComponent]
      } catch { return ["error": error.localizedDescription] }
    case "report.openIssue":
      if let url = DiagnosticReport.issueURL() { NSWorkspace.shared.open(url) }
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func storage(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "storage.scan": model.startScan(deep: p.values["deep"] as? Bool ?? false)
    case "storage.cancelScan": model.cancelScan()
    case "storage.setLevel": model.level = try p.choice("level")
    case "storage.setSelected":
      let ids: [String] = try p.require("ids")
      model.setSelected(ids, try p.require("selected"))
    case "storage.resetSelection": model.resetSelection()
    case "storage.focusClean": model.focusClean(on: try p.require("ids"))
    case "storage.endCleanFocus": model.endCleanFocus()
    case "storage.clean": await model.clean()
    case "storage.dismissCleanResult": model.dismissCleanResult()
    case "storage.cleanClosed":
      model.endCleanFocus()
      model.discardPicked()
    case "storage.openUninstaller":
      guard let finding = try model.scan?.finding(p.id) else { throw RequestError.stale }
      model.openUninstaller(finding)
    case "storage.protectPath":
      let path: String = try p.require("path")
      guard path.hasPrefix("/") else { throw RequestError.invalid }
      if !model.config.protectedPaths.contains(path) { model.config.protectedPaths.append(path) }
    case "storage.advise": await model.adviseStorage(goal: p.values["goal"] as? String)
    case "usage.open", "usage.measure", "usage.cleanClosed":
      if method == "usage.open" { await model.openUsage() }
      if method == "usage.measure" { model.measureUsage() }
      if method == "usage.cleanClosed" {
        let text: String = try p.require("sinceISO")
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let since = (try? fractional.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)) else {
          throw RequestError.invalid
        }
        model.endCleanFocus()
        if let receipt = model.receipts.first, receipt.date >= since { model.pruneUsage(after: receipt) }
        model.discardPicked()
      }
      return await model.usageFields(apps: model.installedAppsIndex())
    case "usage.cancel": model.cancelUsage()
    case "usage.pickForRemoval":
      let path: String = try p.require("path")
      func find(_ nodes: [UsageNode]) -> UsageNode? {
        for node in nodes {
          if node.path == path { return node }
          if let child = find(node.children) { return child }
        }
        return nil
      }
      guard let node = find(model.usage?.areas ?? model.usagePartial) else { throw RequestError.stale }
      let refusal = await model.pick(forRemoval: path, bytes: node.bytes)
      return ["refusal": refusal]
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func performance(_ method: String, _ p: Parameters) async throws -> Fields {
    if model.isDemo && ["perf.quitApp", "perf.relaunchApp", "perf.shutDownSimulator"].contains(method) {
      return ["message": "Sample data: nothing was changed."]
    }
    switch method {
    case "perf.quitApp", "perf.relaunchApp", "perf.setKeepRunning":
      let id = try p.id
      guard let app = model.apps.first(where: { $0.id == id }) else { throw RequestError.stale }
      if method == "perf.quitApp" { return ["message": await model.quit(app, force: p.force)] }
      if method == "perf.relaunchApp" { return ["message": await model.relaunch(app)] }
      model.setKeepRunning(app, try p.require("keep"))
    case "perf.shutDownSimulator":
      let udid: String = try p.require("udid")
      guard let simulator = model.simulators.first(where: { $0.udid == udid }) else { throw RequestError.stale }
      return ["message": await model.shutDown(simulator)]
    case "perf.performSuggestion":
      let id = try p.id
      let offered = model.suggestions + model.battery.suggestions
      guard let item = offered.first(where: { $0.id == id && $0.actionable }) else { throw RequestError.stale }
      return ["message": await model.perform(item)]
    case "relief.open": model.openRelief()
    case "relief.setChosen":
      let id = try p.id
      guard let action = model.relief?.plan.actions.first(where: { $0.id == id }) else { throw RequestError.stale }
      model.setChosen(action, try p.require("chosen"))
    case "relief.perform": await model.performRelief()
    case "relief.dismiss":
      model.dismissRelief()
      if !model.showsRelief { model.reliefDismissed() }
    case "battery.energyReport": return Fields(model.energyReport(try p.choice("period")), adding: [:])
    case "battery.quitEnergyApp":
      let id = try p.id
      guard let use = EnergyPeriod.allCases.lazy.compactMap({ period in
        self.model.energyReport(period).apps.first { $0.id == id && $0.isRunning }
      }).first else { throw RequestError.stale }
      let result = p.force ? await model.forceQuit(energy: use) : await model.quit(energy: use)
      return ["message": result]
    case "battery.performAwakeHolder":
      let id = try p.id
      guard let holder = model.battery.awake?.holders.first(where: { $0.id == id }) else { throw RequestError.stale }
      return ["message": await model.perform(holder)]
    default: throw RequestError.invalid
    }
    return [:]
  }

  /// The Security section reads and points; it changes nothing. A settings link must be
  /// one of its own panes, and a file one it named itself.
  private func security(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "security.refresh":
      await model.refreshSecurity()
    case "security.scan":
      guard !model.isDemo else { throw RequestError.sample }
      model.startSecurityScan(deep: p.values["deep"] as? Bool ?? false, loginItems: p.values["loginItems"] as? Bool ?? false)
    case "security.openSettingsPane":
      guard model.openSecuritySettings(try p.require("url")) else { throw RequestError.invalid }
    case "security.revealPath":
      guard model.revealSecurityPath(try p.require("path")) else { throw RequestError.stale }
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func network(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "network.runSpeedTest": await model.runSpeedTest()
    case "network.requestLocation":
      if !model.isDemo { model.requestLocation() }
      schedule()
    case "network.dismissSetup":
      model.networkSetupAsked = true
    case "network.saveRouterAccess", "network.forgetRouterAccess":
      let host: String = try p.require("host")
      guard let status = model.network.status, host == status.path.router,
            let router = status.router, router.kind == "AT&T gateway" else { throw RequestError.stale }
      if method == "network.saveRouterAccess" {
        try await RouterReader.saveAccess(p.require("code"), router: host)
      } else {
        try await RouterReader.forgetAccess(router, host: host)
      }
      model.network.status?.router?.accessSaved = RouterReader.hasAccess(router, host: host)
    case "network.importLittleSnitch":
      guard !model.isDemo else { throw RequestError.sample }
      let panel = NSOpenPanel()
      panel.prompt = "Import"
      let url = await panel.begin() == .OK ? panel.url : nil
      return ["error": url.flatMap(model.importLittleSnitch)]
    case "network.reviewLittleSnitch":
      guard !model.isDemo else { throw RequestError.sample }
      await model.reviewLittleSnitch()
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func assistant(_ method: String, _ p: Parameters) async throws -> Fields {
    if model.isDemo {
      // These model methods write to the conversation or notes store directly.
      if ["assistant.renameConversation", "assistant.setPinned", "assistant.setUnread"].contains(method) {
        let id = try p.uuid()
        guard let index = model.savedConversations.firstIndex(where: { $0.id == id }) else { throw RequestError.stale }
        switch method {
        case "assistant.renameConversation": model.savedConversations[index].name = try p.require("name") as String
        case "assistant.setPinned": model.savedConversations[index].pinned = try p.require("pinned")
        default: model.savedConversations[index].unread = try p.require("unread")
        }
        return [:]
      }
      if method == "assistant.resolveSuggestedNote" || (p.values["question"] as? String)?.localizedCaseInsensitiveContains("little snitch") == true {
        throw RequestError.sample
      }
    }
    switch method {
    case "assistant.ask": try await model.ask(p.require("question"))
    case "assistant.askEdited": try await model.askEdited(p.require("question"), replacing: p.message)
    case "assistant.clearConversation": model.clearConversation()
    case "assistant.openConversation":
      let id = try p.uuid()
      guard let index = model.savedConversations.firstIndex(where: { $0.id == id }) else { throw RequestError.stale }
      if model.isDemo { model.savedConversations[index].unread = false }
      model.openConversation(id)
    case "assistant.renameConversation": try model.renameConversation(p.uuid(), to: p.require("name"))
    case "assistant.setPinned": try model.setPinned(p.uuid(), p.require("pinned"))
    case "assistant.setUnread": try model.setUnread(p.uuid(), p.require("unread"))
    case "assistant.deleteConversation":
      let id = try p.uuid()
      guard model.savedConversations.contains(where: { $0.id == id }) else { throw RequestError.stale }
      if model.isDemo {
        model.savedConversations.removeAll { $0.id == id }
        if id == model.conversationID { model.clearConversation() }
      } else { model.deleteConversation(id) }
    case "assistant.deleteConversations":
      let rawIDs: [String] = try p.require("ids")
      let ids = try rawIDs.map { raw in
        guard let uuid = UUID(uuidString: raw) else { throw RequestError.invalid }
        return uuid
      }
      if model.isDemo {
        let idSet = Set(ids)
        model.savedConversations.removeAll { idSet.contains($0.id) }
        if idSet.contains(model.conversationID) { model.clearConversation() }
      } else { model.deleteConversations(ids) }
    case "assistant.preferProvider": try model.preferProvider(p.id)
    case "assistant.approveAction": try await model.approveAction(p.require("actionId"), in: p.message)
    case "assistant.approveAllActions": try await model.approveAllActions(in: p.message)
    case "assistant.declineAction": try model.declineAction(p.require("actionId"), in: p.message)
    case "assistant.putBackAction": try await model.putBackAction(p.require("actionId"), in: p.message)
    case "assistant.setProposalTicked": try model.setTicked(p.require("ticked"), item: p.require("itemId"), in: p.message)
    case "assistant.reviewRemoval": return ["opened": try model.reviewRemoval(in: p.message)]
    case "assistant.endRemovalReview": model.endRemovalReview()
    case "assistant.putBackRemoval": try await model.putBackRemoval(in: p.message)
    case "assistant.resolveSuggestedNote":
      return ["error": try model.resolveSuggestedNote(in: p.message, keep: p.require("keep"))]
    case "assistant.saveRulesFile":
      let id = try p.message
      guard let data = model.messages.first(where: { $0.id == id })?.rulesFile else { throw RequestError.stale }
      return ["saved": try await save(data, as: "Glade suggested rules.lsrules")]
    case "assistant.saveCleanedBackup":
      do {
        let backup = try model.cleanedLittleSnitchBackup().get()
        return ["saved": try await save(backup.data, as: backup.name), "removed": backup.removed]
      } catch { return ["saved": false, "error": error.localizedDescription] }
    case "assistant.listRuns":
      let runs = model.isDemo ? SampleData.sampleRuns() : await Task.detached(priority: .userInitiated) { Assistant.runs() }.value
      return ["runs": runs.map { runFields($0, includeBody: false) }]
    case "assistant.getRun":
      let id = try p.id
      let run: AssistantRun? = if model.isDemo {
        SampleData.sampleRuns().first { $0.id == id }
      } else {
        await Task.detached(priority: .userInitiated) { Assistant.runs(limit: 100).first { $0.id == id } }.value
      }
      return ["run": run.map { runFields($0, includeBody: true) }]
    case "assistant.loadRuns":
      let runs = model.isDemo ? SampleData.sampleRuns() : await Task.detached(priority: .userInitiated) { Assistant.runs() }.value
      return ["runs": runs.map { runFields($0, includeBody: true) }]
    case "assistant.refreshProviders":
      if !model.isDemo { await model.refreshProviders() }
    default: throw RequestError.invalid
    }
    return [:]
  }

  private func runFields(_ r: AssistantRun, includeBody: Bool) -> Fields {
    var out: Fields = [
      "id": r.id, "date": r.date, "purpose": r.purpose, "provider": r.provider, "model": r.model,
      "error": r.error, "duration": r.duration, "inputTokens": r.inputTokens, "outputTokens": r.outputTokens,
      "costUSD": r.costUSD, "rejected": r.rejected, "proactive": r.proactive,
      "providerName": model.providerName(r.provider),
    ]
    if includeBody {
      out.set("system", r.system)
      out.set("prompt", r.prompt)
      out.set("reply", r.reply)
    }
    return out
  }

  private func save(_ data: Data, as name: String) async throws -> Bool {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    guard await panel.begin() == .OK, let url = panel.url else { return false }
    try data.write(to: url, options: .atomic)
    return true
  }

  private func settings(_ method: String, _ p: Parameters) async throws -> Fields {
    switch method {
    case "settings.updateAppearance":
      if p.values["mode"] != nil {
        model.appearance = try p.choice("mode")
        syncAppearance()
      }
      if p.values["accent"] != nil { model.accent = try p.choice("accent") }
      if let hex = p.values["customAccent"] as? String, hex.wholeMatch(of: /#[0-9a-fA-F]{6}/) != nil {
        model.customAccent = hex
      }
      if let show = p.values["menuBarShowsFreeSpace"] as? Bool { model.menuBarShowsFreeSpace = show }
    case "settings.updateConfig": try updateConfig(p.require("patch"))
    case "settings.addNote":
      guard !model.isDemo else { throw RequestError.sample }
      return ["error": try model.keepNote(p.require("text"), source: .person)]
    case "settings.removeNote":
      guard !model.isDemo else { throw RequestError.sample }
      try model.removeNote(p.uuid())
    case "settings.setOpenAtLogin":
      guard !model.isDemo else { throw RequestError.sample }
      var problem: String?
      do { try LoginItem.set(p.require("enabled")) } catch { problem = error.localizedDescription }
      return ["enabled": LoginItem.isEnabled, "needsApproval": LoginItem.needsApproval, "error": problem]
    case "settings.getSystemIntegrations":
      async let cli = cliFields()
      let orderedAgents = AgentConnection.Agent.allCases
      let byAgent = await withTaskGroup(of: (Int, Fields).self) { group in
        for (index, agent) in orderedAgents.enumerated() {
          group.addTask { (index, await self.agentFields(agent)) }
        }
        var pairs: [(Int, Fields)] = []
        for await pair in group { pairs.append(pair) }
        return pairs.sorted { $0.0 < $1.0 }.map(\.1)
      }
      return [
        "loginItemAvailable": LoginItem.isAvailable, "loginItemEnabled": LoginItem.isEnabled,
        "commandLine": await cli, "agents": byAgent, "updaterAvailable": updater.checkForUpdates != nil,
        "updaterAutoCheck": updater.automaticallyChecks?.wrappedValue ?? false,
        "appVersion": Brand.version, "appBuild": Brand.build, "repositoryURL": Brand.repository,
      ]
    case "settings.installCLI", "settings.removeCLI":
      guard !model.isDemo else { throw RequestError.sample }
      if method == "settings.installCLI" { _ = try await CommandLineTool.install() }
      else { try await CommandLineTool.remove() }
      return await cliFields()
    case "settings.connectAgent", "settings.disconnectAgent":
      guard !model.isDemo else { throw RequestError.sample }
      let agent: AgentConnection.Agent = try p.choice("agent")
      if method == "settings.connectAgent" { try await AgentConnection.connect(agent) }
      else { try await AgentConnection.disconnect(agent) }
      return await agentFields(agent)
    case "settings.checkForUpdates": updater.checkForUpdates?()
    case "settings.setAutoUpdates": updater.automaticallyChecks?.wrappedValue = try p.require("enabled")
    case "settings.finishSetup":
      if model.isDemo { model.showsSetup = false } else { model.finishSetup() }
    default: throw RequestError.invalid
    }
    return [:]
  }

  /// Each pane can update one nested setting without resetting the others.
  /// Provider dictionaries are complete replacements so removing a choice sticks.
  private func updateConfig(_ patch: [String: Any]) throws {
    let data = try JSONEncoder().encode(model.config)
    guard var fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw RequestError.invalid }
    // Omission means the default limit. Explicit null means unlimited.
    if model.config.assistant.runsPerDay == nil, var assistant = fields["assistant"] as? [String: Any] {
      assistant["runsPerDay"] = NSNull()
      fields["assistant"] = assistant
    }
    for (key, value) in patch where fields[key] != nil {
      if var group = fields[key] as? [String: Any], var changed = value as? [String: Any] {
        // The scheduled scan keeps the date it last ran when one of its choices changes.
        if key == "automation", let care = changed["scheduledCare"] as? [String: Any],
           var kept = group["scheduledCare"] as? [String: Any] {
          kept.merge(care.filter { $0.key != "lastScheduledScan" }) { _, new in new }
          changed["scheduledCare"] = kept
        }
        group.merge(changed) { _, new in new }
        fields[key] = group
      } else {
        guard !(value is NSNull) else { throw RequestError.invalid }
        fields[key] = value
      }
    }
    let next = try JSONDecoder().decode(GladeConfig.self, from: JSONSerialization.data(withJSONObject: fields))
    let unlocked = Set(next.unlockedZones).subtracting(model.config.unlockedZones)
    let allowed = model.webZones.filter { !$0.locked }.map(\.id)
    guard unlocked.isSubset(of: allowed) else { throw RequestError.invalid }
    if model.config.network != next.network {
      let host = next.network.internetHost
      guard !host.isEmpty, host.count < 254, !host.hasPrefix("-"),
            host.allSatisfy({ $0.isLetter || $0.isNumber || ".-:".contains($0) }),
            [10, 15, 20, 30].contains(next.network.testSeconds) else { throw RequestError.invalid }
    }
    applyConfig(next)
  }

  private func cliFields() async -> Fields {
    switch await CommandLineTool.status() {
    case .unavailable: ["status": "unavailable", "summary": "Available after installing the app."]
    case .notInstalled: ["status": "notInstalled", "summary": "Not installed"]
    case .installed(let path, let onPath):
      ["status": "installed", "summary": Redactor.tilde(path), "path": path, "onPath": onPath]
    case .otherCopy(let path, _):
      ["status": "otherCopy", "summary": "\(Redactor.tilde(path)) opens another copy of Glade.", "path": path]
    case .occupied(let path):
      ["status": "occupied", "summary": "Another tool uses \(Redactor.tilde(path)).", "path": path]
    }
  }

  private func agentFields(_ agent: AgentConnection.Agent) async -> Fields {
    let status: (String, String, Bool) = switch await AgentConnection.state(agent) {
    case .notInstalled: ("notInstalled", "Not installed", false)
    case .notConnected: ("notConnected", "Not connected", true)
    case .connected: ("connected", "Connected", false)
    case .connectedElsewhere: ("connectedElsewhere", "Connected to another copy of Glade", true)
    case .unavailable(let reason): ("unavailable", reason, false)
    }
    return ["id": agent.id, "title": agent.title, "state": status.0, "summary": status.1,
            "commandLine": AgentConnection.commandLine(agent), "canConnect": status.2 && AgentConnection.gladeExecutable != nil]
  }
}
