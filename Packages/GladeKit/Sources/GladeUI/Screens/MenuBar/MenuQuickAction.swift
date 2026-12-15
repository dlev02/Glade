import SwiftUI

/// One of the popover’s quick actions: a symbol over a short name and, when there is
/// one, a figure. A few sit side by side in one tile, which draws the background.
struct MenuQuickAction: View {
  var symbol: String
  var title: String
  var caption: String?
  var identifier: String
  var action: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: 3) {
        Image(systemName: symbol)
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(hovering ? .primary : .secondary)
          .frame(height: 18)
          .accessibilityHidden(true)
        Text(title)
          .font(.callout)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        Text(caption ?? " ")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .padding(.vertical, Metrics.s + 2)
      .padding(.horizontal, Metrics.xs)
      .frame(maxWidth: .infinity)
      .background(.fill.opacity(hovering && isEnabled ? 0.5 : 0), in: .rect(cornerRadius: 8))
      .padding(3)
      .contentShape(.rect)
      .opacity(isEnabled ? 1 : 0.45)
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(.snappy(duration: 0.12), value: hovering)
    .accessibilityIdentifier(identifier)
    .accessibilityLabel(caption.map { "\(title), \($0)" } ?? title)
  }
}
