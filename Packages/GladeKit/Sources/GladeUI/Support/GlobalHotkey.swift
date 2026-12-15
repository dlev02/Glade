import AppKit
import Carbon.HIToolbox
import GladeKit
import SwiftUI

/// One shortcut that works from any app, registered with Carbon’s hot key service. That
/// service hands over only the one combination asked for, so it needs no Accessibility
/// or Input Monitoring permission and never sees anything else that’s typed.
final class GlobalHotkey {
  static let shared = GlobalHotkey()

  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private var action: (() -> Void)?
  /// The shortcut registered now, or `nil`.
  private(set) var registered: HotkeySpec?

  /// Registers `spec`, replacing whatever was there. `nil` just removes it.
  /// Returns `false` when macOS refuses, usually because another app holds the keys.
  @discardableResult
  func set(_ spec: HotkeySpec?, action: @escaping () -> Void) -> Bool {
    remove()
    guard let spec else { return true }
    guard spec.isUsable, let code = spec.keyCode else {
      Log.warning(.app, "Ignored a shortcut Glade can’t register: \(spec.display)")
      return false
    }
    if handler == nil {
      var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      let status = InstallEventHandler(GetEventDispatcherTarget(), globalHotkeyPressed, 1, &kind, nil, &handler)
      guard status == noErr else {
        Log.warning(.app, "Couldn’t listen for the shortcut: error \(status)")
        return false
      }
    }
    var modifiers: UInt32 = 0
    if spec.command { modifiers |= UInt32(cmdKey) }
    if spec.option { modifiers |= UInt32(optionKey) }
    if spec.control { modifiers |= UInt32(controlKey) }
    if spec.shift { modifiers |= UInt32(shiftKey) }
    // 'GLAD'
    let identifier = EventHotKeyID(signature: 0x474C_4144, id: 1)
    var reference: EventHotKeyRef?
    let status = RegisterEventHotKey(code, modifiers, identifier, GetEventDispatcherTarget(), 0, &reference)
    guard status == noErr, let reference else {
      Log.warning(.app, "macOS refused the shortcut \(spec.display): error \(status)")
      return false
    }
    hotKey = reference
    registered = spec
    self.action = action
    Log.info(.app, "Shortcut \(spec.display) opens \(Brand.name) from anywhere")
    return true
  }

  func remove() {
    if let hotKey {
      UnregisterEventHotKey(hotKey)
      Log.info(.app, "Shortcut \(registered?.display ?? "") removed")
    }
    hotKey = nil
    registered = nil
    action = nil
  }

  fileprivate func pressed() {
    action?()
  }

  /// The menu bar item’s button, when the item is showing. Clicking it opens and closes
  /// the popover exactly as the pointer would.
  static var menuBarButton: NSStatusBarButton? {
    for window in NSApp.windows where String(describing: type(of: window)).contains("StatusBar") {
      if let button = window.contentView as? NSStatusBarButton { return button }
      if let button = window.contentView?.subviews.compactMap({ $0 as? NSStatusBarButton }).first { return button }
    }
    return nil
  }
}

/// Carbon calls this on the main thread when the registered keys are pressed.
private nonisolated func globalHotkeyPressed(_: EventHandlerCallRef?, _: EventRef?, _: UnsafeMutableRawPointer?) -> OSStatus {
  DispatchQueue.main.async {
    MainActor.assumeIsolated { GlobalHotkey.shared.pressed() }
  }
  return noErr
}

extension HotkeySpec {
  /// The same keys for a menu command.
  var keyboardShortcut: KeyboardShortcut? {
    guard isUsable else { return nil }
    let equivalent: KeyEquivalent
    if key.count == 1, let character = key.lowercased().first {
      equivalent = KeyEquivalent(character)
    } else if key.hasPrefix("F"), let number = Int(key.dropFirst()), (1...12).contains(number),
      let scalar = UnicodeScalar(NSF1FunctionKey + number - 1)
    {
      equivalent = KeyEquivalent(Character(scalar))
    } else {
      return nil
    }
    var modifiers: SwiftUI.EventModifiers = []
    if command { modifiers.insert(.command) }
    if option { modifiers.insert(.option) }
    if control { modifiers.insert(.control) }
    if shift { modifiers.insert(.shift) }
    return KeyboardShortcut(equivalent, modifiers: modifiers)
  }
}
