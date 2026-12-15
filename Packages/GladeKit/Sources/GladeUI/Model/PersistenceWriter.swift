import Foundation
import GladeKit

/// Serialises disk writes off the main actor so settings, scans, disk usage,
/// notes and conversations never block the interface or race each other.
actor PersistenceWriter {
  static let shared = PersistenceWriter()

  func saveConfig(_ config: GladeConfig) {
    ConfigStore.save(config)
  }

  func saveScan(_ scan: ScanResult) {
    ScanEngine.save(scan)
  }

  func saveUsage(_ usage: DiskUsage) {
    DiskUsageMeter.save(usage)
  }

  func saveConversation(_ conversation: SavedConversation) {
    ConversationStore.save(conversation)
  }

  func deleteConversations(_ ids: [UUID]) {
    for id in ids {
      ConversationStore.delete(id)
    }
  }

  func saveNotes(_ notes: [AssistantNote]) {
    AssistantNotes.save(notes)
  }
}
