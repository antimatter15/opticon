import SQLite3
import XCTest
@testable import Opticon

/// Measures the schema as it is and the pack store prototype (`PackStoreLab.swift`) on a real, large
/// library. Opt in with OPTICON_BENCH_DIR=<folder with a copy of opticon.sqlite> (a copy: one test
/// deletes its last day, and the pack store is written beside it as `packs.sqlite`):
///
///   OPTICON_BENCH_DIR=<copy> swift test -c release -Xswiftc -enable-testing --filter PackStoreProbe
///
/// - `testWritesPerFrameAsTheSchemaIs`: the last day is deleted, then put back frame by frame through
///   `insertFrame` and `setText`, as capturing does; the write-ahead log is folded back before each
///   call, so its size after is what that call wrote. OPTICON_LAB_FRAMES=<n> frames (1,500).
/// - `testPackStoreOnARealLibrary`: builds the pack store from the index (a few minutes the first
///   time; OPTICON_PACK_POSITIONS=1 keeps word positions), then compares sizes, searches (the same
///   stretches must be found: words at random, queries with small words against the app's own
///   answer), the whole of what Playback asks, apps, titles and URLs, a sample of frames' boxes, and
///   what capturing (in the store, and in a file of their own for open recordings) and deleting write.
/// - `testOneQueryAsTheAppAnswersIt` (OPTICON_LAB_QUERY="…"): the app's own `searchAll` on the copy.
/// - `testWhatSealingWritesByHowTheIndexMerges` (OPTICON_PACK_MERGE=1): what sealing writes as a
///   part of the index fills, under FTS5's merge settings.
/// - `testWhatAPackIsMadeOf` (OPTICON_PACK_PARTS=1): how much of the packs is text, runs and boxes.
/// - `testSearchingWithNothingInTheFileCache` (OPTICON_PACK_COLD=1): searches of fresh clones of
///   both files, read from disk.
/// - `testMovingALibraryOver` (OPTICON_PACK_MOVE=1): the copy moved over in place, old tables dropped.
/// - `testDeletingAndAddingAgainLeavesSearchAsItWas` (OPTICON_PACK_CHURN=1): hundreds of recordings
///   deleted, added back and cut into, on a clone of the pack store; searches against the original.
/// - `testSealingFinishedRecordingsOutOfTheTables` (OPTICON_PACK_HYBRID=1): what sealing writes when
///   capturing is left as it is; for a copy whose tables hold only its newest recordings.
/// - `testSealingRealFramesMakesTheSightingsTheAppMade` (OPTICON_PACK_REWIND=1): for a library
///   imported from Rewind, sealing from Rewind's own per-frame OCR boxes against the app's spans.
final class PackStoreProbe: XCTestCase {
  /// A connection that may write, to keep open while a test reads `index` through read-only ones: a
  /// copy in write-ahead mode whose log isn't beside it (as the `sqlite3` tool leaves one) can't be
  /// opened by a connection that may only read, which can't make the log's files.
  private func held(_ index: String) -> OpaquePointer? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(index, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { sqlite3_close_v2(db); return nil }
    sqlite3_exec(db, "SELECT count(*) FROM sqlite_master", nil, nil, nil)
    return db
  }

  private func logSize(_ database: String) -> Int {
    var info = stat()
    return stat(database + "-wal", &info) == 0 ? Int(info.st_size) : 0
  }

  private func summary(_ v: [Int]) -> String {
    let s = v.sorted()
    guard !s.isEmpty else { return "nothing" }
    return String(format: "mean %.1f KB, median %.1f KB, 90th percentile %.1f KB", Double(s.reduce(0, +)) / Double(s.count) / 1024,
                  Double(s[s.count / 2]) / 1024, Double(s[s.count * 9 / 10]) / 1024)
  }

  private func rows(_ db: OpaquePointer?, _ statement: String, _ each: (OpaquePointer) -> Void) {
    var s: OpaquePointer?
    XCTAssertEqual(sqlite3_prepare_v2(db, statement, -1, &s, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    while sqlite3_step(s) == SQLITE_ROW { each(s!) }
    sqlite3_finalize(s)
  }

  /// Moves a copy of a library over, in place: packs and their index made in `opticon.sqlite`
  /// itself, then `lines`, `line_spans` and their indexes dropped and the file rebuilt. What the file
  /// is before and after, and how long it takes. Only with OPTICON_PACK_MOVE=1: it changes the copy.
  func testMovingALibraryOver() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_MOVE"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_MOVE=1")
    }
    let index = dir + "/opticon.sqlite"
    func megabytes() -> Double {
      var info = stat()
      return stat(index, &info) == 0 ? Double(info.st_size) / 1_048_576 : 0
    }
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(index, &db), SQLITE_OK)
    defer { sqlite3_close(db) }
    sqlite3_exec(db, "PRAGMA journal_mode = WAL", nil, nil, nil)
    let before = megabytes()
    var t = Date()
    try PackStore.build(from: index, to: index)
    let built = Date().timeIntervalSince(t)
    // A search each way while both are there: the same answer.
    let search = try PackStore.Search(path: index)
    for q in ["invoice", "github", "import numpy"] {
      let got = search.stretches(q), expected = PackStore.stretchesAsItIs(index: db, q)
      XCTAssertEqual(got.count, expected.count, q)
      XCTAssertTrue(zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }, q)
    }
    t = Date()
    var err: UnsafeMutablePointer<CChar>?
    XCTAssertEqual(sqlite3_exec(db, """
      DROP TRIGGER IF EXISTS lines_ai; DROP TRIGGER IF EXISTS lines_ad;
      DROP TABLE lines_fts; DROP TABLE line_spans; DROP TABLE lines;
      PRAGMA wal_checkpoint(TRUNCATE); VACUUM; PRAGMA wal_checkpoint(TRUNCATE);
      """, nil, nil, &err), SQLITE_OK, err.map { String(cString: $0) } ?? "")
    let tidied = Date().timeIntervalSince(t)
    print(String(format: "moved over in place: %.0f MB before, %.0f MB after; %.0f s to make the packs and their index, %.0f s to drop the old tables and rebuild the file",
                 before, megabytes(), built, tidied))
    rows(db, "SELECT name, round(sum(pgsize) / 1048576.0) FROM dbstat GROUP BY name HAVING sum(pgsize) > 20 * 1048576 ORDER BY 2 DESC") {
      print(String(format: "  %6.0f MB  %@", sqlite3_column_double($0, 1), String(cString: sqlite3_column_text($0, 0))))
    }
    XCTAssertEqual(try PackStore.Search(path: index).stretches("github").count, search.stretches("github").count)
  }

  /// The smallest change: capturing left as it is, and each finished recording sealed out of the
  /// tables into a pack (its `line_spans` rows deleted, and the lines nothing else shows). What each
  /// such sealing writes. For a copy whose tables hold only what isn't sealed yet (the newest day,
  /// say); only with OPTICON_PACK_HYBRID=1: it changes the copy.
  func testSealingFinishedRecordingsOutOfTheTables() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_HYBRID"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_HYBRID=1")
    }
    let index = dir + "/opticon.sqlite"
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(index, &db), SQLITE_OK)
    defer { sqlite3_close(db) }
    sqlite3_exec(db, "PRAGMA journal_mode = WAL", nil, nil, nil)
    let store = try PackStore.Store(path: index)
    try store.exec("PRAGMA wal_autocheckpoint = 0")
    var recordings: [(id: Int64, frames: Int)] = []
    rows(db, "SELECT segment_id, (SELECT count(*) FROM frames f WHERE f.segment_id = s.segment_id) FROM (SELECT DISTINCT segment_id FROM line_spans) s ORDER BY 1") {
      recordings.append((sqlite3_column_int64($0, 0), Int(sqlite3_column_int64($0, 1))))
    }
    let searches = ["github", "error", "the"]
    let before = searches.map { PackStore.stretchesAsItIs(index: db, $0) }
    var written: [Int] = [], frames = 0, seconds = 0.0
    for r in recordings {
      try store.exec("PRAGMA wal_checkpoint(TRUNCATE)")
      let t = Date()
      let made = try XCTUnwrap(PackStore.sealed(index: db, segment: r.id))
      try store.exec("BEGIN")
      try store.add(segment: r.id, frames: made.frames, made.sealed, inTransaction: true)
      // Its rows out of the tables, and the lines nothing else shows (the trigger takes them out of lines_fts).
      try store.exec("""
        CREATE TEMP TABLE gone AS SELECT DISTINCT line_id FROM line_spans WHERE segment_id = \(r.id);
        DELETE FROM line_spans WHERE segment_id = \(r.id);
        DELETE FROM lines WHERE id IN (SELECT line_id FROM gone) AND NOT EXISTS (SELECT 1 FROM line_spans WHERE line_id = lines.id);
        DROP TABLE gone;
        COMMIT;
        """)
      seconds += Date().timeIntervalSince(t)
      written.append(logSize(index))
      frames += r.frames
    }
    try store.exec("PRAGMA wal_checkpoint(TRUNCATE)")
    print(String(format: "%d recordings (%d frames) sealed out of the tables: %@ each (%.1f KB a frame), %.0f ms each", recordings.count, frames, summary(written),
                 Double(written.reduce(0, +)) / Double(max(frames, 1)) / 1024, seconds / Double(max(recordings.count, 1)) * 1000))
    var left = 0
    rows(db, "SELECT count(*) FROM line_spans") { left = Int(sqlite3_column_int64($0, 0)) }
    XCTAssertEqual(left, 0)
    // What was found in the tables is found in the packs.
    let search = try PackStore.Search(path: index)
    for (q, expected) in zip(searches, before) {
      let got = search.stretches(q)
      XCTAssertEqual(got.count, expected.count, q)
      XCTAssertTrue(zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }, q)
    }
  }

  /// Deletes a few hundred recordings spread over the library and adds them again, then deletes
  /// parts of others, and checks searches against a second copy that was left alone. (FTS5 takes a
  /// document out of a contentless index only if it's given the same text again, and says nothing
  /// if it isn't: this is what would show it.) Only with OPTICON_PACK_CHURN=1: it works on a clone of
  /// `packs.sqlite` beside it.
  func testDeletingAndAddingAgainLeavesSearchAsItWas() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_CHURN"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_CHURN=1")
    }
    let original = dir + "/packs.sqlite", copy = dir + "/packs-churn.sqlite"
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: copy + suffix) }
    _ = try PackStore.Store(path: original)  // (folds its log back as it closes)
    XCTAssertEqual(clonefile(original, copy, 0), 0)
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: copy + suffix) } }
    let store = try PackStore.Store(path: copy)
    let times = store.frameTimes()
    let ids = times.keys.sorted()
    let every = max(1, ids.count / 400)
    let chosen = ids.enumerated().filter { $0.offset % every == 3 }.map(\.element)
    var t = Date()
    var kept: [(id: Int64, frames: Int, raw: [UInt8])] = []
    for id in chosen {
      kept.append((id, times[id]!.count, try XCTUnwrap(store.pack(id))))
      try store.delete(segment: id)
    }
    let deleted = Date().timeIntervalSince(t)
    let gone = try PackStore.Search(path: copy)
    let reference = try PackStore.Search(path: original)
    let words = ["github", "error", "invoice", "python", "the", "import numpy", "chrome"]
    for q in words {
      let without = gone.stretches(q), all = reference.bits(q)
      // What's left is what the untouched copy finds outside the deleted recordings.
      let expected = PackStore.stretches(all.filter { !chosen.contains($0.key) }, times: reference.allTimes)
      XCTAssertEqual(without, expected, "after deleting: \(q)")
    }
    t = Date()
    for k in kept {
      let (lines, sightings) = PackStore.unpack(k.raw)
      var byLine = [[PackStore.Sighting]](repeating: [], count: lines.count)
      for s in sightings { byLine[s.line].append(s) }
      try store.add(segment: k.id, frames: k.frames, PackStore.seal(times: times[k.id]!, lines: zip(lines, byLine).map { ($0.0, $0.1) }))
    }
    let added = Date().timeIntervalSince(t)
    // Then part of each of another few hundred deleted, as the app deletes a stretch of time.
    var cut = 0
    let others = ids.enumerated().filter { $0.offset % every == 7 }.map(\.element)
    var removedFrames: [Int64: Swift.Range<Int>] = [:]
    for id in others {
      let frames = times[id]!
      guard frames.count >= 12 else { continue }
      let range = (frames.count / 3)..<(frames.count / 3 + 4)
      let shorter = PackStore.removing(range, collapsed: false, times: frames, pack: try XCTUnwrap(store.pack(id)))
      try store.replace(segment: id, frames: shorter.times.count, shorter.sealed)
      removedFrames[id] = range
      cut += 1
    }
    let after = try PackStore.Search(path: copy)
    var compared = 0
    for q in words {
      var expected = reference.bits(q)
      // In the untouched copy's answer, the frames that were cut out are cleared: before them and after
      // them are then separate stretches, as they are in the changed copy (compared by their times).
      for (id, range) in removedFrames {
        guard var b = expected[id] else { continue }
        for f in range {
          b.v[f >> 6] &= ~(1 << UInt64(f & 63))
          b.c[f >> 6] &= ~(1 << UInt64(f & 63))
        }
        if range.lowerBound > 0 { b.c[(range.lowerBound - 1) >> 6] &= ~(1 << UInt64((range.lowerBound - 1) & 63)) }
        expected[id] = b.isEmpty ? nil : b
      }
      let want = PackStore.stretches(expected, times: reference.allTimes), got = after.stretches(q)
      XCTAssertEqual(got.count, want.count, "after adding again and cutting: \(q)")
      XCTAssertTrue(zip(got, want).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }, q)
      compared += got.count
    }
    print(String(format: "%d recordings deleted (%.1f s) and added again (%.1f s), part of %d more cut out: %d searches still find the same %d stretches",
                 chosen.count, deleted, added, cut, words.count, compared))
  }

  /// Sealing from frames, on real ones: Rewind's database has what OCR read on every frame, a box at
  /// a time, and an index imported from it has the spans `TextDatabase` made of exactly that. Each
  /// of a few hundred of Rewind's videos is sealed from its frames' boxes and compared, sighting for
  /// sighting, with the same recording sealed from the index's spans. Only with OPTICON_PACK_REWIND=1
  /// (and a Rewind library where the importer looks): Rewind's database is decrypted into the bench
  /// folder for the test, and removed after.
  func testSealingRealFramesMakesTheSightingsTheAppMade() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_REWIND"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_REWIND=1")
    }
    let source = RewindImporter.defaultRewindFolder.appendingPathComponent("db-enc.sqlite3")
    guard FileManager.default.fileExists(atPath: source.path) else { throw XCTSkip("no Rewind library") }
    let fm = FileManager.default
    let snapshot = dir + "/rewind-snapshot.sqlite3", plain = dir + "/rewind.sqlite3"
    let scratch = [snapshot, snapshot + "-wal", plain]
    for f in scratch { try? fm.removeItem(atPath: f) }
    defer { for f in scratch { try? fm.removeItem(atPath: f) } }
    XCTAssertEqual(clonefile(source.path, snapshot, 0), 0)
    if fm.fileExists(atPath: source.path + "-wal") { XCTAssertEqual(clonefile(source.path + "-wal", snapshot + "-wal", 0), 0) }
    try SQLCipher.decrypt(database: URL(fileURLWithPath: snapshot), wal: URL(fileURLWithPath: snapshot + "-wal"), passphrase: RewindImporter.passphrase,
                          to: URL(fileURLWithPath: plain))
    let keep = held(dir + "/opticon.sqlite")
    defer { sqlite3_close_v2(keep) }
    var rewind: OpaquePointer?, index: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(plain, &rewind, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
    XCTAssertEqual(sqlite3_open_v2(dir + "/opticon.sqlite", &index, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
    defer {
      sqlite3_close_v2(rewind)
      sqlite3_close_v2(index)
    }
    // Videos every one of whose frames Rewind had text for (the app has since read the others itself).
    let every = ProcessInfo.processInfo.environment["OPTICON_LAB_EVERY"].flatMap(Int.init) ?? 40
    var videos: [Int64] = []
    rows(rewind, """
      SELECT v.id FROM video v WHERE v.id % \(every) = 0
        AND NOT EXISTS (SELECT 1 FROM frame f WHERE f.videoId = v.id AND NOT EXISTS (SELECT 1 FROM doc_segment d WHERE d.frameId = f.id))
      """) { videos.append(sqlite3_column_int64($0, 0)) }
    struct Seen: Hashable {
      var text: String
      var f0: Int, n: Int
      var x: UInt16, y: UInt16, w: UInt16, h: UInt16
    }
    func seen(_ sealed: PackStore.Sealed) -> [Seen: Int] {
      let (lines, sightings) = PackStore.unpack(sealed.bytes)
      var out: [Seen: Int] = [:]
      for s in sightings { out[Seen(text: lines[s.line], f0: s.f0, n: s.n, x: s.x, y: s.y, w: s.w, h: s.h), default: 0] += 1 }
      return out
    }
    var compared = 0, same = 0, sightings = 0, missing = 0, extra = 0, skipped = 0, shown = 0
    for video in videos {
      var ids: [Int64] = [], times: [TimeInterval] = []
      rows(rewind, "SELECT id, (julianday(createdAt) - 2440587.5) * 86400.0 FROM frame WHERE videoId = \(video) ORDER BY videoFrameIndex") {
        ids.append(sqlite3_column_int64($0, 0))
        times.append(sqlite3_column_double($0, 1))
      }
      guard let first = times.first, let low = ids.min(), let high = ids.max() else { continue }
      // The recording it became: the one that starts when the video does.
      var segment: Int64?
      rows(index, "SELECT id FROM segments WHERE start BETWEEN \(first - 0.01) AND \(first + 0.01)") { segment = sqlite3_column_int64($0, 0) }
      guard let segment, let expected = PackStore.sealed(index: index, segment: segment), expected.frames == ids.count else {
        skipped += 1
        continue
      }
      // Each frame's boxes: its text (the front window's, then the rest) cut where its nodes say, in UTF-16.
      var position: [Int64: Int] = [:]
      for (i, id) in ids.enumerated() { position[id] = i }
      var text = [[UInt16]?](repeating: nil, count: ids.count)
      rows(rewind, "SELECT d.frameId, c.c0, c.c1 FROM doc_segment d JOIN searchRanking_content c ON c.id = d.docid WHERE d.frameId BETWEEN \(low) AND \(high)") { row in
        guard let i = position[sqlite3_column_int64(row, 0)] else { return }
        var units: [UInt16] = []
        for column in [Int32(1), 2] {
          guard let p = sqlite3_column_text16(row, column) else { continue }
          units.append(contentsOf: UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt16.self), count: Int(sqlite3_column_bytes16(row, column)) / 2))
        }
        text[i] = units
      }
      var frames = [[(text: String, rect: CGRect)]?](repeating: nil, count: ids.count)
      for i in ids.indices where text[i] != nil { frames[i] = [] }
      rows(rewind, "SELECT frameId, textOffset, textLength, leftX, topY, width, height FROM node WHERE frameId BETWEEN \(low) AND \(high) ORDER BY frameId, id") { row in
        guard let i = position[sqlite3_column_int64(row, 0)], let units = text[i] else { return }
        let offset = Int(sqlite3_column_int64(row, 1)), length = Int(sqlite3_column_int64(row, 2))
        guard offset >= 0, length > 0, offset + length <= units.count else { return }
        frames[i]?.append((String(decoding: units[offset..<(offset + length)], as: UTF16.self),
                           CGRect(x: sqlite3_column_double(row, 3), y: sqlite3_column_double(row, 4),
                                  width: sqlite3_column_double(row, 5), height: sqlite3_column_double(row, 6))))
      }
      // (The importer puts a frame that isn't later than the one before a millisecond after it.)
      for i in times.indices.dropFirst() where times[i] <= times[i - 1] { times[i] = times[i - 1] + 0.001 }
      let got = seen(PackStore.seal(times: times, lines: PackStore.sightings(times: times, frames: frames))), want = seen(expected.sealed)
      compared += 1
      sightings += want.values.reduce(0, +)
      if got == want { same += 1 }
      for (s, n) in want { missing += max(0, n - (got[s] ?? 0)) }
      for (s, n) in got { extra += max(0, n - (want[s] ?? 0)) }
      if got != want, shown < 4 {
        shown += 1
        // (Positions and runs only: where the two differ, not what the text says.)
        for (s, n) in want where (got[s] ?? 0) < n { print("  video \(video): the app has  frames \(s.f0)+\(s.n) at \(s.x),\(s.y) size \(s.w)x\(s.h), \(s.text.count) characters") }
        for (s, n) in got where (want[s] ?? 0) < n { print("  video \(video): sealing has  frames \(s.f0)+\(s.n) at \(s.x),\(s.y) size \(s.w)x\(s.h), \(s.text.count) characters") }
      }
    }
    print(String(format: "%d of Rewind's videos sealed from their frames' boxes (%d sightings): %d come out sighting for sighting as the app made them; in the others, %d of the app's sightings aren't made and %d others are (%d videos left out: not found, or cut short)",
                 compared, sightings, same, missing, extra, skipped))
    XCTAssertGreaterThan(compared, 0)
    XCTAssertEqual(same, compared)
  }

  func testPackStoreOnARealLibrary() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let index = dir + "/opticon.sqlite", path = dir + "/packs.sqlite"
    func ms(_ since: Date) -> Double { Date().timeIntervalSince(since) * 1000 }
    let keep = held(index)
    defer { sqlite3_close_v2(keep) }

    if !FileManager.default.fileExists(atPath: path) {
      let t = Date()
      try PackStore.build(from: index, to: path) { done, of in
        if done % 2000 == 0 { print(String(format: "  %d of %d recordings, %.0f s", done, of, Date().timeIntervalSince(t))) }
      }
      print(String(format: "built the pack store in %.0f s", Date().timeIntervalSince(t)))
    }

    var old: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(index, &old, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
    defer { sqlite3_close_v2(old) }
    sqlite3_exec(old, "PRAGMA cache_size = -262144", nil, nil, nil)

    // Sizes: what the text and its indexes take, each way.
    func megabytes(_ db: OpaquePointer?, _ like: [String]) -> Double {
      var bytes = 0.0
      rows(db, "SELECT sum(pgsize) FROM dbstat WHERE " + like.map { "name LIKE '\($0)'" }.joined(separator: " OR ")) { bytes = sqlite3_column_double($0, 0) }
      return bytes / 1_048_576
    }
    let store = try PackStore.Store(path: path)
    print("\nsize, MB                       as it is    pack store")
    print(String(format: "  sightings and their indexes  %8.0f    %8.0f   (line_spans, spans_line_start, spans_seg | each recording's runs, boxes, text and times)",
                 megabytes(old, ["line_spans", "spans_%"]), megabytes(store.db, ["seg_%"])))
    print(String(format: "  lines and their index        %8.0f    %8.0f   (lines, its hash index, lines_fts | the index of each recording's lines)",
                 megabytes(old, ["lines", "lines_fts%", "sqlite_autoindex_lines%"]), megabytes(store.db, ["line_fts%"])))

    // Searches: the same stretches, and how long each takes (the best of three, then of two).
    var opening = Date()
    let search = try PackStore.Search(path: path)
    let firstOpening = ms(opening)
    opening = Date()
    _ = try PackStore.Search(path: path)
    print(String(format: "\nopening the store for searching (every frame's time and which run each number is, read into memory): %.0f ms, then %.0f ms", firstOpening, ms(opening)))
    // ("where mar": in one recording a line with the one ends at a frame and a line with the other begins at the next, a millisecond later.)
    let fixed = ["zxqvjk", "invoice", "kubernetes deployment yaml", "import numpy", "where mar", "arduino", "python", "error", "github", "google docs", "chrome",
                 "youtube.com", "the", "th"]
    var same = 0, total = 0
    func compare(_ q: String, show: Bool) -> (old: Double, new: Double) {
      var got: [PackStore.Stretch] = [], expected: [PackStore.Stretch] = []
      var new = Double.infinity, was = Double.infinity
      for _ in 0..<3 {
        let t = Date()
        got = search.stretches(q)
        new = min(new, ms(t))
      }
      for _ in 0..<(show ? 2 : 1) {
        let t = Date()
        expected = PackStore.stretchesAsItIs(index: old, q)
        was = min(was, ms(t))
      }
      let equal = got.count == expected.count && zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }
      total += 1
      if equal { same += 1 }
      if show || !equal {
        print(String(format: "  %-28@ %7d stretches %10.1f ms %10.1f ms%@", q as NSString, expected.count, was, new, equal ? "" : "   DIFFERENT (\(got.count))"))
      }
      return (was, new)
    }
    print("\nsearch                                              as it is   pack store")
    for q in fixed { _ = compare(q, show: true) }

    // Words at random from the library's own vocabulary, rare to very common, and pairs of them.
    sqlite3_exec(old, "CREATE VIRTUAL TABLE temp.vocabulary USING fts5vocab(main, 'lines_fts', 'row')", nil, nil, nil)
    let each = ProcessInfo.processInfo.environment["OPTICON_LAB_WORDS"].flatMap(Int.init) ?? 25
    var middling: [String] = []
    print("\nwords at random, by how many lines they're in (a search, on average)")
    for (name, low, high, count) in [("100,000+", 100_000, Int(Int32.max), min(each, 8)), ("10,000+", 10_000, 99_999, each), ("1,000+", 1000, 9999, each),
                                     ("100+", 100, 999, each), ("10+", 10, 99, each), ("under 10", 1, 9, each)] {
      var words: [String] = []
      rows(old, "SELECT term FROM temp.vocabulary WHERE doc BETWEEN \(low) AND \(high) AND length(term) BETWEEN 2 AND 24 AND term NOT GLOB '*[^a-z0-9]*' ORDER BY random() LIMIT \(count)") {
        words.append(String(cString: sqlite3_column_text($0, 0)))
      }
      var was = 0.0, new = 0.0
      for w in words {
        let t = compare(w, show: false)
        was += t.old
        new += t.new
      }
      if low >= 100, low < 100_000 { middling += words }
      if !words.isEmpty { print(String(format: "  %-28@ %7d words    %10.1f ms %10.2f ms", name as NSString, words.count, was / Double(words.count), new / Double(words.count))) }
    }
    middling.shuffle()
    var was = 0.0, new = 0.0
    let pairs = min(each, middling.count / 2)
    for i in 0..<pairs {
      let t = compare(middling[2 * i] + " " + middling[2 * i + 1], show: false)
      was += t.old
      new += t.new
    }
    if pairs > 0 { print(String(format: "  %-28@ %7d pairs    %10.1f ms %10.2f ms", "two words at once" as NSString, pairs, was / Double(pairs), new / Double(pairs))) }
    print("\(same) of \(total) searches found exactly the same stretches of time")
    XCTAssertEqual(same, total)

    // What Playback waits for: when the words were on screen (for the timeline) and a list of results,
    // each with a preview. As it is, `searchAll` (which also looks in app names, window titles and
    // URLs); the pack store's text search, the same look at apps, titles and URLs (asked of the index
    // as it is, as `searchAll` asks it), and a preview for each result from its recording's pack,
    // made by the app's own `preview`.
    if let app = TextDatabase.readOnly(folder: URL(fileURLWithPath: dir)) {
      // Queries with small words, looked for as the app does (`PackStore.Plan`): one small word among
      // others is left out; with several, some line must have most of the query's words close
      // together, which this index can't say (it doesn't keep a word's place), so the packs of the
      // recordings that have the words in one run are read. Against the app's own `matchingRanges`,
      // which also has when an app's name, a window's title or a URL matched: here, which contexts
      // match is asked of the index as it is, and when they were on screen of the store's runs.
      func contexts(matching q: String) -> Set<Int64> {
        var ids = Set<Int64>()
        guard let match = TextDatabase.ftsQuery(q) else { return ids }
        var s: OpaquePointer?
        sqlite3_prepare_v2(old, "SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?1 UNION SELECT id FROM contexts WHERE url LIKE ?2 ESCAPE '\\'", -1, &s, nil)
        sqlite3_bind_text(s, 1, match, -1, PackStore.transient)
        if let part = TextDatabase.urlPart(q) { sqlite3_bind_text(s, 2, TextDatabase.likePattern(part), -1, PackStore.transient) }
        while sqlite3_step(s) == SQLITE_ROW { ids.insert(sqlite3_column_int64(s, 0)) }
        sqlite3_finalize(s)
        return ids
      }
      search.small = MatchWords.small
      print("\nqueries with small words                 the app   pack store   (recordings whose packs are read)")
      var smallSame = 0
      let smallQueries = ["the invoice", "terms of service", "to be or not to be", "what is the", "how to get", "it is what it is", "one of the",
                          "state of the art", "out of memory", "this is not a drill", "you are not the owner of this"]
      for q in smallQueries {
        var appMs = Double.infinity, packMs = Double.infinity
        var expected: [PackStore.Stretch] = [], got: [PackStore.Stretch] = []
        for _ in 0..<2 {
          let t = Date()
          expected = app.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }
          appMs = min(appMs, ms(t))
        }
        for _ in 0..<3 {
          let t = Date()
          let ids = contexts(matching: q)
          let all = (PackStore.stretches(search.bits(q), times: search.allTimes, gap: -1)
                     + (ids.isEmpty ? [] : store.stretches(showingContexts: ids, times: search.allTimes))).sorted { $0.start < $1.start }
          got = []
          for r in all {
            if let last = got.last, r.start - last.end <= 5 {
              if r.end > last.end { got[got.count - 1].end = r.end }
            } else {
              got.append(r)
            }
          }
          packMs = min(packMs, ms(t))
        }
        let plan = PackStore.plan(PackStore.words(of: q), small: MatchWords.small)
        let read = plan.gathered.map { g in
          var among: Set<Int64>?
          for word in plan.words {
            let has = Set(search.bits(matching: "\"\(word)\"*").keys)
            among = among.map { $0.intersection(has) } ?? has
          }
          return search.bits(matching: g.near).keys.filter { among?.contains($0) ?? true }.count
        }
        let equal = got.count == expected.count && zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }
        if equal { smallSame += 1 }
        // A first look, when every word is small: only the newest few hundred of those recordings.
        var first = ""
        if let g = plan.gathered, plan.words.isEmpty {
          var firstMs = Double.infinity, results = 0
          for _ in 0..<3 {
            let t = Date()
            results = PackStore.hits(search.bits(gathered: g, newest: 256), times: search.allTimes).count
            firstMs = min(firstMs, ms(t))
          }
          first = String(format: "; the newest 256 of them: %d results after %.0f ms", results, firstMs)
        }
        print(String(format: "  %-30@ %6d stretches %8.0f ms %8.0f ms   %@%@%@", q as NSString, expected.count, appMs, packMs,
                     read.map { "(\($0))" } ?? "(none: the index alone)", first, equal ? "" : "   DIFFERENT: \(got.count) stretches"))
      }
      print("\(smallSame) of \(smallQueries.count) found exactly the same stretches of time as the app")
      XCTAssertEqual(smallSame, smallQueries.count)
      search.small = []

      print("\nthe whole search, results and previews      as it is             pack store")
      for q in ["invoice", "import numpy", "error", "github", "the"] {
        var appMs = Double.infinity, results = 0
        var timeline: [ClosedRange<TimeInterval>] = []
        for _ in 0..<2 {
          let t = Date()
          let found = app.searchAll(q)
          results = found.hits.count
          timeline = found.ranges
          appMs = min(appMs, ms(t))
        }
        let terms = TextDatabase.queryTerms(q)
        var packMs = Double.infinity, firstMs = Double.infinity, listed = 0, previews = 0
        var contexts: [PackStore.Stretch] = [], text: [PackStore.Stretch] = []
        for _ in 0..<3 {
          let t = Date()
          let bits = search.bits(q)
          _ = PackStore.stretches(bits, times: search.allTimes)
          let hits = PackStore.hits(bits, times: search.allTimes)
          // (Apps, titles and URLs: unchanged by any of this, so the same question of the same tables.)
          contexts = []
          if let match = TextDatabase.ftsQuery(q) {
            var s: OpaquePointer?
            sqlite3_prepare_v2(old, """
              SELECT f.time, f.segment_id FROM frames f
              WHERE f.context_id IN (SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?1
                                     UNION SELECT id FROM contexts WHERE url LIKE ?2 ESCAPE '\\')
              ORDER BY f.time
              """, -1, &s, nil)
            sqlite3_bind_text(s, 1, match, -1, PackStore.transient)
            if let part = TextDatabase.urlPart(q) { sqlite3_bind_text(s, 2, TextDatabase.likePattern(part), -1, PackStore.transient) }
            // (Frames a few seconds apart are one stretch, as `searchAll` takes them.)
            while sqlite3_step(s) == SQLITE_ROW {
              let time = sqlite3_column_double(s, 0)
              if let last = contexts.last, time - last.end <= 5 { contexts[contexts.count - 1].end = time } else { contexts.append(PackStore.Stretch(start: time, end: time)) }
            }
            sqlite3_finalize(s)
          }
          text = PackStore.stretches(bits, times: search.allTimes, gap: -1)
          var packs: [Int64: [UInt8]] = [:]
          previews = 0
          for (n, h) in hits.enumerated() {
            // (The first screenful of results is what's looked at first: when those are ready.)
            if n == 20 { firstMs = min(firstMs, ms(t)) }
            if packs[h.segment] == nil { packs[h.segment] = store.pack(h.segment) ?? [] }
            let onScreen = PackStore.boxes(in: packs[h.segment]!, at: h.frame).map { TextDatabase.TextBox(text: $0.text, rect: $0.rect) }
            let wanted = terms.map { Array($0.utf8) }
            let matching = onScreen.map(\.text).filter { text in
              var found = [Bool](repeating: false, count: wanted.count)
              Array(text.utf8).withUnsafeBufferPointer { PackStore.wordStarts($0, wanted, found: &found) }
              return found.contains(true)
            }
            if !TextDatabase.mark(TextDatabase.preview(lines: Array(matching.prefix(8)), terms: terms, onScreen: onScreen), terms: terms).isEmpty { previews += 1 }
          }
          listed = hits.count
          if hits.count <= 20 { firstMs = min(firstMs, ms(t)) }
          packMs = min(packMs, ms(t))
        }
        // What the timeline is given: the text's stretches and the contexts' together, as `searchAll` joins them.
        var joined: [PackStore.Stretch] = []
        for r in (text + contexts).sorted(by: { $0.start < $1.start }) {
          if let last = joined.last, r.start - last.end <= 5 {
            if r.end > last.end { joined[joined.count - 1].end = r.end }
          } else {
            joined.append(r)
          }
        }
        let sameTimeline = joined.count == timeline.count && zip(joined, timeline).allSatisfy { abs($0.start - $1.lowerBound) < 0.002 && abs($0.end - $1.upperBound) < 0.002 }
        XCTAssertTrue(sameTimeline, "the timeline for “\(q)”: \(joined.count) stretches against searchAll's \(timeline.count)")
        print(String(format: "  %-28@ %6d results %8.0f ms %7d results %7.0f ms   (the first 20 after %.0f ms; %d with a preview; the timeline's %d stretches %@)",
                     q as NSString, results, appMs, listed, packMs, firstMs, previews, timeline.count, sameTimeline ? "the same" : "DIFFERENT"))
      }
    }

    // Other things that read the whole index as it is: every frame's time (what Playback lists when it
    // opens), how much each day takes (Settings › Storage), the frame nearest a time.
    do {
      var t = Date()
      var count = 0
      rows(old, "SELECT s.id, s.path, f.time, f.frame_index, f.id FROM frames f JOIN segments s ON s.id = f.segment_id ORDER BY s.start, s.id, f.frame_index") { _ in count += 1 }
      let listOld = ms(t)
      t = Date()
      let allTimes = store.frameTimes()
      let listNew = ms(t)
      t = Date()
      var days = 0
      rows(old, "SELECT date(start, 'unixepoch', 'localtime'), count(*) FROM line_spans GROUP BY 1") { _ in days += 1 }
      let daysOld = ms(t)
      t = Date()
      var weight: [Int: Int] = [:]
      rows(store.db, "SELECT segment_id, sightings FROM seg_lines") {
        if let first = allTimes[sqlite3_column_int64($0, 0)]?.first { weight[Int(first / 86400), default: 0] += Int(sqlite3_column_int64($0, 1)) }
      }
      let daysNew = ms(t)
      let at = allTimes.values.first?.first ?? 0
      t = Date()
      rows(old, "SELECT s.path, f.frame_index, f.time FROM frames f JOIN segments s ON s.id = f.segment_id WHERE f.time <= \(at + 1000) ORDER BY f.time DESC LIMIT 1") { _ in }
      let nearOld = ms(t)
      print("\nother whole-index reads                    as it is     pack store")
      print(String(format: "  every frame's time (%d)        %8.0f ms %10.0f ms   (from seg_times; the app also asks each video's size)", count, listOld, listNew))
      print(String(format: "  text per day (%d days)             %8.0f ms %10.0f ms   (the packs' sizes by day)", days, daysOld, daysNew))
      print(String(format: "  the frame nearest a time           %8.0f ms            —   (looked up in the frame times already in memory)", nearOld))
    }

    // Frames: the table and its indexes as it is, against each recording's runs of contexts and the
    // table of which recordings each context is in; and a search of app names, titles and URLs each way.
    do {
      print(String(format: "\nframes, MB                     %8.0f    %8.1f   (frames and its indexes | seg_frames, context_segments; times are in seg_times)",
                   megabytes(old, ["frames", "frames\\_%' ESCAPE '\\", "sqlite_autoindex_frames%"]), megabytes(store.db, ["seg_frames", "context_segments"])))
      print("apps, titles and URLs                                as it is   by recording")
      for q in ["xcode", "github", "youtube.com", "chrome"] {
        guard let match = TextDatabase.ftsQuery(q) else { continue }
        func bind(_ s: OpaquePointer?) {
          sqlite3_bind_text(s, 1, match, -1, PackStore.transient)
          if let part = TextDatabase.urlPart(q) { sqlite3_bind_text(s, 2, TextDatabase.likePattern(part), -1, PackStore.transient) }
        }
        var was = Double.infinity, new = Double.infinity
        var expected: [PackStore.Stretch] = [], got: [PackStore.Stretch] = []
        for _ in 0..<3 {
          var t = Date()
          var s: OpaquePointer?
          sqlite3_prepare_v2(old, """
            SELECT f.time FROM frames f
            WHERE f.context_id IN (SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?1 UNION SELECT id FROM contexts WHERE url LIKE ?2 ESCAPE '\\')
            ORDER BY f.time
            """, -1, &s, nil)
          bind(s)
          expected = []
          while sqlite3_step(s) == SQLITE_ROW {
            let time = sqlite3_column_double(s, 0)
            if let last = expected.last, time - last.end <= 5 { expected[expected.count - 1].end = time } else { expected.append(PackStore.Stretch(start: time, end: time)) }
          }
          sqlite3_finalize(s)
          was = min(was, ms(t))
          t = Date()
          var ids = Set<Int64>()
          sqlite3_prepare_v2(old, "SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?1 UNION SELECT id FROM contexts WHERE url LIKE ?2 ESCAPE '\\'", -1, &s, nil)
          bind(s)
          while sqlite3_step(s) == SQLITE_ROW { ids.insert(sqlite3_column_int64(s, 0)) }
          sqlite3_finalize(s)
          got = store.stretches(showingContexts: ids, times: search.allTimes)
          new = min(new, ms(t))
        }
        let equal = got.count == expected.count && zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }
        XCTAssertTrue(equal, "apps, titles and URLs: \(q)")
        print(String(format: "  %-28@ %7d stretches %10.1f ms %10.1f ms%@", q as NSString, expected.count, was, new, equal ? "" : "   DIFFERENT (\(got.count))"))
      }
    }

    // A sample of frames: the boxes on screen, each way.
    var checked = 0, equal = 0, boxes = 0, packMs = 0.0, oldMs = 0.0
    var frames: [(segment: Int64, index: Int, time: Double)] = []
    rows(old, "SELECT segment_id, frame_index, time FROM frames WHERE id % 1999 = 0") { frames.append((sqlite3_column_int64($0, 0), Int(sqlite3_column_int64($0, 1)), sqlite3_column_double($0, 2))) }
    for f in frames {
      var expected: [PackStore.Box] = []
      var t = Date()
      rows(old, "SELECT l.text, s.x, s.y, s.w, s.h FROM line_spans s JOIN lines l ON l.id = s.line_id WHERE s.segment_id = \(f.segment) AND s.start <= \(f.time + 0.001) AND s.end >= \(f.time - 0.001)") {
        expected.append(PackStore.Box(text: String(cString: sqlite3_column_text($0, 0)),
                                      rect: CGRect(x: sqlite3_column_double($0, 1), y: sqlite3_column_double($0, 2), width: sqlite3_column_double($0, 3), height: sqlite3_column_double($0, 4))).packed)
      }
      oldMs += ms(t)
      t = Date()
      let got = store.boxes(segment: f.segment, frame: f.index)
      packMs += ms(t)
      checked += 1
      boxes += expected.count
      if got.count == expected.count, Set(got) == Set(expected) { equal += 1 }
    }
    print(String(format: "\n%d of %d frames have exactly the same boxes (%d boxes); a frame's boxes take %.2f ms as it is, %.2f ms from its pack", equal, checked, boxes,
                 oldMs / Double(max(checked, 1)), packMs / Double(max(checked, 1))))
    XCTAssertEqual(equal, checked)

    // Capturing: the newest recordings' frames again, as new recordings (each frame's text one row,
    // then the recording sealed), then those recordings deleted. The log is folded back before each.
    try store.exec("PRAGMA wal_autocheckpoint = 0")
    func fold() { try? store.exec("PRAGMA wal_checkpoint(TRUNCATE)") }
    var recordings: [(times: [Double], frames: [[PackStore.Box]?])] = []
    var newest: [Int64] = []
    rows(old, "SELECT id FROM segments ORDER BY start DESC LIMIT 12") { newest.append(sqlite3_column_int64($0, 0)) }
    for id in newest.reversed() {
      var spans: [(start: Double, end: Double, box: PackStore.Box)] = []
      rows(old, "SELECT l.text, s.x, s.y, s.w, s.h, s.start, s.end FROM line_spans s JOIN lines l ON l.id = s.line_id WHERE s.segment_id = \(id)") {
        spans.append((sqlite3_column_double($0, 5), sqlite3_column_double($0, 6),
                      PackStore.Box(text: String(cString: sqlite3_column_text($0, 0)),
                                    rect: CGRect(x: sqlite3_column_double($0, 1), y: sqlite3_column_double($0, 2), width: sqlite3_column_double($0, 3), height: sqlite3_column_double($0, 4)))))
      }
      var times: [Double] = []
      rows(old, "SELECT time FROM frames WHERE segment_id = \(id) ORDER BY frame_index") { times.append(sqlite3_column_double($0, 0) + 86400 * 365) }
      recordings.append((times, times.map { t in spans.filter { $0.start <= t - 86400 * 365 + 0.001 && $0.end >= t - 86400 * 365 - 0.001 }.map(\.box) }))
    }
    let first = store.scalar("SELECT max(segment_id) FROM seg_times") + 1
    var text: [Int] = [], sealing: [Int] = [], frameCount = 0
    var sealMs = 0.0
    for (n, r) in recordings.enumerated() {
      let segment = first + Int64(n)
      for (i, boxes) in r.frames.enumerated() {
        fold()
        try store.put(frame: i, of: segment, time: r.times[i], boxes: boxes ?? [])
        text.append(logSize(path))
        frameCount += 1
      }
      fold()
      let t = Date()
      try store.add(segment: segment, frames: r.times.count, PackStore.seal(times: r.times, frames: r.frames))
      sealMs += ms(t)
      sealing.append(logSize(path))
    }
    print("\nwritten by the pack store (\(frameCount) frames of \(recordings.count) recordings; the frame's own row is as it is, and not counted)")
    print("  per frame, when its text is stored: \(summary(text))")
    print(String(format: "  per recording, when it's sealed: %@ (%.1f KB a frame, %.0f ms each)", summary(sealing), Double(sealing.reduce(0, +)) / Double(max(frameCount, 1)) / 1024,
                 sealMs / Double(max(recordings.count, 1))))
    // The same frames into a file of their own for open recordings (`PackStore.Hot`): the frame's row
    // too, and its text as what changed since the frame before; by the size of the file's pages.
    print("  open recordings in a file of their own:   the frame's row   its text   cleared when sealed   in all, a frame")
    for pageSize in [4096, 1024, 512] {
      let file = dir + "/hot-\(pageSize).sqlite"
      for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file + suffix) }
      do {
        let hot = try PackStore.Hot(path: file, pageSize: pageSize)
        try hot.exec("PRAGMA wal_autocheckpoint = 0")
        var row = 0, changed = 0, cleared = 0
        for (n, r) in recordings.enumerated() {
          for (i, boxes) in r.frames.enumerated() {
            try hot.exec("PRAGMA wal_checkpoint(TRUNCATE)")
            try hot.captured(frame: i, of: Int64(n + 1), time: r.times[i])
            row += logSize(file)
            try hot.exec("PRAGMA wal_checkpoint(TRUNCATE)")
            try hot.read(frame: i, of: Int64(n + 1), boxes: boxes ?? [])
            changed += logSize(file)
          }
          try hot.exec("PRAGMA wal_checkpoint(TRUNCATE)")
          try hot.clear(Int64(n + 1))
          cleared += logSize(file)
        }
        let per = Double(max(frameCount, 1)) * 1024
        print(String(format: "    pages of %4d bytes %25.1f KB %8.1f KB %15.1f KB %15.1f KB", pageSize, Double(row) / per, Double(changed) / per, Double(cleared) / per,
                     Double(row + changed + cleared) / per))
      }
      for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file + suffix) }
    }
    // And with several frames to a commit (a page that several frames' rows are in is then written once).
    for every in [10, 60] {
      let file = dir + "/hot-every-\(every).sqlite"
      for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file + suffix) }
      do {
        let hot = try PackStore.Hot(path: file, pageSize: 1024)
        try hot.exec("PRAGMA wal_autocheckpoint = 0")
        var both = 0, cleared = 0
        for (n, r) in recordings.enumerated() {
          var i = 0
          while i < r.frames.count {
            try hot.exec("PRAGMA wal_checkpoint(TRUNCATE); BEGIN")
            for j in i..<min(i + every, r.frames.count) {
              try hot.captured(frame: j, of: Int64(n + 1), time: r.times[j])
              try hot.read(frame: j, of: Int64(n + 1), boxes: r.frames[j] ?? [])
            }
            try hot.exec("COMMIT")
            both += logSize(file)
            i += every
          }
          try hot.exec("PRAGMA wal_checkpoint(TRUNCATE)")
          try hot.clear(Int64(n + 1))
          cleared += logSize(file)
        }
        let per = Double(max(frameCount, 1)) * 1024
        print(String(format: "    pages of 1024 bytes, a commit every %2d frames: %.1f KB for a frame's row and text, %.1f KB cleared when sealed, %.1f KB a frame in all",
                     every, Double(both) / per, Double(cleared) / per, Double(both + cleared) / per))
      }
      for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file + suffix) }
    }
    fold()
    let t = Date()
    for n in recordings.indices { try store.delete(segment: first + Int64(n)) }
    print(String(format: "  deleting those %d recordings: %.0f ms, %.1f MB written", recordings.count, ms(t), Double(logSize(path)) / 1_048_576))
    fold()
    XCTAssertEqual(store.scalar("SELECT max(segment_id) FROM seg_times"), first - 1)
  }


  private struct Frame {
    var time: TimeInterval
    var boxes: [TextDatabase.TextBox]
  }

  /// What sealing writes over a part's life, by how FTS5 merges (OPTICON_PACK_MERGE=1; needs
  /// `packs.sqlite`). Each sealing is a transaction, which FTS5 writes as a new piece of its index;
  /// with four pieces of a size it starts merging them into one of the next size, a little with
  /// every write ('automerge', 4 unless told otherwise), so a word's postings are written again
  /// each time their piece is merged. Here the oldest 1,024 recordings fill a part of a new store
  /// under each setting: what that wrote, how big the part's index ends up, and how fast it answers.
  func testWhatSealingWritesByHowTheIndexMerges() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_MERGE"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_MERGE=1")
    }
    let original = dir + "/packs.sqlite", path = dir + "/packs-merge.sqlite"
    guard FileManager.default.fileExists(atPath: original) else { throw XCTSkip("no packs.sqlite: run testPackStoreOnARealLibrary first") }
    func remove() { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    defer { remove() }
    let source = try PackStore.Store(path: original, readOnly: true)
    let times = source.frameTimes()
    let ids = Array(times.keys.sorted().prefix(1024))
    print("\nwhat sealing writes, by how the index merges (\(ids.count) recordings filling a part, \(ids.reduce(0) { $0 + times[$1]!.count }) frames)")
    print("  automerge          a recording     a frame    the part's index      \"the\"   \"github\"")
    for automerge in [4, 8, 16, 0] {
      remove()
      var written = 0, frames = 0
      do {
        let store = try PackStore.Store(path: path)
        try store.exec("PRAGMA wal_autocheckpoint = 0")
        for (n, id) in ids.enumerated() {
          guard let raw = source.pack(id), let t = times[id] else { continue }
          let (lines, sightings) = PackStore.unpack(raw)
          var byLine = [[PackStore.Sighting]](repeating: [], count: lines.count)
          for s in sightings { byLine[s.line].append(s) }
          let sealed = PackStore.seal(times: t, lines: zip(lines, byLine).map { ($0.0, $0.1) })
          try store.exec("PRAGMA wal_checkpoint(TRUNCATE)")
          try store.add(segment: id, frames: t.count, sealed)
          written += logSize(path)
          frames += t.count
          // (The part's table is there once its first recording is.)
          if n == 0 {
            let part = store.scalar("SELECT max(part) FROM parts")
            try store.exec("INSERT INTO line_fts_\(part)(line_fts_\(part), rank) VALUES('automerge', \(automerge))")
          }
        }
        try store.exec("PRAGMA wal_checkpoint(TRUNCATE)")
      }
      var index = 0.0
      var db: OpaquePointer?
      XCTAssertEqual(sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
      rows(db, "SELECT sum(pgsize) FROM dbstat WHERE name LIKE 'line_fts%'") { index = sqlite3_column_double($0, 0) / 1_048_576 }
      let search = try PackStore.Search(path: path)
      func best(_ word: String) -> Double {
        var ms = Double.infinity
        for _ in 0..<7 {
          let t = Date()
          _ = search.bits(matching: "\"\(word)\"*")
          ms = min(ms, Date().timeIntervalSince(t) * 1000)
        }
        return ms
      }
      print(String(format: "  %-16@ %8.0f KB  %8.1f KB  %12.1f MB  %10.1f ms %8.1f ms", (automerge == 4 ? "4 (FTS5's own)" : automerge == 0 ? "none (16 at once)" : "\(automerge)") as NSString,
                   Double(written) / Double(ids.count) / 1024, Double(written) / Double(max(frames, 1)) / 1024, index, best("the"), best("github")))
      sqlite3_close_v2(db)
    }
  }

  /// Searches with nothing in the file cache (OPTICON_PACK_COLD=1; needs `packs.sqlite`): what a
  /// search of old history is like when the index hasn't been read lately. Each search is of a
  /// fresh clone of the file, which shares its blocks on disk and has nothing in memory, opened
  /// anew; the pack store's time includes opening it (frame times and the runs' numbers).
  func testSearchingWithNothingInTheFileCache() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_COLD"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_COLD=1")
    }
    let index = dir + "/opticon.sqlite", packs = dir + "/packs.sqlite"
    guard FileManager.default.fileExists(atPath: packs) else { throw XCTSkip("no packs.sqlite: run testPackStoreOnARealLibrary first") }
    _ = try PackStore.Store(path: packs)  // (folds its log back as it closes)
    func remove(_ file: String) { for suffix in ["", "-wal", "-shm", "-journal"] { try? FileManager.default.removeItem(atPath: file + suffix) } }
    func megabytesRead(_ db: OpaquePointer?) -> Double {
      var pages = 0.0, size = 0.0
      rows(db, "PRAGMA page_size") { size = sqlite3_column_double($0, 0) }
      var misses: Int32 = 0, high: Int32 = 0
      sqlite3_db_status(db, SQLITE_DBSTATUS_CACHE_MISS, &misses, &high, 0)
      pages = Double(misses)
      return pages * size / 1_048_576
    }
    // The store as sealing leaves it has each recording's times and runs' numbers wherever they were
    // written, among the packs; tidied (VACUUM), each table is in one stretch of the file.
    let tidy = dir + "/packs-tidy.sqlite"
    remove(tidy)
    var source: OpaquePointer?
    XCTAssertEqual(sqlite3_open(packs, &source), SQLITE_OK)
    XCTAssertEqual(sqlite3_exec(source, "VACUUM INTO '\(tidy)'", nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(source)))
    sqlite3_close_v2(source)
    defer { remove(tidy) }
    print("\nwith nothing in the file cache          as it is                 pack store: opening it, the search      tidied: opening it, the search")
    for q in ["invoice", "github", "the"] {
      let coldIndex = dir + "/cold-index.sqlite", coldPacks = dir + "/cold-packs.sqlite"
      remove(coldIndex)
      XCTAssertEqual(clonefile(index, coldIndex, 0), 0)
      var db: OpaquePointer?
      XCTAssertEqual(sqlite3_open(coldIndex, &db), SQLITE_OK)
      var t = Date()
      let expected = PackStore.stretchesAsItIs(index: db, q)
      let was = Date().timeIntervalSince(t) * 1000
      let read = megabytesRead(db)
      sqlite3_close_v2(db)
      remove(coldIndex)
      var timings: [(opening: Double, search: Double)] = []
      for file in [packs, tidy] {
        remove(coldPacks)
        XCTAssertEqual(clonefile(file, coldPacks, 0), 0)
        // (A connection that may write, for the ones that only read to be able to open the clone: see `held`.)
        let keep = held(coldPacks)
        t = Date()
        let search = try PackStore.Search(path: coldPacks)
        let opening = Date().timeIntervalSince(t) * 1000
        t = Date()
        let got = search.stretches(q)
        timings.append((opening, Date().timeIntervalSince(t) * 1000))
        sqlite3_close_v2(keep)
        XCTAssertTrue(got.count == expected.count && zip(got, expected).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }, q)
        remove(coldPacks)
      }
      print(String(format: "  %-10@ %7d stretches %8.0f ms (%4.0f MB read) %14.0f ms, %4.0f ms %22.0f ms, %4.0f ms", q as NSString, expected.count, was, read,
                   timings[0].opening, timings[0].search, timings[1].opening, timings[1].search))
    }
  }

  /// What a pack is made of (OPTICON_PACK_PARTS=1; needs `packs.sqlite`): in every twentieth
  /// recording, how much of the pack is the lines' text, their runs of frames, and the boxes, as
  /// they are and each compressed on its own.
  func testWhatAPackIsMadeOf() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], ProcessInfo.processInfo.environment["OPTICON_PACK_PARTS"] == "1" else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_PACK_PARTS=1")
    }
    let original = dir + "/packs.sqlite"
    guard FileManager.default.fileExists(atPath: original) else { throw XCTSkip("no packs.sqlite: run testPackStoreOnARealLibrary first") }
    let store = try PackStore.Store(path: original, readOnly: true)
    let ids = store.frameTimes().keys.sorted().enumerated().filter { $0.offset % 20 == 0 }.map(\.element)
    var raw = [0, 0, 0], packed = [0, 0, 0], whole = 0, lines = 0, sightings = 0
    // The boxes again with fewer bits to a position (13 as the store has them: 1/8192 of the screen).
    let precisions = [13, 12, 11, 10]
    var coarser = [Int](repeating: 0, count: precisions.count), coarserRaw = [Int](repeating: 0, count: precisions.count)
    for id in ids {
      guard let bytes = store.pack(id), !bytes.isEmpty else { continue }
      let unpacked = PackStore.unpack(bytes).sightings
      for (p, bits) in precisions.enumerated() {
        // (As sealing writes them: each of x, y, width and height as its difference from the same line's
        // sighting before, or for a line's first from the first of the line before.)
        var w = PackStore.Writer()
        for field in 0..<4 {
          var previous = 0, previousFirst = 0, line = -1
          for s in unpacked {
            let step = [s.x, s.y, s.w, s.h][field]
            let v = Int(step) >> (16 - bits)
            if s.line != line {
              previous = previousFirst
              previousFirst = v
              line = s.line
            }
            let d = v - previous
            w.varint(d >= 0 ? 2 * d : -2 * d - 1)
            previous = v
          }
        }
        coarserRaw[p] += w.bytes.count
        coarser[p] += PackStore.compress(w.bytes).count
      }
      // (As `PackStore.unpack` reads it: the lines' text, then each line's runs, then four columns of boxes.)
      let (textEnd, runsEnd): (Int, Int) = bytes.withUnsafeBufferPointer { buf in
        var r = PackStore.Reader(buf.baseAddress!, count: buf.count)
        let n = r.varint()
        lines += n
        for _ in 0..<n { r.at += r.varint() }
        let textEnd = r.at
        for _ in 0..<n {
          let runs = r.varint()
          sightings += runs
          for _ in 0..<runs {
            _ = r.varint()
            _ = r.varint()
          }
        }
        return (textEnd, r.at)
      }
      for (k, range) in [0..<textEnd, textEnd..<runsEnd, runsEnd..<bytes.count].enumerated() {
        raw[k] += range.count
        packed[k] += PackStore.compress(Array(bytes[range])).count
      }
      whole += PackStore.compress(bytes).count
    }
    let mb = 1_048_576.0
    print(String(format: "\nwhat a pack is made of (%d recordings: %d lines, %d sightings)        as it is    compressed on its own", ids.count, lines, sightings))
    for (k, name) in ["the lines' text", "their runs of frames", "the boxes"].enumerated() {
      print(String(format: "  %-22@ %10.1f MB (%2.0f%%) %10.1f MB (%2.0f%%)   %.1f bytes a %@", name as NSString, Double(raw[k]) / mb, 100 * Double(raw[k]) / Double(raw.reduce(0, +)),
                   Double(packed[k]) / mb, 100 * Double(packed[k]) / Double(packed.reduce(0, +)), Double(packed[k]) / Double(k == 0 ? lines : sightings), k == 0 ? "line" : "sighting"))
    }
    print(String(format: "  %-22@ %10.1f MB       %10.1f MB         (%.1f MB compressed as one, as the store keeps it)", "in all" as NSString, Double(raw.reduce(0, +)) / mb,
                 Double(packed.reduce(0, +)) / mb, Double(whole) / mb))
    print("  the boxes, by how finely a position is kept (a step of the screen's width or height):")
    for (p, bits) in precisions.enumerated() {
      print(String(format: "    %2d bits (1/%d)  %10.1f MB       %10.1f MB   %.1f bytes a sighting", bits, 1 << bits, Double(coarserRaw[p]) / mb, Double(coarser[p]) / mb,
                   Double(coarser[p]) / Double(max(sightings, 1))))
    }
  }

  /// One query, as the app itself answers it on the copy (OPTICON_LAB_QUERY="…"): to look into a
  /// search that came out differently.
  func testOneQueryAsTheAppAnswersIt() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], let q = ProcessInfo.processInfo.environment["OPTICON_LAB_QUERY"] else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_LAB_QUERY")
    }
    let keep = held(dir + "/opticon.sqlite")
    defer { sqlite3_close_v2(keep) }
    let app = try XCTUnwrap(TextDatabase.readOnly(folder: URL(fileURLWithPath: dir)))
    let t = Date()
    let found = app.searchAll(q)
    print(String(format: "“%@”: %d results, %d stretches on the timeline, %.0f ms", q, found.hits.count, found.ranges.count, Date().timeIntervalSince(t) * 1000))
  }

  func testWritesPerFrameAsTheSchemaIs() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let folder = URL(fileURLWithPath: dir)
    let limit = ProcessInfo.processInfo.environment["OPTICON_LAB_FRAMES"].flatMap(Int.init) ?? 1500
    var sql: OpaquePointer?
    XCTAssertEqual(sqlite3_open(folder.appendingPathComponent("opticon.sqlite").path, &sql), SQLITE_OK)
    defer { sqlite3_close(sql) }
    // (A copy made with VACUUM INTO isn't in write-ahead mode, and can't be put in it once two
    // connections are open: the app's own would fail to, quietly, and there'd be no log to measure.)
    var mode = ""
    func rows(_ statement: String, _ each: (OpaquePointer) -> Void) {
      var s: OpaquePointer?
      XCTAssertEqual(sqlite3_prepare_v2(sql, statement, -1, &s, nil), SQLITE_OK, String(cString: sqlite3_errmsg(sql)))
      while sqlite3_step(s) == SQLITE_ROW { each(s!) }
      sqlite3_finalize(s)
    }

    rows("PRAGMA journal_mode = WAL") { mode = String(cString: sqlite3_column_text($0, 0)) }
    XCTAssertEqual(mode, "wal")

    // The last day's recordings, each frame with the boxes that were on screen at it.
    var day = ""
    rows("SELECT substr(path, 1, 11) FROM segments ORDER BY start DESC LIMIT 1") { day = String(cString: sqlite3_column_text($0, 0)) }
    var recordings: [(path: String, start: TimeInterval, frames: [Frame])] = []
    var ids: [Int64] = []
    rows("SELECT id, path, start FROM segments WHERE substr(path, 1, 11) = '\(day)' ORDER BY start") {
      ids.append(sqlite3_column_int64($0, 0))
      recordings.append((String(cString: sqlite3_column_text($0, 1)), sqlite3_column_double($0, 2), []))
    }
    var total = 0
    for (n, id) in ids.enumerated() where total < limit {
      var spans: [(start: Double, end: Double, box: TextDatabase.TextBox)] = []
      rows("SELECT l.text, s.x, s.y, s.w, s.h, s.start, s.end FROM line_spans s JOIN lines l ON l.id = s.line_id WHERE s.segment_id = \(id)") {
        spans.append((sqlite3_column_double($0, 5), sqlite3_column_double($0, 6),
                      TextDatabase.TextBox(text: String(cString: sqlite3_column_text($0, 0)),
                                           rect: CGRect(x: sqlite3_column_double($0, 1), y: sqlite3_column_double($0, 2),
                                                        width: sqlite3_column_double($0, 3), height: sqlite3_column_double($0, 4)))))
      }
      rows("SELECT time FROM frames WHERE segment_id = \(id) ORDER BY frame_index") { s in
        let t = sqlite3_column_double(s, 0)
        recordings[n].frames.append(Frame(time: t, boxes: spans.filter { $0.start <= t + 0.001 && $0.end >= t - 0.001 }.map(\.box)))
      }
      total += recordings[n].frames.count
    }
    recordings.removeAll { $0.frames.isEmpty }

    let db = try XCTUnwrap(TextDatabase(folder: folder))
    var t = Date()
    db.deleteSegments(pathPrefix: day)
    print(String(format: "deleted %@ (%d recordings) in %.1f s; replaying %d frames of %d recordings", day, ids.count,
                 Date().timeIntervalSince(t), total, recordings.count))

    let log = folder.appendingPathComponent("opticon.sqlite-wal").path
    // (Asked of the file each time: a URL keeps the size it was first told.)
    func logged() -> Int {
      var info = stat()
      return stat(log, &info) == 0 ? Int(info.st_size) : 0
    }
    var refused = 0
    func fold() {
      var busy: Int32 = 0
      rows("PRAGMA wal_checkpoint(TRUNCATE)") { busy = sqlite3_column_int($0, 0) }
      if busy != 0 || logged() != 0 { refused += 1 }
    }
    var captured: [Int] = [], read: [Int] = [], boxes = 0
    // Which pages each `setText` wrote (their numbers are in the log's frame headers): named at the end.
    var written: [Int: Int] = [:]
    func notePages() {
      guard let fd = FileHandle(forReadingAtPath: log) else { return }
      defer { try? fd.close() }
      var at: UInt64 = 32
      let size = UInt64(logged())
      while at + 24 + 4096 <= size {
        try? fd.seek(toOffset: at)
        guard let head = try? fd.read(upToCount: 4), head.count == 4 else { break }
        written[Int(head[0]) << 24 | Int(head[1]) << 16 | Int(head[2]) << 8 | Int(head[3]), default: 0] += 1
        at += 24 + 4096
      }
    }
    t = Date()
    for r in recordings {
      for (i, f) in r.frames.enumerated() {
        fold()
        let id = try XCTUnwrap(db.insertFrame(segmentPath: r.path, segmentStart: r.start, index: i, time: f.time, context: nil))
        captured.append(logged())
        fold()
        db.setText(frameID: id, boxes: f.boxes)
        read.append(logged())
        notePages()
        boxes += f.boxes.count
      }
    }
    fold()
    // What those pages are now (a page can have changed hands since, so this is close, not exact).
    sqlite3_exec(sql, "CREATE TEMP TABLE written(pageno INTEGER PRIMARY KEY, times INTEGER)", nil, nil, nil)
    for (page, times) in written { sqlite3_exec(sql, "INSERT INTO written VALUES (\(page), \(times))", nil, nil, nil) }
    var shares: [(String, Int)] = []
    // (dbstat read through once, each of its pages looked up among those written: the other way
    // round it's read through once per page.)
    rows("SELECT d.name, sum(w.times) FROM dbstat d CROSS JOIN written w ON w.pageno = d.pageno GROUP BY 1 ORDER BY 2 DESC") {
      shares.append((String(cString: sqlite3_column_text($0, 0)), Int(sqlite3_column_int64($0, 1))))
    }
    let allPages = max(1, shares.reduce(0) { $0 + $1.1 })
    print("pages written by setText, by what they belong to now:")
    for (name, pages) in shares where pages * 100 >= allPages { print(String(format: "  %5.1f%%  %@", Double(pages) * 100 / Double(allPages), name)) }
    func summary(_ v: [Int]) -> String {
      let s = v.sorted()
      return String(format: "mean %.1f KB, median %.1f KB, 90th percentile %.1f KB", Double(s.reduce(0, +)) / Double(s.count) / 1024,
                    Double(s[s.count / 2]) / 1024, Double(s[s.count * 9 / 10]) / 1024)
    }
    print(String(format: "%d frames, %.0f boxes a frame, replayed in %.0f s", read.count, Double(boxes) / Double(read.count), Date().timeIntervalSince(t)))
    if refused > 0 { print("the log couldn't be folded back \(refused) times: these sizes can't be trusted") }
    print("written per frame when captured (insertFrame): \(summary(captured))")
    print("written per frame when its text is stored (setText): \(summary(read))")
    print(String(format: "in all: %.1f KB a frame, %.0f MB for the %d frames", Double(captured.reduce(0, +) + read.reduce(0, +)) / Double(read.count) / 1024,
                 Double(captured.reduce(0, +) + read.reduce(0, +)) / 1_048_576, read.count))
  }
}
