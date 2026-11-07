import XCTest
@testable import Opticon

@MainActor
final class PauseTests: XCTestCase {
  func testTimedAndIndefinitePause() {
    let s = Settings.shared
    let saved = (s.userPaused, s.pauseUntil)
    defer { s.userPaused = saved.0; s.pauseUntil = saved.1 }

    let c = RecordingController()
    c.resume()
    XCTAssertFalse(c.isUserPaused)

    c.pause(minutes: 15)
    XCTAssertTrue(c.isUserPaused)
    XCTAssertFalse(s.userPaused)
    XCTAssertEqual(s.pauseUntil!.timeIntervalSinceNow, 900, accuracy: 2)

    c.pause(minutes: nil)
    XCTAssertTrue(c.isUserPaused)
    XCTAssertNil(s.pauseUntil)

    // An expired timed pause no longer counts.
    s.userPaused = false
    s.pauseUntil = Date().addingTimeInterval(-1)
    XCTAssertFalse(c.isUserPaused)

    c.pause(minutes: 30)
    c.resume()
    XCTAssertFalse(c.isUserPaused)
  }

  func testPlaybackDeltaDirections() {
    XCTAssertGreaterThan(playbackDelta(dy: -5, dx: 0, precise: true), 0)   // scroll down → back
    XCTAssertLessThan(playbackDelta(dy: 5, dx: 0, precise: true), 0)       // scroll up → forward
    XCTAssertGreaterThan(playbackDelta(dy: 0, dx: 5, precise: true), 0)    // trackpad swipe right drags the strip right → back
    XCTAssertGreaterThan(playbackDelta(dy: 0, dx: -5, precise: false), 0)  // ⇧ + wheel down → back
  }
}
