import Foundation

/// A malware scanner the person installed themselves, found on this Mac. Glade never
/// bundles, downloads or updates one; it only notices what is already here.
public struct LocalScanner: Codable, Sendable, Identifiable, Hashable {
  /// The command’s name: `yr`, `yara` or `clamscan`.
  public var id: String
  public var title: String
  /// Where it is installed, or `nil` when it isn’t.
  public var path: String?
  /// Whether Glade can run it with Apple’s XProtect rules for a deeper check.
  public var readsAppleRules: Bool

  public var installed: Bool { path != nil }

  public init(id: String, title: String, path: String? = nil, readsAppleRules: Bool) {
    self.id = id
    self.title = title
    self.path = path
    self.readsAppleRules = readsAppleRules
  }

  static let known: [(id: String, title: String, readsAppleRules: Bool)] = [
    ("yr", "YARA-X", true),
    ("yara", "YARA", true),
    ("clamscan", "ClamAV", false),
  ]

  /// Looks in the usual install folders (Homebrew’s included). Runs nothing.
  public static func detect() -> [LocalScanner] {
    known.map { LocalScanner(id: $0.id, title: $0.title, path: Shell.which($0.id), readsAppleRules: $0.readsAppleRules) }
  }

  /// The arguments that scan the files listed in `list` with `rules`.
  func arguments(rules: String, list: String) -> [String] {
    switch id {
    case "yr": ["scan", "--scan-list", rules, list]
    // -w: no warnings. -N: never follow a link out of what was listed.
    default: ["--scan-list", "-w", "-N", rules, list]
    }
  }
}
