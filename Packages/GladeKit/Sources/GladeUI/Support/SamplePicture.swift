import CoreGraphics
import Foundation
import GladeKit

/// A drawn stand-in for a picture, so sample data and screenshots never show anyone’s
/// own photos. The same scene always draws the same way; `variant` nudges it, as shots
/// of one moment differ a little.
enum SamplePicture {
  static func png(scene: String, variant: Int, screenshot: Bool, width: Int, height: Int) -> Data? {
    let width = max(16, width), height = max(16, height)
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    var random = Generator(seed: scene)
    let size = CGSize(width: width, height: height)
    if screenshot {
      drawScreenshot(in: context, size: size, random: &random)
    } else {
      drawLandscape(in: context, size: size, random: &random, variant: variant)
    }
    return context.makeImage().flatMap(PhotoThumbnail.png)
  }

  /// Numbers that depend only on the scene’s name, the same on every launch.
  private struct Generator {
    private var state: UInt64

    init(seed: String) {
      state = 0xcbf2_9ce4_8422_2325
      for byte in seed.utf8 { state = (state ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
    }

    /// From 0 up to, not including, 1.
    mutating func next() -> Double {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(state >> 11) / Double(1 << 53)
    }
  }

  private static func colour(hue: Double, saturation: Double, brightness: Double) -> CGColor {
    let h = (hue - floor(hue)) * 6, c = brightness * saturation
    let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = brightness - c
    let (r, g, b): (Double, Double, Double) = switch Int(h) {
    case 0: (c, x, 0)
    case 1: (x, c, 0)
    case 2: (0, c, x)
    case 3: (0, x, c)
    case 4: (x, 0, c)
    default: (c, 0, x)
    }
    return CGColor(red: r + m, green: g + m, blue: b + m, alpha: 1)
  }

  private static func drawLandscape(in context: CGContext, size: CGSize, random: inout Generator, variant: Int) {
    let hue = random.next(), warm = 0.06 + random.next() * 0.08
    let shift = Double(variant) * 0.035
    let sky = [
      colour(hue: hue, saturation: 0.38, brightness: 0.62 - shift * 0.6),
      colour(hue: warm, saturation: 0.45, brightness: 0.97 - shift * 0.4),
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky, locations: [0, 1]) {
      context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: 0, y: size.height * 0.3), options: [.drawsAfterEndLocation])
    }
    let sun = CGPoint(x: size.width * (0.25 + random.next() * 0.5 + shift), y: size.height * (0.5 + random.next() * 0.22))
    let radius = min(size.width, size.height) * (0.07 + random.next() * 0.05)
    context.setFillColor(colour(hue: warm, saturation: 0.25, brightness: 1))
    context.fillEllipse(in: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2))
    for layer in 0..<3 {
      let base = size.height * (0.46 - Double(layer) * 0.14), swell = size.height * (0.1 - Double(layer) * 0.02)
      let phase = random.next() * 6 + shift * 2, waves = 1.2 + random.next() * 1.6
      let path = CGMutablePath()
      path.move(to: CGPoint(x: 0, y: 0))
      var x = 0.0
      while x <= size.width + 4 {
        let t = x / size.width
        path.addLine(to: CGPoint(x: x, y: base + sin(t * waves * .pi + phase) * swell + sin(t * 7 + phase * 2) * swell * 0.18))
        x += 4
      }
      path.addLine(to: CGPoint(x: size.width, y: 0))
      path.closeSubpath()
      context.addPath(path)
      context.setFillColor(colour(hue: hue + 0.04 * Double(layer), saturation: 0.42, brightness: 0.46 - Double(layer) * 0.12))
      context.fillPath()
    }
  }

  private static func drawScreenshot(in context: CGContext, size: CGSize, random: inout Generator) {
    let dark = random.next() < 0.4
    let paper = dark ? 0.16 : 0.97, ink = dark ? 0.34 : 0.84
    let accent = colour(hue: random.next(), saturation: 0.5, brightness: dark ? 0.75 : 0.7)
    context.setFillColor(CGColor(gray: dark ? 0.1 : 0.9, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    let window = CGRect(x: size.width * 0.06, y: size.height * 0.08, width: size.width * 0.88, height: size.height * 0.84)
    context.setFillColor(CGColor(gray: paper, alpha: 1))
    context.fill(window)
    let bar = size.height * 0.07
    context.setFillColor(CGColor(gray: dark ? 0.22 : 0.92, alpha: 1))
    context.fill(CGRect(x: window.minX, y: window.maxY - bar, width: window.width, height: bar))
    let side = window.width * (0.2 + random.next() * 0.1)
    context.setFillColor(CGColor(gray: dark ? 0.19 : 0.945, alpha: 1))
    context.fill(CGRect(x: window.minX, y: window.minY, width: side, height: window.height - bar))
    let line = max(2, size.height * 0.022)
    var y = window.maxY - bar - line * 2.6
    var row = 0
    while y > window.minY + line * 2 {
      context.setFillColor(CGColor(gray: ink, alpha: 1))
      context.fill(CGRect(x: window.minX + side * 0.14, y: y, width: side * (0.4 + random.next() * 0.4), height: line))
      context.setFillColor(row == 1 ? accent : CGColor(gray: ink, alpha: 1))
      let content = window.width - side
      context.fill(CGRect(x: window.minX + side + content * 0.07, y: y, width: content * (0.3 + random.next() * 0.55), height: line))
      y -= line * 2.4
      row += 1
    }
  }
}
