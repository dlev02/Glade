import GladeKit
import SwiftUI

/// Names for the AIs Glade talks to, worked out from the providers it has found, so
/// the Assistant and History screens describe who answered the same way.
extension AppModel {
  // MARK: Notes

  func loadNotes() async {
    let loaded = await Task.detached(priority: .utility) { AssistantNotes.load() }.value
    guard !isDemo else { return }
    if !notesLoaded {
      cachedNotes = loaded
      notesLoaded = true
      notesRevision += 1
    }
  }

  /// The notes the Assistant gets with every question.
  public var notes: [AssistantNote] {
    // Read so a change redraws whatever lists them.
    _ = notesRevision
    return cachedNotes
  }

  /// Keeps a note; returns why not when it can’t be kept.
  @discardableResult
  public func keepNote(_ text: String, source: AssistantNote.Source) -> String? {
    do {
      let validated = try AssistantNotes.validate(text, existing: cachedNotes)
      let note = AssistantNote(text: validated, source: source)
      cachedNotes.append(note)
      notesLoaded = true
      notesRevision += 1
      let snapshot = cachedNotes
      Log.info(.agent, "Kept a note for the Assistant (\(source.rawValue)); \(snapshot.count) in all")
      Task { await PersistenceWriter.shared.saveNotes(snapshot) }
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  public func removeNote(_ id: UUID) {
    cachedNotes.removeAll { $0.id == id }
    notesLoaded = true
    notesRevision += 1
    let snapshot = cachedNotes
    Task { await PersistenceWriter.shared.saveNotes(snapshot) }
  }

  /// Saves or dismisses the note an answer suggested.
  public func resolveSuggestedNote(in message: Message.ID, keep: Bool) -> String? {
    guard let index = messages.firstIndex(where: { $0.id == message }), let note = messages[index].suggestedNote else { return nil }
    var problem: String?
    if keep { problem = keepNote(note, source: .assistant) }
    if problem == nil { messages[index].suggestedNote = nil }
    return problem
  }

  /// The provider a message, run or receipt refers to. Records store the provider’s
  /// identifier, older ones its name; either matches.
  func providerStatus(_ reference: String?) -> ProviderStatus? {
    guard let reference else { return nil }
    return providers.first { $0.id == reference || $0.name == reference }
  }

  /// A provider’s name for display, falling back to whatever was recorded.
  func providerName(_ reference: String?) -> String {
    providerStatus(reference)?.name ?? reference ?? "Assistant"
  }

  /// Who answered, with a note when the model ran on this Mac.
  func providerCaption(_ reference: String?) -> String {
    let name = providerName(reference)
    return providerStatus(reference)?.isLocal == true ? "\(name) · on this Mac" : name
  }

  /// Moves a provider to the front of the preferred order, so it answers next.
  func preferProvider(_ id: String) {
    var order = config.assistant.order
    order.removeAll { $0 == id }
    order.insert(id, at: 0)
    config.assistant.order = order
  }

  /// Replaces an earlier question in this conversation and asks the edited version,
  /// clearing the turns that followed it.
  public func askEdited(_ question: String, replacing messageID: Message.ID) async {
    let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard canSwitchConversation, !trimmed.isEmpty else { return }
    if let index = messages.firstIndex(where: { $0.id == messageID && $0.role == .person }) {
      messages.removeSubrange(index...)
      keepConversation()
    }
    await ask(trimmed)
  }
}
