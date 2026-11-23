import XCTest
@testable import Opticon

/// Opt-in (OPTICON_AROUND_PROBE=1): on the real library, the frames around several times are what the old query, through
/// the frames' table, found (every recording, its first frame's number and its frames' times).
final class FramesAroundProbe: XCTestCase {
  @MainActor func testMatchesTheTable() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_AROUND_PROBE"] == "1")
    let folder = Settings.shared.storageFolder
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    let first = try XCTUnwrap(db.firstFrameTime()), last = try XCTUnwrap(db.lastFrameTime())
    let path = folder.appendingPathComponent("opticon.sqlite").path
    for i in 0...8 {
      let mid = first + (last - first) * Double(i) / 8
      let range = PlaybackModel.windowRange(around: mid)
      let t = Date()
      let rows = db.framesAround(from: range.lowerBound, to: range.upperBound)
      let ms = Date().timeIntervalSince(t) * 1000
      // The old query on the index's own frames, by the sqlite3 shell.
      let p = Process(), out = Pipe()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
      p.arguments = ["file:\(path)?mode=ro", """
        SELECT s.id, min(f.frame_index), count(*), group_concat(f.time, ',') FROM (SELECT * FROM main.frames ORDER BY segment_id, frame_index) f
        JOIN main.segments s ON s.id = f.segment_id
        WHERE f.segment_id IN (SELECT DISTINCT segment_id FROM main.frames WHERE time BETWEEN \(range.lowerBound) AND \(range.upperBound))
        GROUP BY s.id ORDER BY s.start, s.id
        """]
      p.standardOutput = out
      try p.run()
      let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      p.waitUntilExit()
      let old = text.split(separator: "\n").map { line -> (Int64, Int, [Double]) in
        let c = line.split(separator: "|")
        return (Int64(c[0])!, Int(c[1])!, c[3].split(separator: ",").map { Double($0)! })
      }
      let mine = rows.filter { r in old.contains { $0.0 == r.id } }
      XCTAssertEqual(mine.map(\.id), old.map(\.0), "recordings at \(mid)")
      XCTAssertEqual(mine.map(\.firstIndex), old.map(\.1), "first frames at \(mid)")
      XCTAssertEqual(mine.map(\.times), old.map(\.2), "times at \(mid)")
      print(String(format: "PROBE around %d: %d recordings (%d open), %d frames, %.1f ms", i, mine.count, rows.count - mine.count,
                   mine.reduce(0) { $0 + $1.times.count }, ms))
    }
  }
}
