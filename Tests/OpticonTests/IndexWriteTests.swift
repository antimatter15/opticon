import SQLite3
import XCTest
@testable import Opticon

final class IndexWriteTests: XCTestCase {
  func testExtendingScreenCommitsImmediatelyWithoutRewritingHistoricalIndexPages() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    // (How the tables the text began in are written: with them, whatever the tests are run with.)
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .legacy))
    var sql: OpaquePointer?
    XCTAssertEqual(sqlite3_open(db.url.path, &sql), SQLITE_OK)
    defer { sqlite3_close(sql) }
    func execute(_ statement: String) {
      XCTAssertEqual(sqlite3_exec(sql, statement, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(sql)))
    }
    let seed = try XCTUnwrap(db.insertFrame(segmentPath: "seed", segmentStart: 0, index: 0, time: 0, context: nil))
    db.setText(frameID: seed, boxes: (1...5000).map {
      TextDatabase.TextBox(text: "word-\($0)", rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.04))
    })
    execute("""
      BEGIN;
      DELETE FROM line_spans; DELETE FROM frames; DELETE FROM segments;
      WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000)
      INSERT INTO segments(id,path,start) SELECT i, 'seg-'||i, i*1800 FROM n;
      WITH RECURSIVE n(i) AS (VALUES(0) UNION ALL SELECT i+1 FROM n WHERE i<99999)
      INSERT INTO line_spans(line_id,segment_id,start,end,x,y,w,h)
      SELECT (i%100*7919+i/100*3)%5000+1, i/100+1, (i/100+1)*1800, (i/100+1)*1800+10, .1,.2,.3,.04 FROM n;
      COMMIT;
      """)
    let boxes = (0..<100).map { i in
      TextDatabase.TextBox(text: "word-\((i * 7919 + 999 * 3) % 5000 + 1)", rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.04))
    }
    let time = 1_800_012.0
    let id = try XCTUnwrap(db.insertFrame(segmentPath: "seg-1000", segmentStart: 1_800_000, index: 0, time: time, context: nil))
    execute("PRAGMA wal_checkpoint(TRUNCATE)")
    db.setText(frameID: id, boxes: boxes)
    let bytes = try folder
      .appendingPathComponent("opticon.sqlite-wal").resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    XCTAssertLessThan(bytes, 100_000, "one screen should not rewrite the historical line index")
    // An independent reader sees all endpoints immediately, with no timer, flush or orderly shutdown.
    let reader = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    XCTAssertEqual(reader.boxes(segmentPath: "seg-1000", frameIndex: 0).count, 100)
    XCTAssertFalse(reader.searchAll(boxes[0].text).hits.isEmpty)
    // Out-of-order OCR still extends the indexed start as well as the end.
    let earlier = try XCTUnwrap(db.insertFrame(segmentPath: "seg-1000", segmentStart: 1_800_000, index: 1, time: 1_799_998, context: nil))
    db.setText(frameID: earlier, boxes: boxes)
    XCTAssertEqual(reader.boxes(segmentPath: "seg-1000", frameIndex: 1).count, 100)
  }
}
