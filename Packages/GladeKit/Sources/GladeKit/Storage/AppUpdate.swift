import Foundation

/// How an app gets its updates, and whether one is waiting, as far as this Mac can tell.
public struct AppUpdate: Codable, Sendable, Identifiable, Hashable {
  public enum Channel: String, Codable, Sendable {
    /// Homebrew installed it and can say whether a newer version exists.
    case homebrew
    /// The App Store updates it.
    case appStore
    /// It checks for updates itself (Sparkle).
    case itself
  }

  /// The app’s path, or the Homebrew name when the app can’t be found.
  public var id: String
  public var name: String
  public var bundlePath: String?
  public var channel: Channel
  public var installed: String?
  /// The newer version, when Homebrew reported one.
  public var latest: String?
  /// Homebrew’s name for it, for `brew upgrade --cask`.
  public var cask: String?

  public init(
    id: String, name: String, bundlePath: String? = nil, channel: Channel, installed: String? = nil,
    latest: String? = nil, cask: String? = nil
  ) {
    self.id = id
    self.name = name
    self.bundlePath = bundlePath
    self.channel = channel
    self.installed = installed
    self.latest = latest
    self.cask = cask
  }
}

/// The answer to one Check for Updates.
public struct AppUpdateReport: Codable, Sendable {
  public var checked: Date
  /// Apps Homebrew says have a newer version.
  public var outdated: [AppUpdate]
  /// Apps the App Store keeps up to date.
  public var appStore: [AppUpdate]
  /// Apps that check for updates themselves.
  public var selfUpdating: [AppUpdate]
  public var hasHomebrew: Bool
  /// Why Homebrew’s answer is missing, in plain words.
  public var problem: String?

  public init(
    checked: Date = Date(), outdated: [AppUpdate] = [], appStore: [AppUpdate] = [], selfUpdating: [AppUpdate] = [],
    hasHomebrew: Bool = false, problem: String? = nil
  ) {
    self.checked = checked
    self.outdated = outdated
    self.appStore = appStore
    self.selfUpdating = selfUpdating
    self.hasHomebrew = hasHomebrew
    self.problem = problem
  }
}
