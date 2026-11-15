import XCTest
@testable import Opticon

final class PowerSourceTests: XCTestCase {
  func testRepeatedReadsUseSnapshotUntilPowerChanges() {
    var queries = 0, battery = false
    let state = CachedPowerState { queries += 1; return battery }
    for _ in 0..<1000 { XCTAssertFalse(state.onBattery) }
    XCTAssertEqual(queries, 1)
    battery = true
    state.refresh()
    XCTAssertTrue(state.onBattery)
    XCTAssertEqual(queries, 2)
    battery = false
    state.refresh()
    XCTAssertFalse(state.onBattery)
  }

  func testSystemNotificationRegistrationAndReads() {
    let first = PowerSource.isOnBattery()
    XCTAssertEqual(PowerSource.isOnBattery(), first)
  }
}
