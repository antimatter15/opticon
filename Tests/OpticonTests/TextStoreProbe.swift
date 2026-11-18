import SQLite3
import XCTest
@testable import Opticon

/// The move of the text on screen into packs (`TextStore.swift`) on a real, large library. Opt in
/// with OPTICON_BENCH_DIR=<folder with a copy of opticon.sqlite> (a copy: it's changed):
///
///   OPTICON_BENCH_DIR=<copy> swift test -c release -Xswiftc -enable-testing --filter TextStoreProbe
///
/// - `testShadowOnARealLibrary`: opens the copy in shadow, seals every recording that's ready (as
///   the indexer's idle loop would, one after another), then searches as Playback does and waits
///   for each search's comparison with the packs. Nothing may differ.
/// - `testMovingARealLibraryToPacks` (OPTICON_BENCH_TABLES=<folder with another copy, left as it
///   is>): the copy in OPTICON_BENCH_DIR, sealed in shadow already, is opened asking for packs: it
///   moves over (the old tables dropped, the file rebuilt). Then both are asked the same things.
/// - `testAsTheAppDoesItUnlessToldOtherwise` (OPTICON_LAB_DEFAULT=1): a copy that still has the
///   old tables, opened as the app opens it: sealed as the idle loop would, moved over, then
///   every recording sealed again from its own pack as after a change of format, the emptied
///   parts of the index dropped and the file made again. On a copy already moved over: only
///   what the idle loop does next (how long it's opened in is the thing to see).
/// - On a copy already moved over (and OPTICON_BENCH_TABLES): `testAskingInSQLAgainstTheOldTables`
///   (what agents ask, each way: the same rows, how long), `testWhatCapturingWritesInPacks`,
///   `testAskingWithARecordingOpen`, `testWhereAScreenTextQueryGoes`, `testWhatReadingARecordingCosts`.
final class TextStoreProbe: XCTestCase {
  /// What capturing writes with the text in packs (OPTICON_BENCH_TABLES as above; OPTICON_LAB_FRAMES
  /// frames, 1,500 unless said): the newest recordings of the copy left in tables are captured
  /// again into the copy in packs, frame by frame through `insertFrame` and `setText` as the
  /// recorder and the indexer call them, with the app and window each frame had. Both files'
  /// write-ahead logs are folded back before each call, so their sizes after are what it wrote.
  /// Then each recording is sealed, the same way.
  func testWhatCapturingWritesInPacks() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], let other = ProcessInfo.processInfo.environment["OPTICON_BENCH_TABLES"] else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_BENCH_TABLES")
    }
    let limit = ProcessInfo.processInfo.environment["OPTICON_LAB_FRAMES"].flatMap(Int.init) ?? 1500
    let folder = URL(fileURLWithPath: dir)
    let packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertEqual(packs.storeMode, .packs)
    let tables = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: other), mode: .legacy))
    func logSize(_ name: String) -> Int {
      var info = stat()
      return stat(folder.appendingPathComponent(name + "-wal").path, &info) == 0 ? Int(info.st_size) : 0
    }
    func fold() {
      packs.queue.sync {
        packs.exec("PRAGMA wal_checkpoint(TRUNCATE)")
        packs.exec("PRAGMA recent.wal_checkpoint(TRUNCATE)")
      }
    }
    packs.queue.sync { _ = packs.exec("PRAGMA wal_autocheckpoint = 0") }
    func summary(_ v: [Int]) -> String {
      let s = v.sorted()
      guard !s.isEmpty else { return "nothing" }
      return String(format: "mean %.1f KB, median %.1f KB, 90th percentile %.1f KB", Double(s.reduce(0, +)) / Double(s.count) / 1024,
                    Double(s[s.count / 2]) / 1024, Double(s[s.count * 9 / 10]) / 1024)
    }
    var rowIndex: [Int] = [], rowOpen: [Int] = [], textIndex: [Int] = [], textOpen: [Int] = [], sealIndex: [Int] = [], sealOpen: [Int] = []
    var frames = 0, recordings = 0
    var sealMs = 0.0
    for path in tables.recentSegmentPaths(limit: 40).reversed() where frames < limit {
      let times = tables.frameTimes(segmentPath: path)
      let again = "again/" + path
      for (i, time) in times.enumerated() {
        let context = tables.context(segmentPath: path, frameIndex: i)
        let boxes = tables.boxes(segmentPath: path, frameIndex: i)
        fold()
        let id = try XCTUnwrap(packs.insertFrame(segmentPath: again, segmentStart: times[0] + 1e9, index: i, time: time + 1e9, context: context))
        rowIndex.append(logSize("opticon.sqlite"))
        rowOpen.append(logSize("opticon-recent.sqlite"))
        fold()
        packs.setText(frameID: id, boxes: boxes)
        textIndex.append(logSize("opticon.sqlite"))
        textOpen.append(logSize("opticon-recent.sqlite"))
      }
      frames += times.count
      recordings += 1
      packs.markCompacted(segmentPath: again)
      fold()
      let t = Date()
      XCTAssertTrue(packs.sealNext())
      sealMs += Date().timeIntervalSince(t) * 1000
      sealIndex.append(logSize("opticon.sqlite"))
      sealOpen.append(logSize("opticon-recent.sqlite"))
    }
    fold()
    print("\nwritten with the text in packs (\(frames) frames of \(recordings) recordings captured again)")
    print("  a frame's row:   the open recordings' file \(summary(rowOpen)); the index \(summary(rowIndex))")
    print("  a frame's text:  the open recordings' file \(summary(textOpen)); the index \(summary(textIndex))")
    let perFrame = { (v: [Int]) in Double(v.reduce(0, +)) / Double(max(frames, 1)) / 1024 }
    print(String(format: "  sealing a recording: the index %@; the open recordings' file %@ (%.0f ms each)", summary(sealIndex), summary(sealOpen), sealMs / Double(max(recordings, 1))))
    print(String(format: "  in all, a frame: %.1f KB for its row, %.1f KB for its text, %.1f KB when its recording is sealed: %.1f KB",
                 perFrame(rowIndex) + perFrame(rowOpen), perFrame(textIndex) + perFrame(textOpen), perFrame(sealIndex) + perFrame(sealOpen),
                 perFrame(rowIndex) + perFrame(rowOpen) + perFrame(textIndex) + perFrame(textOpen) + perFrame(sealIndex) + perFrame(sealOpen)))
    // What was captured again is found again, and then taken out.
    XCTAssertFalse(packs.searchAll("the").hits.isEmpty)
    packs.deleteSegments(pathPrefix: "again/")
    fold()
  }

  /// What a statement costs while a recording is open (its lines aren't in the index: they're read
  /// from its frames): OPTICON_LAB_FRAMES frames (900 unless said: half an hour) of the copy left
  /// in tables are captured again into the copy in packs as one recording, left open, and
  /// statements are asked each of a connection just opened, as a tool run from a terminal asks.
  func testAskingWithARecordingOpen() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], let other = ProcessInfo.processInfo.environment["OPTICON_BENCH_TABLES"] else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_BENCH_TABLES")
    }
    let limit = ProcessInfo.processInfo.environment["OPTICON_LAB_FRAMES"].flatMap(Int.init) ?? 900
    let folder = URL(fileURLWithPath: dir)
    let packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertEqual(packs.storeMode, .packs)
    let tables = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: other), mode: .legacy))
    func ask(_ sql: String) -> (answer: String, ms: Double) {
      var best = Double.infinity
      var answer = "?"
      for _ in 0..<3 {
        let t = Date()
        guard let index = AgentIndex(folder: folder) else { return ("?", 0) }
        answer = (try? index.run(sql))?.rows.first?.first.flatMap { $0 } ?? "?"
        best = min(best, Date().timeIntervalSince(t) * 1000)
      }
      return (answer, best)
    }
    let statements = ["SELECT count(*) FROM segments", "SELECT count(*) FROM screen_text WHERE query = '\"kubernetes deployment\"'",
                      "SELECT count(*) FROM screen_text WHERE query = 'kubernetes'", "SELECT count(*) FROM screen_text WHERE query = 'the' AND start >= 3000000000",
                      "SELECT count(*) FROM screen_text WHERE query = 'the' AND start >= 2000000000",
                      "SELECT count(*) FROM (SELECT text FROM screen_text WHERE query = 'the' ORDER BY start DESC LIMIT 30)",
                      "SELECT count(*) FROM screen_text WHERE start >= 2000000000"]
    let before = statements.map { ask($0) }
    var frames = 0
    let again = "again/open.mp4"
    var start = 0.0
    for path in tables.recentSegmentPaths(limit: 40).reversed() where frames < limit {
      let times = tables.frameTimes(segmentPath: path)
      if frames == 0 { start = times[0] + 1e9 }
      for (i, time) in times.enumerated() where frames < limit {
        let id = try XCTUnwrap(packs.insertFrame(segmentPath: again, segmentStart: start, index: frames, time: start + Double(frames) * 2,
                                                 context: tables.context(segmentPath: path, frameIndex: i)))
        packs.setText(frameID: id, boxes: tables.boxes(segmentPath: path, frameIndex: i))
        frames += 1
      }
    }
    packs.queue.sync {
      packs.exec("PRAGMA wal_checkpoint(TRUNCATE)")
      packs.exec("PRAGMA recent.wal_checkpoint(TRUNCATE)")
    }
    let after = statements.map { ask($0) }
    print("\na statement asked of a connection just opened, with nothing open, and with a recording of \(frames) frames open:")
    for (i, sql) in statements.enumerated() {
      print(String(format: "  %6.2f ms  %6.2f ms   %@  (%@, %@)", before[i].ms, after[i].ms, sql, before[i].answer, after[i].answer))
    }
    packs.deleteSegments(pathPrefix: "again/")
    packs.queue.sync {
      packs.exec("PRAGMA wal_checkpoint(TRUNCATE)")
      packs.exec("PRAGMA recent.wal_checkpoint(TRUNCATE)")
    }
  }

  /// What agents ask in SQL, asked of a copy on the old tables (OPTICON_BENCH_TABLES) and of one
  /// in packs (OPTICON_BENCH_DIR), each through `agentSQL` in this process, warm (the best of
  /// three): the same rows, and how long each takes. OPTICON_BENCH_QUERIES: FTS5 queries with `|`
  /// between them.
  func testAskingInSQLAgainstTheOldTables() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], let other = ProcessInfo.processInfo.environment["OPTICON_BENCH_TABLES"] else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_BENCH_TABLES")
    }
    let new = try XCTUnwrap(TextDatabase.readOnly(folder: URL(fileURLWithPath: dir)))
    guard new.storeMode == .packs else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    let old = try XCTUnwrap(TextDatabase.readOnly(folder: URL(fileURLWithPath: other), mode: .legacy))
    let queries = ProcessInfo.processInfo.environment["OPTICON_BENCH_QUERIES"]?.components(separatedBy: "|")
      ?? ["kubernetes", "invoice", "\"kubernetes deployment\"", "kubernetes deploy*", "invoice OR receipt", "NEAR(import numpy, 3)", "\"terms of service\"",
          "\"to be or not to be\"", "\"pull request\" OR \"merge request\"", "error NOT github", "\"of the\"", "github", "the", "th*"]
    let week = try XCTUnwrap(old.agentSQL("SELECT max(time) - 7 * 86400, max(time) FROM frames").rows.first).compactMap { $0 }
    /// How a statement is asked each way: the old tables' and `screen_text`'s.
    let shapes: [(name: String, old: String, new: String, rows: Int, ordered: Bool)] = [
      ("how many rows",
       "SELECT count(*) FROM line_spans WHERE line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH '?')",
       "SELECT count(*) FROM screen_text WHERE query = '?'", 10, false),
      ("the newest 30, as the skill asks",
       """
       SELECT sp.start, sp.end, l.text, s.path, c.app, c.window FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id
       JOIN segments s ON s.id = sp.segment_id
       LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = sp.segment_id AND time >= sp.start ORDER BY time LIMIT 1)
       LEFT JOIN contexts c ON c.id = f.context_id
       WHERE lines_fts MATCH '?' ORDER BY sp.start DESC LIMIT 30
       """,
       """
       SELECT st.start, st."end", st.text, s.path, c.app, c.window FROM screen_text st
       JOIN segments s ON s.id = st.segment_id
       LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = st.segment_id AND time >= st.start ORDER BY time LIMIT 1)
       LEFT JOIN contexts c ON c.id = f.context_id
       WHERE st.query = '?' ORDER BY st.start DESC LIMIT 30
       """, 30, true),
      ("every row, with its text",
       "SELECT sp.segment_id, sp.start, sp.end, l.text FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id WHERE lines_fts MATCH '?'",
       "SELECT segment_id, start, \"end\", text FROM screen_text WHERE query = '?'", 200_000, false),
      ("every row, with its text and place",
       // (A place to a hundredth of the screen here: a pack keeps it to 1/8192, and the two round apart now and then at a thousandth.)
       "SELECT sp.segment_id, sp.start, l.text, round(sp.x + sp.y + sp.w + sp.h, 2) FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id WHERE lines_fts MATCH '?'",
       "SELECT segment_id, start, text, round(x + y + w + h, 2) FROM screen_text WHERE query = '?'", 200_000, false),
      ("the last week's rows, with their text",
       "SELECT sp.segment_id, sp.start, sp.end, l.text FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id WHERE lines_fts MATCH '?' AND sp.end >= \(week[0]) AND sp.start <= \(week[1])",
       "SELECT segment_id, start, \"end\", text FROM screen_text WHERE query = '?' AND \"end\" >= \(week[0]) AND start <= \(week[1])", 200_000, false),
    ]
    func ask(_ db: TextDatabase, _ sql: String, _ rows: Int) -> (rows: [String], more: Bool, ms: Double)? {
      var best = Double.infinity
      var answer: TextDatabase.SQLAnswer?
      for _ in 0..<3 {
        let t = Date()
        guard let a = try? db.agentSQL(sql, maxRows: rows) else { return nil }
        best = min(best, Date().timeIntervalSince(t) * 1000)
        answer = a
      }
      // (Times to the millisecond: a pack's are the frames' own, a span's what was written then.)
      return (answer!.rows.map { $0.map { v in v.flatMap { Double($0) }.map { $0 > 1_000_000 ? String(format: "%.3f", $0) : String(format: "%.3f", $0) } ?? v ?? "NULL" }.joined(separator: "|") }, answer!.more, best)
    }
    var slower: [String] = [], different: [String] = []
    print(String(format: "%-34@ %-38@ %9@ %12@ %12@", "query" as NSString, "asked for" as NSString, "rows" as NSString, "old tables" as NSString, "screen_text" as NSString))
    for q in queries {
      let escaped = q.replacingOccurrences(of: "'", with: "''")
      for shape in shapes {
        guard let a = ask(old, shape.old.replacingOccurrences(of: "'?'", with: "'\(escaped)'"), shape.rows),
          let b = ask(new, shape.new.replacingOccurrences(of: "'?'", with: "'\(escaped)'"), shape.rows)
        else {
          XCTFail("couldn't ask “\(q)” (\(shape.name))")
          continue
        }
        // The same rows: in the same order where it's asked for (by time alone: which of two at one time comes first isn't said);
        // all of them where they're all given (else only how many were).
        var same = a.rows.count == b.rows.count && a.more == b.more
        if same, shape.ordered {
          same = a.rows.map { $0.split(separator: "|").first ?? "" } == b.rows.map { $0.split(separator: "|").first ?? "" }
        } else if same, !a.more {
          let x = a.rows.sorted(), y = b.rows.sorted()
          same = x == y
          if !same, shape.name.hasSuffix("place") {
            // (All but the place the same, and the places within a hundredth: a line at two places at once, by place.)
            func parts(_ row: String) -> (String, Double) {
              let cut = row.lastIndex(of: "|") ?? row.startIndex
              return (String(row[..<cut]), Double(row[row.index(after: cut)...]) ?? 0)
            }
            let px = x.map(parts).sorted { $0 < $1 }, py = y.map(parts).sorted { $0 < $1 }
            same = zip(px, py).allSatisfy { $0.0 == $1.0 && abs($0.1 - $1.1) <= 0.0101 }
            if !same, let first = zip(px, py).first(where: { !($0.0 == $1.0 && abs($0.1 - $1.1) <= 0.0101) }) {
              print("    (the first unlike: \(first.0.0.suffix(60)) at \(first.0.1) from the tables, \(first.1.0.suffix(60)) at \(first.1.1) from screen_text)")
            }
          }
        }
        if !same { different.append("“\(q)”, \(shape.name): \(a.rows.count)\(a.more ? "+" : "") rows from the tables, \(b.rows.count)\(b.more ? "+" : "") from screen_text") }
        let count = shape.rows == 10 ? a.rows.first ?? "" : "\(a.rows.count)\(a.more ? "+" : "")"
        let mark = b.ms > a.ms * 1.1 && b.ms - a.ms > 0.3 ? "  slower" : ""
        if !mark.isEmpty { slower.append("“\(q)”, \(shape.name): \(String(format: "%.2f", a.ms)) ms from the tables, \(String(format: "%.2f", b.ms)) from screen_text") }
        print(String(format: "%-34@ %-38@ %9@ %9.2f ms %9.2f ms%@%@", q as NSString, shape.name as NSString, count as NSString, a.ms, b.ms, mark, same ? "" : "  DIFFERENT"))
      }
    }
    // What's on screen at a moment, for many moments (a join asks it row after row).
    let moments = try old.agentSQL("SELECT segment_id, time FROM frames WHERE id % 9973 = 0 LIMIT 250").rows.map { ($0[0] ?? "", $0[1] ?? "") }
    var tookOld = Double.infinity, tookNew = Double.infinity
    var seen = 0, unlike = 0
    for _ in 0..<3 {
      var t = Date()
      var x: [[String]] = []
      for m in moments {
        x.append(((try? old.agentSQL("SELECT l.text FROM line_spans sp JOIN lines l ON l.id = sp.line_id WHERE sp.segment_id = \(m.0) AND sp.start <= \(m.1) + 0.001 AND sp.end >= \(m.1) - 0.001", maxRows: 10_000))?.rows ?? []).map { $0[0] ?? "" }.sorted())
      }
      tookOld = min(tookOld, Date().timeIntervalSince(t) * 1000)
      t = Date()
      var y: [[String]] = []
      for m in moments {
        y.append(((try? new.agentSQL("SELECT text FROM screen_text WHERE segment_id = \(m.0) AND start <= \(m.1) + 0.001 AND \"end\" >= \(m.1) - 0.001", maxRows: 10_000))?.rows ?? []).map { $0[0] ?? "" }.sorted())
      }
      tookNew = min(tookNew, Date().timeIntervalSince(t) * 1000)
      seen = x.reduce(0) { $0 + $1.count }
      unlike = zip(x, y).filter { $0 != $1 }.count
    }
    print(String(format: "what's on screen at each of %d moments (%d lines): %.1f ms from the tables, %.1f ms from screen_text; %d of them differ", moments.count, seen, tookOld, tookNew, unlike))
    if unlike > 0 { different.append("\(unlike) moments' lines") }
    print("\(different.count) answers differ; \(slower.count) took longer from screen_text than from the tables")
    for line in different + slower { print("  " + line) }
    XCTAssertTrue(different.isEmpty)
  }

  /// Where the time of a `screen_text` query goes, a step at a time (OPTICON_BENCH_DIR: a copy in packs).
  func testWhereAScreenTextQueryGoes() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: URL(fileURLWithPath: dir)))
    guard db.storeMode == .packs else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    _ = try db.agentSQL("SELECT count(*) FROM screen_text WHERE query = 'warm'")
    func best(_ body: () -> Void) -> Double {
      var best = Double.infinity
      for _ in 0..<5 {
        let t = DispatchTime.now().uptimeNanoseconds
        body()
        best = min(best, Double(DispatchTime.now().uptimeNanoseconds - t) / 1_000_000)
      }
      return best
    }
    for q in ["\"kubernetes deployment\"", "kubernetes deploy*", "kubernetes", "invoice", "error NOT github"] {
      let e = q.replacingOccurrences(of: "'", with: "''")
      var lines: [Int64] = []
      var places: [PackStore.Place] = []
      var rows = 0
      let whole = best { rows = Int((try? db.agentSQL("SELECT count(*) FROM screen_text WHERE query = '\(e)'"))?.rows.first?.first.flatMap { $0 } ?? "") ?? -1 }
      let nothing = best { _ = try? db.agentSQL("SELECT count(*) FROM segments WHERE id = 1") }
      let search = try XCTUnwrap(db.queue.sync { db.currentPackSearch() })
      let finding = best { _ = db.queue.sync { db.currentPackSearch() } }
      let asking = best { lines = (try? search.lines(matching: q)) ?? [] }
      let open = best { _ = db.queue.sync { db.openRecordings() } }
      let numbering = search.numbering
      let grouping = best { places = numbering.recordings(of: lines).map { numbering.places[$0.recording] } }
      let store = try XCTUnwrap(db.queue.sync { db.packReader })
      let reading = best { db.queue.sync { for p in places { _ = PackStore.Recording(p, in: store) } } }
      let times = best { db.queue.sync { for p in places { _ = store.times(of: p.segment) } } }
      let kept = best { db.queue.sync { for p in places { _ = db.cachedRecording(p.segment) } } }
      let together = best { search.perform(places.count) { i, store in _ = PackStore.Recording(places[i], in: store) } }
      let boxes = best { db.queue.sync { for p in places { _ = store.boxes(of: p.segment) } } }
      let boxesTogether = best { search.perform(places.count) { i, store in _ = store.boxes(of: places[i].segment) } }
      print(String(format: "    (%d recordings' runs on one connection %.2f ms, on several at once %.2f; their boxes %.2f and %.2f)", places.count, reading, together, boxes, boxesTogether))
      let agents = try XCTUnwrap(AgentIndex(folder: URL(fileURLWithPath: dir)))
      let plan = best {
        let r = ScreenTextTable.Reading(owner: agents)
        r.query = q
        r.wantsText = false
        r.wantsBoxes = false
        r.wantsTimes = false
        r.plan(only: nil)
      }
      let all = best {
        let r = ScreenTextTable.Reading(owner: agents)
        r.query = q
        r.wantsText = false
        r.wantsBoxes = false
        r.wantsTimes = false
        r.plan(only: nil)
        r.at = -1
        while r.advance() {}
      }
      print(String(format: "%@: %d rows of %d lines in %d recordings\n    the whole statement %.2f ms (a statement that reads no text: %.2f)\n    the search at hand %.3f, the index asked %.2f, open recordings %.3f, lines to recordings %.3f; planned in all %.2f\n    each recording's runs %.2f (kept ones looked up: %.2f), its times %.2f; planned and every row read %.2f",
                   q, rows, lines.count, places.count, whole, nothing, finding, asking, open, grouping, plan, reading, kept, times, all))
    }
  }

  /// What reading a sealed recording back costs, a piece at a time (OPTICON_BENCH_DIR: a copy in packs).
  func testWhatReadingARecordingCosts() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: URL(fileURLWithPath: dir)))
    guard db.storeMode == .packs else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    let places = try XCTUnwrap(db.queue.sync { db.currentPackSearch()?.numbering.places })
    let some = stride(from: 0, to: places.count, by: max(1, places.count / 300)).map { places[$0] }
    func time(_ what: String, _ body: (PackStore.Store, PackStore.Place) -> Int) {
      var best = Double.infinity, n = 0
      for _ in 0..<3 {
        let t = Date()
        n = db.queue.sync { some.reduce(0) { $0 + body(db.packReader!, $1) } }
        best = min(best, Date().timeIntervalSince(t) * 1000)
      }
      print(String(format: "  %-44@ %7.1f ms for %d recordings (%.0f µs each; %d)", what as NSString, best, some.count, best * 1000 / Double(some.count), n))
    }
    time("its place among the lines") { $0.lines(of: $1.segment)?.lines ?? 0 }
    time("its runs") { $0.runs(of: $1.segment)?.lines ?? 0 }
    time("its runs, every line's read") { $0.runs(of: $1.segment)?.all().runs.count ?? 0 }
    time("its boxes") { $0.boxes(of: $1.segment)?.count ?? 0 }
    time("its text, a line at a time") { $0.text(from: $1.first, lines: $1.lines).count }
    time("its frames' times") { $0.times(of: $1.segment)?.count ?? 0 }
    time("all of it, put together") { $0.pack($1.segment)?.count ?? 0 }
    time("what's on screen at its middle frame") { store, place in store.pack(place.segment).map { PackStore.placedBoxes(in: $0, at: place.frames / 2).count } ?? 0 }
    var best = Double.infinity
    for _ in 0..<3 {
      let t = Date()
      for place in some { _ = db.boxes(segmentID: place.segment, time: place.end) }
      best = min(best, Date().timeIntervalSince(t) * 1000)
    }
    print(String(format: "  %-44@ %7.1f ms (%.0f µs each)", "the app's own boxes at a time" as NSString, best, best * 1000 / Double(some.count)))
  }

  func testMovingARealLibraryToPacks() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"], let other = ProcessInfo.processInfo.environment["OPTICON_BENCH_TABLES"] else {
      throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_BENCH_TABLES")
    }
    let folder = URL(fileURLWithPath: dir)
    func megabytes(_ name: String) -> Double {
      var info = stat()
      return stat(folder.appendingPathComponent(name).path, &info) == 0 ? Double(info.st_size) / 1_048_576 : 0
    }
    let before = megabytes("opticon.sqlite")
    var t = Date()
    let packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    print(String(format: "opened asking for packs in %.1f s: in %@", Date().timeIntervalSince(t), packs.storeMode.rawValue))
    if packs.storeMode != .packs {
      // Not sealed yet: as the indexer's idle loop would, a recording at a time, then the move.
      t = Date()
      var sealed = 0
      while packs.sealNext() { sealed += 1 }
      print(String(format: "sealed %d recordings in %.0f s", sealed, Date().timeIntervalSince(t)))
      t = Date()
      XCTAssertTrue(packs.enterPacksIfReady())
      print(String(format: "moved over in %.1f s", Date().timeIntervalSince(t)))
    }
    print(String(format: "the index is %.0f MB, was %.0f MB; the open recordings' file %.1f MB", megabytes("opticon.sqlite"), before, megabytes("opticon-recent.sqlite")))
    XCTAssertEqual(packs.storeMode, .packs)
    let tables = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: other), mode: .legacy))

    // The same frames.
    t = Date()
    let a = tables.segmentFrameTimes()
    let listTables = Date().timeIntervalSince(t) * 1000
    t = Date()
    let b = packs.segmentFrameTimes()
    print(String(format: "every frame's time: %.0f ms from the tables, %.0f ms in packs (%d recordings)", listTables, Date().timeIntervalSince(t) * 1000, b.count))
    XCTAssertEqual(a.map(\.path), b.map(\.path))
    XCTAssertEqual(a.map(\.times), b.map(\.times))
    let s = tables.stats(includingLines: false), u = packs.stats(includingLines: false)
    XCTAssertEqual([s.frames, s.pending, s.fast], [u.frames, u.pending, u.fast])

    // The same answers to searches, as Playback asks them.
    var words: [String] = []
    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(tables.url.path, &raw, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
    sqlite3_exec(raw, "CREATE VIRTUAL TABLE temp.vocabulary USING fts5vocab(main, 'lines_fts', 'row')", nil, nil, nil)
    var st: OpaquePointer?
    for (low, high, count) in [(100_000, Int(Int32.max), 4), (10_000, 99_999, 12), (1000, 9999, 12), (100, 999, 12), (1, 99, 12)] {
      sqlite3_prepare_v2(raw, "SELECT term FROM temp.vocabulary WHERE doc BETWEEN \(low) AND \(high) AND length(term) BETWEEN 2 AND 24 AND term NOT GLOB '*[^a-z0-9]*' ORDER BY random() LIMIT \(count)", -1, &st, nil)
      while sqlite3_step(st) == SQLITE_ROW { words.append(String(cString: sqlite3_column_text(st, 0))) }
      sqlite3_finalize(st)
    }
    sqlite3_close_v2(raw)
    var queries = ["invoice", "github", "the", "th", "import numpy", "where mar", "the invoice", "terms of service", "to be or not to be", "what is the",
                   "state of the art", "youtube.com", "xcode", "chrome"] + words
    for i in stride(from: 4, to: min(words.count, 40) - 1, by: 2) { queries.append(words[i] + " " + words[i + 1]) }
    print("\nthe whole search                 results    the tables     in packs")
    var same = 0, sameSnippets = 0, results = 0
    var slower: [String] = []
    var sumTables = 0.0, sumPacks = 0.0
    for (n, q) in queries.enumerated() {
      t = Date()
      let x = tables.searchAll(q)
      let tookTables = Date().timeIntervalSince(t) * 1000
      t = Date()
      let y = packs.searchAll(q)
      let tookPacks = Date().timeIntervalSince(t) * 1000
      let sameRanges = x.ranges.count == y.ranges.count && zip(x.ranges, y.ranges).allSatisfy { abs($0.lowerBound - $1.lowerBound) < 0.002 && abs($0.upperBound - $1.upperBound) < 0.002 }
      let key = { (h: TextDatabase.SearchHit) in "\(h.segmentPath) \(h.frameIndex) \(h.start) \(h.time) \(h.matchedContext) \(h.fromCaption)" }
      let sameHits = x.hits.map(key) == y.hits.map(key)
      if sameRanges && sameHits { same += 1 }
      sumTables += tookTables
      sumPacks += tookPacks
      if tookPacks > tookTables { slower.append(String(format: "“%@” %.0f ms in packs, %.0f from the tables", q, tookPacks, tookTables)) }
      results += x.hits.count
      sameSnippets += zip(x.hits, y.hits).filter { $0.snippet == $1.snippet }.count
      if n < 14 || !(sameRanges && sameHits) {
        print(String(format: "  %-28@ %6d %10.0f ms %10.0f ms%@", q as NSString, x.hits.count, tookTables, tookPacks,
                     sameRanges && sameHits ? "" : "   DIFFERENT (\(x.ranges.count) and \(y.ranges.count) stretches, results \(sameHits ? "the same" : "not"))"))
      }
    }
    print("\(same) of \(queries.count) searches gave the same results and the same stretches of time; \(sameSnippets) of \(results) previews are the same line")
    print(String(format: "all %d searches: %.1f s from the tables, %.1f s in packs; %d took longer in packs%@", queries.count, sumTables / 1000, sumPacks / 1000, slower.count,
                 slower.isEmpty ? "" : ": " + slower.joined(separator: "; ")))
    XCTAssertEqual(same, queries.count)

    // The same boxes on a sample of frames.
    var frames = 0, boxes = 0, different = 0
    t = Date()
    for (n, recording) in b.enumerated() where n % 40 == 0 {
      for i in recording.times.indices where i % 25 == 0 {
        let x = tables.boxes(segmentPath: recording.path, frameIndex: i)
        var y = packs.boxes(segmentPath: recording.path, frameIndex: i)
        frames += 1
        boxes += x.count
        // Each box of the one is a box of the other (a pack keeps a place to 1/8192 of the screen).
        var same = x.count == y.count
        for a in x where same {
          if let k = y.firstIndex(where: { $0.text == a.text && abs($0.rect.minX - a.rect.minX) < 0.0002 && abs($0.rect.minY - a.rect.minY) < 0.0002
              && abs($0.rect.width - a.rect.width) < 0.0002 && abs($0.rect.height - a.rect.height) < 0.0002 }) {
            y.remove(at: k)
          } else {
            same = false
          }
        }
        if !same { different += 1 }
      }
    }
    print(String(format: "%d of %d frames have the same boxes (%d boxes), both read in %.1f s", frames - different, frames, boxes, Date().timeIntervalSince(t)))
    XCTAssertEqual(different, 0)
    print(TextStoreCommand.describe(packs.storeStatus(sizes: true), folder: folder))
  }

  private func counts(_ db: TextDatabase, _ kind: String) -> (ok: Int, failed: Int) {
    let s = db.storeStatus().counts.first { $0.kind == kind }
    return (s?.ok ?? 0, s?.failed ?? 0)
  }

  func testShadowOnARealLibrary() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let folder = URL(fileURLWithPath: dir)
    var t = Date()
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    print(String(format: "opened in shadow in %.1f s: %@", Date().timeIntervalSince(t), TextStoreCommand.describe(db.storeStatus(), folder: folder)))
    t = Date()
    var sealed = 0
    while db.sealNext() {
      sealed += 1
      if sealed % 2000 == 0 { print(String(format: "  %d recordings sealed, %.0f s", sealed, Date().timeIntervalSince(t))) }
    }
    print(String(format: "sealed %d recordings in %.0f s (%.1f ms each)", sealed, Date().timeIntervalSince(t), Date().timeIntervalSince(t) * 1000 / Double(max(sealed, 1))))
    XCTAssertEqual(counts(db, "seal").failed, 0)

    // Searches as Playback makes them; each waits for its comparison.
    var words: [String] = []
    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(folder.appendingPathComponent("opticon.sqlite").path, &raw, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
    sqlite3_exec(raw, "CREATE VIRTUAL TABLE temp.vocabulary USING fts5vocab(main, 'lines_fts', 'row')", nil, nil, nil)
    var s: OpaquePointer?
    for (low, high, count) in [(100_000, Int(Int32.max), 4), (10_000, 99_999, 10), (1000, 9999, 10), (100, 999, 10), (1, 99, 10)] {
      sqlite3_prepare_v2(raw, "SELECT term FROM temp.vocabulary WHERE doc BETWEEN \(low) AND \(high) AND length(term) BETWEEN 2 AND 24 AND term NOT GLOB '*[^a-z0-9]*' ORDER BY random() LIMIT \(count)", -1, &s, nil)
      while sqlite3_step(s) == SQLITE_ROW { words.append(String(cString: sqlite3_column_text(s, 0))) }
      sqlite3_finalize(s)
    }
    sqlite3_close_v2(raw)
    var queries = ["invoice", "github", "the", "th", "import numpy", "where mar", "the invoice", "terms of service", "to be or not to be", "what is the",
                   "state of the art", "youtube.com"] + words
    for i in stride(from: 0, to: min(words.count, 30) - 1, by: 2) { queries.append(words[i + 4] + " " + words[i + 5]) }
    print("\nsearches in shadow                 results   the tables     compared")
    var compared = counts(db, "search").ok + counts(db, "search").failed
    for q in queries {
      t = Date()
      let found = db.searchAll(q)
      let took = Date().timeIntervalSince(t) * 1000
      t = Date()
      while counts(db, "search").ok + counts(db, "search").failed <= compared, Date().timeIntervalSince(t) < 120 { Thread.sleep(forTimeInterval: 0.005) }
      let now = counts(db, "search")
      XCTAssertEqual(now.ok + now.failed, compared + 1, "“\(q)” was compared")
      compared = now.ok + now.failed
      if queries.firstIndex(of: q)! < 12 || now.failed > 0 {
        print(String(format: "  %-28@ %6d %10.0f ms %8.0f ms later%@", q as NSString, found.hits.count, took, Date().timeIntervalSince(t) * 1000, now.failed > 0 ? "   DIFFERENT" : ""))
      }
    }
    t = Date()
    let status = db.storeStatus(sizes: true)
    print(TextStoreCommand.describe(status, folder: folder))
    print(String(format: "(the sizes took %.1f s to add up)", Date().timeIntervalSince(t)))
    XCTAssertEqual(counts(db, "search").failed, 0)
    XCTAssertEqual(counts(db, "search").ok, queries.count)
  }

  /// As the app does it unless told otherwise, on a copy that still has the old tables (and
  /// OPTICON_LAB_DEFAULT=1): opened asking for what the defaults ask for, it's in shadow, with
  /// nothing moved as it opens; every settled recording is sealed as the indexer's idle loop
  /// would; then it moves over. Then every recording is marked as sealed in an older version of
  /// the format and sealed again from its own pack (`resealNext`). What searches find is to be
  /// the same throughout. OPTICON_LAB_REPORT=<file>: what's printed, there too.
  func testAsTheAppDoesItUnlessToldOtherwise() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"], env["OPTICON_LAB_DEFAULT"] == "1" else { throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_LAB_DEFAULT=1") }
    let folder = URL(fileURLWithPath: dir)
    var said: [String] = []
    func say(_ line: String) {
      print(line)
      said.append(line)
      if let out = env["OPTICON_LAB_REPORT"] { try? (said.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8) }
    }
    let file = folder.appendingPathComponent("opticon.sqlite")
    func size() -> Double { Double(((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0) / 1_073_741_824 }
    let words = ["the", "error", "github", "invoice", "python", "chrome", "th", "numpy"]
    var t = Date()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    say(String(format: "opened in %.2f s, asking for %@: it's in %@; the file is %.2f GB", Date().timeIntervalSince(t), db.requestedMode.rawValue, db.storeMode.rawValue, size()))
    XCTAssertEqual(db.requestedMode, .packs)
    func found() -> [Int] { words.map { db.searchAll($0).ranges.count } }
    if db.storeMode == .packs {
      // A copy that's moved over already (and been sealed again): what the idle loop does next.
      let was = found()
      t = Date()
      var steps = 0
      while db.sealNext() || db.resealNext() { steps += 1 }
      say(String(format: "the idle loop's %d steps (recordings sealed again, emptied parts of the index dropped) took %.1f s; the file is %.2f GB", steps, Date().timeIntervalSince(t), size()))
      t = Date()
      XCTAssertTrue(db.enterPacksIfReady())
      say(String(format: "then asked whether the file is to be made again: %.1f s; the file is %.2f GB", Date().timeIntervalSince(t), size()))
      XCTAssertEqual(found(), was)
      say("stretches found for \(words.count) words, before and after: \(was)")
      say(TextStoreCommand.describe(db.storeStatus(sizes: true), folder: URL(fileURLWithPath: "<copy>")))
      return
    }
    XCTAssertEqual(db.storeMode, .shadow)
    let inTables = found()
    t = Date()
    XCTAssertFalse(db.enterPacksIfReady())
    say(String(format: "asked whether it's ready to move, with everything still to seal: %.2f s", Date().timeIntervalSince(t)))

    t = Date()
    var sealed = 0
    while db.sealNext() {
      sealed += 1
      if sealed % 4000 == 0 { say(String(format: "  %d recordings sealed, %.0f s", sealed, Date().timeIntervalSince(t))) }
    }
    say(String(format: "sealed %d recordings beside the tables in %.0f s (%.1f ms each); the file is %.2f GB", sealed, Date().timeIntervalSince(t),
               Date().timeIntervalSince(t) * 1000 / Double(max(sealed, 1)), size()))
    XCTAssertEqual(counts(db, "seal").failed, 0)

    t = Date()
    XCTAssertTrue(db.enterPacksIfReady())
    say(String(format: "moved over in %.1f s (the writer's queue is taken that long): the file is %.2f GB", Date().timeIntervalSince(t), size()))
    XCTAssertEqual(db.storeMode, .packs)
    XCTAssertEqual(found(), inTables, "in packs")
    say("stretches found for \(words.count) words, in the tables and then in packs: \(inTables)")

    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(file.path, &raw, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
    sqlite3_busy_timeout(raw, 5000)
    XCTAssertEqual(sqlite3_exec(raw, "UPDATE seg_times SET version = version - 1", nil, nil, nil), SQLITE_OK)
    sqlite3_close_v2(raw)
    say(TextStoreCommand.describe(db.storeStatus(), folder: URL(fileURLWithPath: "<copy>")))
    t = Date()
    var again = 0
    while db.resealNext() {
      again += 1
      if again % 4000 == 0 { say(String(format: "  %d recordings sealed again, %.0f s", again, Date().timeIntervalSince(t))) }
    }
    say(String(format: "sealed recordings again from their own packs and dropped the parts of the index that emptied, %d steps in %.0f s (%.1f ms each); the file is %.2f GB",
               again, Date().timeIntervalSince(t), Date().timeIntervalSince(t) * 1000 / Double(max(again, 1)), size()))
    XCTAssertEqual(db.storeStatus().outdated, 0)
    t = Date()
    XCTAssertTrue(db.enterPacksIfReady())
    say(String(format: "then the file made again without the room that left: %.1f s; the file is %.2f GB", Date().timeIntervalSince(t), size()))
    XCTAssertEqual(found(), inTables, "sealed again")
    say(TextStoreCommand.describe(db.storeStatus(sizes: true), folder: URL(fileURLWithPath: "<copy>")))
  }
}
