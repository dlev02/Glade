import Foundation

/// Reading what the launch folders and macOS’s own tools say. Each of these takes text
/// or data and touches nothing on disk.
extension PersistenceAudit {
  /// One launch agent or daemon, from its property list.
  static func parseLaunchItem(_ data: Data, path: String, source: Source) -> Item? {
    let fallback = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
      return Item(
        id: "\(source.rawValue):\(path)", source: source, name: fallback, path: path, risk: .review,
        reasons: ["Its settings file is damaged, so macOS can’t start it."]
      )
    }
    let list = (plist["ProgramArguments"] as? [Any])?.compactMap { $0 as? String } ?? []
    let program = (plist["Program"] as? String) ?? list.first
    // `Program` names the program by itself; otherwise it is the first argument.
    let arguments = plist["Program"] == nil ? Array(list.dropFirst()) : (list.first == program ? Array(list.dropFirst()) : list)
    let disabled = plist["Disabled"] as? Bool
    return Item(
      id: "\(source.rawValue):\(path)", source: source, name: (plist["Label"] as? String) ?? fallback, path: path,
      executable: program.map { ($0 as NSString).expandingTildeInPath }, arguments: arguments,
      enabled: disabled.map { !$0 }
    )
  }

  /// One entry in macOS’s list of login and background items.
  struct BackgroundItem: Sendable, Equatable {
    var uid: Int?
    var uuid: String?
    var name: String
    var developer: String?
    var type: String
    var enabled: Bool?
    var identifier: String?
    /// The file that sets it up: a property list, or an app.
    var path: String?
    var executable: String?

    var key: String { uuid ?? identifier ?? name }

    var source: Source {
      let lower = type.lowercased()
      if lower.contains("daemon") { return .launchDaemon }
      if lower.contains("agent") { return .launchAgent }
      return .loginItem
    }
  }

  /// `sfltool dumpbtm`: records per user, each a block of "Key: value" lines under "#1:".
  /// Other people’s records are left out, and so are the entries that only group a
  /// developer’s items.
  static func parseBackgroundItems(_ text: String, user: Int = Int(getuid())) -> [BackgroundItem] {
    var items: [BackgroundItem] = []
    var uid: Int?
    var fields: [String: String]?

    func finish() {
      defer { fields = nil }
      guard let fields, let type = fields["type"], !type.lowercased().hasPrefix("developer") else { return }
      // System-wide records carry no user, or one below zero.
      if let uid, uid > 0, uid != user { return }
      let name = fields["name"] ?? fields["identifier"] ?? ""
      guard !name.isEmpty, name != "(null)" else { return }
      let disposition = fields["disposition"]?.lowercased()
      let url = fields["url"].flatMap { $0 == "(null)" ? nil : URL(string: $0) }
      items.append(BackgroundItem(
        uid: uid, uuid: fields["uuid"], name: name, developer: present(fields["developer name"]), type: type,
        enabled: disposition.map { $0.contains("enabled") && !$0.contains("disabled") },
        identifier: fields["identifier"], path: url?.isFileURL == true ? url?.path : nil,
        executable: present(fields["executable path"])
      ))
    }

    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("Records for UID") {
        finish()
        uid = line.dropFirst("Records for UID".count).split(separator: ":").first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        continue
      }
      guard let colon = line.firstIndex(of: ":") else { continue }
      let key = line[..<colon].trimmingCharacters(in: .whitespaces)
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      if key.hasPrefix("#") {
        // "#3:" starts an item; "#1: 16.com.example" is one of its embedded identifiers.
        if value.isEmpty {
          finish()
          fields = [:]
        }
        continue
      }
      if fields != nil, !value.isEmpty, fields?[key.lowercased()] == nil { fields?[key.lowercased()] = value }
    }
    finish()
    return items
  }

  private static func present(_ value: String?) -> String? {
    guard let value, !value.isEmpty, value != "(null)" else { return nil }
    return value
  }

  /// `systemextensionsctl list`: tab-separated rows of enabled, active, team, "bundle
  /// (version)", name and "[state]". Extensions waiting to be removed are left out.
  static func parseSystemExtensions(_ text: String) -> [Item] {
    var items: [Item] = []
    for line in text.split(separator: "\n") {
      let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
      guard columns.count >= 6, columns[2] != "teamID", columns[5].hasPrefix("[") else { continue }
      let state = columns[5].lowercased()
      guard !state.contains("uninstall") else { continue }
      let bundle = columns[3].split(separator: " ").first.map(String.init) ?? columns[3]
      guard !bundle.isEmpty, !items.contains(where: { $0.id == "systemExtension:\(bundle)" }) else { continue }
      items.append(Item(
        id: "systemExtension:\(bundle)", source: .systemExtension, name: columns[4].isEmpty ? bundle : columns[4],
        developer: columns[2].isEmpty ? nil : "Team \(columns[2])", enabled: state.contains("activated enabled"),
        settings: .loginItems
      ))
    }
    return items
  }

  /// `profiles list`: one "profileIdentifier: …" line per configuration profile. The
  /// account name in front of each is dropped.
  static func parseProfiles(_ text: String) -> [Item] {
    var items: [Item] = []
    for line in text.split(separator: "\n") {
      guard let range = line.range(of: "profileIdentifier:") else { continue }
      let identifier = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
      guard !identifier.isEmpty, !items.contains(where: { $0.name == identifier }) else { continue }
      // Screen Time and Apple’s own settings arrive as profiles too.
      let apple = identifier.hasPrefix("com.apple.")
      items.append(Item(
        id: "profile:\(identifier)", source: .profile, name: identifier, risk: apple ? .clean : .review,
        reasons: apple ? [] : ["A profile can change settings such as your browser’s home page or where your traffic goes. Check you recognise it."],
        settings: .profiles
      ))
    }
    return items
  }
}
