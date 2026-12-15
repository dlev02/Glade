import GladeKit
import SwiftUI

extension MemoryPressure {
  var title: String {
    switch self {
    case .normal: "Normal"
    case .warning: "Under pressure"
    case .critical: "Critical"
    }
  }

  /// Memory’s colour follows pressure, not how full it is: macOS keeps memory full on
  /// purpose, so a full bar is no cause for alarm.
  var color: Color {
    switch self {
    case .normal: Palette.good
    case .warning: Palette.warning
    case .critical: Palette.critical
    }
  }
}
