import Foundation

/// Apple’s built-in malware protection, as `xprotect` reports it. Read only.
public struct XProtectStatus: Codable, Sendable, Hashable {
  /// The definitions in use, such as "5377".
  public var version: String?
  public var installed: Date?
  /// The version of the copy that ships with macOS, which can trail the one in use.
  public var bundleVersion: String?
  /// Apps are checked as they open.
  public var launchScans: Bool?
  /// The Mac is scanned in the background.
  public var backgroundScans: Bool?
  /// What XProtect’s recent log holds, once it has been read. Reading it takes several seconds.
  public var log: LogSummary?

  public struct LogSummary: Codable, Sendable, Hashable {
    public var entries: Int = 0
    public var from: Date?
    public var to: Date?
    /// Files XProtect checked as they were opened.
    public var filesChecked: Int = 0
    public var backgroundScans: Int = 0
    public var lastBackgroundScan: Date?
    public var lastUpdateCheck: Date?
    /// What the last update check said, such as "Already up to date".
    public var updateResult: String?
    /// Lines that read like a detection. Empty on a healthy Mac.
    public var detections: [Detection] = []

    public init() {}
  }

  public struct Detection: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var date: Date?
    /// The log line’s message with the home folder and anything secret scrubbed.
    public var text: String
  }

  public init(
    version: String? = nil, installed: Date? = nil, bundleVersion: String? = nil,
    launchScans: Bool? = nil, backgroundScans: Bool? = nil, log: LogSummary? = nil
  ) {
    self.version = version
    self.installed = installed
    self.bundleVersion = bundleVersion
    self.launchScans = launchScans
    self.backgroundScans = backgroundScans
    self.log = log
  }

  static let tool = "/usr/bin/xprotect"
  static let bundle = "/Library/Apple/System/Library/CoreServices/XProtect.bundle"
  /// Apple’s own rules, which an optional deep scan can use with a scanner the person installed.
  public static let rulesFile = bundle + "/Contents/Resources/XProtect.yara"

  /// - Parameter includeLog: Also read the recent log, which takes ten seconds or so.
  public static func current(includeLog: Bool = false) async -> XProtectStatus {
    async let versionOutput = output(["version"], timeout: 8)
    async let statusOutput = output(["status"], timeout: 8)
    var status = XProtectStatus()
    if let text = await versionOutput { (status.version, status.installed) = parseVersion(text) }
    if let text = await statusOutput { (status.launchScans, status.backgroundScans) = parseStatus(text) }
    status.bundleVersion = (NSDictionary(contentsOfFile: bundle + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String)
    if includeLog, let text = await output(["logs"], timeout: 45) {
      status.log = parseLog(text)
    }
    return status
  }

  private static func output(_ arguments: [String], timeout: TimeInterval) async -> String? {
    guard let result = try? await Shell.run(tool, arguments, timeout: timeout, quiet: true), result.succeeded else { return nil }
    return result.stdout
  }

  // MARK: Parsing

  /// "Version: 5377 Installed: 2026-11-21 10:10:58 +0000"
  static func parseVersion(_ text: String) -> (version: String?, installed: Date?) {
    var version: String?
    var installed: Date?
    if let range = text.range(of: #"Version:\s*([0-9][0-9A-Za-z.]*)"#, options: .regularExpression) {
      version = text[range].split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) }
    }
    if let range = text.range(of: #"Installed:\s*([0-9-]+ [0-9:]+ [+-][0-9]{4})"#, options: .regularExpression) {
      let stamp = text[range].dropFirst("Installed:".count).trimmingCharacters(in: .whitespaces)
      installed = date(stamp, format: "yyyy-MM-dd HH:mm:ss Z")
    }
    return (version, installed)
  }

  /// "XProtect launch scans: enabled" and "XProtect background scans: enabled".
  static func parseStatus(_ text: String) -> (launch: Bool?, background: Bool?) {
    func value(_ name: String) -> Bool? {
      for line in text.split(separator: "\n") where line.lowercased().contains(name) {
        let state = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        if state.hasPrefix("enabled") { return true }
        if state.hasPrefix("disabled") { return false }
      }
      return nil
    }
    return (value("launch scans"), value("background scans"))
  }

  /// Words that only appear when XProtect found or removed something.
  private static let detectionPhrases = [
    "threatdetected", "malware detected", "detected malware", "malware found", "remediated",
    "remediation succeeded", "quarantined", "matched rule", "yara match",
  ]
  private static let reassuringPhrases = ["nothreatdetected", "no threat", "0 threats"]

  static func parseLog(_ text: String) -> LogSummary {
    var summary = LogSummary()
    var first: Substring?
    var last: Substring?
    var lastScan: Substring?
    var lastUpdate: Substring?
    for line in text.split(separator: "\n") {
      // Entries start with a date; the header and wrapped lines don’t.
      guard line.count > 30, line.first?.isNumber == true else { continue }
      summary.entries += 1
      if first == nil { first = line }
      last = line
      if line.contains("performing a direct malware and dylib scan") {
        summary.filesChecked += 1
      } else if line.contains("Queuing a scan") {
        summary.backgroundScans += 1
        lastScan = line
      } else if let range = line.range(of: "Update finished with ") {
        lastUpdate = line
        summary.updateResult = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
      } else if summary.detections.count < 20 {
        let lower = line.lowercased()
        if detectionPhrases.contains(where: lower.contains), !reassuringPhrases.contains(where: lower.contains) {
          let message = line.split(separator: " ", omittingEmptySubsequences: true).dropFirst(7).joined(separator: " ")
          summary.detections.append(Detection(
            id: "xprotect-\(summary.entries)", date: date(of: line), text: String(Redactor.scrub(message).prefix(300))
          ))
        }
      }
    }
    summary.from = first.flatMap(date(of:))
    summary.to = last.flatMap(date(of:))
    summary.lastBackgroundScan = lastScan.flatMap(date(of:))
    summary.lastUpdateCheck = lastUpdate.flatMap(date(of:))
    return summary
  }

  /// The date at the start of a log line: "2026-12-10 03:25:57.298128-0600 …".
  private static func date(of line: Substring) -> Date? {
    let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
    guard parts.count >= 2 else { return nil }
    return date("\(parts[0]) \(parts[1])", format: "yyyy-MM-dd HH:mm:ss.SSSSSSZ")
  }

  private static func date(_ text: String, format: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    return formatter.date(from: text)
  }
}
