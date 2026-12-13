import GladeKit
import SwiftUI

/// The main window: one unified sidebar, one chrome owner (titles, toolbar and
/// inspector), and all visited sections kept built behind the active one so switching
/// tabs is instant and sidebar animations stay smooth.
public struct RootView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openSettings) private var openSettings
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var columnVisibility: NavigationSplitViewVisibility = .all
  @State private var storage: StorageViewState
  @State private var performance = PerformanceViewState()
  @State private var assistant = AssistantViewState()
  @State private var history = HistoryViewState()
  @State private var network = NetworkViewState()

  /// Visited sections stay built behind the active one; hidden pages freeze their size.
  @State private var kept: Set<AppModel.Section> = []
  /// Discrete layout breakpoints measured once on the detail pane.
  @State private var pageLayout = PageLayout.defaultLayout
  /// Whether the window can be seen at all; hidden, every page stops its live readings.
  @State private var windowVisible = true

  /// Section back/forward navigation stacks for ⌘[ and ⌘].
  @State private var backStack: [AppModel.Section] = []
  @State private var forwardStack: [AppModel.Section] = []
  @State private var isNavigatingHistory = false

  /// Floating ⌘K Quick Open palette.
  @State private var quickOpenScope: QuickOpenScope?

  public init() {
    _storage = State(initialValue: StorageViewState())
  }

  /// For snapshots that show the window with Storage in a particular state.
  init(storage: StorageViewState) {
    _storage = State(initialValue: storage)
  }

  public var body: some View {
    @Bindable var model = model
    NavigationSplitView(columnVisibility: $columnVisibility) {
      Sidebar(
        openQuickOpen: { scope in openQuickOpen(scope) },
        openStorageCategory: { category in openStorageCategory(category) }
      )
      .navigationSplitViewColumnWidth(min: 204, ideal: 228, max: 320)
    } detail: {
      detailStack
        .background(.windowBackground, ignoresSafeAreaEdges: .all)
        .onGeometryChange(for: PageLayout?.self) { proxy in
          proxy.size.width > 0 ? PageLayout(width: proxy.size.width) : nil
        } action: { layout in
          if let layout, layout != pageLayout { pageLayout = layout }
        }
        .environment(\.pageLayout, pageLayout)
        .environment(\.isWindowVisible, windowVisible)
        .background { WindowVisibility(isVisible: $windowVisible) }
        .modifier(SectionTitles())
        .toolbar {
          SectionToolbar(
            model: model,
            storage: storage,
            performance: performance,
            assistant: assistant,
            history: history,
            network: network,
            pageLayout: pageLayout,
            reduceMotion: reduceMotion
          )
        }
        .inspector(isPresented: inspectorBinding) {
          SectionInspector(storage: storage, assistant: assistant, history: history)
        }
    }
    .environment(\.isQuickOpenOpen, quickOpenScope != nil)
    .overlay {
      if let scope = quickOpenScope {
        QuickOpenPanel(scope: scope, onSelect: handleQuickOpen, onDismiss: { quickOpenScope = nil })
      }
    }
    .frame(minWidth: 900, minHeight: 580)
    .accent(model.tint)
    .preferredColorScheme(model.appearance.colorScheme)
    .task {
      if DemoState.value("demoSettingsTab") != nil {
        try? await Task.sleep(for: .seconds(1))
        openSettings()
      }
    }
    .onChange(of: model.section, initial: true) { old, new in
      kept.insert(new)
      if old != new, !isNavigatingHistory {
        backStack.append(old)
        if backStack.count > 24 { backStack.removeFirst() }
        forwardStack.removeAll()
      }
      isNavigatingHistory = false
    }
    .onChange(of: windowVisible) { _, visible in
      Log.info(.app, visible ? "Window visible again; live readings resume" : "Window hidden; live readings pause")
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeQuickOpen)) { _ in
      openQuickOpen(.all)
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeFind)) { _ in
      switch model.section {
      case .storage: storage.searchFocus += 1
      case .performance: performance.searchFocus += 1
      default: openQuickOpen(.all)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeNewConversation)) { _ in
      guard model.canSwitchConversation else { return }
      model.section = .assistant
      model.clearConversation()
      assistant.composerFocus += 1
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeFocusComposer)) { _ in
      model.section = .assistant
      assistant.composerFocus += 1
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeNavigateBack)) { _ in
      guard let previous = backStack.popLast() else { return }
      forwardStack.append(model.section)
      isNavigatingHistory = true
      model.section = previous
    }
    .onReceive(NotificationCenter.default.publisher(for: .gladeNavigateForward)) { _ in
      guard let next = forwardStack.popLast() else { return }
      backStack.append(model.section)
      isNavigatingHistory = true
      model.section = next
    }
    .sheet(isPresented: $model.showsSetup) {
      SetupView()
        .accent(model.tint)
    }
    .sheet(isPresented: $model.showsRelief, onDismiss: model.reliefDismissed) {
      ReliefSheet()
        .accent(model.tint)
    }
  }

  // MARK: Kept Detail Stack

  private var detailStack: some View {
    let section = model.section
    return ZStack {
      if section == .overview || kept.contains(.overview) {
        OverviewScreen()
          .keptPage(showing: section == .overview)
      }
      if section == .storage || kept.contains(.storage) {
        StorageScreen(state: storage)
          .keptPage(showing: section == .storage)
      }
      if section == .performance || kept.contains(.performance) {
        PerformanceScreen(state: performance)
          .keptPage(showing: section == .performance)
      }
      if section == .battery || kept.contains(.battery) {
        BatteryScreen()
          .keptPage(showing: section == .battery)
      }
      if section == .network || kept.contains(.network) {
        NetworkScreen(state: network)
          .keptPage(showing: section == .network)
      }
      if section == .assistant || kept.contains(.assistant) {
        AssistantScreen(state: assistant)
          .keptPage(showing: section == .assistant)
      }
      if section == .history || kept.contains(.history) {
        HistoryScreen(state: history)
          .keptPage(showing: section == .history)
      }
    }
  }

  // MARK: Inspector Binding

  private var inspectorBinding: Binding<Bool> {
    Binding(
      get: {
        switch model.section {
        case .storage: !pageLayout.showsInlineInspector && storage.showsInspector
        case .assistant: !pageLayout.showsInlineInspector && assistant.showsDetails
        case .history: !pageLayout.showsInlineHistory && history.showsReceipt && history.selection != nil
        default: false
        }
      },
      set: { open in
        switch model.section {
        case .storage: storage.showsInspector = open
        case .assistant: assistant.showsDetails = open
        case .history: history.showsReceipt = open
        default: break
        }
      }
    )
  }

  // MARK: Quick Open & Navigation Helpers

  private func openQuickOpen(_ scope: QuickOpenScope) {
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.14)) {
      if quickOpenScope == scope {
        quickOpenScope = nil
      } else {
        quickOpenScope = scope
      }
    }
  }

  private func openStorageCategory(_ category: StorageCategory) {
    model.section = .storage
    if storage.scope == .ready {
      let hasReady = model.scan?.findings.contains { $0.category == category && StorageScope.ready.includes($0) } ?? false
      if !hasReady { storage.scope = .everything }
    }
    storage.query = ""
    storage.collapsed = Set(StorageCategory.allCases).subtracting([category])
    storage.refresh(scan: model.scan)
  }

  private func handleQuickOpen(_ item: QuickOpenItem) {
    quickOpenScope = nil
    switch item.kind {
    case .section(let section):
      model.section = section

    case .action(let action):
      switch action {
      case .scan:
        model.startScan()
      case .scanDeep:
        model.startScan(deep: true)
      case .freeUpMemory:
        model.openRelief()
      case .newConversation:
        model.section = .assistant
        if model.canSwitchConversation { model.clearConversation() }
        assistant.composerFocus += 1
      case .askDiagnose:
        model.section = .assistant
        Task { await model.ask("Why is my Mac slow or running low on memory and storage right now?") }
      case .testSpeed:
        model.section = .network
        network.confirmsTest = true
      case .settings:
        openSettings()
      }

    case .finding(let finding):
      model.section = .storage
      StorageReveal.request(finding.id)

    case .runningApp(let app):
      model.section = .performance
      if !performance.filter.includes(app) {
        performance.filter = .everything
      }
      performance.search = ""
      performance.selection = app.id

    case .conversation(let conversation):
      model.section = .assistant
      if model.canSwitchConversation || model.conversationID == conversation.id {
        model.openConversation(conversation.id)
      }

    case .receipt(let receipt):
      model.section = .history
      history.selection = receipt.id
      if !pageLayout.showsInlineHistory { history.showsReceipt = true }
    }
  }
}

/// The window’s title and subtitle. Kept apart from `RootView` because the subtitle
/// follows live readings (network rates, the processor’s status); read in the root,
/// every reading rebuilt both columns of the split view.
private struct SectionTitles: ViewModifier {
  @Environment(AppModel.self) private var model
  /// Ticks every 30s so relative subtitles ("Scanned 4 minutes ago") stay fresh.
  @State private var now = Date()

  func body(content: Content) -> some View {
    content
      .navigationTitle(title)
      .navigationSubtitle(subtitle)
      .task(id: model.section == .overview) {
        guard model.section == .overview else { return }
        now = .now
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(30))
          now = .now
        }
      }
  }

  private var title: String {
    switch model.section {
    case .battery: model.batteryTitle
    case .assistant: model.activeConversationTitle ?? model.section.title
    default: model.section.title
    }
  }

  private var subtitle: String {
    switch model.section {
    case .overview:
      if model.isScanning { return "Scanning…" }
      guard let scan = model.scan else { return "" }
      if now.timeIntervalSince(scan.finished) < 60 { return "Scanned just now" }
      return "Scanned \(scan.finished.formatted(.relative(presentation: .named)))"

    case .performance:
      return StatusLine.text(model.snapshot)

    case .battery:
      let hasBattery = model.battery.status?.reading.hasBattery ?? BatteryReader.hasBattery
      return hasBattery ? (model.battery.status?.sentence ?? "") : ""

    case .network:
      return networkSubtitle

    case .assistant:
      return model.activeConversationTitle == nil ? "" : model.section.title

    case .storage, .history:
      return ""
    }
  }

  private var networkSubtitle: String {
    let net = model.network
    guard let status = net.status else { return "" }
    var parts = [status.path.medium.title]
    if let vpn = status.path.vpns.first(where: \.connected), status.path.vpnCarriesEverything {
      parts.append("through \(vpn.name)")
    }
    if status.receiving + status.sending > 0 || !net.traffic.isEmpty {
      let down = net.traffic.map(\.received).reduce(0, +)
      let up = net.traffic.map(\.sent).reduce(0, +)
      parts.append("↓ \(NetworkDiagnosis.rate(down))  ↑ \(NetworkDiagnosis.rate(up))")
    }
    return parts.joined(separator: " · ")
  }
}
