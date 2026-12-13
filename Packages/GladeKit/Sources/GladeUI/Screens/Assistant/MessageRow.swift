import AppKit
import GladeKit
import SwiftUI

/// One turn: the person’s words in a quiet bubble on the right, the assistant’s answer
/// as plain reading text on the left, or a notice when something went wrong.
/// Answers are rendered from their Markdown; Copy copies the Markdown itself.
struct MessageRow: View {
  @State private var backupProblem: String?
  @Environment(AppModel.self) private var model
  var message: AppModel.Message
  /// This message’s advice still describes the selection, so its card can act on it.
  var isLiveAdvice: Bool
  var canEdit = true
  var onEdit: (() -> Void)? = nil
  var showWhatWasSent: () -> Void
  @State private var isHovered = false
  @FocusState private var focusedAction: Action?

  private enum Action { case copy, edit, sent }

  private var hasButtons: Bool { message.offersCleanedBackup || message.rulesFile != nil }

  var body: some View {
    switch message.role {
    case .person: person
    case .assistant: assistant
    case .problem: problem
    }
  }

  private var person: some View {
    VStack(alignment: .trailing, spacing: 5) {
      HStack {
        Spacer(minLength: Metrics.xxl * 3)
        Text(verbatim: message.text)
          .textSelection(.enabled)
          .padding(.horizontal, 14)
          .padding(.vertical, 9)
          .background(.fill.secondary, in: .rect(cornerRadius: 18))
          .contextMenu {
            Button("Copy Message", systemImage: "document.on.document", action: copy)
            if let onEdit, canEdit {
              Button("Edit Message", systemImage: "pencil", action: onEdit)
            }
          }
          .accessibilityActions {
            Button("Copy Message", action: copy)
            if let onEdit, canEdit {
              Button("Edit Message", action: onEdit)
            }
          }
      }

      HStack(spacing: Metrics.xs) {
        Text(timestamp)
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospacedDigit()
          .padding(.trailing, 2)
        MessageCopyButton(tooltip: "Copy message") { message.text }
          .focused($focusedAction, equals: .copy)
        if let onEdit {
          MessageActionButton(
            title: "Edit message",
            symbol: "pencil",
            isDisabled: !canEdit,
            action: onEdit
          )
          .focused($focusedAction, equals: .edit)
        }
      }
      .padding(.trailing, 4)
      .opacity(isHovered || focusedAction != nil ? 1 : 0)
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .onHover { hovering in
      withAnimation(.snappy(duration: 0.14)) { isHovered = hovering }
    }
  }

  private var timestamp: String {
    let calendar = Calendar.current
    if calendar.isDateInToday(message.date) {
      return message.date.formatted(date: .omitted, time: .shortened)
    }
    return message.date.formatted(.dateTime.weekday(.wide).hour().minute())
  }

  private var assistant: some View {
    VStack(alignment: .leading, spacing: Metrics.s) {
      // Every answer says which AI wrote it, quietly.
      Text(model.responderName(message.provider, model: message.model))
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityLabel("\(model.responderName(message.provider, model: message.model)) answered")
      MarkdownText(message.text, spacing: Metrics.m)
        .lineSpacing(3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu {
          Button("Copy", systemImage: "document.on.document", action: copy)
          Button("Show What Was Sent", systemImage: Symbols.whatWasSent, action: showWhatWasSent)
        }
        // VoiceOver reaches the same two actions on the answer itself.
        .accessibilityActions {
          Button("Copy", action: copy)
          Button("Show What Was Sent", action: showWhatWasSent)
        }
      if let advice = message.advice {
        AdviceCard(advice: advice, isLive: isLiveAdvice)
          .padding(.top, Metrics.xs)
      }
      if let proposal = message.proposal {
        ProposalCard(message: message.id, state: proposal)
          .padding(.top, Metrics.xs)
      }
      if let actions = message.actions {
        ActionCard(message: message.id, state: actions)
          .padding(.top, Metrics.xs)
      }
      if hasButtons {
        HStack(spacing: Metrics.m) {
          if message.offersCleanedBackup {
            Button("Save Cleaned Backup…", systemImage: "square.and.arrow.down") { saveCleanedBackup() }
              .help("Your backup without these rules, to restore in Little Snitch")
          }
          if let file = message.rulesFile {
            Button("Save New Rules…", systemImage: "plus.square.on.square") { save(file) }
          }
        }
        .padding(.top, Metrics.xs)
        if let backupProblem {
          Text(backupProblem).font(.caption).foregroundStyle(Palette.critical)
        }
      }
      if let note = message.suggestedNote {
        NoteSuggestion(message: message.id, note: note)
          .padding(.top, Metrics.xs)
      }
      actions
    }
    .onHover { hovering in
      withAnimation(.snappy(duration: 0.15)) { isHovered = hovering }
    }
  }

  /// Saves the cleaned backup next to where the person chooses; Little Snitch’s File ›
  /// Restore from Backup… takes it from there.
  private func saveCleanedBackup() {
    switch model.cleanedLittleSnitchBackup() {
    case .failure(let error):
      backupProblem = error.localizedDescription
    case .success(let cleaned):
      backupProblem = nil
      let panel = NSSavePanel()
      panel.nameFieldStringValue = cleaned.name
      panel.message = "Without \(cleaned.removed) rules. Then in Little Snitch: File › Restore from Backup…"
      guard panel.runModal() == .OK, let url = panel.url else { return }
      do {
        try cleaned.data.write(to: url, options: .atomic)
      } catch {
        backupProblem = error.localizedDescription
      }
    }
  }

  /// Saves suggested Little Snitch rules where the person chooses; opening the file
  /// imports it into Little Snitch.
  private func save(_ file: Data) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Glade suggested rules.lsrules"
    panel.canCreateDirectories = true
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try file.write(to: url, options: .atomic)
      Log.info(.app, "Saved suggested Little Snitch rules")
    } catch {
      Log.warning(.app, "Couldn’t save the suggested rules: \(error.localizedDescription)")
    }
  }

  /// Always gently visible under answers so copy and inspection are never hidden, with
  /// crisp rounded hover pills and floating labels matching native AI chat controls.
  private var actions: some View {
    HStack(spacing: Metrics.xs) {
      MessageCopyButton(tooltip: "Copy message") { message.text }
        .focused($focusedAction, equals: .copy)
      MessageActionButton(
        title: "Show what was sent",
        symbol: Symbols.whatWasSent,
        action: showWhatWasSent
      )
      .focused($focusedAction, equals: .sent)
    }
    .padding(.leading, -6)
    .padding(.top, hasButtons ? 2 : -2)
    .opacity(isHovered || focusedAction != nil ? 1 : 0.78)
  }

  private var problem: some View {
    HangingIcon {
      Image(systemName: "exclamationmark.triangle")
        .foregroundStyle(Palette.warning)
        .accessibilityLabel("Problem")
    } text: {
      Text(verbatim: message.text)
        .textSelection(.enabled)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.callout)
  }

  private func copy() {
    Copying.copy(message.text)
  }
}

/// A compact icon button under a chat message with a rounded hover pill and a crisp
/// floating label above it while hovered.
private struct MessageActionButton: View {
  var title: String
  var symbol: String
  var isDisabled = false
  var action: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(hovering && !isDisabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        .frame(width: 26, height: 26)
        .background(hovering && !isDisabled ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
        .contentShape(.rect(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .disabled(isDisabled)
    .opacity(isDisabled ? 0.4 : 1)
    .accessibilityLabel(title)
    .onHover { hovering = $0 }
    .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: hovering)
    .overlay(alignment: .top) {
      if hovering && !isDisabled {
        MessageActionTooltip(text: title)
          .offset(y: -32)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .zIndex(hovering ? 20 : 0)
  }
}

/// Copies a message’s text, switching briefly to a tick and updating its hover pill.
private struct MessageCopyButton: View {
  var tooltip: String
  var text: () -> String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovering = false
  @State private var copied = false
  @State private var reset: Task<Void, Never>?

  var body: some View {
    Button {
      Copying.copy(text())
      copied = true
      reset?.cancel()
      reset = Task {
        try? await Task.sleep(for: .seconds(1.5))
        if !Task.isCancelled { copied = false }
      }
    } label: {
      Image(systemName: copied ? "checkmark" : "document.on.document")
        .font(.system(size: 13, weight: copied ? .semibold : .regular))
        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        .foregroundStyle(copied ? AnyShapeStyle(Palette.good) : (hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)))
        .frame(width: 26, height: 26)
        .background(hovering ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
        .contentShape(.rect(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(copied ? "Copied" : tooltip)
    .onHover { hovering = $0 }
    .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: hovering)
    .overlay(alignment: .top) {
      if hovering || copied {
        MessageActionTooltip(text: copied ? "Copied" : tooltip)
          .offset(y: -32)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .zIndex(hovering || copied ? 20 : 0)
  }
}

private struct MessageActionTooltip: View {
  var text: String

  var body: some View {
    Text(text)
      .font(.caption.weight(.medium))
      .foregroundStyle(.primary)
      .fixedSize()
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(.regularMaterial, in: .capsule)
      .overlay(.separator.opacity(0.6), in: .capsule.stroke(lineWidth: 0.75))
      .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
  }
}
