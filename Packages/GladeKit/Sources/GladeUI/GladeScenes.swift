import GladeKit
import SwiftUI

/// What the host app provides for software updates, which live outside this package.
public struct UpdaterHooks {
  /// Opens the updater’s "check now" flow. `nil` hides the menu item.
  public var checkForUpdates: (() -> Void)?
  public var automaticallyChecks: Binding<Bool>?

  public init(checkForUpdates: (() -> Void)? = nil, automaticallyChecks: Binding<Bool>? = nil) {
    self.checkForUpdates = checkForUpdates
    self.automaticallyChecks = automaticallyChecks
  }
}

extension EnvironmentValues {
  @Entry public var updater = UpdaterHooks()
}

/// Every scene the app has: the main window and the menu bar item.
public struct GladeScenes: Scene {
  private let model: AppModel
  private let updater: UpdaterHooks

  public init(model: AppModel, updater: UpdaterHooks = UpdaterHooks()) {
    self.model = model
    self.updater = updater
  }

  public var body: some Scene {
    Window(Brand.name, id: "main") {
      WebWindowHost(model: model, updater: updater)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 880, minHeight: 560)
        .onOpenURL { model.open($0) }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1220, height: 780)
    // `glade://show/<section>` opens this window, even when it’s closed.
    .handlesExternalEvents(matching: ["\(AppModel.Section.linkScheme)://show"])
    .commands {
      GladeCommands(model: model, updater: updater)
    }

    MenuBarExtra {
      MenuBarView()
        .environment(model)
        .accent(model.tint)
    } label: {
      MenuBarLabel(model: model)
    }
    .menuBarExtraStyle(.window)
  }
}

/// The menu bar item itself: a small gauge, and free space when that’s switched on.
struct MenuBarLabel: View {
  var model: AppModel

  var body: some View {
    let pressure = model.snapshot?.memory.pressure ?? .normal
    HStack(spacing: 4) {
      Image(systemName: pressure == .normal ? "leaf" : "leaf.fill")
      if model.menuBarShowsFreeSpace, let disk = model.snapshot?.disk {
        Text(Format.bytes(disk.availableBytes))
          .monospacedDigit()
      }
    }
    .accessibilityLabel(Brand.name)
  }
}

/// Menu bar commands, so everything is reachable from the keyboard.
struct GladeCommands: Commands {
  var model: AppModel
  var updater: UpdaterHooks
  @Environment(\.openWindow) private var openWindow

  private func show(_ command: Notification.Name) {
    openWindow(id: "main")
    NSApp.activate()
    WebWindowHost.sendWhenOpen(command)
  }

  var body: some Commands {
    CommandGroup(replacing: .appSettings) {
      Button("Settings…") { show(.gladeOpenSettings) }.keyboardShortcut(",")
    }
    CommandGroup(after: .appInfo) {
      if let check = updater.checkForUpdates {
        Button("Check for Updates…") { check() }
      }
      // Only an installed copy can open at login, so the item is dimmed elsewhere.
      Toggle("Open at Login", isOn: Binding(
        get: { LoginItem.isEnabled },
        set: { try? LoginItem.set($0) }
      ))
      .disabled(!LoginItem.isAvailable)
    }
    CommandGroup(replacing: .newItem) {
      Button("New Conversation") {
        NotificationCenter.default.post(name: .gladeNewConversation, object: nil)
      }
      .keyboardShortcut("n")
      .disabled(!model.canSwitchConversation)
    }
    CommandGroup(after: .textEditing) {
      Divider()
      Button("Quick Open…") {
        NotificationCenter.default.post(name: .gladeQuickOpen, object: nil)
      }
      .keyboardShortcut(model.config.shortcuts.quickOpen.keyboardShortcut ?? KeyboardShortcut("k"))
      Button("Find") {
        NotificationCenter.default.post(name: .gladeFind, object: nil)
      }
      .keyboardShortcut("f")
      Button("Focus Assistant") {
        NotificationCenter.default.post(name: .gladeFocusComposer, object: nil)
      }
      .keyboardShortcut("l")
    }
    CommandMenu("Scan") {
      Button("Scan Now") { model.startScan() }
        .keyboardShortcut(model.config.shortcuts.scan.keyboardShortcut ?? KeyboardShortcut("r"))
        .disabled(model.isScanning)
      Button("Scan Including Duplicates") { model.startScan(deep: true) }
        .keyboardShortcut(model.config.shortcuts.deepScan.keyboardShortcut ?? KeyboardShortcut("r", modifiers: [.command, .shift]))
        .disabled(model.isScanning)
      Button("Stop Scanning") { model.cancelScan() }
        .keyboardShortcut(".")
        .disabled(!model.isScanning)
    }
    CommandGroup(after: .sidebar) {
      Button("Toggle Sidebar") { show(.gladeToggleSidebar) }
        .keyboardShortcut("s", modifiers: [.command, .option])
      Button("Toggle Inspector") { show(.gladeToggleInspector) }
        .keyboardShortcut("i", modifiers: [.command, .option])
      Divider()
      Button("Back") {
        NotificationCenter.default.post(name: .gladeNavigateBack, object: nil)
      }
      .keyboardShortcut("[")
      Button("Forward") {
        NotificationCenter.default.post(name: .gladeNavigateForward, object: nil)
      }
      .keyboardShortcut("]")
      Divider()
      ForEach(Array(AppModel.Section.allCases.enumerated()), id: \.element) { index, section in
        Button(section.title) { model.section = section }
          .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
      }
      Divider()
    }
    CommandGroup(replacing: .help) {
      Button("Set Up \(Brand.name)…") { model.showsSetup = true }
      Button("Report a Problem…") { show(.gladeReportProblem) }
      Link("\(Brand.name) on GitHub", destination: URL(string: Brand.repository)!)
    }
  }
}

extension Notification.Name {
  static let gladeOpenSettings = Notification.Name("gladeOpenSettings")
  static let gladeToggleSidebar = Notification.Name("gladeToggleSidebar")
  static let gladeToggleInspector = Notification.Name("gladeToggleInspector")
  public static let gladeReportProblem = Notification.Name("gladeReportProblem")
  static let gladeQuickOpen = Notification.Name("gladeQuickOpen")
  static let gladeFind = Notification.Name("gladeFind")
  static let gladeNewConversation = Notification.Name("gladeNewConversation")
  static let gladeFocusComposer = Notification.Name("gladeFocusComposer")
  static let gladeNavigateBack = Notification.Name("gladeNavigateBack")
  static let gladeNavigateForward = Notification.Name("gladeNavigateForward")
}
