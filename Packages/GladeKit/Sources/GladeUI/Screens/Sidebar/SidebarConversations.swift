import GladeKit
import SwiftUI

/// Compact sidebar conversations list integrated into the main sidebar so Assistant
/// never needs a second side-by-side sidebar. Shows pinned chats first, then the
/// eight most recent, with hover actions, inline rename and a "Show All" trigger.
struct SidebarConversations: View {
  private struct PendingDelete {
    var title: String
    var message: String?
    var buttonTitle: String
    var ids: [UUID]
  }

  @Environment(AppModel.self) private var model
  @Environment(\.accentMark) private var accentMark
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.drawsOffscreen) private var drawsOffscreen
  @Environment(\.isQuickOpenOpen) private var isQuickOpenOpen
  var metrics: SidebarMetrics
  var onShowAll: () -> Void

  @AppStorage("sidebarConversationsExpanded") private var isExpanded = true
  @State private var hoveredID: UUID?
  @State private var renamingID: UUID?
  @State private var newName = ""
  @State private var pendingDelete: PendingDelete?
  @FocusState private var nameFocused: Bool

  private static let visibleLimit = 8

  var body: some View {
    let all = model.savedConversations
    let visible = displayed(from: all)

    VStack(alignment: .leading, spacing: 2) {
      header(total: all.count)
      if isExpanded {
        if drawsOffscreen {
          rows(visible: visible, total: all.count)
        } else {
          // Only the conversations scroll, so the sections above never move.
          ScrollView {
            rows(visible: visible, total: all.count)
          }
          .scrollBounceBehavior(.basedOnSize)
        }
      }
    }
    .confirmationDialog(
      pendingDelete?.title ?? "",
      isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
      titleVisibility: .visible,
      presenting: pendingDelete
    ) { pending in
      Button(pending.buttonTitle, role: .destructive) {
        model.deleteConversations(pending.ids)
      }
    } message: { pending in
      if let message = pending.message {
        Text(message)
      }
    }
  }

  private func rows(visible: [SavedConversation], total: Int) -> some View {
    LazyVStack(alignment: .leading, spacing: 2) {
      if visible.isEmpty {
        Text("No conversations yet")
          .font(.caption)
          .foregroundStyle(.tertiary)
          .padding(.horizontal, Metrics.s)
          .padding(.vertical, Metrics.xs)
      } else {
        ForEach(visible) { conversation in
          row(conversation)
            .contextMenu { menu(conversation) }
        }
        if total > visible.count {
          Button {
            onShowAll()
          } label: {
            HStack(spacing: Metrics.s) {
              Text("Show all \(total)…")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.s)
            .frame(height: 24)
            .contentShape(.rect(cornerRadius: 6))
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("sidebar.conversations.showAll")
        }
      }
    }
    .padding(.bottom, Metrics.s)
  }

  private func header(total: Int) -> some View {
    HStack(spacing: Metrics.xs) {
      Button {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.16)) { isExpanded.toggle() }
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .foregroundStyle(.tertiary)
            .frame(width: 12)
          Text("Conversations")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Spacer(minLength: 0)
        }
        .frame(height: 22)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(isExpanded ? "Hide Conversations" : "Show Conversations")

      Spacer(minLength: 0)

      Button {
        model.section = .assistant
        if model.canSwitchConversation {
          model.clearConversation()
        }
      } label: {
        Image(systemName: "plus")
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(.secondary)
          .frame(width: 22, height: 22)
          .contentShape(.rect(cornerRadius: 5))
      }
      .buttonStyle(.plain)
      .disabled(!model.canSwitchConversation)
      .help("New Conversation (⌘N)")
      .accessibilityLabel("New Conversation")
      .accessibilityIdentifier("sidebar.newConversation")
    }
    .padding(.horizontal, Metrics.xs)
    .padding(.top, Metrics.s)
    .padding(.bottom, 2)
    .contextMenu {
      let unpinned = model.savedConversations.filter { !$0.pinned }
      if !unpinned.isEmpty {
        Button("Delete All Unpinned…", systemImage: "trash", role: .destructive) {
          confirmBulkDelete(
            ids: unpinned.map(\.id),
            title: unpinned.count == 1 ? "Delete 1 unpinned conversation?" : "Delete all \(unpinned.count) unpinned conversations?",
            sparesPinned: model.savedConversations.contains(where: \.pinned)
          )
        }
      }
    }
  }

  @ViewBuilder
  private func row(_ conversation: SavedConversation) -> some View {
    let selected = model.section == .assistant && model.conversationID == conversation.id
    let key = activeState == .key
    let hovering = hoveredID == conversation.id

    if renamingID == conversation.id {
      TextField("Name", text: $newName)
        .textFieldStyle(.roundedBorder)
        .font(metrics.font)
        .focused($nameFocused)
        .onSubmit { finishRenaming(conversation.id) }
        .onExitCommand { renamingID = nil }
        .onChange(of: nameFocused) { _, focused in if !focused { finishRenaming(conversation.id) } }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    } else {
      HStack(spacing: 6) {
        if conversation.unread {
          Circle()
            .fill(selected && key ? AnyShapeStyle(.white) : AnyShapeStyle(accentMark))
            .frame(width: 6, height: 6)
            .accessibilityLabel("Unread")
        }
        if conversation.pinned {
          Image(systemName: "pin.fill")
            .font(.system(size: 10))
            .foregroundStyle(selected && key ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.tertiary))
        }
        Text(conversation.title)
          .font(.system(size: max(12, metrics.fontSize - 0.5), weight: conversation.unread ? .medium : .regular))
          .foregroundStyle(selected && key ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 0)
        if hovering {
          Menu {
            menu(conversation)
          } label: {
            Image(systemName: Symbols.more)
              .font(.system(size: 11))
              .foregroundStyle(selected && key ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.secondary))
              .frame(width: 20, height: 20)
              .contentShape(.rect)
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
        }
      }
      .padding(.horizontal, Metrics.s)
      .frame(height: max(26, metrics.height - 2))
      .background {
        RoundedRectangle(cornerRadius: 8)
          .fill(fill(selected: selected, key: key, hovering: hovering))
      }
      .contentShape(.rect(cornerRadius: 8))
      .onTapGesture {
        guard model.canSwitchConversation || conversation.id == model.conversationID else { return }
        model.section = .assistant
        model.openConversation(conversation.id)
      }
      .onHover { inside in
        guard !isQuickOpenOpen else { return }
        if inside {
          hoveredID = conversation.id
        } else if hoveredID == conversation.id {
          hoveredID = nil
        }
      }
      .onChange(of: isQuickOpenOpen) { _, open in
        if open { hoveredID = nil }
      }
      .opacity(!model.canSwitchConversation && conversation.id != model.conversationID ? 0.5 : 1)
      .accessibilityAddTraits(selected ? .isSelected : [])
    }
  }

  @ViewBuilder
  private func menu(_ conversation: SavedConversation) -> some View {
    Button(
      conversation.unread ? "Mark as Read" : "Mark as Unread",
      systemImage: conversation.unread ? "envelope.open" : "envelope.badge"
    ) {
      model.setUnread(conversation.id, !conversation.unread)
    }
    Button(conversation.pinned ? "Unpin" : "Pin", systemImage: conversation.pinned ? "pin.slash" : "pin") {
      model.setPinned(conversation.id, !conversation.pinned)
    }
    Button("Rename…", systemImage: "pencil") {
      newName = conversation.name ?? conversation.title
      renamingID = conversation.id
      nameFocused = true
    }
    Divider()
    Button("Delete…", systemImage: "trash", role: .destructive) {
      pendingDelete = PendingDelete(
        title: "Delete “\(conversation.title)”?",
        message: nil,
        buttonTitle: "Delete",
        ids: [conversation.id]
      )
    }
    let below = unpinnedBelow(conversation.id)
    let others = otherUnpinned(excluding: conversation.id)
    if !below.isEmpty {
      Button("Delete Chats Below…", systemImage: "trash", role: .destructive) {
        confirmBulkDelete(
          ids: below.map(\.id),
          title: below.count == 1 ? "Delete 1 conversation below this?" : "Delete \(below.count) conversations below this?",
          sparesPinned: false
        )
      }
    }
    if !others.isEmpty {
      Button("Delete Other Chats…", systemImage: "trash", role: .destructive) {
        let sparesPinned = model.savedConversations.contains { $0.pinned && $0.id != conversation.id }
        confirmBulkDelete(
          ids: others.map(\.id),
          title: others.count == 1 ? "Delete 1 other conversation?" : "Delete \(others.count) other conversations?",
          sparesPinned: sparesPinned
        )
      }
    }
  }

  private func unpinnedBelow(_ id: UUID) -> [SavedConversation] {
    let all = model.savedConversations
    guard let index = all.firstIndex(where: { $0.id == id }) else { return [] }
    return all.dropFirst(index + 1).filter { !$0.pinned }
  }

  private func otherUnpinned(excluding id: UUID) -> [SavedConversation] {
    model.savedConversations.filter { !$0.pinned && $0.id != id }
  }

  private func confirmBulkDelete(ids: [UUID], title: String, sparesPinned: Bool) {
    let note = sparesPinned ? "Pinned conversations will be kept. This can’t be undone." : "This can’t be undone."
    pendingDelete = PendingDelete(
      title: title,
      message: note,
      buttonTitle: ids.count == 1 ? "Delete 1 Conversation" : "Delete \(ids.count) Conversations",
      ids: ids
    )
  }

  private func finishRenaming(_ id: UUID) {
    guard renamingID == id else { return }
    model.renameConversation(id, to: newName)
    renamingID = nil
  }

  /// Pinned conversations always appear first, followed by the newest unpinned ones up to the cap.
  private func displayed(from all: [SavedConversation]) -> [SavedConversation] {
    let pinned = all.filter(\.pinned)
    let recent = all.filter { !$0.pinned }
    let remaining = max(0, Self.visibleLimit - pinned.count)
    return pinned + Array(recent.prefix(remaining))
  }

  private func fill(selected: Bool, key: Bool, hovering: Bool) -> AnyShapeStyle {
    if selected { return key ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary) }
    return hovering ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear)
  }
}
