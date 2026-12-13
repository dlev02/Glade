import GladeKit
import SwiftUI

/// Sizes that follow System Settings › Appearance › Sidebar icon size.
struct SidebarMetrics {
  var font: Font
  var fontSize: CGFloat
  var icon: CGFloat
  var height: CGFloat

  static var current: SidebarMetrics {
    switch UserDefaults.standard.integer(forKey: "NSTableViewDefaultSizeMode") {
    case 1: SidebarMetrics(font: .system(size: 11), fontSize: 11, icon: 14, height: 24)
    case 3: SidebarMetrics(font: .system(size: 15), fontSize: 15, icon: 22, height: 38)
    default: SidebarMetrics(font: .system(size: 13), fontSize: 13, icon: 16, height: 30)
    }
  }
}

/// The unified sidebar: Quick Open search trigger at the top, the seven sections in
/// Glade’s chosen accent, and collapsible Assistant conversations directly beneath so
/// the app never has two sidebars side by side. Search and the sections never scroll;
/// only the conversations do, in whatever height is left above the storage meter.
struct Sidebar: View {
  @Environment(AppModel.self) private var model
  @FocusState private var focused: Bool
  var openQuickOpen: (QuickOpenScope) -> Void
  var openStorageCategory: (StorageCategory) -> Void

  @AppStorage("sidebarConversationsExpanded") private var conversationsExpanded = true

  var body: some View {
    let metrics = SidebarMetrics.current
    VStack(alignment: .leading, spacing: 0) {
      searchTrigger
        .padding(.top, 6)
        .padding(.bottom, Metrics.s)

      VStack(alignment: .leading, spacing: 2) {
        ForEach(AppModel.Section.allCases) { section in
          SidebarRow(
            section: section,
            title: section == .battery ? model.batteryTitle : section.title,
            selected: isSectionSelected(section),
            metrics: metrics
          )
        }
      }
      .focusable()
      .focused($focused)
      .focusEffectDisabled()
      .onKeyPress(.downArrow) { move(1) }
      .onKeyPress(.upArrow) { move(-1) }

      Divider()
        .padding(.vertical, Metrics.s)
        .padding(.horizontal, Metrics.xs)

      SidebarConversations(metrics: metrics) {
        openQuickOpen(.conversations)
      }
      .frame(maxHeight: .infinity, alignment: .top)

      // In the stack rather than a safe-area inset, so the conversations above stop at
      // its top edge instead of scrolling underneath it.
      StorageMeter(openCategory: openStorageCategory)
        .padding(.horizontal, -10)
        .padding(.top, Metrics.xs)
    }
    .padding(.horizontal, 10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Sections")
  }

  private var searchTrigger: some View {
    Button {
      openQuickOpen(.all)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(.secondary)
        Text("Search")
          .font(.callout)
          .foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Text("⌘K")
          .font(.caption2.weight(.medium))
          .foregroundStyle(.tertiary)
      }
      .padding(.horizontal, Metrics.s)
      .frame(height: 28)
      .background(.fill.quaternary, in: .rect(cornerRadius: 8))
      .contentShape(.rect(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .help("Quick Open (⌘K)")
    .accessibilityIdentifier("sidebar.search")
  }

  /// When viewing a saved conversation that is visible under Conversations, that chat
  /// row carries the single accent pill instead of double-highlighting Assistant.
  private func isSectionSelected(_ section: AppModel.Section) -> Bool {
    guard model.section == section else { return false }
    if section == .assistant, conversationsExpanded,
      model.savedConversations.contains(where: { $0.id == model.conversationID })
    {
      return false
    }
    return true
  }

  private func move(_ step: Int) -> KeyPress.Result {
    let all = AppModel.Section.allCases
    guard let index = all.firstIndex(of: model.section) else { return .ignored }
    let next = index + step
    guard all.indices.contains(next) else { return .handled }
    model.section = all[next]
    return .handled
  }
}

private struct SidebarRow: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accentMark) private var accentMark
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isQuickOpenOpen) private var isQuickOpenOpen
  var section: AppModel.Section
  var title: String
  var selected: Bool
  var metrics: SidebarMetrics
  @State private var hovering = false

  var body: some View {
    let key = activeState == .key
    Button {
      model.section = section
    } label: {
      HStack(spacing: Metrics.s) {
        Image(systemName: section.symbol)
          .font(.system(size: metrics.icon * 0.82))
          .foregroundStyle(selected && key ? AnyShapeStyle(.white) : AnyShapeStyle(accentMark))
          .frame(width: metrics.icon + 4)
        Text(title)
          .font(metrics.font)
          .foregroundStyle(selected && key ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Metrics.s)
      .frame(height: metrics.height)
      .background {
        RoundedRectangle(cornerRadius: 8)
          .fill(fill(selected: selected, key: key))
      }
      .contentShape(.rect(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .onHover { inside in
      guard !isQuickOpenOpen else { return }
      hovering = inside
    }
    .onChange(of: isQuickOpenOpen) { _, open in
      if open { hovering = false }
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: hovering)
    .accessibilityIdentifier("sidebar.\(section.rawValue)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func fill(selected: Bool, key: Bool) -> AnyShapeStyle {
    if selected { return key ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary) }
    return hovering && !isQuickOpenOpen ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear)
  }
}
