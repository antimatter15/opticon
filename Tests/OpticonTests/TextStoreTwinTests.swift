import XCTest
@testable import Opticon

/// Two indexes given exactly the same things to record and to do, one with the text in the
/// tables it began in and one with it in packs (`TextStore.swift`): whatever is asked of them,
/// they answer the same, with nothing sealed yet, with everything sealed, and after frames and
/// recordings are deleted.
final class TextStoreTwinTests: XCTestCase {
  private struct Random {
    var state: UInt64
    mutating func next(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(below))
    }
  }

  private static let vocabulary = ["alpha", "alphabet", "bravo", "bravado", "charlie", "chart", "delta", "echo", "foxtrot", "golf", "hotel", "india",
                                   "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform",
                                   "the", "of", "to", "is", "be", "café", "Zürich"]
  private static let queries = vocabulary + ["al", "br", "cafe", "zurich", "alpha bravo", "the alpha", "to the", "of the echo", "kilo lima", "nothere",
                                             "is to the", "to be", "be the bravo of", "safari", "example.com", "report", "xcode", "golf hotel india"]
  private static let contexts: [AppContext?] = [
    AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Alpha report", url: "https://example.com/reports/alpha"),
    AppContext(app: "Xcode", bundleID: "com.apple.dt.Xcode", window: "bravo.swift", url: nil),
    AppContext(app: "Terminal", bundleID: "com.apple.Terminal", window: "zsh", url: nil),
    nil,
  ]

  private var tables: TextDatabase!
  private var packs: TextDatabase!
  private var both: [TextDatabase] { [tables, packs] }

  override func setUpWithError() throws {
    func open(_ mode: TextDatabase.StoreMode) throws -> TextDatabase {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-twin-\(UUID())")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
      return try XCTUnwrap(TextDatabase(folder: folder, mode: mode))
    }
    tables = try open(.legacy)
    packs = try open(.packs)
    XCTAssertEqual(packs.storeMode, .packs)
  }

  private func path(_ r: Int) -> String { String(format: "2026-03-%02d/%02d-00-00.mp4", r / 24 + 1, r % 24) }

  /// Records `count` recordings in both, frame by frame, each frame read as it's captured (or,
  /// `unreadable`, now and then not at all). `creeping`: lines move by less than what counts as
  /// another place, too.
  private func record(_ range: Range<Int>, random: inout Random, unreadable: Bool, creeping: Bool) throws {
    for r in range {
      let start = 1_772_000_000 + Double(r) * 3600
      var pool: [(text: String, x: Double, y: Double)] = (0..<24).map { i in
        ((0..<(1 + random.next(4))).map { _ in Self.vocabulary[random.next(Self.vocabulary.count)] }.joined(separator: " "),
         0.05 + Double(random.next(4)) * 0.2, 0.02 + Double(i) * 0.035)
      }
      pool.append((pool[0].text, 0.6, 0.93))
      var on = pool.map { _ in random.next(3) == 0 }
      var time = start - 2
      var context = Self.contexts[random.next(Self.contexts.count)]
      for i in 0..<(12 + random.next(30)) {
        for k in on.indices where random.next(6) == 0 { on[k].toggle() }
        for k in pool.indices {
          switch random.next(40) {
          case 0 where creeping: pool[k].x += 0.001
          case 1: pool[k].y += 0.02
          case 2 where creeping: pool[k].x -= 0.0029
          case 3: pool[k].y += 0.0051
          default: break
          }
        }
        time += random.next(25) == 0 ? 40 : 2
        if random.next(6) == 0 { context = Self.contexts[random.next(Self.contexts.count)] }
        var boxes = zip(pool, on).filter(\.1).map { TextDatabase.TextBox(text: $0.0.text, rect: CGRect(x: $0.0.x, y: $0.0.y, width: 0.15, height: 0.02)) }
        if random.next(15) == 0 { boxes = [] }
        let failed = unreadable && random.next(10) == 0
        for db in both {
          let id = try XCTUnwrap(db.insertFrame(segmentPath: path(r), segmentStart: start, index: i, time: time, context: context))
          if failed { db.markFailed(frameID: id) } else { db.setText(frameID: id, boxes: boxes) }
        }
      }
    }
  }

  /// Everything a reader of the index asks, asked of both.
  private func assertSameAnswers(_ what: String, file: StaticString = #filePath, line: UInt = #line) {
    var found = 0, sameSnippets = 0, results = 0
    for q in Self.queries {
      let a = tables.searchAll(q), b = packs.searchAll(q)
      XCTAssertEqual(a.ranges.count, b.ranges.count, "\(what): when “\(q)” was on screen", file: file, line: line)
      for (x, y) in zip(a.ranges, b.ranges) {
        XCTAssertEqual(x.lowerBound, y.lowerBound, accuracy: 0.002, "\(what): “\(q)”", file: file, line: line)
        XCTAssertEqual(x.upperBound, y.upperBound, accuracy: 0.002, "\(what): “\(q)”", file: file, line: line)
      }
      XCTAssertEqual(a.hits.map { "\($0.segmentPath) \($0.frameIndex) \($0.start) \($0.time) \($0.matchedContext) \($0.app ?? "-") \($0.url ?? "-")" },
                     b.hits.map { "\($0.segmentPath) \($0.frameIndex) \($0.start) \($0.time) \($0.matchedContext) \($0.app ?? "-") \($0.url ?? "-")" },
                     "\(what): results for “\(q)”", file: file, line: line)
      found += a.ranges.count
      results += a.hits.count
      sameSnippets += zip(a.hits, b.hits).filter { $0.snippet == $1.snippet }.count
      for h in b.hits where !h.matchedContext { XCTAssertTrue(h.snippet.contains("["), "\(what): “\(q)” is marked in its preview: \(h.snippet)", file: file, line: line) }
    }
    XCTAssertGreaterThan(found, 300, "\(what): the queries find things", file: file, line: line)
    // (A preview is of the lines with the words on the frame a result opens at; the tables keep the
    // lines seen over the whole stretch, the last on screen first. Mostly the same line.)
    print("\(what): \(sameSnippets) of \(results) previews are the same line")
    XCTAssertGreaterThan(sameSnippets * 10, results * 6, "\(what): previews", file: file, line: line)

    XCTAssertEqual(tables.segmentPaths().sorted(), packs.segmentPaths().sorted(), what, file: file, line: line)
    let all = tables.segmentFrameTimes()
    XCTAssertEqual(all.map(\.path), packs.segmentFrameTimes().map(\.path), what, file: file, line: line)
    XCTAssertEqual(all.map(\.times), packs.segmentFrameTimes().map(\.times), what, file: file, line: line)
    XCTAssertEqual(tables.recentSegmentPaths(limit: 5), packs.recentSegmentPaths(limit: 5), what, file: file, line: line)
    XCTAssertEqual(tables.firstFrameTime(), packs.firstFrameTime(), what, file: file, line: line)
    let s = tables.stats(includingLines: false), t = packs.stats(includingLines: false)
    XCTAssertEqual([s.frames, s.pending, s.fast], [t.frames, t.pending, t.fast], what, file: file, line: line)
    XCTAssertEqual(tables.spanCount(), packs.spanCount(), "\(what): sightings in all", file: file, line: line)
    XCTAssertEqual(tables.frameTimes(showing: .text("alpha")), packs.frameTimes(showing: .text("alpha")), what, file: file, line: line)
    var boxes = 0
    for (path, times) in all {
      XCTAssertEqual(tables.frameTimes(segmentPath: path), packs.frameTimes(segmentPath: path), what, file: file, line: line)
      for i in times.indices where i % 3 == 0 {
        func sorted(_ b: [TextDatabase.TextBox]) -> [TextDatabase.TextBox] {
          b.sorted { ($0.text, $0.rect.minY, $0.rect.minX) < ($1.text, $1.rect.minY, $1.rect.minX) }
        }
        let a = sorted(tables.boxes(segmentPath: path, frameIndex: i)), b = sorted(packs.boxes(segmentPath: path, frameIndex: i))
        XCTAssertEqual(a.map(\.text), b.map(\.text), "\(what): the lines on frame \(i) of \(path)", file: file, line: line)
        for (x, y) in zip(a, b) {
          // (A pack keeps a place to 1/8192 of the screen.)
          XCTAssertEqual(x.rect.minX, y.rect.minX, accuracy: 0.0002, what, file: file, line: line)
          XCTAssertEqual(x.rect.minY, y.rect.minY, accuracy: 0.0002, what, file: file, line: line)
          XCTAssertEqual(x.rect.width, y.rect.width, accuracy: 0.0002, what, file: file, line: line)
          XCTAssertEqual(x.rect.height, y.rect.height, accuracy: 0.0002, what, file: file, line: line)
        }
        XCTAssertEqual(tables.context(segmentPath: path, frameIndex: i), packs.context(segmentPath: path, frameIndex: i), what, file: file, line: line)
        boxes += a.count
      }
    }
    XCTAssertGreaterThan(boxes, 500, what, file: file, line: line)
  }

  /// Both looked through for inactive stretches (some recordings have a few collapsed), and, where the text is in packs, sealed.
  private func settle(random: inout Random) {
    for (n, path) in tables.segmentPaths().sorted().enumerated() where !settled.contains(path) {
      settled.insert(path)
      let t = tables.frameTimes(segmentPath: path)
      if n % 3 == 0 || t.count < 8 {
        for db in both { db.markCompacted(segmentPath: path) }
      } else {
        let a = 1 + random.next(t.count / 3), b = a + 2 + random.next(3)
        var stretches = [(first: t[a], last: t[min(b, t.count - 1)])]
        if b + 4 < t.count { stretches.append((first: t[b + 1], last: t[b + 4])) }
        for db in both { db.collapseIdle(segmentPath: path, stretches: stretches) }
      }
    }
    while packs.sealNext() {}
  }

  private var settled = Set<String>()

  func testTheSameAnswersWithTheTextInPacks() throws {
    var random = Random(state: 314)
    try record(0..<24, random: &random, unreadable: false, creeping: false)
    assertSameAnswers("nothing sealed yet")

    settle(random: &random)
    XCTAssertEqual(packs.storeStatus().sealed, 24)
    assertSameAnswers("all sealed")

    // More recorded since (not sealed), and frames deleted from sealed recordings and open ones; a recording deleted whole.
    try record(24..<30, random: &random, unreadable: false, creeping: false)
    assertSameAnswers("some sealed, some open")
    for r in [1, 5, 9, 25, 27] {
      let t = tables.frameTimes(segmentPath: path(r))
      let a = random.next(t.count - 3), b = a + 1 + random.next(3)
      for db in both { db.deleteFrames(segmentPath: path(r), from: t[a], to: t[b]) }
    }
    for db in both {
      db.deleteFrames(segmentPath: path(3), from: 0, to: .greatestFiniteMagnitude)
      db.deleteSegments(pathPrefix: path(7))
      db.deleteSegments(pathPrefix: path(26))
    }
    assertSameAnswers("after deleting")

    // Then the rest is settled and sealed, and an inactive stretch of a recording that's sealed already is collapsed.
    settle(random: &random)
    let t = tables.frameTimes(segmentPath: path(12))
    for db in both { db.collapseIdle(segmentPath: path(12), stretches: [(first: t[2], last: t[6])]) }
    assertSameAnswers("all sealed again")
    XCTAssertEqual(packs.storeStatus().sealed, packs.storeStatus().recordings - 1, "(all but the one with no frames left)")
  }

  /// An index that began with its text in the tables moves over: in shadow first, its settled
  /// recordings sealed beside the tables; then, asked for packs, it stays as it is until the last
  /// of them is sealed, and moves. What wasn't sealed (a recording with frames still to read)
  /// goes into the file of open recordings, the tables are dropped, and it answers as its twin
  /// that never moved does: then, when it's opened again, and with more recorded since.
  func testAnIndexMovesOverToPacks() throws {
    let folder = packs.url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("opticon-twin-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    var random = Random(state: 1618)
    try record(0..<18, random: &random, unreadable: false, creeping: false)
    // One more with frames not read yet (in both): it can't be sealed.
    let open = path(40), start = 1_772_000_000 + 40 * 3600.0
    var waiting: [(time: TimeInterval, boxes: [TextDatabase.TextBox])] = []
    for i in 0..<10 {
      let boxes = [TextDatabase.TextBox(text: "papa quebec \(Self.vocabulary[i])", rect: CGRect(x: 0.1, y: 0.1 + Double(i % 3) * 0.1, width: 0.2, height: 0.02))]
      for db in both {
        let id = try XCTUnwrap(db.insertFrame(segmentPath: open, segmentStart: start, index: i, time: start + Double(i) * 2, context: Self.contexts[0]))
        if i % 3 != 2 { db.setText(frameID: id, boxes: boxes) }
      }
      if i % 3 == 2 { waiting.append((start + Double(i) * 2, boxes)) }
    }
    // Looked through for inactive stretches; half of them sealed, in shadow.
    for (n, path) in tables.segmentPaths().sorted().enumerated() where path != open {
      settled.insert(path)
      let t = tables.frameTimes(segmentPath: path)
      if n % 2 == 0 {
        for db in both { db.markCompacted(segmentPath: path) }
      } else {
        for db in both { db.collapseIdle(segmentPath: path, stretches: [(first: t[1], last: t[4])]) }
      }
    }
    for _ in 0..<5 { XCTAssertTrue(packs.sealNext()) }
    assertSameAnswers("in shadow")

    // Asked for packs: not until every settled recording is sealed.
    packs = nil
    packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertEqual(packs.storeMode, .shadow)
    XCTAssertFalse(packs.enterPacksIfReady())
    assertSameAnswers("asked for packs, still in shadow")
    while packs.sealNext() {}
    XCTAssertTrue(packs.enterPacksIfReady())
    XCTAssertEqual(packs.storeMode, .packs)
    XCTAssertEqual(try indexRows(folder, "SELECT count(*) FROM sqlite_master WHERE name IN ('lines', 'line_spans', 'lines_fts')"), [["0"]])
    XCTAssertEqual(try indexRows(folder, "SELECT value FROM store_state WHERE key = 'mode'"), [["packs"]])
    XCTAssertEqual(packs.storeStatus().sealed, 18)
    assertSameAnswers("moved over")

    // Opened again, whatever is asked for: in packs. The frames that were waiting are read; it's settled and sealed.
    packs = nil
    packs = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    XCTAssertEqual(packs.storeMode, .packs)
    assertSameAnswers("opened again")
    for db in both {
      let pending = db.pendingFrames(limit: 20)
      XCTAssertEqual(pending.count, waiting.count)
      for f in pending { db.setText(frameID: f.id, boxes: try XCTUnwrap(waiting.first { $0.time == f.time }).boxes) }
      db.markCompacted(segmentPath: open)
    }
    assertSameAnswers("the open one read")
    XCTAssertTrue(packs.sealNext())
    XCTAssertFalse(packs.sealNext())
    try record(18..<22, random: &random, unreadable: false, creeping: false)
    assertSameAnswers("and more recorded")
  }

  /// SQL, as agents ask it: once the text is in packs, `screen_text` has the rows `line_spans`
  /// joined to `lines` had, whichever way they're asked for, and `frames` has every frame, of
  /// sealed recordings and open ones.
  /// What the packs' index is asked for a query: what it says of a line's words, and no less.
  func testWhatAQuerySaysOfALinesWords() {
    func asked(_ query: String) -> String? { ScreenTextTable.candidates(for: query).expression }
    XCTAssertEqual(asked("kubernetes"), "\"kubernetes\"")
    XCTAssertEqual(asked("kubernetes deploy*"), "(\"kubernetes\" AND \"deploy\"*)")
    XCTAssertEqual(asked("\"pull request\" OR \"merge request\""), "((\"pull\" AND \"request\") OR (\"merge\" AND \"request\"))")
    XCTAssertEqual(asked("\"to be or not to be\""), "(\"to\" AND \"be\" AND \"or\" AND \"not\")")
    XCTAssertEqual(asked("error NOT github"), "\"error\"")
    XCTAssertEqual(asked("NEAR(import numpy, 3)"), "(\"import\" AND \"numpy\")")
    XCTAssertEqual(asked("NEAR(\"import numpy\" as np) OR pandas"), "((\"import\" AND \"numpy\" AND \"as\" AND \"np\") OR \"pandas\")")
    // NOT binds closest, then AND, then OR; words side by side closer than any.
    XCTAssertEqual(asked("a OR b NOT c d"), "(\"a\" OR \"b\")")
    XCTAssertEqual(asked("one OR two three"), "(\"one\" OR (\"two\" AND \"three\"))")
    XCTAssertEqual(asked("(alpha OR bravo) AND echo NOT golf"), "((\"alpha\" OR \"bravo\") AND \"echo\")")
    XCTAssertEqual(asked("alpha NOT (bravo OR echo) AND golf"), "(\"alpha\" AND \"golf\")")
    XCTAssertEqual(asked("text : Alpha + bravo \"lima-kilo\"* ^echo"), "(\"alpha\" AND \"bravo\" AND \"lima\" AND \"kilo\"* AND \"echo\")")
    XCTAssertEqual(asked("- {text other} : (alpha OR al*)"), "(\"alpha\" OR \"al\"*)")
    XCTAssertEqual(asked("Café"), "\"\(PackStore.folded("Café"))\"")
    // An empty phrase matches nothing: what's beside it, or nothing at all.
    XCTAssertNil(asked("\"\""))
    XCTAssertNil(asked("\"--\" NOT alpha"))
    XCTAssertEqual(asked("alpha OR \"\""), "\"alpha\"")
    XCTAssertEqual(asked("\"\" alpha"), "\"alpha\"")
    // What can't be read as FTS5 reads it (it refuses these): any of its words, as the start of one.
    XCTAssertEqual(asked("(alpha OR bravo) echo"), "(\"alpha\"* OR \"bravo\"* OR \"echo\"*)")
    XCTAssertEqual(asked("alpha AND"), "\"alpha\"*")
    XCTAssertEqual(asked("\"alpha bravo"), "(\"alpha\"* OR \"bravo\"*)")

    // And which lines are worth asking FTS5 about, by the words that start one of theirs.
    let either = ScreenTextTable.candidates(for: "\"pull request\" OR \"merge request\"")
    XCTAssertEqual(either.words.map { $0.text }, ["pull", "request", "merge"])
    XCTAssertTrue(either.allows([true, true, false]))
    XCTAssertTrue(either.allows([false, true, true]))
    XCTAssertFalse(either.allows([true, false, true]))
    XCTAssertFalse(either.allows([false, true, false]))
    XCTAssertFalse(ScreenTextTable.candidates(for: "\"\"").allows([]))
  }

  func testScreenTextHasWhatTheSpansAndLinesHad() throws {
    var random = Random(state: 577)
    try record(0..<10, random: &random, unreadable: false, creeping: false)
    settle(random: &random)
    try record(10..<13, random: &random, unreadable: false, creeping: false)  // (still open)
    let old = try XCTUnwrap(TextDatabase.readOnly(folder: tables.url.deletingLastPathComponent()))
    let new = try XCTUnwrap(TextDatabase.readOnly(folder: packs.url.deletingLastPathComponent()))
    XCTAssertEqual(new.storeMode, .packs)
    /// Rows as text, in an order that doesn't depend on how they were read; places to four decimals (a pack rounds them).
    func rows(_ db: TextDatabase, _ sql: String, file: StaticString = #filePath, line: UInt = #line) -> [String] {
      guard let answer = try? db.agentSQL(sql, maxRows: 1_000_000) else {
        XCTFail("couldn't run: \(sql)", file: file, line: line)
        return []
      }
      return answer.rows.map { $0.map { $0 ?? "NULL" }.joined(separator: "|") }.sorted()
    }
    let spans = "SELECT s.path, sp.start, sp.end, l.text, round(sp.x, 3), round(sp.y, 3) FROM line_spans sp JOIN lines l ON l.id = sp.line_id JOIN segments s ON s.id = sp.segment_id"
    let text = "SELECT s.path, st.start, st.\"end\", st.text, round(st.x, 3), round(st.y, 3) FROM screen_text st JOIN segments s ON s.id = st.segment_id"

    // All of it.
    let all = rows(old, spans)
    XCTAssertGreaterThan(all.count, 1000)
    XCTAssertEqual(rows(new, text), all)
    XCTAssertEqual(rows(new, "SELECT count(*), count(DISTINCT line) FROM screen_text WHERE segment_id = 3"),
                   rows(old, "SELECT count(*), count(DISTINCT line_id) FROM line_spans WHERE segment_id = 3"))
    // Lines with words (the index's whole words; `*` for what starts with one).
    for (words, match) in [("alpha", "alpha"), ("alph*", "alph*"), ("alpha bravo", "alpha bravo"), ("café", "café"), ("CAFE the", "cafe the"), ("zulu", "zulu"), ("br* ech*", "br* ech*")] {
      let expected = rows(old, spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH '\(match)')")
      XCTAssertEqual(rows(new, text + " WHERE st.query = '\(words)'"), expected, "“\(words)”")
      if words == "alpha" { XCTAssertGreaterThan(expected.count, 20) }
    }
    // Anything FTS5 takes, asked of each line as `lines_fts` was: phrases, either of two, one without another, words near each other.
    for match in ["\"alpha bravo\"", "\"the alpha\" OR \"the bravo\"", "alpha OR zulu", "alpha NOT bravo", "NEAR(alpha bravo, 2)", "NEAR(the echo)",
                  "(alpha OR bravo) AND echo", "alph* NOT alphabet", "\"of the\" golf", "^alpha", "\"caf\" *", "alpha AND bravo", "text : alpha",
                  "\"the alpha\" OR \"the bravo\" OR \"of echo\"", "alpha bravo OR zulu NOT echo", "(alpha NOT bravo) OR \"the echo\"", "the + alpha OR golf + hotel",
                  "NEAR(\"the alpha\" bravo, 4) OR gol*", "{text} : alpha OR - text : bravo", "alpha OR \"\"", "\"\" alpha", "\"the-alpha\" OR \"caf\"*",
                  "alpha NOT bravo NOT echo", "the NOT (alpha OR bravo) AND of", "\"\""] {
      let expected = rows(old, spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH '\(match)')")
      XCTAssertEqual(rows(new, text + " WHERE st.query = '\(match)'"), expected, "“\(match)”")
    }
    XCTAssertGreaterThan(rows(new, text + " WHERE st.query = 'alpha OR zulu'").count, 20)
    XCTAssertLessThan(rows(new, text + " WHERE st.query = 'NEAR(alpha bravo, 2)'").count, rows(new, text + " WHERE st.query = 'alpha bravo'").count + 1)
    XCTAssertGreaterThan(rows(new, text + " WHERE st.query = 'alpha NOT bravo'").count, 20)
    // What FTS5 can't make sense of, it says.
    XCTAssertThrowsError(try new.agentSQL("SELECT count(*) FROM screen_text WHERE query = 'alpha OR'")) {
      XCTAssertTrue("\($0)".contains("fts5: syntax error"), "\($0)")
    }
    XCTAssertThrowsError(try new.agentSQL("SELECT count(*) FROM screen_text WHERE query = 'nothere AND AND alpha'"), "though no line has the word")
    // And whatever else FTS5 takes: expressions made at random of all it has, each asked both ways.
    func word() -> String {
      let w = Self.vocabulary[random.next(Self.vocabulary.count)]
      return random.next(5) == 0 ? String(w.prefix(2 + random.next(2))) + "*" : w
    }
    func term() -> String {
      switch random.next(12) {
      case 0: return "\"\(word().replacingOccurrences(of: "*", with: "")) \(word().replacingOccurrences(of: "*", with: ""))\""
      case 1: return "\"the \(String(word().prefix(2)))\"*"
      case 2: return "NEAR(\(word()) \(word()), \(random.next(4)))"
      case 3: return "NEAR(\"the \(Self.vocabulary[random.next(Self.vocabulary.count)])\" \(word()))"
      case 4: return "^" + word()
      case 5: return word() + " + " + word()
      case 6: return "text : " + word()
      case 7: return "\"\(Self.vocabulary[random.next(Self.vocabulary.count)])-\(Self.vocabulary[random.next(Self.vocabulary.count)])\""
      default: return word()
      }
    }
    func expression(_ depth: Int) -> String {
      guard depth > 0 else { return term() }
      switch random.next(9) {
      case 0, 1: return expression(depth - 1) + " OR " + expression(depth - 1)
      case 2: return expression(depth - 1) + " AND " + expression(depth - 1)
      case 3: return expression(depth - 1) + " NOT " + expression(depth - 1)
      case 4: return "(" + expression(depth - 1) + ")"
      case 5: return term() + " " + term()
      case 6: return term() + " " + term() + " " + term()
      default: return term()
      }
    }
    /// Whether an expression has a phrase of several words (`"two words"`, `"two-words"`, `a + b`):
    /// the tables find one in a line; a sealed recording's is found over a line's end too (Passages.swift).
    func hasPhrase(_ expression: String) -> Bool {
      if expression.contains("+") { return true }
      for (i, piece) in expression.split(separator: "\"", omittingEmptySubsequences: false).enumerated() where i % 2 == 1 {
        if piece.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).count > 1 { return true }
      }
      return false
    }
    var some = 0, refused = 0, more = 0
    for _ in 0..<500 {
      let match = expression(1 + random.next(3))
      guard let answer = try? old.agentSQL(spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH '\(match)')", maxRows: 1_000_000) else {
        XCTAssertThrowsError(try new.agentSQL(text + " WHERE st.query = '\(match)'"), "“\(match)”")
        refused += 1
        continue
      }
      let expected = answer.rows.map { $0.map { $0 ?? "NULL" }.joined(separator: "|") }.sorted()
      let found = rows(new, text + " WHERE st.query = '\(match)'")
      if hasPhrase(match), found != expected {
        // (Every row the tables have, and more.)
        var left: [String: Int] = [:]
        for row in found { left[row, default: 0] += 1 }
        var missing = 0
        for row in expected {
          if (left[row] ?? 0) > 0 { left[row]! -= 1 } else { missing += 1 }
        }
        XCTAssertEqual(missing, 0, "“\(match)”: \(missing) of the tables' \(expected.count) rows aren't among the \(found.count) found")
        more += 1
      } else {
        XCTAssertTrue(found == expected, "“\(match)”: \(found.count) rows, not \(expected.count)")
      }
      if !expected.isEmpty { some += 1 }
    }
    XCTAssertGreaterThan(more, 0, "some phrase is found over a line's end")
    XCTAssertGreaterThan(some, 200, "\(some) of 500 found something (\(refused) FTS5 refused)")
    XCTAssertLessThan(refused, 50)
    // One recording (a sealed one, an open one); what's on screen at a moment; a stretch of time.
    for segment in [2, 12] {
      XCTAssertEqual(rows(new, text + " WHERE st.segment_id = \(segment)"), rows(old, spans + " WHERE sp.segment_id = \(segment)"))
      let t = tables.frameTimes(segmentPath: path(segment - 1))[5]
      let now = rows(old, spans + " WHERE sp.segment_id = \(segment) AND sp.start <= \(t) AND sp.end >= \(t)")
      XCTAssertFalse(now.isEmpty)
      XCTAssertEqual(rows(new, text + " WHERE st.segment_id = \(segment) AND st.start <= \(t) AND st.\"end\" >= \(t)"), now)
      XCTAssertEqual(rows(new, text + " WHERE st.start <= \(t) AND st.\"end\" >= \(t)"), now)
      XCTAssertEqual(rows(new, text + " WHERE st.query = 'the' AND st.\"end\" >= \(t) AND st.start <= \(t + 30)"),
                     rows(old, spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH 'the') AND sp.end >= \(t) AND sp.start <= \(t + 30)"))
    }
    // A query within times: a stretch a recording or two are in, one that none is, all of them.
    let whole = tables.frameTimes(segmentPath: path(4))
    for (from, to) in [(whole[2], whole[whole.count - 2]), (whole[0] - 5000, whole[0] + 9000), (10.0, 20.0), (whole[0] + 1e8, whole[0] + 2e8), (0.0, 1e12)] {
      for match in ["the", "alpha OR zulu", "\"the alpha\"", "alph*"] {
        XCTAssertEqual(rows(new, text + " WHERE st.query = '\(match)' AND st.\"end\" >= \(from) AND st.start <= \(to)"),
                       rows(old, spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH '\(match)') AND sp.end >= \(from) AND sp.start <= \(to)"),
                       "“\(match)” from \(from) to \(to)")
      }
    }
    XCTAssertThrowsError(try new.agentSQL("SELECT count(*) FROM screen_text WHERE query = 'alpha OR' AND start <= 20"), "said, though no recording is that early")
    // What began since a moment, what ended by one, with a query and without.
    for (new1, old1) in [("st.start >= \(whole[3])", "sp.start >= \(whole[3])"), ("st.\"end\" <= \(whole[5])", "sp.end <= \(whole[5])"),
                         ("st.start > \(whole[1]) AND st.\"end\" < \(whole[whole.count - 1])", "sp.start > \(whole[1]) AND sp.end < \(whole[whole.count - 1])"),
                         ("st.start >= \(whole[0] + 1e8)", "sp.start >= \(whole[0] + 1e8)")] {
      XCTAssertEqual(rows(new, text + " WHERE " + new1), rows(old, spans + " WHERE " + old1), new1)
      XCTAssertEqual(rows(new, text + " WHERE st.query = 'the' AND " + new1),
                     rows(old, spans + " WHERE sp.line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH 'the') AND " + old1), new1)
    }
    // The skill's recipe for a search, as it is each way.
    let recipe = { (from: String, on: String) in """
      SELECT sp.start, s.path, c.app, c.window FROM \(from)
      JOIN segments s ON s.id = sp.segment_id
      LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = sp.segment_id AND time >= sp.start ORDER BY time LIMIT 1)
      LEFT JOIN contexts c ON c.id = f.context_id
      WHERE \(on) ORDER BY sp.start DESC LIMIT 30
      """ }
    XCTAssertEqual(rows(new, recipe("screen_text sp", "sp.query = 'golf'")),
                   rows(old, recipe("lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id", "lines_fts MATCH 'golf'")))
    // Every frame, the open recordings' too.
    let frames = "SELECT s.path, f.frame_index, f.time, f.ocr_state, c.app FROM frames f JOIN segments s ON s.id = f.segment_id LEFT JOIN contexts c ON c.id = f.context_id"
    XCTAssertEqual(rows(new, frames), rows(old, frames))
    XCTAssertEqual(rows(new, "SELECT count(*) FROM frames WHERE segment_id = 12"), rows(old, "SELECT count(*) FROM frames WHERE segment_id = 12"))
    // `frames` asked every way a query asks a table: by id, by recording and time, in order, in joins
    // (a recording that's sealed, one that's open): the rows the table gave.
    for sql in [
      "SELECT segment_id, frame_index, time FROM frames WHERE id = (SELECT max(id) FROM frames WHERE segment_id = 3)",
      "SELECT segment_id, frame_index FROM frames WHERE rowid = (SELECT min(id) FROM frames WHERE segment_id = 12)",
      "SELECT frame_index, time FROM frames WHERE segment_id = 3 AND time >= (SELECT min(time) + 20 FROM frames WHERE segment_id = 3) ORDER BY time LIMIT 5",
      "SELECT frame_index, time FROM frames WHERE segment_id = 12 ORDER BY time DESC LIMIT 4",
      "SELECT frame_index FROM frames WHERE segment_id = 2 AND frame_index BETWEEN 3 AND 6",
      "SELECT count(*), min(time), max(time) FROM frames WHERE context_id = (SELECT id FROM contexts ORDER BY id LIMIT 1)",
      "SELECT f.segment_id, count(*), sum(f.ocr_state) FROM frames f JOIN segments s ON s.id = f.segment_id GROUP BY 1",
      "SELECT s.path, f.frame_index FROM segments s LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = s.id ORDER BY time DESC LIMIT 1)",
      "SELECT segment_id, frame_index FROM frames WHERE time > (SELECT avg(time) FROM frames) ORDER BY time LIMIT 7",
      "SELECT segment_id, frame_index FROM frames WHERE time <= (SELECT avg(time) FROM frames) ORDER BY time DESC LIMIT 7",
      "SELECT segment_id, frame_index FROM frames WHERE ocr_state = 1 AND segment_id IN (2, 11, 12) ORDER BY time DESC LIMIT 9",
      "SELECT count(*) FROM frames a JOIN frames b ON b.segment_id = a.segment_id AND b.frame_index = a.frame_index + 1 WHERE a.segment_id IN (1, 12)",
      "SELECT c.app, count(*) FROM frames f LEFT JOIN contexts c ON c.id = f.context_id WHERE f.time BETWEEN (SELECT min(time) FROM frames) + 3000 AND (SELECT max(time) FROM frames) - 3000 GROUP BY 1",
      "SELECT count(*), count(input), count(win_x), count(display_id) FROM frames",
    ] {
      XCTAssertEqual(rows(new, sql), rows(old, sql), sql)
    }
    XCTAssertEqual(rows(new, "SELECT type FROM temp.sqlite_master WHERE name = 'frames'"), ["table"], "asked of the two tables, not a view of them")
    XCTAssertEqual(try indexRows(packs.url.deletingLastPathComponent(), "SELECT count(*) FROM frames WHERE segment_id = 12"),
                   try indexRows(tables.url.deletingLastPathComponent(), "SELECT count(*) FROM frames WHERE segment_id = 12"))

    // Only reading, a statement at a time.
    XCTAssertThrowsError(try new.agentSQL("DELETE FROM segments"))
    XCTAssertThrowsError(try new.agentSQL("SELECT 1; SELECT 2"))
    XCTAssertThrowsError(try new.agentSQL("SELECT * FROM line_spans"), "the tables are gone: said so, not answered with nothing")
    XCTAssertThrowsError(try new.agentSQL("SELECT count(*) FROM screen_text WHERE query = ''"), "as `lines_fts MATCH ''` was")
    XCTAssertEqual(try new.agentSQL("SELECT count(*) FROM screen_text WHERE query = '\"\"'").rows, [["0"]])
    XCTAssertTrue(try new.agentSQL("SELECT text FROM screen_text WHERE query = 'alpha' LIMIT 3", maxRows: 2).more)
  }

  /// With frames that are never read, and lines that creep: sealed or not, the same answers.
  func testTheSameAnswersWithUnreadFramesAndCreepingLines() throws {
    var random = Random(state: 2718)
    try record(0..<20, random: &random, unreadable: true, creeping: true)
    assertSameAnswers("nothing sealed yet")
    settle(random: &random)
    // (Sealing tries a recording's unreadable frames once more first: they fail again.)
    while true {
      let pending = packs.pendingFrames(limit: 50)
      for f in pending { packs.markFailed(frameID: f.id) }
      if pending.isEmpty && !packs.sealNext() { break }
    }
    XCTAssertEqual(packs.storeStatus().sealed, 20)
    assertSameAnswers("all sealed")
  }
}
