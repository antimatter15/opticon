import XCTest
@testable import Opticon

final class InputRecorderTests: XCTestCase {
  private func move(_ t: Double, _ x: CGFloat, _ y: CGFloat) -> InputEvent { InputEvent(kind: .move, time: t, x: x, y: y) }

  /// A steady straight sweep keeps only its ends; a turn or a change of speed keeps the points that shape it.
  func testSimplifyKeepsOnlyWhatInterpolationCantReproduce() {
    let straight = (0...20).map { move(Double($0) * 0.01, CGFloat($0) * 10, 100) }
    XCTAssertEqual(InputRecorder.simplify(straight).map(\.x), [0, 200])

    // An L: right, then down. The corner stays.
    let corner = (0...10).map { move(Double($0) * 0.01, CGFloat($0) * 10, 0) }
      + (1...10).map { move(0.1 + Double($0) * 0.01, 100, CGFloat($0) * 10) }
    let kept = InputRecorder.simplify(corner)
    XCTAssertEqual(kept.count, 3)
    XCTAssertEqual(kept[1].x, 100)
    XCTAssertEqual(kept[1].y, 0)

    // Same straight path, but it stops halfway for a while: the stop is kept (position over time isn't linear).
    let pause = (0...10).map { move(Double($0) * 0.01, CGFloat($0) * 10, 0) }
      + (1...10).map { move(0.1 + Double($0) * 0.1, 100 + CGFloat($0), 0) }
    XCTAssertGreaterThan(InputRecorder.simplify(pause).count, 2)

    // Clicks and scrolls are never dropped, and split movement runs.
    var mixed = straight
    mixed.insert(InputEvent(kind: .down, time: 0.105, x: 105, y: 100, button: 0, clicks: 1), at: 11)
    let m = InputRecorder.simplify(mixed)
    XCTAssertTrue(m.contains { $0.kind == .down })
  }

  /// Compact integer arrays: [E, T ms, X px, Y px, ...] in the saved frame's pixels.
  func testJSONIsCompactIntegerArrays() throws {
    let display = CGRect(x: 1000, y: 0, width: 2000, height: 1000)   // points
    let frame = CGSize(width: 1600, height: 800)                       // saved image is smaller
    let events = [move(99.5, 1500, 250),
                  InputEvent(kind: .down, time: 99.8, x: 2000, y: 500, button: 0, clicks: 2, target: "AXButton Send"),
                  InputEvent(kind: .scroll, time: 99.9, x: 2000, y: 500, dx: 0, dy: -12.34, precise: true)]
    let json = try XCTUnwrap(InputRecorder.json(events, frameTime: 100, display: display, frameSize: frame))
    XCTAssertEqual(json, #"[[0,-500,400,200],[2,-200,800,400,0,2,"AXButton Send"],[4,-100,800,400,0,-12,1]]"#)
    XCTAssertNil(InputRecorder.json([], frameTime: 100, display: display, frameSize: frame))
  }

  /// Stored with the frame and readable as JSON whether SQLite keeps it as JSONB or text.
  func testStoredWithTheFrame() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-input-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let json = #"[[2,-200,800,400,0,1]]"#
    _ = db.insertFrame(segmentPath: "2026-11-05/10-00-00.mp4", segmentStart: 100, index: 0, time: 100, context: nil, input: json)
    _ = db.insertFrame(segmentPath: "2026-11-05/10-00-00.mp4", segmentStart: 100, index: 1, time: 102, context: nil)
    let out = try indexRows(folder, "SELECT coalesce(json(input), 'null') FROM frames ORDER BY frame_index").map { $0[0] }
    XCTAssertEqual(out, [json, "null"])
  }

  /// What's stored with a frame reads back as it was written (the debug view draws it).
  func testStoredInputReadsBack() {
    let t0 = 1_000.0
    var down = InputEvent(kind: .down, time: t0 - 0.5, x: 300, y: 200, button: 0, clicks: 2)
    down.target = "AXButton Send"
    let events = [InputEvent(kind: .move, time: t0 - 1.5, x: 100, y: 100), InputEvent(kind: .move, time: t0 - 1, x: 200, y: 150),
                  down, InputEvent(kind: .up, time: t0 - 0.45, x: 300, y: 200, button: 0),
                  InputEvent(kind: .scroll, time: t0 - 0.2, x: 300, y: 200, dx: 0, dy: -12, precise: true)]
    let json = InputRecorder.json(events, frameTime: t0, display: CGRect(x: 0, y: 0, width: 1000, height: 500),
                                  frameSize: CGSize(width: 2000, height: 1000))
    let back = InputRecorder.stored(json ?? "")
    XCTAssertEqual(back.map(\.kind), [.move, .move, .down, .up, .scroll])
    XCTAssertEqual(back.map(\.ms), [-1500, -1000, -500, -450, -200])
    XCTAssertEqual(back[0].x, 200)   // the frame's pixels: twice the display's points here
    XCTAssertEqual(back[2].clicks, 2)
    XCTAssertEqual(back[2].target, "AXButton Send")
    XCTAssertEqual(back[4].dy, -12)
    XCTAssertTrue(back[4].trackpad)
    XCTAssertTrue(InputRecorder.stored("not json").isEmpty)
  }
}
