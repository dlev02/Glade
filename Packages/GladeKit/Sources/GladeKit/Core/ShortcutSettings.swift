import Foundation

/// One key with its modifiers, such as ⌥⌘G.
public struct HotkeySpec: Codable, Sendable, Equatable, Hashable {
  /// The key as the keyboard labels it: a letter, a digit or F1 to F12.
  public var key: String
  public var command: Bool
  public var option: Bool
  public var control: Bool
  public var shift: Bool

  public init(key: String, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) {
    self.key = key.uppercased()
    self.command = command
    self.option = option
    self.control = control
    self.shift = shift
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    key = try c.decode(String.self, forKey: .key).uppercased()
    command = try c.decodeIfPresent(Bool.self, forKey: .command) ?? false
    option = try c.decodeIfPresent(Bool.self, forKey: .option) ?? false
    control = try c.decodeIfPresent(Bool.self, forKey: .control) ?? false
    shift = try c.decodeIfPresent(Bool.self, forKey: .shift) ?? false
  }

  /// As macOS writes it: ⌃⌥⇧⌘ then the key.
  public var display: String {
    (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + key
  }

  /// The key’s position on the keyboard, which is what macOS registers a shortcut by.
  public var keyCode: UInt32? { Self.keyCodes[key] }

  /// A key Glade knows, held with Command or Control: Option or Shift alone would take
  /// over ordinary typing.
  public var isUsable: Bool { keyCode != nil && (command || control) }

  /// Shortcuts macOS or Glade’s own menus already use, so a clash can be pointed out
  /// before it’s saved.
  public var clash: String? {
    Self.taken[display]
  }

  static let taken: [String: String] = [
    "⌘Q": "Quit", "⌘W": "Close Window", "⌘H": "Hide", "⌘M": "Minimise", "⌘,": "Settings",
    "⌘C": "Copy", "⌘V": "Paste", "⌘X": "Cut", "⌘A": "Select All", "⌘Z": "Undo", "⇧⌘Z": "Redo",
    "⌘N": "New Conversation", "⌘F": "Find", "⌘L": "Ask the Assistant",
    "⌥⌘S": "Show or Hide the Sidebar", "⌥⌘I": "Show or Hide Details",
    "⌥⌘D": "Show or Hide the Dock", "⌥⌘W": "Close All Windows", "⌥⌘H": "Hide Others",
    "⌥⌘M": "Minimise All", "⌥⌘V": "Move Here in Finder", "⌥⌘T": "Show or Hide the Toolbar",
    "⌥⌘F": "Search in many apps",
    "⌘1": "Overview", "⌘2": "Storage", "⌘3": "Performance", "⌘4": "Battery", "⌘5": "Network",
    "⌘6": "Security", "⌘7": "Assistant", "⌘8": "History",
    "⇧⌘3": "Screenshot", "⇧⌘4": "Screenshot", "⇧⌘5": "Screenshot",
    "⌃⌘F": "Full Screen", "⌃⌘Q": "Lock Screen", "⌃⌘D": "Look Up",
  ]

  /// Positions on an ANSI keyboard (Carbon’s `kVK_ANSI_…`).
  static let keyCodes: [String: UInt32] = [
    "A": 0, "S": 1, "D": 2, "F": 3, "H": 4, "G": 5, "Z": 6, "X": 7, "C": 8, "V": 9, "B": 11,
    "Q": 12, "W": 13, "E": 14, "R": 15, "Y": 16, "T": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "O": 31, "U": 32, "I": 34, "P": 35,
    "L": 37, "J": 38, "K": 40, "N": 45, "M": 46,
    "F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97, "F7": 98, "F8": 100,
    "F9": 101, "F10": 109, "F11": 103, "F12": 111,
  ]
}

/// The keys for Glade’s everyday commands, and the one that works from any app.
public struct ShortcutSettings: Codable, Sendable, Equatable {
  public var quickOpen: HotkeySpec
  public var scan: HotkeySpec
  public var deepScan: HotkeySpec
  /// Opens Glade from anywhere on the Mac. Off until the person picks one.
  public var menuBarGlobal: HotkeySpec?

  /// What Glade suggests for the key that works everywhere. ⌥⌘S is left alone: it
  /// shows and hides the sidebar.
  public static let suggestedGlobal = HotkeySpec(key: "G", command: true, option: true)

  public init() {
    quickOpen = HotkeySpec(key: "K", command: true)
    scan = HotkeySpec(key: "R", command: true)
    deepScan = HotkeySpec(key: "R", command: true, shift: true)
    menuBarGlobal = nil
  }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    // One unreadable shortcut falls back to its default; the others are kept.
    quickOpen = Self.usable((try? c.decodeIfPresent(HotkeySpec.self, forKey: .quickOpen)) ?? nil) ?? quickOpen
    scan = Self.usable((try? c.decodeIfPresent(HotkeySpec.self, forKey: .scan)) ?? nil) ?? scan
    deepScan = Self.usable((try? c.decodeIfPresent(HotkeySpec.self, forKey: .deepScan)) ?? nil) ?? deepScan
    menuBarGlobal = Self.usable((try? c.decodeIfPresent(HotkeySpec.self, forKey: .menuBarGlobal)) ?? nil)
  }

  private static func usable(_ spec: HotkeySpec?) -> HotkeySpec? {
    guard let spec, spec.isUsable else { return nil }
    return spec
  }

  /// Two of Glade’s own commands on the same keys, or one on keys macOS or another
  /// menu command uses. `nil` when nothing clashes.
  public var conflict: String? {
    let named: [(String, HotkeySpec)] = [("Quick Open", quickOpen), ("Scan", scan), ("Scan Including Duplicates", deepScan)]
      + (menuBarGlobal.map { [("Open Glade from anywhere", $0)] } ?? [])
    for (index, first) in named.enumerated() {
      for second in named[(index + 1)...] where first.1 == second.1 {
        return "\(first.0) and \(second.0) both use \(first.1.display)."
      }
    }
    for (name, spec) in named {
      if let other = spec.clash { return "\(spec.display) is already \(other); \(name) may not work." }
    }
    return nil
  }
}
