import XCTest
@testable import Opticon

/// The mouse over a transcript line (someone talking): the input of every frame from the seconds before the line to its
/// end, timed from the frame shown (halfway through), whichever frames hold it.
final class MouseSpanTests: XCTestCase {
  func testInputOverALineFromItsFrames() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    // A frame every 2 s from t=1000; each holds one move, a second before it.
    for i in 0...15 {
      _ = db.insertFrame(segmentPath: "2026-11-23/10-00-00.mp4", segmentStart: 1000, index: i, time: 1000 + Double(i) * 2,
                         context: nil, input: "[[0,-1000,\(i),0]]")
    }
    // The line: 1010–1016, shown at its middle (the frame at 1013 s isn't one: the one at 1012, index 6).
    let parts = db.inputSpan(segmentPath: "2026-11-23/10-00-00.mp4", frameIndex: 6, from: 1010 - MouseTrail.reach, to: 1016)
    let events = parts.flatMap { p in InputRecorder.stored(p.json).map { $0.ms + p.offset } }
    // From the frames at 1004 (the lead-in) on, to past the line's end (a frame holds what came before it).
    XCTAssertEqual(events.first, 1003 * 1000 - 1012 * 1000)
    XCTAssertTrue(events.contains(1015 * 1000 - 1012 * 1000), "the move during the line, after the frame shown")
    XCTAssertTrue(events.max()! >= (1016 - 1012) * 1000)
    // A frame that doesn't exist: nothing.
    XCTAssertTrue(db.inputSpan(segmentPath: "2026-11-23/10-00-00.mp4", frameIndex: 99, from: 0, to: 2000).isEmpty)
  }

  func testShownHalfwayThroughTheLine() {
    XCTAssertEqual(PlaybackModel.previewTime(Caption(start: 100, end: 120, text: "")), 110)
    // A short line: half a second in, as before.
    XCTAssertEqual(PlaybackModel.previewTime(Caption(start: 100, end: 100.4, text: "")), 100.5)
  }
}
