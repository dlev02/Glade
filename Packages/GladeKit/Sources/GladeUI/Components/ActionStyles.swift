import SwiftUI

extension View {
  /// A secondary action in the content: a quiet grey capsule with a primary label.
  public func secondaryAction() -> some View {
    buttonStyle(QuietFillStyle()).labelStyle(.titleOnly)
  }
}

/// Padding and height for a capsule button at each control size.
private struct CapsuleMetrics {
  var horizontal: CGFloat
  var vertical: CGFloat
  var height: CGFloat

  init(_ size: ControlSize) {
    switch size {
    case .mini, .small: (horizontal, vertical, height) = (10, 2, 22)
    case .large, .extraLarge: (horizontal, vertical, height) = (16, 7, 34)
    default: (horizontal, vertical, height) = (12, 4, 28)
    }
  }
}

/// A quiet grey capsule with a primary label, for secondary actions in the content.
public struct QuietFillStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.controlSize) private var controlSize
  @State private var hovering = false

  public init() {}

  public func makeBody(configuration: Configuration) -> some View {
    let metrics = CapsuleMetrics(controlSize)
    configuration.label
      .fontWeight(.medium)
      .foregroundStyle(.primary)
      .padding(.horizontal, metrics.horizontal)
      .padding(.vertical, metrics.vertical)
      .frame(minHeight: metrics.height)
      .background(fill(pressed: configuration.isPressed), in: .capsule)
      .opacity(isEnabled ? 1 : 0.45)
      .contentShape(.capsule)
      .onHover { hovering = $0 }
      .animation(.snappy(duration: 0.12), value: configuration.isPressed)
      .animation(.snappy(duration: 0.12), value: hovering)
  }

  private func fill(pressed: Bool) -> AnyShapeStyle {
    if pressed { return AnyShapeStyle(.fill) }
    return hovering && isEnabled ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.fill.tertiary)
  }
}
