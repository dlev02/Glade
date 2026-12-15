import Foundation
import GladeKit

/// What the Security section shows, refreshed by `AppModel.refreshSecurity()` and
/// `AppModel.startSecurityScan(deep:loginItems:)`.
public struct SecurityState {
  var revision = UUID()

  /// macOS’s own protections.
  public var posture: SecurityPosture? { didSet { revision = UUID() } }
  /// Everything set to start by itself.
  public var persistence: PersistenceAudit? { didSet { revision = UUID() } }
  public var permissions: AppPermissionsAudit? { didSet { revision = UUID() } }
  /// The last malware check the person asked for.
  public var report: MalwareScanner.Report? { didSet { revision = UUID() } }
  /// Scanners the person installed themselves.
  public var scanners: [LocalScanner] = [] { didSet { revision = UUID() } }
  public var isRefreshing = false { didSet { revision = UUID() } }
  public var isScanning = false { didSet { revision = UUID() } }

  public init() {}

  /// Every file the section names, which are the only ones it will show in Finder.
  var paths: Set<String> {
    var paths = Set<String>()
    for item in persistence?.items ?? [] {
      if let path = item.path { paths.insert(path) }
    }
    for finding in report?.findings ?? [] {
      if let path = finding.path { paths.insert(path) }
    }
    for grant in permissions?.groups.flatMap(\.grants) ?? [] {
      if let path = grant.path { paths.insert(path) }
    }
    return paths
  }
}
