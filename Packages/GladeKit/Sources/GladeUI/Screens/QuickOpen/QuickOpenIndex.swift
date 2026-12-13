import Foundation
import GladeKit

/// Filter scopes for Quick Open (⌘K), e.g. opening directly into Conversations from
/// the sidebar’s "Show All" link.
enum QuickOpenScope: Equatable {
  case all
  case conversations
}

/// One searchable hit in the Quick Open (⌘K) palette.
struct QuickOpenItem: Identifiable {
  enum Kind {
    case section(AppModel.Section)
    case action(QuickAction)
    case finding(Finding)
    case runningApp(AppUsage)
    case conversation(SavedConversation)
    case receipt(Receipt)
  }

  enum QuickAction: String {
    case scan
    case scanDeep
    case freeUpMemory
    case newConversation
    case askDiagnose
    case testSpeed
    case settings
  }

  let id: String
  let group: String
  let title: String
  let subtitle: String?
  let trailing: String?
  let symbol: String
  let kind: Kind
}

/// Builds a ranked, fast in-memory list of matches across everything Glade knows:
/// sections, quick actions, storage findings, running apps, conversations and history.
enum QuickOpenIndex {
  @MainActor
  static func search(
    query raw: String,
    scope: QuickOpenScope = .all,
    model: AppModel
  ) -> [QuickOpenItem] {
    let query = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    if scope == .conversations {
      return matchConversations(query: query, model: model, limit: 40)
    }

    var results: [QuickOpenItem] = []

    // 1. Sections
    let sections = AppModel.Section.allCases.compactMap { section -> QuickOpenItem? in
      let title = section == .battery ? model.batteryTitle : section.title
      guard query.isEmpty || matches(query, title) else { return nil }
      return QuickOpenItem(
        id: "section.\(section.rawValue)", group: "Go to",
        title: title, subtitle: nil,
        trailing: "⌘\((AppModel.Section.allCases.firstIndex(of: section) ?? 0) + 1)",
        symbol: section.symbol, kind: .section(section)
      )
    }
    results.append(contentsOf: sections)

    // 2. Actions
    let allActions: [(QuickOpenItem.QuickAction, String, String?, String?, String)] = [
      (.scan, "Scan Storage", "Check what can be freed", "⌘R", Symbols.scan),
      (.scanDeep, "Scan Including Duplicates", "Find duplicate files across your Mac", "⇧⌘R", "document.on.document"),
      (.freeUpMemory, "Free Up Memory", "Quit idle apps and simulators", nil, Symbols.freeUp),
      (.newConversation, "New Conversation", "Ask the Assistant about this Mac", "⌘N", Symbols.newConversation),
      (.askDiagnose, "Diagnose Why Mac Is Slow", "Ask the Assistant with live readings", nil, "stethoscope"),
      (.testSpeed, "Test Connection Speed", "Open Network speed test", nil, "speedometer"),
      (.settings, "Settings", "Preferences, assistant and protection", "⌘,", Symbols.settings),
    ]
    for (action, title, subtitle, shortcut, symbol) in allActions {
      if query.isEmpty || matches(query, title, subtitle) {
        results.append(QuickOpenItem(
          id: "action.\(action.rawValue)", group: "Actions",
          title: title, subtitle: subtitle, trailing: shortcut,
          symbol: symbol, kind: .action(action)
        ))
      }
    }

    // Without a query, show a clean starter list (sections, actions, recent chats).
    if query.isEmpty {
      results.append(contentsOf: matchConversations(query: "", model: model, limit: 5))
      return results
    }

    // 3. Conversations
    results.append(contentsOf: matchConversations(query: query, model: model, limit: 6))

    // 4. Running apps & processes
    let appHits = model.apps
      .filter { matches(query, $0.name, $0.bundleIdentifier) }
      .sorted { $0.memoryBytes > $1.memoryBytes }
      .prefix(6)
      .map { app in
        QuickOpenItem(
          id: "app.\(app.id)", group: "Running",
          title: app.name,
          subtitle: ProcessGuide.note(for: app)?.caption ?? (app.kind == .app ? "App" : "Process"),
          trailing: Format.bytes(app.memoryBytes),
          symbol: app.kind == .app ? "app" : "gearshape",
          kind: .runningApp(app)
        )
      }
    results.append(contentsOf: appHits)

    // 5. Storage findings
    if let findings = model.scan?.findings {
      let findingHits = findings
        .filter { finding in
          matches(query, finding.title, finding.category.title, finding.paths.first)
        }
        .sorted { $0.bytes > $1.bytes }
        .prefix(10)
        .map { finding in
          QuickOpenItem(
            id: "finding.\(finding.id)", group: "Storage",
            title: finding.title,
            subtitle: finding.category.title,
            trailing: Format.bytes(finding.bytes),
            symbol: finding.category.symbol,
            kind: .finding(finding)
          )
        }
      results.append(contentsOf: findingHits)
    }

    // 6. History receipts
    let receiptHits = model.receipts
      .filter { !$0.dryRun }
      .filter { receipt in
        matches(query, receipt.date.formatted(date: .abbreviated, time: .shortened))
          || receipt.entries.contains { matches(query, $0.title) }
      }
      .prefix(5)
      .map { receipt in
        QuickOpenItem(
          id: "receipt.\(receipt.id)", group: "History",
          title: "Clean · \(receipt.date.formatted(date: .abbreviated, time: .shortened))",
          subtitle: "\(receipt.entries.count) items",
          trailing: Format.bytes(receipt.freedBytes),
          symbol: AppModel.Section.history.symbol,
          kind: .receipt(receipt)
        )
      }
    results.append(contentsOf: receiptHits)

    return results
  }

  @MainActor
  private static func matchConversations(query: String, model: AppModel, limit: Int) -> [QuickOpenItem] {
    model.savedConversations
      .filter { conversation in
        query.isEmpty
          || conversation.title.localizedCaseInsensitiveContains(query)
          || conversation.turns.contains { $0.text.localizedCaseInsensitiveContains(query) }
      }
      .prefix(limit)
      .map { conversation in
        let when = Calendar.current.isDateInToday(conversation.updated)
          ? conversation.updated.formatted(date: .omitted, time: .shortened)
          : conversation.updated.formatted(.dateTime.day().month(.abbreviated))
        let badges = [conversation.pinned ? "Pinned" : nil, conversation.unread ? "Unread" : nil].compactMap { $0 }
        return QuickOpenItem(
          id: "chat.\(conversation.id.uuidString)",
          group: "Conversations",
          title: conversation.title,
          subtitle: badges.isEmpty ? nil : badges.joined(separator: " · "),
          trailing: when,
          symbol: conversation.pinned ? "pin.fill" : (conversation.unread ? "circle.fill" : "bubble.left"),
          kind: .conversation(conversation)
        )
      }
  }

  private static func matches(_ query: String, _ fields: String?...) -> Bool {
    let tokens = query.split(separator: " ")
    let haystacks = fields.compactMap { $0?.lowercased() }
    return tokens.allSatisfy { token in
      haystacks.contains { $0.contains(token) }
    }
  }
}
