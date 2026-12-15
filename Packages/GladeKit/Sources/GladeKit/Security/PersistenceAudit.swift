import Foundation

/// Everything set to start by itself on this Mac, with who signed it and whether
/// anything about it stands out. Read only: it lists the system’s launch folders,
/// asks macOS’s own tools about extensions, profiles and login items, and checks each
/// program’s signature. It never enters a protected area, so the person’s own
/// `~/Library/LaunchAgents` is learnt about from macOS, not by looking inside.
public struct PersistenceAudit: Codable, Sendable {
  public enum Source: String, Codable, Sendable, CaseIterable {
    case launchAgent, launchDaemon, privilegedHelper, startupItem, loginItem, systemExtension, profile

    public var title: String {
      switch self {
      case .launchAgent: "Launch Agent"
      case .launchDaemon: "Launch Daemon"
      case .privilegedHelper: "Helper Tool"
      case .startupItem: "Startup Item"
      case .loginItem: "Login Item"
      case .systemExtension: "System Extension"
      case .profile: "Profile"
      }
    }
  }

  public struct Item: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var source: Source
    /// Its label, or the name macOS shows for it.
    public var name: String
    public var developer: String?
    /// The file that sets it up, for Reveal in Finder. Left out when it is in a protected area.
    public var path: String?
    /// The program it starts.
    public var executable: String?
    public var arguments: [String]
    public var signing: CodeSigning?
    /// Whether it is switched on, when macOS says.
    public var enabled: Bool?
    public var risk: PersistenceRisk
    public var reasons: [String]
    /// Where it is managed in System Settings, when it can be.
    public var settings: SettingsPane?

    public init(
      id: String, source: Source, name: String, developer: String? = nil, path: String? = nil, executable: String? = nil,
      arguments: [String] = [], signing: CodeSigning? = nil, enabled: Bool? = nil, risk: PersistenceRisk = .clean,
      reasons: [String] = [], settings: SettingsPane? = nil
    ) {
      self.id = id
      self.source = source
      self.name = name
      self.developer = developer
      self.path = path
      self.executable = executable
      self.arguments = arguments
      self.signing = signing
      self.enabled = enabled
      self.risk = risk
      self.reasons = reasons
      self.settings = settings
    }
  }

  public struct Options: Sendable {
    /// Read login and background items with `sfltool dumpbtm`. macOS asks for an
    /// administrator’s password first, so set this only when a person is there and asked
    /// for it. Running as an administrator already, they are always read.
    public var askForLoginItems = false

    public init(askForLoginItems: Bool = false) {
      self.askForLoginItems = askForLoginItems
    }
  }

  public var read: Date
  /// Most worth attention first.
  public var items: [Item]
  /// Whether macOS’s list of login and background items was read.
  public var loginItemsRead: Bool
  /// How many items were left alone because they are in a protected area.
  public var skippedProtected: Int

  public init(read: Date, items: [Item], loginItemsRead: Bool, skippedProtected: Int) {
    self.read = read
    self.items = items
    self.loginItemsRead = loginItemsRead
    self.skippedProtected = skippedProtected
  }

  public var suspicious: [Item] { items.filter { $0.risk == .suspicious } }
  public var review: [Item] { items.filter { $0.risk == .review } }

  public var sentence: String {
    let suspicious = suspicious.count, review = review.count
    if suspicious > 0 { return "\(suspicious) of \(items.count) startup items \(suspicious == 1 ? "looks" : "look") suspicious." }
    if review > 0 { return "\(review) of \(items.count) startup items \(review == 1 ? "is" : "are") worth a look." }
    return items.isEmpty ? "Nothing is set to start by itself." : "Nothing stands out in \(items.count) startup items."
  }

  /// The folders that hold items for every user of this Mac.
  static let systemFolders: [(path: String, source: Source)] = [
    ("/Library/LaunchAgents", .launchAgent),
    ("/Library/LaunchDaemons", .launchDaemon),
    ("/Library/PrivilegedHelperTools", .privilegedHelper),
    ("/Library/StartupItems", .startupItem),
  ]

  public static func run(
    options: Options = Options(), config: GladeConfig = ConfigStore.load(), now: Date = Date(),
    protection: Protection? = nil
  ) async -> PersistenceAudit {
    let protection = protection ?? Protection(config: config)
    var skipped = 0
    var items: [Item] = []
    for folder in systemFolders {
      let found = await entries(in: folder.path, source: folder.source, protection: protection)
      items += found.items
      skipped += found.skipped
    }

    // A helper tool that a launch daemon starts is the same thing listed twice.
    let started = Set(items.filter { $0.source != .privilegedHelper }.compactMap(\.executable))
    items.removeAll { $0.source == .privilegedHelper && started.contains($0.executable ?? "") }

    async let extensionsOutput = output("/usr/bin/systemextensionsctl", ["list"], timeout: 10)
    async let profilesOutput = output("/usr/bin/profiles", ["list"], timeout: 10)
    items += parseSystemExtensions(await extensionsOutput ?? "")
    items += parseProfiles(await profilesOutput ?? "")

    var loginItemsRead = false
    if options.askForLoginItems || geteuid() == 0 {
      // A person may be typing a password, so this one waits longer.
      if let text = await output("/usr/bin/sfltool", ["dumpbtm"], timeout: 120) {
        loginItemsRead = true
        let merged = await merge(parseBackgroundItems(text), into: items, protection: protection)
        items = merged.items
        skipped += merged.skipped
      } else {
        Log.info(.security, "macOS didn’t hand over its login items list")
      }
    }

    items.sort { ($0.risk, $1.name.lowercased()) > ($1.risk, $0.name.lowercased()) }
    let audit = PersistenceAudit(read: now, items: items, loginItemsRead: loginItemsRead, skippedProtected: skipped)
    Log.info(.security, "Startup audit: \(items.count) items, \(audit.suspicious.count) suspicious, \(audit.review.count) to review, \(skipped) protected")
    return audit
  }

  private static func output(_ tool: String, _ arguments: [String], timeout: TimeInterval) async -> String? {
    guard let result = try? await Shell.run(tool, arguments, timeout: timeout, quiet: true), result.succeeded else { return nil }
    return result.stdout
  }

  // MARK: Folders

  /// The items one launch folder holds. Names the safety policy protects are passed
  /// over without being opened.
  static func entries(in folder: String, source: Source, protection: Protection) async -> (items: [Item], skipped: Int) {
    guard SecurityPath.local(folder, by: protection) != nil, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return ([], 0) }
    var skipped = 0
    var drafts: [Item] = []
    for name in names.sorted() where !name.hasPrefix(".") {
      let path = folder + "/" + name
      guard SecurityPath.local(path, by: protection) != nil else {
        skipped += 1
        continue
      }
      switch source {
      case .launchAgent, .launchDaemon:
        guard name.hasSuffix(".plist") else { continue }
        guard let data = try? SafeRead.data(path, limit: 4 * 1024 * 1024) else {
          drafts.append(Item(
            id: "\(source.rawValue):\(path)", source: source, name: String(name.dropLast(6)), path: path, risk: .review,
            reasons: ["Glade couldn’t read this startup item."]
          ))
          continue
        }
        if let item = parseLaunchItem(data, path: path, source: source) { drafts.append(item) }
      case .privilegedHelper:
        drafts.append(Item(id: "\(source.rawValue):\(path)", source: source, name: name, path: path, executable: path))
      default:
        drafts.append(Item(
          id: "\(source.rawValue):\(path)", source: source, name: name, path: path, risk: .review,
          reasons: ["Startup items are an old way to start software that macOS no longer uses."]
        ))
      }
    }
    let items = await forEachConcurrently(drafts, limit: 6) { inspect($0, protection: protection) }
    return (items, skipped)
  }

  /// Checks the program an item starts and judges it. A program in a protected area is
  /// left unchecked and says so.
  static func inspect(_ draft: Item, protection: Protection) -> Item {
    var item = draft
    // An item that already has its verdict (unreadable, a startup item) keeps it.
    guard item.reasons.isEmpty else { return item }
    var compiled = true
    if let target = target(of: item) {
      if !SecurityPath.allowed(target, by: protection) {
        item.reasons.append("Glade skipped a protected or linked program.")
      } else if !FileManager.default.fileExists(atPath: target) {
        item.signing = .missingBinary
      } else if SecurityPath.local(target, by: protection) == nil || !FileManager.default.isReadableFile(atPath: target) {
        item.risk = .review
        item.reasons.append("Glade couldn’t read this program locally to check who made it.")
      } else {
        let signing = CodeSigning.check(target)
        item.signing = signing
        if case .developerSigned(_, let authority) = signing, item.developer == nil {
          item.developer = CodeSigning.developerName(authority)
        }
        if signing == .unsigned { compiled = CodeSigning.isCompiledProgram(target) }
      }
    }
    let assessment = PersistenceRisk.assess(
      name: item.name, executable: item.executable, arguments: item.arguments, signing: item.signing, compiled: compiled
    )
    item.risk = max(item.risk, assessment.risk)
    item.reasons += assessment.reasons
    // Judged as written; kept with anything secret scrubbed, since arguments can hold tokens.
    item.arguments = item.arguments.map(Redactor.scrub)
    return item
  }

  /// The file whose signature matters: the program, or the script handed to an interpreter.
  static func target(of item: Item) -> String? {
    guard let executable = item.executable, executable.hasPrefix("/") else { return nil }
    let name = (executable as NSString).lastPathComponent.lowercased()
    guard PersistenceRisk.interpreters.contains(name), !item.arguments.contains("-c"), !item.arguments.contains("-e") else {
      return executable
    }
    return item.arguments.first { $0.hasPrefix("/") && $0 != executable } ?? executable
  }

  // MARK: Login items

  /// Adds what macOS lists to what the folders held. An item both know about is kept
  /// once, with macOS’s word on whether it is switched on.
  static func merge(_ background: [BackgroundItem], into existing: [Item], protection: Protection) async -> (items: [Item], skipped: Int) {
    var items = existing
    var skipped = 0
    var drafts: [Item] = []
    var seen = Set<String>()
    for entry in background {
      if let path = entry.path, let index = items.firstIndex(where: { $0.path == path }) {
        items[index].enabled = entry.enabled
        if items[index].developer == nil { items[index].developer = entry.developer }
        continue
      }
      guard seen.insert(entry.key).inserted else { continue }
      // The file that sets it up is shown only where Glade may look.
      let shownPath = entry.path.flatMap { SecurityPath.allowed($0, by: protection) ? $0 : nil }
      let program = entry.executable ?? entry.path.flatMap { $0.hasSuffix(".plist") ? nil : $0 }
      if let program, !SecurityPath.allowed(program, by: protection), shownPath == nil {
        skipped += 1
        continue
      }
      drafts.append(Item(
        id: "loginItem:\(entry.key)", source: entry.source, name: entry.name, developer: entry.developer, path: shownPath,
        executable: program, enabled: entry.enabled, settings: .loginItems
      ))
    }
    items += await forEachConcurrently(drafts, limit: 6) { inspect($0, protection: protection) }
    return (items, skipped)
  }
}
