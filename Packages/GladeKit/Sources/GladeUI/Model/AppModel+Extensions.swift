import AppKit
import Foundation
import GladeKit

/// Add-ons and app updates, for Storage’s Apps & Extensions tab.
extension AppModel {
  /// Lists the add-ons on this Mac. Reading only: names, sizes and where they are.
  public func loadExtensions() async -> [ExtensionItem] {
    let items: [ExtensionItem]
    if isDemo {
      items = SampleData.sampleExtensions()
    } else {
      let config = config
      items = await ExtensionsScanner.inventory(config: config)
    }
    extras.extensions = items
    return items
  }

  public func openExtensionSettings() {
    guard !isDemo, let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension?ExtensionItems") else { return }
    NSWorkspace.shared.open(url)
  }

  /// Asks Homebrew which apps have a newer version. Only ever started by a press of
  /// Check for Updates; the checking is Homebrew’s own.
  public func checkAppUpdates() {
    guard !extras.isCheckingUpdates else { return }
    if isDemo {
      extras.updates = SampleData.sampleUpdates()
      return
    }
    extras.isCheckingUpdates = true
    let config = config
    Task { [weak self] in
      let apps = await InstalledApps.current(config: config)
      let report = await AppUpdates.check(apps: apps.apps)
      guard let self else { return }
      self.extras.updates = report
      self.extras.isCheckingUpdates = false
    }
  }

  public func openAppStoreUpdates() {
    guard !isDemo, let url = URL(string: "macappstore://showUpdatesPage") else { return }
    NSWorkspace.shared.open(url)
  }
}
