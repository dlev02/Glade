import GladeKit
import SwiftUI

extension EnvironmentValues {
  /// Whether the floating Quick Open palette is open above the window; pages use this
  /// to suppress pointer hover reactions underneath the dimmed backdrop.
  @Entry var isQuickOpenOpen = false
}

/// Floating ⌘K search palette anchored at the top-centre of the window. Searches
/// sections, actions, storage findings, running apps, conversations and history.
struct QuickOpenPanel: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accentMark) private var accentMark
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var scope: QuickOpenScope
  var onSelect: (QuickOpenItem) -> Void
  var onDismiss: () -> Void

  @State private var query = ""
  @State private var selectedIndex = 0
  @State private var hoveredID: String?
  @FocusState private var isFocused: Bool

  var body: some View {
    let items = QuickOpenIndex.search(query: query, scope: scope, model: model)
    let clamped = items.isEmpty ? 0 : min(selectedIndex, items.count - 1)

    ZStack(alignment: .top) {
      Color.black.opacity(0.22)
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture { onDismiss() }

      VStack(spacing: 0) {
        HStack(spacing: Metrics.s) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.secondary)
          TextField(
            scope == .conversations ? "Search conversations…" : "Search Storage, apps, chats or actions…",
            text: $query
          )
          .textFieldStyle(.plain)
          .font(.title3)
          .focused($isFocused)
          // Reads the selection when Return is pressed: the field can keep an older
          // copy of this closure, which opened the first row whatever was highlighted.
          .onSubmit { submit() }
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
          }
          Text("Esc")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.fill.quaternary, in: .rect(cornerRadius: 4))
        }
        .padding(.horizontal, Metrics.l)
        .padding(.vertical, Metrics.m + 2)

        Divider()

        if items.isEmpty {
          VStack(spacing: Metrics.xs) {
            Text("No matches for “\(query)”")
              .foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, Metrics.xxl)
        } else {
          ScrollViewReader { proxy in
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                  if index == 0 || items[index - 1].group != item.group {
                    Text(item.group)
                      .font(.caption.weight(.semibold))
                      .foregroundStyle(.secondary)
                      .padding(.horizontal, Metrics.m)
                      .padding(.top, index == 0 ? Metrics.s : Metrics.m)
                      .padding(.bottom, 2)
                  }
                  let isSelected = index == clamped
                  let isHovered = hoveredID == item.id
                  row(item, selected: isSelected, hovered: isHovered)
                    .id(item.id)
                    .onHover { inside in
                      if inside {
                        hoveredID = item.id
                      } else if hoveredID == item.id {
                        hoveredID = nil
                      }
                    }
                    .onTapGesture { onSelect(item) }
                }
              }
              .padding(.horizontal, Metrics.s)
              .padding(.bottom, Metrics.s)
            }
            .frame(maxHeight: 380)
            .onChange(of: clamped) {
              if items.indices.contains(clamped) {
                proxy.scrollTo(items[clamped].id, anchor: .center)
              }
            }
          }
        }
      }
      .frame(maxWidth: 600)
      .contentShape(.rect(cornerRadius: Metrics.cardRadius))
      // A thick backing under the glass, so the page behind never shows through the results.
      .background(.thickMaterial, in: .rect(cornerRadius: Metrics.cardRadius))
      .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cardRadius))
      .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
      .padding(.top, 64)
      .padding(.horizontal, Metrics.xl)
      .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
    }
    .onAppear { isFocused = true }
    .onChange(of: query) {
      selectedIndex = 0
      hoveredID = nil
    }
    .onKeyPress(.downArrow) { step(1) }
    .onKeyPress(.upArrow) { step(-1) }
    .onKeyPress(.escape) {
      onDismiss()
      return .handled
    }
    .onExitCommand { onDismiss() }
    .accessibilityIdentifier("quickOpen.panel")
  }

  private func submit() {
    let items = QuickOpenIndex.search(query: query, scope: scope, model: model)
    guard !items.isEmpty else { return }
    onSelect(items[min(selectedIndex, items.count - 1)])
  }

  private func step(_ delta: Int) -> KeyPress.Result {
    let count = QuickOpenIndex.search(query: query, scope: scope, model: model).count
    guard count > 0 else { return .handled }
    selectedIndex = min(max(min(selectedIndex, count - 1) + delta, 0), count - 1)
    return .handled
  }

  private func row(_ item: QuickOpenItem, selected: Bool, hovered: Bool) -> some View {
    HStack(spacing: Metrics.m) {
      Image(systemName: item.symbol)
        .font(.system(size: 13))
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(accentMark))
        .frame(width: 20)
      VStack(alignment: .leading, spacing: 1) {
        Text(item.title)
          .font(.callout.weight(selected || hovered ? .medium : .regular))
          .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
          .lineLimit(1)
        if let subtitle = item.subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            .lineLimit(1)
        }
      }
      Spacer(minLength: Metrics.s)
      if let trailing = item.trailing {
        Text(trailing)
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(hovered ? .secondary : .tertiary))
      }
    }
    .padding(.horizontal, Metrics.m)
    .padding(.vertical, 7)
    .background(rowFill(selected: selected, hovered: hovered), in: .rect(cornerRadius: 8))
    .contentShape(.rect(cornerRadius: 8))
    .animation(reduceMotion ? nil : .snappy(duration: 0.1), value: hovered)
  }

  private func rowFill(selected: Bool, hovered: Bool) -> AnyShapeStyle {
    if selected { return AnyShapeStyle(.tint) }
    return hovered ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear)
  }
}
