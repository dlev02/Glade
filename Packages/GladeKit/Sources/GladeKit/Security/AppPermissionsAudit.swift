import AppKit
import Foundation
import SQLite3

/// Which apps hold which privacy permissions, read from the Mac-wide privacy database.
///
/// Strictly read only: the database is opened as an immutable, read-only file, so
/// nothing is written beside it and it is never locked. It needs Full Disk Access, and
/// says so quietly when it doesn’t have it. The person’s own privacy database, under
/// their home folder, is a protected area and is never opened; the permissions kept
/// there (camera, microphone, folders and automation) are managed in System Settings.
public struct AppPermissionsAudit: Codable, Sendable {
  public enum Access: String, Codable, Sendable {
    case allowed, limited

    public var title: String { self == .allowed ? "Allowed" : "Limited" }
  }

  public struct Grant: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    /// The app’s name, or its identifier when the app is no longer installed.
    public var name: String
    public var bundleID: String?
    /// The app on disk, for its icon.
    public var path: String?
    public var access: Access
    /// What the permission covers, such as "Desktop, Documents" or "Controls Finder".
    public var detail: String?
    public var modified: Date?

    public init(
      id: String, name: String, bundleID: String? = nil, path: String? = nil, access: Access = .allowed,
      detail: String? = nil, modified: Date? = nil
    ) {
      self.id = id
      self.name = name
      self.bundleID = bundleID
      self.path = path
      self.access = access
      self.detail = detail
      self.modified = modified
    }
  }

  public struct Group: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var detail: String
    public var settingsURL: String
    public var grants: [Grant]
    /// These choices live in the person’s own privacy database, which Glade never
    /// opens, so an empty list here doesn’t mean no app has the permission.
    public var keptPerUser: Bool

    public init(id: String, title: String, detail: String, settingsURL: String, grants: [Grant], keptPerUser: Bool = false) {
      self.id = id
      self.title = title
      self.detail = detail
      self.settingsURL = settingsURL
      self.grants = grants
      self.keptPerUser = keptPerUser
    }
  }

  public var read: Date
  /// The database couldn’t be read. Turning on Full Disk Access is the fix.
  public var needsFullDiskAccess: Bool
  public var groups: [Group]
  public var fullDiskAccessURL: String

  public init(read: Date, needsFullDiskAccess: Bool, groups: [Group], fullDiskAccessURL: String) {
    self.read = read
    self.needsFullDiskAccess = needsFullDiskAccess
    self.groups = groups
    self.fullDiskAccessURL = fullDiskAccessURL
  }

  /// The permission groups with nobody in them, in the order they are shown.
  public static func emptyGroups() -> [Group] { groups(from: []) { _ in nil } }

  public var grantCount: Int { groups.reduce(0) { $0 + $1.grants.count } }

  public static let systemDatabase = "/Library/Application Support/com.apple.TCC/TCC.db"

  private struct Definition {
    var pane: SettingsPane
    var title: String
    var detail: String
    var keptPerUser = false
  }

  private static let definitions: [Definition] = [
    Definition(pane: .fullDiskAccess, title: "Full Disk Access", detail: "Can read every file on this Mac, including Mail, Messages and other apps’ data."),
    Definition(pane: .screenRecording, title: "Screen Recording", detail: "Can see and record what is on your screen."),
    Definition(pane: .accessibility, title: "Accessibility", detail: "Can control this Mac: click, type and read what other apps show."),
    Definition(pane: .inputMonitoring, title: "Input Monitoring", detail: "Can see what you type and click in any app."),
    Definition(pane: .camera, title: "Camera", detail: "Can use the camera.", keptPerUser: true),
    Definition(pane: .microphone, title: "Microphone", detail: "Can listen through the microphone.", keptPerUser: true),
    Definition(pane: .filesAndFolders, title: "Files & Folders", detail: "Can open your Desktop, Documents or Downloads.", keptPerUser: true),
    Definition(pane: .automation, title: "Automation", detail: "Can control other apps.", keptPerUser: true),
  ]

  /// macOS’s names for each permission, and what Glade calls them.
  static let services: [String: (pane: SettingsPane, detail: String?)] = [
    "kTCCServiceSystemPolicyAllFiles": (.fullDiskAccess, nil),
    "kTCCServiceScreenCapture": (.screenRecording, nil),
    "kTCCServiceAccessibility": (.accessibility, nil),
    "kTCCServiceListenEvent": (.inputMonitoring, nil),
    "kTCCServiceCamera": (.camera, nil),
    "kTCCServiceMicrophone": (.microphone, nil),
    "kTCCServiceSystemPolicyDesktopFolder": (.filesAndFolders, "Desktop"),
    "kTCCServiceSystemPolicyDocumentsFolder": (.filesAndFolders, "Documents"),
    "kTCCServiceSystemPolicyDownloadsFolder": (.filesAndFolders, "Downloads"),
    "kTCCServiceAppleEvents": (.automation, nil),
  ]

  /// One row of the database’s `access` table.
  struct Row: Sendable, Equatable {
    var service: String
    var client: String
    /// 0 is a bundle identifier, 1 a path.
    var clientType: Int
    /// 0 denied, 2 allowed, 3 limited.
    var authValue: Int
    var target: String?
    var modified: Int64
  }

  /// - Parameters:
  ///   - databasePath: The Mac-wide database. Anything in a protected area is refused.
  ///   - resolve: Finds an app’s name and location from its identifier.
  public static func current(
    databasePath: String = systemDatabase, protection: Protection = Protection(),
    resolve: @Sendable (String) -> (name: String, path: String)? = installedApp, now: Date = Date()
  ) -> AppPermissionsAudit {
    let url = FullDiskAccess.settingsURL.absoluteString
    guard protection.canScan(databasePath) else {
      Log.warning(.safety, "Refused to open a privacy database in a protected area")
      return AppPermissionsAudit(read: now, needsFullDiskAccess: true, groups: [], fullDiskAccessURL: url)
    }
    guard let rows = rows(in: databasePath) else {
      return AppPermissionsAudit(read: now, needsFullDiskAccess: true, groups: [], fullDiskAccessURL: url)
    }
    return AppPermissionsAudit(read: now, needsFullDiskAccess: false, groups: groups(from: rows, resolve: resolve), fullDiskAccessURL: url)
  }

  /// Opens the database read-only and immutable, so SQLite takes no lock and writes no
  /// journal beside it, and returns every row, or `nil` when it can’t be read.
  static func rows(in path: String) -> [Row]? {
    guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
    var handle: OpaquePointer?
    let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
    guard sqlite3_open_v2("file:\(encoded)?mode=ro&immutable=1", &handle, flags, nil) == SQLITE_OK, let handle else {
      sqlite3_close(handle)
      return nil
    }
    defer { sqlite3_close(handle) }
    var statement: OpaquePointer?
    let query = "SELECT service, client, client_type, auth_value, indirect_object_identifier, last_modified FROM access"
    guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK, let statement else {
      Log.info(.security, "The privacy database couldn’t be read (\(sqlite3_errcode(handle)))")
      return nil
    }
    defer { sqlite3_finalize(statement) }
    var rows: [Row] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      guard let service = sqlite3_column_text(statement, 0), let client = sqlite3_column_text(statement, 1) else { continue }
      let target = sqlite3_column_text(statement, 4).map { String(cString: $0) }
      rows.append(Row(
        service: String(cString: service), client: String(cString: client), clientType: Int(sqlite3_column_int(statement, 2)),
        authValue: Int(sqlite3_column_int(statement, 3)), target: target == "UNUSED" ? nil : target,
        modified: sqlite3_column_int64(statement, 5)
      ))
    }
    return rows
  }

  /// The rows as groups, keeping only permissions that were granted.
  static func groups(from rows: [Row], resolve: (String) -> (name: String, path: String)?) -> [Group] {
    var grants: [SettingsPane: [String: Grant]] = [:]
    for row in rows {
      guard let service = services[row.service], let access = access(row.authValue) else { continue }
      let isPath = row.clientType == 1
      let app = isPath ? nil : resolve(row.client)
      var detail = service.detail
      if service.pane == .automation, let target = row.target {
        detail = "Controls \(resolve(target)?.name ?? target)"
      }
      var grant = grants[service.pane]?[row.client] ?? Grant(
        id: "\(service.pane.rawValue):\(row.client)",
        name: app?.name ?? (isPath ? (row.client as NSString).lastPathComponent : row.client),
        bundleID: isPath ? nil : row.client, path: app?.path ?? (isPath ? enclosingApp(row.client) ?? row.client : nil),
        access: access, detail: nil, modified: nil
      )
      if let detail {
        let parts = (grant.detail.map { $0.components(separatedBy: ", ") } ?? []) + [detail]
        grant.detail = parts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
      }
      // Limited on any part means limited overall.
      if access == .limited { grant.access = .limited }
      if row.modified > 0 {
        let date = Date(timeIntervalSince1970: TimeInterval(row.modified))
        grant.modified = max(grant.modified ?? date, date)
      }
      grants[service.pane, default: [:]][row.client] = grant
    }
    return definitions.map { definition in
      Group(
        id: definition.pane.rawValue, title: definition.title, detail: definition.detail, settingsURL: definition.pane.url,
        grants: (grants[definition.pane] ?? [:]).values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
        keptPerUser: definition.keptPerUser
      )
    }
  }

  static func access(_ value: Int) -> Access? {
    switch value {
    case 2: .allowed
    case 3: .limited
    default: nil
    }
  }

  /// The app a program sits inside, if it sits inside one.
  static func enclosingApp(_ path: String) -> String? {
    guard let range = path.range(of: ".app/") else { return path.hasSuffix(".app") ? path : nil }
    return String(path[..<range.lowerBound]) + ".app"
  }

  /// An installed app’s name and location, from its identifier.
  public static func installedApp(_ bundleID: String) -> (name: String, path: String)? {
    guard bundleID.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let info = Bundle(url: url)?.infoDictionary
    let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)
      ?? url.deletingPathExtension().lastPathComponent
    return (name, url.path)
  }
}
