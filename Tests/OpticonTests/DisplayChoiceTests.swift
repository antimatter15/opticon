import XCTest
@testable import Opticon

final class DisplayChoiceTests: XCTestCase {
  /// Whichever of the keyboard (the focused window's display) and the pointer was used last decides.
  func testFollowsTheLastInputUsed() {
    func choose(focus: CGDirectDisplayID?, pointer: CGDirectDisplayID?, key: TimeInterval, mouse: TimeInterval) -> CGDirectDisplayID? {
      DisplayChoice.choose(focus: focus, pointer: pointer, secondsSinceKey: key, secondsSincePointer: mouse)
    }
    // Typing in a window on display 1 with the pointer parked on display 2: the window's display.
    XCTAssertEqual(choose(focus: 1, pointer: 2, key: 0.5, mouse: 40), 1)
    // Scrolling or clicking on display 2 since: that one.
    XCTAssertEqual(choose(focus: 1, pointer: 2, key: 12, mouse: 0.2), 2)
    // Nothing touched for a while: stays where it was (the order doesn't change with time).
    XCTAssertEqual(choose(focus: 1, pointer: 2, key: 300.5, mouse: 340), 1)
    XCTAssertEqual(choose(focus: 1, pointer: 2, key: 312, mouse: 300.2), 2)
    // Both on one display, or the focused window unknown: where the pointer is.
    XCTAssertEqual(choose(focus: 2, pointer: 2, key: 0, mouse: 99), 2)
    XCTAssertEqual(choose(focus: nil, pointer: 2, key: 0, mouse: 99), 2)
    XCTAssertEqual(choose(focus: 1, pointer: nil, key: 99, mouse: 0), 1)
  }

  func testWindowBelongsToTheDisplayMostOfItIsOn() {
    let displays: [(Int, CGRect)] = [(1, CGRect(x: 0, y: 0, width: 1440, height: 900)), (2, CGRect(x: 1440, y: 0, width: 1920, height: 1080))]
    XCTAssertEqual(DisplayChoice.mostOverlapping(CGRect(x: 100, y: 100, width: 800, height: 600), among: displays), 1)
    XCTAssertEqual(DisplayChoice.mostOverlapping(CGRect(x: 1200, y: 100, width: 800, height: 600), among: displays), 2)  // straddles: mostly on 2
    XCTAssertEqual(DisplayChoice.mostOverlapping(CGRect(x: 2000, y: 200, width: 500, height: 500), among: displays), 2)
    XCTAssertNil(DisplayChoice.mostOverlapping(CGRect(x: 9000, y: 0, width: 100, height: 100), among: displays))
  }
}
