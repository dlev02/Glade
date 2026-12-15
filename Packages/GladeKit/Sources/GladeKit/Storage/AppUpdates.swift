import Foundation

/// Finds out which apps have updates waiting, only when a person asks.
///
/// Glade makes no network request of its own here: it runs the person’s own Homebrew
/// (`brew outdated`), which does its usual check, and reads each app’s own files to see
/// whether the App Store or the app itself (Sparkle) keeps it up to date. Nothing runs
/// on a schedule.
public enum AppUpdates {
  static let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
  /// Keeps Homebrew quiet and stops it reporting this run to its own analytics.
  static let environment = ["HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_NO_COLOR": "1"]

  public static var brew: String? { brewPaths.first { FileManager.default.isExecutableFile(atPath: $0) } }

  /// Which apps look after their own updates, read from the apps themselves.
  public static func channels(for apps: [InstalledApp]) -> (appStore: [AppUpdate], selfUpdating: [AppUpdate]) {
    var store: [AppUpdate] = [], own: [AppUpdate] = []
    for app in apps where app.isStandardLocation && !app.path.hasPrefix("/System/") {
      var info = stat()
      if lstat(app.path + "/Contents/_MASReceipt", &info) == 0 {
        store.append(AppUpdate(id: app.path, name: app.name, bundlePath: app.path, channel: .appStore, installed: app.version))
      } else if let plist = InstalledApps.infoPlist(of: app.path), plist["SUFeedURL"] != nil || plist["SUPublicEDKey"] != nil {
        own.append(AppUpdate(id: app.path, name: app.name, bundlePath: app.path, channel: .itself, installed: app.version))
      }
    }
    let byName: (AppUpdate, AppUpdate) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    return (store.sorted(by: byName), own.sorted(by: byName))
  }

  /// Asks Homebrew which of the apps it installed have a newer version.
  public static func check(apps: [InstalledApp]) async -> AppUpdateReport {
    let channels = channels(for: apps)
    var report = AppUpdateReport(appStore: channels.appStore, selfUpdating: channels.selfUpdating)
    guard let brew else {
      Log.info(.app, "Update check: Homebrew isn’t installed")
      return report
    }
    report.hasHomebrew = true
    do {
      let result = try await Shell.run(
        brew, ["outdated", "--cask", "--greedy", "--json=v2"], environment: environment, timeout: 180
      )
      guard result.succeeded else {
        Log.warning(.app, "Update check: brew outdated ended with status \(result.status)\(result.timedOut ? " (timed out)" : "")")
        report.problem = result.timedOut ? "Homebrew took too long to answer." : "Homebrew couldn’t check for updates."
        return report
      }
      report.outdated = parse(outdated: result.stdout, apps: apps)
      Log.info(.app, "Update check: \(report.outdated.count) apps with a newer version in Homebrew")
    } catch {
      Log.warning(.app, "Update check: brew couldn’t be run: \(error)")
      report.problem = "Homebrew couldn’t be run."
    }
    return report
  }

  /// Reads `brew outdated --json=v2`.
  static func parse(outdated json: String, apps: [InstalledApp]) -> [AppUpdate] {
    // Homebrew may print notices before the JSON.
    guard let start = json.firstIndex(of: "{"),
          let object = try? JSONSerialization.jsonObject(with: Data(json[start...].utf8)) as? [String: Any],
          let casks = object["casks"] as? [[String: Any]] else { return [] }
    return casks.compactMap { cask -> AppUpdate? in
      guard let token = cask["name"] as? String, isCaskName(token) else { return nil }
      let installed = (cask["installed_versions"] as? [String])?.last ?? cask["installed_versions"] as? String
      let app = app(forCask: token, in: apps)
      return AppUpdate(
        id: app?.path ?? token, name: app?.name ?? token, bundlePath: app?.path, channel: .homebrew,
        installed: installed, latest: cask["current_version"] as? String, cask: token
      )
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  /// The installed app a Homebrew name stands for: the one Homebrew’s own folder
  /// names, or failing that the one whose name matches.
  static func app(forCask token: String, in apps: [InstalledApp]) -> InstalledApp? {
    for root in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
      for version in DiskWalk.children(of: "\(root)/\(token)") {
        for item in DiskWalk.children(of: version) where item.hasSuffix(".app") {
          let name = (item as NSString).lastPathComponent.lowercased()
          if let match = apps.first(where: { ($0.path as NSString).lastPathComponent.lowercased() == name }) { return match }
        }
      }
    }
    let compact = InstalledApps.compact(token)
    return apps.first { $0.isStandardLocation && InstalledApps.compact($0.name) == compact }
  }

  /// Homebrew names are lowercase letters, digits and a few marks; anything else is
  /// never passed to a command.
  public static func isCaskName(_ token: String) -> Bool {
    token.range(of: #"^[a-z0-9][a-z0-9@+._-]{0,80}$"#, options: .regularExpression) != nil
  }

  /// The command that updates one app, for the person to copy.
  public static func upgradeCommand(cask: String) -> String? {
    isCaskName(cask) ? "brew upgrade --cask \(cask)" : nil
  }
}
