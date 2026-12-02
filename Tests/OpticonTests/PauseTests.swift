import SwiftUI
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

  /// Paused, the menu's "+30m" pauses that much longer: a timed pause ends later; one with no time of its own (until
  /// resumed, until sleep) becomes one ending that long from now.
  func testExtendingAPause() {
    let s = Settings.shared
    let saved = (s.userPaused, s.pauseUntil, s.pauseUntilSleep, s.pauseUntilCharging)
    defer { s.userPaused = saved.0; s.pauseUntil = saved.1; s.pauseUntilSleep = saved.2; s.pauseUntilCharging = saved.3 }
    let c = RecordingController()
    c.pause(minutes: 30)
    c.extendPause(minutes: 60)
    XCTAssertEqual(s.pauseUntil!.timeIntervalSinceNow, 90 * 60, accuracy: 2)
    c.extendPause(minutes: 30)
    XCTAssertEqual(s.pauseUntil!.timeIntervalSinceNow, 120 * 60, accuracy: 2)
    XCTAssertTrue(c.isUserPaused)
    c.pause(minutes: nil)
    c.extendPause(minutes: 30)
    XCTAssertFalse(s.userPaused)
    XCTAssertEqual(s.pauseUntil!.timeIntervalSinceNow, 30 * 60, accuracy: 2)
    c.pauseUntilSleep()
    c.extendPause(minutes: 60)
    XCTAssertFalse(s.pauseUntilSleep)
    XCTAssertEqual(s.pauseUntil!.timeIntervalSinceNow, 60 * 60, accuracy: 2)
    c.resume()
  }

  /// The notice that recording resumes shows 30 s before a timed pause ends; none for one ending sooner than that.
  func testResumeNoticeTime() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    XCTAssertEqual(ResumeNotice.fireDate(until: now.addingTimeInterval(30 * 60), now: now), now.addingTimeInterval(30 * 60 - 30))
    XCTAssertNil(ResumeNotice.fireDate(until: now.addingTimeInterval(20), now: now))
    XCTAssertNil(ResumeNotice.fireDate(until: nil, now: now))
  }

  func testPlaybackDeltaDirections() {
    XCTAssertGreaterThan(playbackDelta(dy: -5, dx: 0, precise: true), 0)   // scroll down → back
    XCTAssertLessThan(playbackDelta(dy: 5, dx: 0, precise: true), 0)       // scroll up → forward
    XCTAssertGreaterThan(playbackDelta(dy: 0, dx: 5, precise: true), 0)    // trackpad swipe right drags the strip right → back
    XCTAssertGreaterThan(playbackDelta(dy: 0, dx: -5, precise: false), 0)  // ⇧ + wheel down → back
  }

  /// A swipe keeps to the axis it's mostly moving along: when the other axis briefly gets larger (and
  /// points the other way) it barely counts, and nothing ever switches suddenly.
  func testScrollKeepsToItsMainAxisSmoothly() {
    var lock = ScrollAxisLock()
    // Sideways, to the right (back in time), with events where the vertical part is bigger and upward.
    var total: CGFloat = 0
    var t = 100.0
    for (dx, dy) in [(3.0, 0.5), (6, 1), (5, -2), (1, 6), (4, 1), (2, 5), (5, 0)] as [(CGFloat, CGFloat)] {
      let d = lock.delta(dy: dy, dx: dx, precise: true, now: t)
      XCTAssertGreaterThanOrEqual(d, 0, "never backwards mid-gesture (dx \(dx), dy \(dy))")
      total += d
      t += 0.016
    }
    XCTAssertEqual(total, 26, accuracy: 4, "nearly all of it is the sideways movement")
    // Taking the larger axis each time, the same events would have jumped the other way twice.
    XCTAssertLessThan(playbackDelta(dy: 6, dx: 1, precise: true), 0)

    // Once it's clearly sideways, up-and-down movement is ignored altogether; momentum carries on the same.
    for _ in 0..<20 { _ = lock.delta(dy: 0.3, dx: 5, precise: true, now: t); t += 0.016 }
    XCTAssertEqual(lock.axis, .horizontal)
    XCTAssertEqual(lock.delta(dy: 8, dx: 1, precise: true, now: t + 0.1), 1, accuracy: 0.001)
    // After a pause a new gesture starts from nothing: mostly its larger axis, a little of the other.
    XCTAssertEqual(lock.delta(dy: -8, dx: 1, precise: true, now: t + 1), 8.36, accuracy: 0.01)
    // A new touch does the same at once, however soon.
    XCTAssertEqual(lock.delta(dy: 0.5, dx: 9, precise: true, began: true, now: t + 1.01), 9 - 0.5 * (1 - 9.5 / 14), accuracy: 0.01)
    // A wheel notch needs no waiting; ⇧ + wheel (sideways, not precise) is flipped as before.
    var wheel = ScrollAxisLock()
    XCTAssertEqual(wheel.delta(dy: 0, dx: -1, precise: false, now: 5), 1)
    XCTAssertEqual(wheel.axis, .horizontal)

    // No jumps: as a gesture turns from sideways to up-and-down a fraction of a point at a time, how
    // much each axis counts only ever changes a little from one event to the next.
    var turning = ScrollAxisLock()
    var before = turning.weights, largest = 0.0
    for k in 0..<600 {
      let sideways = k < 200
      _ = turning.delta(dy: sideways ? 0.05 : 0.5, dx: sideways ? 0.5 : 0.05, precise: true, now: 50 + Double(k) * 0.008)
      let now = turning.weights
      largest = max(largest, abs(now.horizontal - before.horizontal), abs(now.vertical - before.vertical))
      before = now
    }
    XCTAssertLessThan(largest, 0.06)
    XCTAssertEqual(turning.axis, .vertical, "and it does come round to the new direction")
  }
}
