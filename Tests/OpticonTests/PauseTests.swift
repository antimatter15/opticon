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

/// ⌘C goes to Playback before the Edit menu (so it copies the selection even with the search field
/// focused), and falls through when Playback has nothing to copy.
final class PlaybackShortcutTests: XCTestCase {
  @MainActor
  func testCommandCReachesPlaybackFirst() throws {
    let panel = PlaybackPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                              backing: .buffered, defer: true)
    var handled = true
    var asked = 0
    panel.onKey = { _ in asked += 1; return handled }
    func cmdC(shift: Bool = false) -> NSEvent {
      NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : [.command], timestamp: 0,
                       windowNumber: panel.windowNumber, context: nil, characters: shift ? "C" : "c",
                       charactersIgnoringModifiers: shift ? "C" : "c", isARepeat: false, keyCode: 8)!
    }
    XCTAssertTrue(panel.performKeyEquivalent(with: cmdC()))
    XCTAssertTrue(panel.performKeyEquivalent(with: cmdC(shift: true)))
    XCTAssertEqual(asked, 2)
    handled = false
    XCTAssertFalse(panel.performKeyEquivalent(with: cmdC()), "nothing to copy: the field gets it")
  }
}
