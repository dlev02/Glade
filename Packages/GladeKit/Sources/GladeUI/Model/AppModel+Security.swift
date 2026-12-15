import AppKit
import GladeKit

/// The Security section: macOS’s protections, what starts by itself, which apps hold a
/// privacy permission, and a malware check the person starts. Everything here reads;
/// the only things it does are open a System Settings pane and show a file in Finder.
extension AppModel {
  /// The section came on screen: read what is cheap to read, unless it was just read.
  func securityAppeared() {
    guard isLive, !securityFrozen else { return }
    if let read = security.posture?.read, Date().timeIntervalSince(read) < 60 { return }
    Task { await refreshSecurity() }
  }

  /// Reads the protections, startup items and permissions again. Quick, and asks for nothing.
  public func refreshSecurity() async {
    guard isLive, !securityFrozen, !security.isRefreshing else { return }
    security.isRefreshing = true
    defer { security.isRefreshing = false }
    let config = config
    async let posture = SecurityPosture.current()
    async let persistence = PersistenceAudit.run(config: config)
    async let permissions = Task.detached(priority: .userInitiated) {
      AppPermissionsAudit.current(protection: Protection(config: config))
    }.value
    async let scanners = Task.detached(priority: .utility) { LocalScanner.detect() }.value
    let read = await (posture, persistence, permissions, scanners)
    security.posture = read.0
    // A list the person typed a password for isn’t thrown away by a routine refresh.
    if security.persistence?.loginItemsRead != true { security.persistence = read.1 }
    security.permissions = read.2
    security.scanners = read.3
  }

  /// Starts the malware check. It takes half a minute, so it runs behind the window.
  /// - Parameter loginItems: Also read macOS’s list of login items, which makes macOS
  ///   ask for an administrator’s password. Only ever set by the person pressing a button.
  public func startSecurityScan(deep: Bool, loginItems: Bool) {
    guard isLive, !securityFrozen, !security.isScanning else { return }
    security.isScanning = true
    let config = config
    Task {
      let report = await MalwareScanner.run(options: .init(deep: deep, askForLoginItems: loginItems), config: config)
      security.report = report
      if report.persistence.loginItemsRead || security.persistence?.loginItemsRead != true {
        security.persistence = report.persistence
      }
      security.scanners = report.scanners
      security.isScanning = false
    }
  }

  /// Opens one of the System Settings panes the section links to, and nothing else.
  @discardableResult
  public func openSecuritySettings(_ link: String) -> Bool {
    guard let pane = SettingsPane(url: link), let url = URL(string: pane.url) else {
      Log.warning(.security, "Refused to open a link that isn’t one of the section’s System Settings panes")
      return false
    }
    if isDemo { return true }
    return NSWorkspace.shared.open(url)
  }

  /// Shows a file the section named in Finder. Anything it didn’t name, or that sits in
  /// a protected area, is refused.
  @discardableResult
  public func revealSecurityPath(_ path: String) -> Bool {
    guard security.paths.contains(path), Protection(config: config).canScan(path) else { return false }
    if isDemo { return true }
    guard FileManager.default.fileExists(atPath: path) else { return false }
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    return true
  }

  /// Shows fixed readings, for snapshots and sample data. Real ones stop.
  func loadSecuritySample(_ sample: SecurityState) {
    securityFrozen = true
    security = sample
  }
}
