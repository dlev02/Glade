import Foundation
import GladeKit

extension SampleData {
  /// The Security section on made-up readings, for screenshots and demo mode.
  static func sampleSecurity(_ scene: SecuritySample.Scene, now: Date = Date()) -> SecurityState {
    let readings = SecuritySample.readings(scene, now: now)
    var state = SecurityState()
    state.posture = readings.posture
    state.persistence = readings.persistence
    state.permissions = readings.permissions
    state.report = readings.report
    state.scanners = readings.scanners
    return state
  }

  /// A real reading of this Mac’s protections, startup items and permissions, for
  /// `glade snapshot security --live`. The malware check isn’t run.
  static func liveSecurity() async -> SecurityState {
    var state = SecurityState()
    state.posture = await SecurityPosture.current()
    state.persistence = await PersistenceAudit.run()
    state.permissions = await Task.detached { AppPermissionsAudit.current() }.value
    state.scanners = LocalScanner.detect()
    return state
  }
}
