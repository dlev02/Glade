import SwiftUI

/// The last few minutes of one reading as a soft area under a smooth line, from 0 to
/// 100, with the newest reading at the right edge. Drawn directly in a `Canvas` rather
/// than Swift Charts so updating 180 points every couple of seconds costs a fraction of
/// a millisecond and keeps Glade’s own CPU use near zero.
struct HistoryChart: View {
  /// One reading, 0–100.
  struct Point: Identifiable, Equatable {
    var date: Date
    var value: Double
    var id: Date { date }
  }

  var points: [Point]
  var color: Color

  var body: some View {
    Canvas(rendersAsynchronously: true) { context, size in
      guard size.width > 1, size.height > 1, points.count >= 2 else { return }
      let firstTime = points.first!.date.timeIntervalSinceReferenceDate
      let lastTime = points.last!.date.timeIntervalSinceReferenceDate
      let span = max(lastTime - firstTime, 1.0)
      let insetY: CGFloat = 1.5
      let usableHeight = max(1, size.height - insetY * 2)

      var coords: [CGPoint] = []
      coords.reserveCapacity(points.count)
      for point in points {
        let xFraction = (point.date.timeIntervalSinceReferenceDate - firstTime) / span
        let yFraction = min(max(point.value / 100.0, 0), 1)
        let x = CGFloat(xFraction) * size.width
        let y = insetY + (1 - CGFloat(yFraction)) * usableHeight
        coords.append(CGPoint(x: x, y: y))
      }

      var line = Path()
      line.move(to: coords[0])
      if coords.count == 2 {
        line.addLine(to: coords[1])
      } else {
        // Smooth monotone-clamped horizontal Hermite curve: no overshoot above 100% or below 0%.
        for i in 0..<(coords.count - 1) {
          let p0 = coords[i]
          let p1 = coords[i + 1]
          let midX = (p0.x + p1.x) * 0.5
          line.addCurve(
            to: p1,
            control1: CGPoint(x: midX, y: p0.y),
            control2: CGPoint(x: midX, y: p1.y)
          )
        }
      }

      var area = line
      area.addLine(to: CGPoint(x: coords.last!.x, y: size.height))
      area.addLine(to: CGPoint(x: coords.first!.x, y: size.height))
      area.closeSubpath()

      context.fill(
        area,
        with: .linearGradient(
          Gradient(colors: [color.opacity(0.26), color.opacity(0.02)]),
          startPoint: .zero,
          endPoint: CGPoint(x: 0, y: size.height)
        )
      )
      context.stroke(
        line,
        with: .color(color),
        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
      )
    }
    .transaction { $0.animation = nil }
    .accessibilityHidden(true)
  }
}
