import Foundation

/// Whose a data folder in the home folder is, for the whole-disk view: the installed app
/// it evidently belongs to, or that none does. Judged from names and the identifiers
/// apps declare, as `AppData` matches them; nothing is opened.
public enum FolderOwner {
  /// Precomputed normalised lookup tables built once per `InstalledApps` index so
  /// describing many folders avoids repeated sorting and string normalisation.
  public struct Lookup: Sendable {
    private var ownerByID: [String: (order: Int, app: InstalledApp)]
    private var ownerByMainID: [String: (order: Int, app: InstalledApp)]
    private var ownerByName: [String: (order: Int, app: InstalledApp)]
    private var thirdPartyByVendor: [String: InstalledApp]
    private var thirdPartyByMaker: [String: InstalledApp]
    private var thirdPartyCompactNames: [(compact: String, app: InstalledApp)]

    public init(apps: [InstalledApp]) {
      // Apps in the usual places first, so a copy in Downloads doesn’t take the credit.
      let ordered = apps.sorted { $0.isStandardLocation && !$1.isStandardLocation }
      var byID: [String: (order: Int, app: InstalledApp)] = [:]
      var byMainID: [String: (order: Int, app: InstalledApp)] = [:]
      var byName: [String: (order: Int, app: InstalledApp)] = [:]
      for (order, app) in ordered.enumerated() {
        let main = app.bundleID.lowercased()
        if !main.isEmpty, byMainID[main] == nil {
          byMainID[main] = (order, app)
        }
        for declared in app.identifiers {
          let normalised = AppData.normalised(declared)
          if byID[normalised] == nil { byID[normalised] = (order, app) }
        }
        let lowerName = app.name.lowercased()
        if byName[lowerName] == nil { byName[lowerName] = (order, app) }
        let file = ((app.path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        if byName[file] == nil { byName[file] = (order, app) }
      }
      ownerByID = byID
      ownerByMainID = byMainID
      ownerByName = byName

      // Apps named after their developer ("Adobe Photoshop") first, so they’re the ones named.
      let thirdPartyPrepared: [(app: InstalledApp, vendor: String?, maker: String?, compact: String, namedAfterMaker: Bool)] = apps
        .filter { !$0.path.hasPrefix("/System/") && !$0.bundleID.lowercased().hasPrefix("com.apple.") }
        .map { app in
          let vendor = InstalledApps.vendor(of: app.bundleID)
          let maker = vendor?.split(separator: ".").last.map(String.init)
          let compact = InstalledApps.compact(app.name)
          let namedAfterMaker = maker.map { compact.hasPrefix($0) } ?? false
          return (app, vendor, maker, compact, namedAfterMaker)
        }
        .sorted { $0.namedAfterMaker && !$1.namedAfterMaker }

      var byVendor: [String: InstalledApp] = [:]
      var byMaker: [String: InstalledApp] = [:]
      var compactNames: [(compact: String, app: InstalledApp)] = []
      for item in thirdPartyPrepared {
        if let vendor = item.vendor, byVendor[vendor] == nil { byVendor[vendor] = item.app }
        if let maker = item.maker, byMaker[maker] == nil { byMaker[maker] = item.app }
        if item.compact.count >= 5 { compactNames.append((item.compact, item.app)) }
      }
      thirdPartyByVendor = byVendor
      thirdPartyByMaker = byMaker
      thirdPartyCompactNames = compactNames
    }

    /// The installed app a folder is named after, by identifier or by name.
    func owner(name: String, in folder: String) -> InstalledApp? {
      let id = AppData.identifier(fromFolder: name, in: folder).id
      var best: (order: Int, app: InstalledApp)?
      if let id {
        if let match = ownerByID[id] { best = match }
        var index = id.startIndex
        while let dot = id[index...].firstIndex(of: ".") {
          let prefix = String(id[..<dot])
          if let match = ownerByMainID[prefix], best == nil || match.order < best!.order {
            best = match
          }
          index = id.index(after: dot)
        }
      }
      if AppData.namedLocations.contains(folder) {
        let lowered = name.lowercased()
        if let match = ownerByName[lowered], best == nil || match.order < best!.order {
          best = match
        }
      }
      return best?.app
    }

    /// A sentence for a folder directly inside one of the places apps keep data
    /// (`~/Library/Application Support/Dreamtime`), or `nil` for any other path.
    public func describe(_ rawPath: String, home rawHome: String = NSHomeDirectory(), apps: InstalledApps) -> String? {
      let path = Protection.clean(rawPath), home = Protection.clean(rawHome)
      let parent = (path as NSString).deletingLastPathComponent
      guard let location = AppData.locations.first(where: { parent == "\(home)/\($0.folder)" }) else { return nil }
      let name = (path as NSString).lastPathComponent
      if let app = owner(name: name, in: location.folder) { return "Used by \(app.name)" }
      let id = AppData.identifier(fromFolder: name, in: location.folder).id
      if let id {
        // macOS’s own components, and SDKs many apps share, belong to no one app.
        if id.hasPrefix("com.apple.") || id.hasPrefix("group.com.apple.") { return "Part of macOS" }
        if AppLeftoverScanner.isNeverReported(id) { return "Shared by several apps" }
        if let vendor = InstalledApps.vendor(of: id), let sibling = thirdPartyByVendor[vendor] {
          return "From the maker of \(sibling.name)"
        }
        if apps.claim(on: id) != nil { return "Something still installed may use this" }
        return "No installed app uses this"
      }
      // A plain name: the developer’s ("Adobe"), or close to an app’s ("Claude-3p").
      let compact = InstalledApps.compact(name)
      if compact.count >= 4, let app = thirdPartyByMaker[compact] {
        return "From the maker of \(app.name)"
      }
      if compact.count >= 5,
         let match = thirdPartyCompactNames.first(where: { $0.compact.hasPrefix(compact) || compact.hasPrefix($0.compact) }) {
        return "Probably \(match.app.name)’s"
      }
      if apps.tools.contains(name.lowercased()) || apps.tools.contains(compact) { return "Something still installed may use this" }
      return "No installed app uses this"
    }
  }

  /// A sentence for a folder directly inside one of the places apps keep data
  /// (`~/Library/Application Support/Dreamtime`), or `nil` for any other path.
  public static func describe(_ rawPath: String, home rawHome: String = NSHomeDirectory(), apps: InstalledApps) -> String? {
    apps.folderOwnerLookup.describe(rawPath, home: rawHome, apps: apps)
  }

  /// The installed app a folder is named after, by identifier or by name.
  static func owner(name: String, in folder: String, apps: [InstalledApp]) -> InstalledApp? {
    Lookup(apps: apps).owner(name: name, in: folder)
  }
}
