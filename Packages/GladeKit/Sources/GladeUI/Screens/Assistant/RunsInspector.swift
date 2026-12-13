import GladeKit
import SwiftUI

/// The Assistant’s Details: what cloud AIs can see, and every run Glade has recorded,
/// newest first. Choosing one shows exactly what was sent.
struct RunsInspector: View {
  /// `nil` until the records have been read.
  var runs: [AssistantRun]?
  /// When folded directly into the Assistant frame on wide windows, blend into the
  /// window surface instead of drawing separate sidebar inspector chrome.
  var embedded = false
  var open: (AssistantRun) -> Void
  @State private var selection: String?

  var body: some View {
    // The privacy line sits above the list, not in it: a list row keeps one line’s
    // height at narrow widths, and this must wrap and show in full.
    VStack(alignment: .leading, spacing: 0) {
      privacy
      if embedded {
        embeddedList
      } else {
        list
      }
    }
  }

  private var privacy: some View {
    HStack(alignment: .firstTextBaseline, spacing: Metrics.s) {
      Image(systemName: Symbols.protected)
        .accessibilityHidden(true)
      Text("Cloud AIs see names, sizes and dates only")
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .padding(.horizontal, embedded ? Metrics.m + Metrics.s : Metrics.l)
    .padding(.top, Metrics.m)
    .padding(.bottom, embedded ? Metrics.m : Metrics.xs)
    .accessibilityElement(children: .combine)
  }

  private var embeddedList: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 2) {
        Text("Sent")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
          .padding(.horizontal, Metrics.s)
          .padding(.bottom, Metrics.xs)
          .accessibilityAddTraits(.isHeader)

        if let runs {
          if runs.isEmpty {
            Text("Nothing sent yet")
              .font(.callout)
              .foregroundStyle(.secondary)
              .padding(.horizontal, Metrics.s)
              .padding(.vertical, Metrics.xs)
          } else {
            ForEach(runs) { run in
              EmbeddedRunButton(run: run) { open(run) }
            }
          }
        } else {
          ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Metrics.m)
        }
      }
      .padding(.horizontal, Metrics.m)
      .padding(.bottom, Metrics.l)
    }
    .scrollEdgeEffectHidden(true, for: .top)
  }

  private var list: some View {
    List(selection: $selection) {
      Section("Sent") {
        if let runs {
          if runs.isEmpty {
            Text("Nothing sent yet")
              .foregroundStyle(.secondary)
              .selectionDisabled()
          } else {
            ForEach(runs) { run in
              RunRow(run: run)
                .tag(run.id)
            }
          }
        } else {
          ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .selectionDisabled()
        }
      }
    }
    .listStyle(.sidebar)
    .onChange(of: selection) { _, id in
      guard let id, let run = runs?.first(where: { $0.id == id }) else { return }
      open(run)
      // A run opens in a sheet; leave nothing highlighted behind it.
      selection = nil
    }
  }
}

private struct EmbeddedRunButton: View {
  var run: AssistantRun
  var action: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      RunRow(run: run)
        .padding(.horizontal, Metrics.s)
        .padding(.vertical, 5)
        .background(hovering ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        .contentShape(.rect(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: hovering)
  }
}
