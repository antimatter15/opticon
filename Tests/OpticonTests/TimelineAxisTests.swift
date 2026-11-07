import XCTest
@testable import Opticon

final class TimelineAxisTests: XCTestCase {
  func testBreaksCollapseToTheirWidth() {
    // 10 s active, an hour away, 10 s active.
    let axis = TimelineAxis(active: [0...10, 3610...3620]) { _, _ in 2 }
    XCTAssertEqual(axis.position(5), 5)
    XCTAssertEqual(axis.position(10), 10)
    XCTAssertEqual(axis.position(3610), 12)  // the hour takes 2
    XCTAssertEqual(axis.position(3620), 22)
    XCTAssertEqual(axis.position(1810), 11, accuracy: 1e-9)  // halfway through the break
    XCTAssertEqual(axis.position(3630), 32)  // past the end: one to one
    XCTAssertEqual(axis.position(-5), -5)
  }

  func testTimeInvertsPosition() {
    let axis = TimelineAxis(active: [100...200, 500...550, 9000...9100]) { a, b in b - a > 1000 ? 30 : 5 }
    for t in stride(from: 50.0, through: 9200, by: 37) where axis.isActive(t) {
      XCTAssertEqual(axis.time(axis.position(t)), t, accuracy: 1e-6)
    }
    for p in stride(from: -10.0, through: 300, by: 3.3) {
      XCTAssertEqual(axis.position(axis.time(p)), p, accuracy: 1e-6)
    }
  }

  func testActiveTimeJoinsRunsAndCutsIdle() {
    let runs: [(start: TimeInterval, end: TimeInterval)] = [(0, 10), (10, 20), (200, 300)]
    let active = TimelineAxis.activeTime(runs: runs, idle: [5...8, 250...400])
    XCTAssertEqual(active, [0...5, 8...20, 200...250])
  }

  func testBreakAround() {
    let axis = TimelineAxis(active: [0...10, 50...60]) { _, _ in 1 }
    XCTAssertEqual(axis.breakAround(30), 10...50)
    XCTAssertNil(axis.breakAround(5))
    XCTAssertNil(axis.breakAround(70))
    XCTAssertTrue(axis.isActive(55))
    XCTAssertFalse(axis.isActive(30))
  }

  func testSplitsAtMidnight() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let split = TimelineAxis.splitAtMidnights([86_000...87_000, 90_000...91_000], calendar: cal)
    XCTAssertEqual(split, [86_000...86_400, 86_400...87_000, 90_000...91_000])
  }
}
