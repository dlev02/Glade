import GladeKit

/// Who started a clean, as a short name: "You", "Claude", "Scheduled".
extension Initiator {
  /// - Parameter providerName: Turns an AI’s identifier into the name people know.
  func name(providerName: (String) -> String) -> String {
    switch self {
    case .user: "You"
    case .commandLine: "Command line"
    case .assistant(let provider): providerName(provider)
    case .automation: "Scheduled"
    }
  }
}
