import AppKit
import GladeKit
import SwiftUI

/// Spacing, shapes and colours used everywhere, so every screen looks like it came
/// from the same hand. Layout sits on a 4-point grid.
public enum Metrics {
  public static let xs: CGFloat = 4
  public static let s: CGFloat = 8
  public static let m: CGFloat = 12
  public static let l: CGFloat = 16
}

/// How the app looks: follow the system, or always light or dark.
public enum Appearance: String, CaseIterable, Identifiable, Sendable {
  case system, light, dark

  public var id: String { rawValue }

  public var nsAppearance: NSAppearance? {
    switch self {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}

/// The accent colours on offer, plus one of the person’s own choosing.
public enum Accent: String, CaseIterable, Identifiable, Sendable {
  case glade, blue, indigo, purple, pink, orange, graphite, custom

  public var id: String { rawValue }

  /// - Parameter custom: The person’s own colour as a hex string, used for `.custom`.
  public func color(custom: String = "") -> Color {
    switch self {
    case .glade: Palette.glade
    case .blue: .blue
    case .indigo: .indigo
    case .purple: .purple
    case .pink: .pink
    case .orange: .orange
    case .graphite: Color(nsColor: .systemGray)
    case .custom: Color(hex: custom) ?? Palette.glade
    }
  }
}

public enum Palette {
  /// The app’s own green: calmer and a touch cooler than the system green.
  public static let glade = Color(light: 0x1C9A68, dark: 0x3FD897)
  /// The empty part of a bar or gauge.
  public static let track = Color.primary.opacity(0.08)

  public static let good = Color.green
  public static let warning = Color.orange
  public static let critical = Color.red

  /// The colour for a level of load from 0 to 1: calm until it matters.
  public static func load(_ fraction: Double) -> Color {
    switch fraction {
    case ..<0.7: good
    case ..<0.9: warning
    default: critical
    }
  }
}

/// Storage categories gathered into the handful of families shown in the storage bar.
/// Twenty-six colours would be noise; seven can be told apart at a glance.
public enum CategoryFamily: String, CaseIterable, Identifiable, Sendable {
  case developer, simulators, agents, models, apps, files, system

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .developer: "Developer"
    case .simulators: "Simulators"
    case .agents: "Agents"
    case .models: "AI Models"
    case .apps: "Apps"
    case .files: "Files & Media"
    case .system: "System"
    }
  }

  public var color: Color {
    switch self {
    case .developer: .blue
    case .simulators: .teal
    case .agents: .purple
    case .models: .pink
    case .apps: .orange
    case .files: .yellow
    case .system: Color(nsColor: .systemGray)
    }
  }
}

extension StorageCategory {
  public var family: CategoryFamily {
    switch self {
    case .developerCaches, .packageCaches, .buildOutputs, .projectDependencies, .xcode, .sdks, .editorExtensions: .developer
    case .simulators, .emulators: .simulators
    case .agentHistory, .agentWorktrees: .agents
    case .aiModels: .models
    case .installedApps, .appCaches, .browserCaches, .appLeftovers, .appCopies, .extensions: .apps
    case .downloads, .mediaDownloads, .largeFiles, .duplicates, .similarPhotos, .screenshots, .games, .deviceBackups: .files
    case .temporaryFiles, .logs, .trash, .documentVersions: .system
    }
  }
}

extension Recovery {
  /// What happens after removal, for a tooltip or a detail line.
  public var explanation: String {
    switch self {
    case .automatic: "The app or tool that made this rebuilds it when it’s next needed."
    case .redownload: "It downloads again when needed, which takes time and bandwidth."
    case .reinstall: "It comes back when you reinstall or rebuild."
    case .permanent: "Nothing recreates this once it’s gone."
    }
  }
}

extension Color {
  /// A colour with separate light and dark values, given as 0xRRGGBB.
  public init(light: UInt32, dark: UInt32) {
    self.init(nsColor: NSColor(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return NSColor(hex: isDark ? dark : light)
    })
  }

  /// Parses `#RRGGBB` or `RRGGBB`.
  public init?(hex: String) {
    let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
    self.init(nsColor: NSColor(hex: value))
  }

  /// This colour, darkened just enough for white text on it to be readable (4.5:1).
  /// The accent as people choose it is for marks: figures, chart lines, ticks. This is
  /// the version for fills: the sidebar selection, prominent buttons, switches.
  public var readableFill: Color {
    let source = NSColor(self)
    return Color(nsColor: NSColor(name: nil) { appearance in
      var resolved = NSColor.systemGreen
      appearance.performAsCurrentDrawingAppearance {
        resolved = source.usingColorSpace(.sRGB) ?? .systemGreen
      }
      var steps = 0
      while resolved.contrastWithWhite < 4.5, steps < 24 {
        resolved = resolved.blended(withFraction: 0.06, of: .black) ?? resolved
        steps += 1
      }
      return resolved
    })
  }
}

extension EnvironmentValues {
  /// The accent at full brightness, for figures, chart lines and ticks. Fills use
  /// `.tint`, which is the darker `readableFill`.
  @Entry public var accentMark: Color = Palette.glade
}

extension View {
  /// Applies the person’s accent: the readable fill as the tint, and the bright
  /// mark in the environment.
  public func accent(_ accent: Color) -> some View {
    tint(accent.readableFill).environment(\.accentMark, accent)
  }
}

extension NSColor {
  /// The WCAG contrast ratio between this colour and white.
  var contrastWithWhite: CGFloat {
    func linear(_ value: CGFloat) -> CGFloat {
      value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    let color = usingColorSpace(.sRGB) ?? self
    let luminance = 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
    return 1.05 / (luminance + 0.05)
  }

  convenience init(hex: UInt32) {
    self.init(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: 1
    )
  }
}

extension Font {
  /// Large figures: free space, sizes, totals. SF Pro semibold, like every other large
  /// number, with natural digit widths so "114 GB" has no gaps around its ones.
  public static func figure(_ size: CGFloat = 34) -> Font {
    .system(size: size, weight: .semibold)
  }
}
