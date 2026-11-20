import XCTest
@testable import Opticon

/// How long each step of opening Playback takes on the real library (OPTICON_LOAD_PROBE=1): its ends, the window
/// around the newest frame, the per-day activity, the whole open, and setting up the other screens.
final class PlaybackLoadProbe: XCTestCase {
  @MainActor func testLoadTimes() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_LOAD_PROBE"] == "1" else { throw XCTSkip("set OPTICON_LOAD_PROBE=1") }
    _ = NSApplication.shared
    let folder = Settings.shared.storageFolder
    var t = Date()
    func lap(_ s: String) { print(String(format: "PROBE %-30@ %7.1f ms", s as NSString, Date().timeIntervalSince(t) * 1000)); t = Date() }
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder)); lap("open db")
    let last = db.lastFrameTime() ?? 0
    _ = db.firstFrameTime(); lap("first and last frame")
    let around = PlaybackModel.windowRange(around: last)
    let window = RecordingsLibrary.window(in: folder, db: db, from: around.lowerBound, to: around.upperBound); lap("window")
    print("PROBE window frames", window.frames.count, "segments", window.segments.count)
    _ = db.segmentDisplays(); lap("segmentDisplays")
    _ = PlaybackModel.dayActivity(db: db); lap("per-day activity (first)")
    _ = PlaybackModel.dayActivity(db: db); lap("per-day activity (kept)")
    let model = PlaybackModel(); model.database = db
    t = Date(); await model.load(folder: folder); lap("model.load")
    let screens = NSScreen.screens.compactMap(\.displayUUID)
    model.setUpScreens(main: NSScreen.main?.displayUUID, connected: screens); lap("setUpScreens")
    print("PROBE other screens", model.otherScreens.count)
    let firstTime = db.firstFrameTime() ?? 0
    let start = PlaybackModel.windowRange(around: firstTime + 3600)
    t = Date()
    let rows = db.framesAround(from: start.lowerBound, to: start.upperBound); lap("  window at the start (query)")
    print("PROBE start window frames", rows.reduce(0) { $0 + $1.times.count }, "segments", rows.count)
    _ = RecordingsLibrary.window(in: folder, db: db, from: start.lowerBound, to: start.upperBound); lap("  window at the start (with files)")
    try await Task.sleep(nanoseconds: 1_500_000_000)  // (what opening set going has finished)
    t = Date()
    model.seek(toTime: (db.firstFrameTime() ?? 0) + 3600)
    for _ in 0..<500 where !model.windowCovers((db.firstFrameTime() ?? 0) + 3600) { try await Task.sleep(nanoseconds: 2_000_000) }
    lap("moving the window to the start")
    try await Task.sleep(nanoseconds: 1_500_000_000)
    t = Date()
    model.seek(toTime: db.lastFrameTime() ?? 0)
    for _ in 0..<500 where !model.windowCovers(db.lastFrameTime() ?? 0) { try await Task.sleep(nanoseconds: 2_000_000) }
    lap("and back to the newest")
  }
}
