import SQLite3
import XCTest
@testable import Opticon

/// Playback on a made-up library of millions of frames (OPTICON_PLAYBACK_SCALE=<frames>, e.g. 5000000): a year of
/// days, recordings of 100 frames 2 s apart, placeholder files. How long opening takes, and moving far off.
final class PlaybackScaleProbe: XCTestCase {
  @MainActor func testOpeningAtScale() async throws {
    guard let n = ProcessInfo.processInfo.environment["OPTICON_PLAYBACK_SCALE"].flatMap(Int.init) else {
      throw XCTSkip("set OPTICON_PLAYBACK_SCALE=<frames>")
    }
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-scale-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var t = Date()
    func lap(_ s: String) { print(String(format: "SCALE %-34@ %8.1f ms", s as NSString, Date().timeIntervalSince(t) * 1000)); t = Date() }
    _ = try XCTUnwrap(TextDatabase(folder: folder))  // the schema

    // Recordings of 100 frames, spread over a year: one every (year / recordings) seconds, during the day.
    let perRecording = 100, recordings = n / perRecording
    let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000)).timeIntervalSince1970
    let spacing = 365 * 86_400.0 / Double(recordings)
    var db: OpaquePointer?
    sqlite3_open(folder.appendingPathComponent("opticon.sqlite").path, &db)
    sqlite3_exec(db, "BEGIN", nil, nil, nil)
    var seg: OpaquePointer?, frame: OpaquePointer?
    sqlite3_prepare_v2(db, "INSERT INTO segments(id, path, start) VALUES (?,?,?)", -1, &seg, nil)
    sqlite3_prepare_v2(db, "INSERT INTO frames(id, segment_id, frame_index, time, ocr_state) VALUES (?,?,?,?,1)", -1, &frame, nil)
    let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"
    var dirs = Set<String>(), id: Int64 = 0
    for r in 0..<recordings {
      let s = start + Double(r) * spacing
      let dir = day.string(from: Date(timeIntervalSince1970: s))
      let path = "\(dir)/\(r).mp4"
      if dirs.insert(dir).inserted { try FileManager.default.createDirectory(at: folder.appendingPathComponent(dir), withIntermediateDirectories: true) }
      FileManager.default.createFile(atPath: folder.appendingPathComponent(path).path, contents: Data([0]))
      sqlite3_bind_int64(seg, 1, Int64(r + 1)); sqlite3_bind_text(seg, 2, path, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      sqlite3_bind_double(seg, 3, s); sqlite3_step(seg); sqlite3_reset(seg)
      for k in 0..<perRecording {
        id += 1
        sqlite3_bind_int64(frame, 1, id); sqlite3_bind_int64(frame, 2, Int64(r + 1)); sqlite3_bind_int64(frame, 3, Int64(k))
        sqlite3_bind_double(frame, 4, s + Double(k) * 2); sqlite3_step(frame); sqlite3_reset(frame)
      }
    }
    sqlite3_finalize(seg); sqlite3_finalize(frame)
    sqlite3_exec(db, "COMMIT", nil, nil, nil)
    sqlite3_close(db)
    lap("made \(id) frames, \(recordings) recordings")

    let index = try XCTUnwrap(TextDatabase(folder: folder))
    lap("open index")
    _ = index.firstFrameTime(); lap("  first frame")
    let lastTime = index.lastFrameTime() ?? 0; lap("  last frame")
    _ = index.segmentDisplays(); lap("  recordings' displays")
    let around = PlaybackModel.windowRange(around: lastTime)
    _ = index.framesAround(from: around.lowerBound, to: around.upperBound); lap("  the window's frames (query)")
    _ = RecordingsLibrary.window(in: folder, db: index, from: around.lowerBound, to: around.upperBound); lap("  the window (with files)")
    _ = index.frameTimes(since: lastTime - 3600); lap("  an hour of frame times")
    print("SCALE version", index.structureVersion)
    let model = PlaybackModel()
    model.database = index
    let before = Self.residentMB()
    await model.load(folder: folder)
    lap("Playback opens (window: \(model.frames.count) frames)")
    print(String(format: "SCALE memory for the window           %8.1f MB", Self.residentMB() - before))
    t = Date()
    for _ in 0..<6000 where model.dayActivity.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
    lap("per-day activity (background, first): \(model.dayActivity.count) days")
    print("SCALE version", index.structureVersion)
    for k in 1...3 { t = Date(); _ = PlaybackModel.dayActivity(db: index); lap("per-day activity (kept, \(k))") }
    let target = start + 30 * 86_400
    t = Date()
    model.seek(toTime: target)
    for _ in 0..<2000 where !model.windowCovers(target) { try await Task.sleep(nanoseconds: 1_000_000) }
    lap("moving the window 11 months back")
    t = Date()
    let everything = Date(timeIntervalSince1970: start)...Date(timeIntervalSince1970: start + 366 * 86_400)
    await model.estimate(everything)
    lap("delete card: counting all of it (\(model.deleteFigures(everything)?.frames ?? -1) frames)")
    t = Date()
    let range = Date(timeIntervalSince1970: start + 100 * 86_400)...Date(timeIntervalSince1970: start + 107 * 86_400)
    await model.estimate(range)
    lap("delete card: a week outside the window")
  }

  static func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
  }
}
