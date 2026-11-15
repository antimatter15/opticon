import SQLite3
import XCTest
@testable import Opticon

final class RecentSegmentsTests: XCTestCase {
  private func folder() throws -> URL {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-recent-\(UUID())")
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: f) }
    return f
  }

  func testMatchesFullListingWithMissingEmptyTiedAndTrimmedSegments() throws {
    let f = try folder(), db = try XCTUnwrap(TextDatabase(folder: f))
    func add(_ path: String, _ start: Double, _ times: [Double], exists: Bool = true) throws {
      db.addSegment(path: path, start: start, times: times)
      if exists { try Data().write(to: f.appendingPathComponent(path)) }
    }
    try add("old.mp4", 10, [10, 20])
    try add("prefix-deleted.mp4", 1, [1000, 1002])
    try add("empty.mp4", 9999, [])
    try add("tie-a.mp4", 100, [1000, 1004])
    try add("tie-b.mp4", 100, [1000, 1008])
    try add("active.mp4", 1001, [1001, 1003])
    for i in 0..<70 { try add("missing-\(i).mp4", 2000 + Double(i), [2000 + Double(i)], exists: false) }
    let all = RecordingsLibrary.loadSegments(in: f, db: db)
    for limit in [0, 1, 3, 4, 8] {
      let recent = RecordingsLibrary.loadRecentSegments(in: f, db: db, limit: limit)
      XCTAssertEqual(recent.map(\.url), Array(all.suffix(limit)).map(\.url))
      XCTAssertEqual(recent.map(\.frameTimes), Array(all.suffix(limit)).map(\.frameTimes))
    }
    let active: Set<String> = ["active.mp4"]
    let expected = all.suffix(3 + active.count).filter { !active.contains($0.url.lastPathComponent) }
    let actual = RecordingsLibrary.loadRecentSegments(in: f, db: db, limit: 3 + active.count)
      .filter { !active.contains($0.url.lastPathComponent) }
    XCTAssertEqual(actual.map(\.url), expected.map(\.url))
  }

  func testLargeHistoryReadsOnlyRecentFrameArrays() throws {
    let f = try folder(), db = try XCTUnwrap(TextDatabase(folder: f))
    var sql: OpaquePointer?
    XCTAssertEqual(sqlite3_open(db.url.path, &sql), SQLITE_OK)
    defer { sqlite3_close(sql) }
    let statement = """
      BEGIN;
      WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000)
      INSERT INTO segments(id,path,start) SELECT i,'seg-'||i||'.mp4',i*1800 FROM n;
      WITH RECURSIVE n(i) AS (VALUES(0) UNION ALL SELECT i+1 FROM n WHERE i<899999)
      INSERT INTO frames(segment_id,frame_index,time,ocr_state) SELECT i/900+1,i%900,1800+i*2,1 FROM n;
      COMMIT;
      """
    XCTAssertEqual(sqlite3_exec(sql, statement, nil, nil, nil), SQLITE_OK)
    for i in 1...1000 { try Data().write(to: f.appendingPathComponent("seg-\(i).mp4")) }
    let start = Date()
    let result = RecordingsLibrary.loadRecentSegments(in: f, db: db, limit: 3)
    let recentMS = Date().timeIntervalSince(start) * 1000
    let fullStart = Date()
    let expected = Array(RecordingsLibrary.loadSegments(in: f, db: db).suffix(3))
    let fullMS = Date().timeIntervalSince(fullStart) * 1000
    XCTAssertEqual(result.map(\.url), expected.map(\.url))
    XCTAssertEqual(result.map(\.frameTimes), expected.map(\.frameTimes))
    XCTAssertEqual(result.reduce(0) { $0 + $1.frameTimes.count }, 2700)
    print("900k-frame history recent selection ms", recentMS, "full history ms", fullMS)
  }
}
