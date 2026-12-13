import CoreLocation
import GladeKit
import SwiftUI

/// The network: whether the connection is healthy and, if not, where the trouble is;
/// latency second by second, the Wi-Fi link and the last speed test; what’s using it;
/// the router and the devices on it; and how much data has gone.
///
/// While it shows it pings the router, the provider and the internet once a second
/// each; nothing runs when it’s gone. A speed test only runs from Test Speed.
struct NetworkScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.isPageShowing) private var isShowing
  @Environment(\.pageLayout) private var pageLayout
  @Bindable var state: NetworkViewState
  @State private var isWatching = false

  init(state: NetworkViewState = NetworkViewState()) {
    self.state = state
  }

  var body: some View {
    let network = model.network
    let stats = Dictionary(uniqueKeysWithValues: NetworkTargets.Kind.allCases.compactMap { kind in network.stats(kind).map { (kind, $0) } })
    let widthClass = pageLayout.widthClass
    Page {
      VStack(alignment: .leading, spacing: Metrics.l) {
        if !model.networkSetupAsked, model.isLive, model.locationStatus == .notDetermined {
          NetworkSetupCard()
        }
        if !model.config.network.enabled {
          Card {
            Text("Network is off in Settings › Network.")
              .foregroundStyle(.secondary)
          }
        }
        NetworkVerdictCard(verdicts: network.verdicts, medium: network.status?.path.medium, latency: stats)
        panels(network, stats: stats, compact: widthClass == .compact)
        HStack(alignment: .top, spacing: Metrics.l) {
          NetworkAppsCard(traffic: network.traffic, today: network.history.byApp(since: Calendar.current.startOfDay(for: Date())))
          RouterCard(report: network.status?.router, host: network.status?.path.router, loading: network.loadingRouter)
            .frame(width: widthClass == .compact ? 280 : widthClass == .wide ? 360 : 320)
        }
        if widthClass == .wide, LittleSnitchRules.isInstalled || network.littleSnitch != nil {
          HStack(alignment: .top, spacing: Metrics.l) {
            DataUsedCard(history: network.history)
              .frame(maxWidth: .infinity)
            LittleSnitchCard(rules: network.littleSnitch)
              .frame(maxWidth: .infinity)
          }
        } else {
          DataUsedCard(history: network.history)
          if LittleSnitchRules.isInstalled || network.littleSnitch != nil {
            LittleSnitchCard(rules: network.littleSnitch)
          }
        }
      }
    }
    .alert("Test your connection’s speed?", isPresented: $state.confirmsTest) {
      Button("Test") { Task { await model.runSpeedTest() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(testMessage(network))
    }
    .onChange(of: isShowing, initial: true) {
      watch(isShowing)
    }
    .onDisappear {
      watch(false)
    }
  }

  private func watch(_ on: Bool) {
    guard on != isWatching else { return }
    isWatching = on
    if on {
      model.networkAppeared()
    } else {
      model.networkDisappeared()
    }
  }

  @ViewBuilder private func panels(_ network: NetworkState, stats: [NetworkTargets.Kind: LatencyStats], compact: Bool) -> some View {
    let latency = LatencyPanel(live: network.live, stats: stats)
    let wifi = WiFiPanel(wifi: network.wifi ?? network.status?.wifi, medium: network.status?.path.medium, signal: network.signal)
    let speed = SpeedPanel(tests: network.tests, testing: network.testing, problem: network.testProblem)
    if compact {
      VStack(spacing: Metrics.l) {
        HStack(alignment: .top, spacing: Metrics.l) { latency; wifi }
          .fixedSize(horizontal: false, vertical: true)
        speed
      }
    } else {
      HStack(alignment: .top, spacing: Metrics.l) { latency; wifi; speed }
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func testMessage(_ network: NetworkState) -> String {
    let seconds = model.config.network.testSeconds
    var text = "It fills your connection for up to \(seconds) seconds"
    if let estimate = model.speedTestEstimate { text += " and uses about \(Format.bytes(estimate)) of data" }
    text += "."
    if network.status?.path.isLimited == true { text += " You’re on a hotspot or Low Data Mode." }
    return text
  }
}
