import GladeKit
import SwiftUI

/// A conversation with the person’s own AI about this Mac. Conversations live in the
/// app’s single sidebar; on wide windows, the Sent activity log folds directly into
/// the right edge of the frame instead of living behind a pull-out inspector.
struct AssistantScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageLayout) private var pageLayout
  @Bindable var state: AssistantViewState
  /// Only set when drawing snapshots.
  var preview: AssistantPreview?
  /// The confirmation for a proposal’s ticked items is showing.
  @State private var showsCleanSheet = false

  init(state: AssistantViewState? = nil, preview: AssistantPreview? = nil, showsDetails: Bool = false) {
    self.state = state ?? AssistantViewState(showsDetails: showsDetails, runs: preview?.runs)
    self.preview = preview
  }

  var body: some View {
    let messages = preview?.messages ?? model.messages
    let assistantState = preview?.state ?? model.assistantState
    let providers = preview?.providers ?? model.providers
    let active = preview?.providers == nil ? model.activeProvider : providers.first(where: \.isReady)
    let inlineDetails = preview == nil && pageLayout.showsInlineInspector

    HStack(spacing: 0) {
      content(messages: messages, state: assistantState, providers: providers, active: active)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      if inlineDetails {
        Divider()
        RunsInspector(runs: state.runs, embedded: true) { state.shownRun = $0 }
          .frame(width: 260)
          .frame(maxHeight: .infinity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .sheet(item: $state.shownRun) { run in
      RunSheet(run: run)
    }
    .sheet(isPresented: $showsCleanSheet, onDismiss: model.endRemovalReview) {
      CleanSheet { showsCleanSheet = false }
    }
    .environment(\.reviewRemoval, ReviewRemovalAction { message in
      if model.reviewRemoval(in: message) { showsCleanSheet = true }
    })
    .onChange(of: model.conversationID) {
      state.cancelEditing()
    }
    .task(id: messages.count) {
      guard preview?.runs == nil else { return }
      await state.loadRuns(model: model)
    }
  }

  @ViewBuilder
  private func content(
    messages: [AppModel.Message], state assistantState: AppModel.AssistantState, providers: [ProviderStatus], active: ProviderStatus?
  ) -> some View {
    if providers.isEmpty {
      ProgressView()
        .controlSize(.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if let active {
      let isThinking = if case .thinking = assistantState { true } else { false }
      Group {
        if messages.isEmpty && !isThinking {
          ConversationStart()
        } else {
          ConversationView(
            messages: messages,
            state: assistantState,
            chosen: active,
            isLive: { advice in preview?.adviceIsLive ?? model.isLive(advice) },
            canEdit: !isThinking,
            editMessage: { message in state.beginEditing(message) }
          ) { message in
            Task { await showRun(for: message) }
          }
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        Composer(
          state: state,
          active: active,
          ready: providers.filter(\.isReady),
          isBusy: isThinking
        )
      }
    } else {
      NoAssistantState()
    }
  }

  /// Opens the run behind an answer: the one its advice names, or else the newest run
  /// that started before the answer arrived.
  private func showRun(for message: AppModel.Message) async {
    await state.loadRuns(model: model)
    let runs = state.runs ?? []
    let run = message.advice.flatMap { advice in runs.first { $0.id == advice.runID } }
      ?? message.proposal.flatMap { card in runs.first { $0.id == card.proposal.runID } }
      ?? runs.first { $0.date <= message.date }
    if let run {
      state.shownRun = run
    } else {
      state.showsDetails = true
    }
  }
}
