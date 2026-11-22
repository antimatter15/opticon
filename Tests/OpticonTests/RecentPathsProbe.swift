import XCTest
@testable import Opticon

/// Opt-in (OPTICON_RECENT_PROBE=1): the newest recordings on the real library, and how long finding them takes.
final class RecentPathsProbe: XCTestCase {
  @MainActor func testRecentPaths() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_RECENT_PROBE"] == "1")
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: Settings.shared.storageFolder))
    for (limit, offset) in [(4, 0), (32, 0), (32, 32), (300, 0)] {
      let t = Date()
      let paths = db.recentSegmentPaths(limit: limit, offset: offset)
      print(String(format: "PROBE recent %d+%d: %.1f ms", limit, offset, Date().timeIntervalSince(t) * 1000), paths.prefix(4))
    }
    // The same as the old query (every recording's first frame, sorted).
    let old = db.queue.sync { db.query("""
      SELECT path FROM (SELECT s.id, s.path, s.start,
        coalesce((SELECT f.time FROM main.frames f WHERE f.segment_id=s.id ORDER BY f.frame_index LIMIT 1),
                 (SELECT f.time FROM recent.frames f WHERE f.segment_id=s.id ORDER BY f.frame_index LIMIT 1)) AS first_time
        FROM segments s) WHERE first_time IS NOT NULL ORDER BY first_time DESC, start DESC, id DESC LIMIT 2000
      """, []) { db.string($0, 0) ?? "" } }
    let new = db.recentSegmentPaths(limit: 1000) + db.recentSegmentPaths(limit: 1000, offset: 1000)
    print("PROBE same as before:", old == new, old.count, new.count, zip(old, new).enumerated().first { $0.element.0 != $0.element.1 } as Any)
    let t = Date()
    let path = try XCTUnwrap(db.recentSegmentPaths(limit: 2).last)
    let times = db.frameTimes(segmentPath: path)
    print(String(format: "PROBE frameTimes %d: %.1f ms", times.count, Date().timeIntervalSince(t) * 1000), times == times.sorted())
  }
}
