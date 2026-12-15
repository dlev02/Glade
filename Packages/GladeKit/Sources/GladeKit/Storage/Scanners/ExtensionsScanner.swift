import Foundation

/// Lists the add-ons on this Mac: app and Safari extensions (as macOS itself lists
/// them), plug-ins in the Library folders, and editor extensions. Reads names, sizes
/// and macOS’s own list only; never a browser’s profile, and never a file’s contents.
///
/// Nothing here removes anything. A plug-in the person chooses in the window becomes
/// a finding (`finding(for:)`), which `Cleaner` removes like any other.
public enum ExtensionsScanner {
  public static let pluginRuleID = "extensions.plugin"

  struct Folder: Sendable {
    /// Relative to a Library folder.
    var path: String
    var extensions: Set<String>
    var kind: ExtensionItem.Kind
  }

  static let folders: [Folder] = [
    Folder(path: "QuickLook", extensions: ["qlgenerator"], kind: .quickLook),
    Folder(path: "Spotlight", extensions: ["mdimporter"], kind: .spotlight),
    Folder(path: "Audio/Plug-Ins/Components", extensions: ["component"], kind: .audio),
    Folder(path: "Audio/Plug-Ins/VST", extensions: ["vst"], kind: .audio),
    Folder(path: "Audio/Plug-Ins/VST3", extensions: ["vst3"], kind: .audio),
    Folder(path: "Audio/Plug-Ins/HAL", extensions: ["driver", "plugin"], kind: .audio),
    Folder(path: "PreferencePanes", extensions: ["prefpane"], kind: .preferencePane),
    Folder(path: "Screen Savers", extensions: ["saver"], kind: .screenSaver),
  ]

  public static func inventory(
    config: GladeConfig = ConfigStore.load(), home: String = NSHomeDirectory(), protection: Protection? = nil,
    includeSystemList: Bool = true
  ) async -> [ExtensionItem] {
    let protection = protection ?? Protection(config: config, home: home)
    async let listed = includeSystemList ? appExtensions() : []
    async let plugins = Task.detached(priority: .utility) { libraryPlugins(home: home, protection: protection) }.value
    async let editors = Task.detached(priority: .utility) { editorExtensions(home: home, protection: protection) }.value
    let items = await listed + plugins + editors
    Log.info(.scan, "Extensions: \(items.count) listed")
    return items.sorted { ($0.kind.rawValue, $0.name.lowercased(), $0.id) < ($1.kind.rawValue, $1.name.lowercased(), $1.id) }
  }

  // MARK: App and Safari extensions

  /// What macOS lists for apps that aren’t part of the system.
  static func appExtensions() async -> [ExtensionItem] {
    guard let result = try? await Shell.run("/usr/bin/pluginkit", ["-m", "-vv"], timeout: 20, quiet: true), result.succeeded else {
      Log.warning(.scan, "Couldn’t list app extensions with pluginkit")
      return []
    }
    return parse(pluginkit: result.stdout)
  }

  /// Reads `pluginkit -m -vv`: one line naming the extension, then indented
  /// `Key = Value` lines.
  static func parse(pluginkit output: String) -> [ExtensionItem] {
    var items: [ExtensionItem] = []
    var head: String?
    var fields: [String: String] = [:]
    func finish() {
      defer {
        head = nil
        fields = [:]
      }
      guard let head, let path = fields["Path"], !isSystem(path) else { return }
      let trimmed = head.trimmingCharacters(in: .whitespaces)
      let flag = head.first
      var identifier = trimmed
      if let first = trimmed.first, "+-!=?".contains(first) {
        identifier = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
      }
      var version: String?
      if identifier.hasSuffix(")"), let open = identifier.lastIndex(of: "(") {
        version = String(identifier[identifier.index(after: open)..<identifier.index(before: identifier.endIndex)])
        identifier = String(identifier[..<open])
      }
      let sdk = fields["SDK"] ?? ""
      let name = fields["Display Name"] ?? fields["Short Name"] ?? identifier
      let parent = fields["Parent Name"]
      let detail = [purpose(sdk), parent, version.map { "Version \($0)" }].compactMap { $0 }.joined(separator: " · ")
      items.append(ExtensionItem(
        id: path, name: name, kind: sdk.hasPrefix("com.apple.Safari.") ? .safari : .app, detail: detail, path: path,
        scope: .insideApp, enabled: flag == "+" ? true : flag == "-" ? false : nil
      ))
    }
    for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
      if let equals = line.range(of: " = "), line.hasPrefix("\t") || line.hasPrefix("        ") {
        fields[line[..<equals.lowerBound].trimmingCharacters(in: .whitespaces)] =
          line[equals.upperBound...].trimmingCharacters(in: .whitespaces)
      } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
        finish()
        head = String(line)
      }
    }
    finish()
    return items
  }

  static func isSystem(_ path: String) -> Bool {
    ["/System/", "/Library/Apple/", "/usr/", "/private/", "/Library/Developer/CoreSimulator/"].contains { path.hasPrefix($0) }
      || path.contains("/Xcode.app/") || path.contains(".simruntime/")
  }

  /// What an extension is for, from the part of macOS it plugs into.
  static func purpose(_ sdk: String) -> String? {
    switch sdk {
    case "com.apple.Safari.web-extension", "com.apple.Safari.extension": "Safari Extension"
    case "com.apple.Safari.content-blocker": "Content Blocker"
    case "com.apple.share-services": "Share Menu"
    case "com.apple.widgetkit-extension": "Widget"
    case "com.apple.FinderSync": "Finder Extension"
    case "com.apple.quicklook.preview", "com.apple.quicklook.thumbnail": "Quick Look"
    case "com.apple.spotlight.import", "com.apple.spotlight.index": "Spotlight"
    case "com.apple.photo-editing": "Photos Editing"
    case "com.apple.fileprovider-nonui": "Cloud Files"
    case "com.apple.usernotifications.service", "com.apple.usernotifications.content-extension": "Notifications"
    case "com.apple.appintents-extension", "com.apple.intents-service": "Shortcuts & Siri"
    case "com.apple.screensaver": "Screen Saver"
    case "com.apple.wallpaper": "Wallpaper"
    case "com.apple.textinputmethod-services": "Keyboard"
    case "com.apple.ctk-tokens": "Smart Cards"
    default: sdk.hasPrefix("com.apple.AudioUnit") ? "Audio Unit" : nil
    }
  }

  // MARK: Plug-ins in the Library folders

  static func libraryPlugins(home: String, protection: Protection) -> [ExtensionItem] {
    var items: [ExtensionItem] = []
    for (library, scope) in [(home + "/Library", ExtensionItem.Scope.user), ("/Library", .everyone)] {
      for folder in folders {
        let directory = library + "/" + folder.path
        guard FileFacts.isDirectory(directory), protection.canScan(directory) else { continue }
        for path in DiskWalk.children(of: directory).sorted() {
          let name = (path as NSString).lastPathComponent
          guard !name.hasPrefix("."), folder.extensions.contains((name as NSString).pathExtension.lowercased()),
                protection.canScan(path) else { continue }
          let measure = DiskWalk.measure([path], protection: protection)
          items.append(ExtensionItem(
            id: path, name: (name as NSString).deletingPathExtension, kind: folder.kind,
            detail: scope == .user ? "Only for you" : "For everyone on this Mac", path: path, bytes: measure.bytes,
            scope: scope, removable: scope == .user && isRemovablePlugin(path, home: home, protection: protection)
          ))
        }
      }
    }
    return items
  }

  /// A real plug-in bundle (never a link) directly inside one of this account’s
  /// plug-in folders, that the safety rules allow removing.
  static func isRemovablePlugin(_ rawPath: String, home: String, protection: Protection) -> Bool {
    let path = Protection.clean(rawPath)
    let parent = (path as NSString).deletingLastPathComponent
    let ext = (path as NSString).pathExtension.lowercased()
    let library = Protection.clean(home) + "/Library/"
    guard folders.contains(where: { parent == library + $0.path && $0.extensions.contains(ext) }) else { return false }
    var info = stat()
    guard lstat(path, &info) == 0 else { return false }
    let type = info.st_mode & S_IFMT
    guard type == S_IFDIR || type == S_IFREG, info.st_uid == getuid() else { return false }
    return protection.verdict(forRemoving: path).isAllowed
  }

  /// The finding for a plug-in the person chose in the window, or why it can’t be one.
  /// Window-only, like a picked folder: never saved with the scan.
  public static func finding(
    for rawPath: String, home: String = NSHomeDirectory(), protection: Protection
  ) -> Result<Finding, PickedFolder.PickError> {
    let path = Protection.clean(rawPath)
    guard isRemovablePlugin(path, home: home, protection: protection) else {
      let verdict = protection.verdict(forRemoving: path)
      Log.info(.safety, "Plug-in \(Redactor.tilde(path)) refused: \(verdict.isAllowed ? "not a plug-in of this account’s" : verdict.explanation)")
      return .failure(PickedFolder.PickError(
        reason: verdict.isAllowed
          ? "Glade can only remove plug-ins in your own Library."
          : PickedFolder.reason(verdict, path: path, protection: protection)
      ))
    }
    let measure = DiskWalk.measure([path], protection: protection)
    let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    let kind = folders.first { $0.extensions.contains((path as NSString).pathExtension.lowercased()) }?.kind ?? .app
    return .success(Finding(
      id: Finding.makeID(rule: pluginRuleID, path: path), ruleID: pluginRuleID, category: .extensions, title: name,
      detail: "A plug-in you chose. It goes to the Trash, so you can put it back.",
      paths: [path], bytes: measure.bytes, fileCount: measure.files, lastUsed: measure.lastUsed,
      recovery: .reinstall, risk: .personal, method: .trash,
      evidence: ["You chose this in Apps & Extensions (\(kind.title))."], autoLevel: nil, idleDaysRequired: 0
    ))
  }

  // MARK: Editor extensions

  static func editorExtensions(home: String, protection: Protection) -> [ExtensionItem] {
    var items: [ExtensionItem] = []
    for editor in EditorExtensionScanner.editors {
      let folder = Protection.clean(Protection.expand(editor.folder, home: home))
      guard FileFacts.isDirectory(folder), protection.canScan(folder) else { continue }
      let old = Set(EditorExtensionScanner.obsolete(in: folder)?.folders ?? [])
      for path in DiskWalk.children(of: folder).sorted() {
        let name = (path as NSString).lastPathComponent
        guard !name.hasPrefix("."), FileFacts.isDirectory(path), protection.canScan(path),
              let parsed = EditorExtensionScanner.parse(name) else { continue }
        let version = parsed.version.map(String.init).joined(separator: ".")
        let measure = DiskWalk.measure([path], protection: protection)
        items.append(ExtensionItem(
          id: path, name: parsed.id, kind: .editor, detail: "\(editor.name) · \(version)", path: path,
          bytes: measure.bytes, scope: .user, isOldVersion: old.contains(name)
        ))
      }
    }
    return items
  }
}
