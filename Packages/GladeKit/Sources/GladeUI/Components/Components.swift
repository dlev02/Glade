import SwiftUI

/// One slice of a storage bar.
public struct BarSegment: Identifiable, Hashable, Sendable {
  public var id: String
  public var title: String
  public var bytes: Int64
  public var color: Color

  public init(id: String, title: String, bytes: Int64, color: Color) {
    self.id = id
    self.title = title
    self.bytes = bytes
    self.color = color
  }
}

/// A recent-history line, drawn as a single path so it costs almost nothing.
public struct Sparkline: View {
  var values: [Double]
  /// The value that fills the full height. `nil` scales to the largest value.
  var ceiling: Double?
  var color: Color

  public init(values: [Double], ceiling: Double? = 100, color: Color = .accentColor) {
    self.values = values
    self.ceiling = ceiling
    self.color = color
  }

  public var body: some View {
    Canvas { context, size in
      guard values.count > 1 else { return }
      let top = max(ceiling ?? values.max() ?? 1, 0.0001)
      let step = size.width / CGFloat(values.count - 1)
      var line = Path()
      for (index, value) in values.enumerated() {
        let point = CGPoint(x: CGFloat(index) * step, y: size.height - CGFloat(min(value, top) / top) * (size.height - 2) - 1)
        if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
      }
      var area = line
      area.addLine(to: CGPoint(x: size.width, y: size.height))
      area.addLine(to: CGPoint(x: 0, y: size.height))
      area.closeSubpath()
      context.fill(area, with: .linearGradient(
        Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]),
        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
      ))
      context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }
    .accessibilityHidden(true)
  }
}

/// A thin level bar with a rounded end.
public struct LevelBar: View {
  var fraction: Double
  var color: Color

  public init(fraction: Double, color: Color) {
    self.fraction = fraction
    self.color = color
  }

  public var body: some View {
    GeometryReader { proxy in
      Capsule()
        .fill(color.gradient)
        .frame(width: max(4, proxy.size.width * min(max(fraction, 0), 1)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.track, in: .capsule)
    }
    .frame(height: 6)
    .accessibilityHidden(true)
  }
}
