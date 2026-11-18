import SQLite3
import XCTest
@testable import Opticon

/// Passages (Passages.swift): lines that read on from one another are found as a recording is
/// sealed, and a phrase the screen wrapped is found over the end of its line.
final class PassageTests: XCTestCase {
  private let paragraph = [
    "The quarterly report shows that revenue grew by",
    "twelve percent while operating costs held steady",
    "across every region except the northern division",
    "where a warehouse fire delayed three shipments",
    "until the insurance assessment was completed in",
    "late autumn.",
  ]
  private let notes = ["Notes from the meeting held on", "Tuesday about the new budget", "proposal for next year"]
  private let menu = ["File", "Edit", "View"]

  /// A page whose paragraph scrolls up a line every two frames (three of its lines on screen at
  /// once: it's never seen whole), with a note beside it and a menu that stay where they are.
  private func frames() -> [[PackStore.Box]?] {
    let height = 0.02, pitch = 0.026
    return (0..<8).map { f in
      var boxes: [PackStore.Box] = []
      let top = f / 2
      for i in top..<min(top + 3, paragraph.count) {
        boxes.append(PackStore.Box(text: paragraph[i], rect: CGRect(x: 0.1, y: 0.2 + Double(i - top) * pitch, width: i == 5 ? 0.12 : 0.5, height: height)))
      }
      for (i, line) in notes.enumerated() {
        boxes.append(PackStore.Box(text: line, rect: CGRect(x: 0.65, y: 0.2 + Double(i) * pitch, width: i == 2 ? 0.2 : 0.27, height: height)))
      }
      for (i, item) in menu.enumerated() {
        boxes.append(PackStore.Box(text: item, rect: CGRect(x: 0.9, y: 0.05 + Double(i) * pitch, width: 0.03, height: height)))
      }
      return boxes
    }
  }

  private func makeStore(recordings: [Int64] = [1]) throws -> (store: PackStore.Store, path: String) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-passages-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("sealed.sqlite").path
    let store = try PackStore.Store(path: path)
    let frames = frames()
    for segment in recordings {
      let start = 1_767_261_600.0 + Double(segment) * 3600
      try store.add(segment: segment, frames: frames.count, PackStore.seal(times: frames.indices.map { start + Double($0) * 2 }, frames: frames))
    }
    return (store, path)
  }

  /// A recording's passages, as the text of their lines.
  private func passages(_ store: PackStore.Store, _ segment: Int64 = 1) throws -> [[String]] {
    let place = try XCTUnwrap(store.lines(of: segment))
    let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
    return store.passages(of: segment).map { $0.lines.map { texts[$0] } }.sorted { $0[0] < $1[0] }
  }

  /// What FTS5 says of each line alone (each a document of its own, in an index made for the
  /// asking): the lines of every recording that match, by what they say and which recording
  /// they're of. What a line of a passage is to be found by.
  private func alone(_ store: PackStore.Store, _ expression: String) throws -> [String] {
    var out: [String] = []
    for place in store.numbering().places {
      let texts = store.text(from: place.first, lines: place.lines)
      let matching = try store.judge(expression, texts).get()
      for (i, text) in texts.enumerated() where matching[i] { out.append("\(place.segment): " + String(decoding: text, as: UTF8.self)) }
    }
    return out.sorted()
  }

  /// Lines by what they say and which recording they're of.
  private func named(_ path: String, _ lines: [Int64]) throws -> [String] {
    let store = try PackStore.Store(path: path, readOnly: true)
    return try lines.map { number in
      let place = try XCTUnwrap(store.recording(holding: number))
      let held = try XCTUnwrap(store.chunk(holding: number))
      return "\(place.segment): " + String(decoding: held.chunk.bytes(Int(number - held.id)), as: UTF8.self)
    }.sorted()
  }

  /// What a phrase is found over, as the text of the lines, and the frames they're all on screen.
  private func crossings(_ search: PackStore.Search, _ store: PackStore.Store, _ phrase: String) throws -> [(lines: [String], frames: [Int])] {
    try search.crossings(matching: "\"\(phrase)\"").map { crossing in
      let place = try XCTUnwrap(store.lines(of: crossing.segment))
      let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
      let bits = try XCTUnwrap(search.frames(of: crossing))
      return (crossing.lines.map { texts[$0] }, (0..<place.frames).filter { bits.v[$0 >> 6] >> UInt64($0 & 63) & 1 == 1 })
    }
  }

  func testAParagraphThatScrollsIsOnePassage() throws {
    let (store, _) = try makeStore()
    // (The paragraph was never on screen whole; the menu's items are too short a line to be one that wrapped.)
    XCTAssertEqual(try passages(store), [notes, paragraph])
  }

  func testAPhraseIsFoundOverTheEndOfALine() throws {
    let (store, path) = try makeStore()
    let search = try PackStore.Search(path: path)
    // A passage's lines are in the index once, with the passage, and not each alone as well.
    XCTAssertEqual(store.scalar("SELECT count(*) FROM line_fts_0 WHERE line_fts_0 MATCH 'warehouse OR quarterly OR budget'"), 0)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM line_fts_0 WHERE line_fts_0 MATCH 'file OR edit OR view'"), 3)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM passage_fts_0 WHERE passage_fts_0 MATCH 'warehouse OR budget'"), 2)
    XCTAssertEqual(try search.lines(matching: "\"warehouse fire\"").count, 1)
    XCTAssertEqual(try search.lines(matching: "\"grew by twelve percent\"").count, 2, "the two lines it's over")

    var found = try crossings(search, store, "grew by twelve percent")
    XCTAssertEqual(found.map(\.lines), [Array(paragraph[0...1])])
    XCTAssertEqual(found.map(\.frames), [[0, 1]], "the frames both lines are on screen")

    found = try crossings(search, store, "completed in late autumn")
    XCTAssertEqual(found.map(\.lines), [Array(paragraph[4...5])])
    XCTAssertEqual(found.map(\.frames), [[6, 7]])

    // Over two line ends.
    found = try crossings(search, store, "steady across every region except the northern division where")
    XCTAssertEqual(found.map(\.lines), [Array(paragraph[1...3])])
    XCTAssertEqual(found.map(\.frames), [[2, 3]])

    found = try crossings(search, store, "budget proposal")
    XCTAssertEqual(found.map(\.lines), [Array(notes[1...2])])
    XCTAssertEqual(found.map(\.frames), [Array(0..<8)])

    // Inside a line (the lines' own index finds it), from one column to the other, down the menu: nothing.
    XCTAssertTrue(try crossings(search, store, "warehouse fire").isEmpty)
    XCTAssertTrue(try crossings(search, store, "grew by notes from").isEmpty)
    XCTAssertTrue(try crossings(search, store, "file edit").isEmpty)
    // A word in every line of a passage, but no phrase of them.
    XCTAssertTrue(try search.crossings(matching: "revenue AND shipments").isEmpty)
    XCTAssertThrowsError(try search.crossings(matching: "\"unfinished"))
  }

  /// Which line a word is in is told from how many words the index makes of each line, which
  /// isn't how many are between its spaces.
  func testWordsAreCountedAsTheIndexCountsThem() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-passages-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("sealed.sqlite").path
    let store = try PackStore.Store(path: path)
    let lines = [
      "State-of-the-art e-mail filtering (v2.1) catches",
      "ninety-nine percent — naïve café's — of unwanted",
      "messages; the rest: re-read/re-sent by 3.14 people",
      "→ ✓ … and (lastly) nothing-else is left.",
    ]
    let frame = lines.enumerated().map { PackStore.Box(text: $1, rect: CGRect(x: 0.1, y: 0.2 + Double($0) * 0.026, width: 0.5, height: 0.02)) }
    try store.add(segment: 1, frames: 2, PackStore.seal(times: [1_767_261_600, 1_767_261_602], frames: [frame, frame]))
    XCTAssertEqual(try passages(store), [lines])
    XCTAssertEqual(store.passages(of: 1).first?.words, [10, 8, 11, 6])
    let search = try PackStore.Search(path: path)
    func found(_ phrase: String) throws -> [[String]] { try crossings(search, store, phrase).map(\.lines) }
    XCTAssertEqual(try found("catches ninety nine"), [Array(lines[0...1])])
    XCTAssertEqual(try found("1 catches ninety"), [Array(lines[0...1])])
    XCTAssertEqual(try found("cafe s of unwanted messages"), [Array(lines[1...2])])
    XCTAssertEqual(try found("people and lastly"), [Array(lines[2...3])])
    XCTAssertEqual(try found("unwanted messages the rest re read re sent by 3 14 people and"), [Array(lines[1...3])])
    XCTAssertTrue(try found("filtering v2 1 catches").isEmpty)
    XCTAssertTrue(try found("nothing else is left").isEmpty)
    // Two phrases of one expression, each over a line end of its own.
    XCTAssertEqual(try search.crossings(matching: "\"catches ninety\" AND \"people and\"").map(\.lines.count), [2, 2])
  }

  func testDeletingARecordingTakesItsPassagesOut() throws {
    let (store, path) = try makeStore(recordings: [1, 2, 3])
    XCTAssertEqual(try PackStore.Search(path: path).crossings(matching: "\"grew by twelve\"").map(\.segment).sorted(), [1, 2, 3])
    try store.delete(segment: 2)
    try store.delete(segment: 2)
    let search = try PackStore.Search(path: path)
    XCTAssertEqual(try search.crossings(matching: "\"grew by twelve\"").map(\.segment).sorted(), [1, 3])
    XCTAssertEqual(try search.crossings(matching: "\"budget proposal\"").map(\.segment).sorted(), [1, 3])
    XCTAssertTrue(store.passages(of: 2).isEmpty)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM seg_passages"), 2)
    // (And what's left reads as it did.)
    XCTAssertEqual(try passages(store, 3), [notes, paragraph])
  }

  /// A recording's lines are kept with each passage's one after another, in the order they're
  /// read (a paragraph that scrolled: its lines weren't first seen in that order beside the
  /// rest); and nothing else of it is other than it was sealed as.
  func testAPassagesLinesAreKeptInTheOrderTheyAreRead() throws {
    let (store, _) = try makeStore(recordings: [1, 2])
    let frames = frames()
    for segment in [Int64(1), 2] {
      let sealed = PackStore.seal(times: frames.indices.map { 1_767_261_600.0 + Double(segment) * 3600 + Double($0) * 2 }, frames: frames)
      let place = try XCTUnwrap(store.lines(of: segment))
      let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
      let first = PackStore.unpack(sealed.bytes).lines
      XCTAssertEqual(texts, paragraph + notes + menu)
      XCTAssertEqual(first, Array(paragraph[0...2]) + notes + menu + Array(paragraph[3...5]), "as they were first seen")
      XCTAssertEqual(store.passages(of: segment).map(\.lines), [Array(0..<6), Array(6..<9)])
      for frame in 0..<8 {
        let expected = (frames[frame] ?? []).map(\.packed)
        XCTAssertEqual(Set(store.boxes(segment: segment, frame: frame)), Set(expected), "frame \(frame)")
        XCTAssertEqual(store.boxes(segment: segment, frame: frame).count, expected.count)
      }
      let d = PackStore.difference(try XCTUnwrap(store.pack(segment)), sealed.bytes)
      XCTAssertEqual([d.onlyFirst, d.onlySecond], [0, 0], "the same sightings")
    }
  }

  /// A line of a passage is found by what it would be found by had it been indexed alone
  /// (what FTS5 says of each line as a document of its own), whatever is asked that has no
  /// phrase over a line's end; and the app's search finds the frames its line is on.
  func testALineOfAPassageIsFoundAsItWouldBeAlone() throws {
    let (store, path) = try makeStore(recordings: [1, 2])
    let search = try PackStore.Search(path: path)
    XCTAssertEqual(try named(path, try search.lines(matching: "warehouse")), ["1: " + paragraph[3], "2: " + paragraph[3]])
    let asked = [
      "warehouse", "wareh*", "the", "\"warehouse fire\"", "\"the northern division\"", "t*", "\"late autumn\"", "file", "nothere",
      "revenue OR shipments", "notes OR file OR autumn", "\"warehouse fire\" OR \"new budget\" OR view",
      "revenue AND shipments", "warehouse AND delayed", "warehouse delayed", "the a", "the AND the", "\"warehouse fire\" three", "w* AND d*", "file AND edit",
      "warehouse NOT delayed", "the NOT warehouse", "the NOT (warehouse OR quarterly)", "the a NOT warehouse", "the AND w* NOT \"warehouse fire\"",
      "the NOT \"division where\"", "\"the northern\" division NOT \"every region\"", "the NOT nothere", "nothere NOT the", "the NOT the", "the NOT warehouse NOT quarterly", "the NOT warehouse fire", "(revenue OR fire) AND (the OR where)", "revenue OR fire AND where",
      "NEAR(warehouse delayed, 2)", "NEAR(warehouse shipments, 1)", "NEAR(revenue shipments, 50)", "NEAR(\"a warehouse\" three)",
      "^where", "^the", "^\"twelve percent\"", "^late + autumn", "text : fire", "{text} : fire AND where", "where + a + warehouse",
      "\"\"", "the OR \"\"", "\"the\" \"quarterly\" report*", "NOTES", "près OR \"wärehouse\"",
    ]
    for expression in asked {
      let found = try search.lines(matching: expression)
      XCTAssertEqual(try named(path, found), try alone(store, expression), expression)
      XCTAssertEqual(found, Array(Set(found)).sorted(), "in order, each once: \(expression)")
    }
    XCTAssertEqual(try alone(store, "warehouse").count, 2)
    XCTAssertEqual(try alone(store, "the NOT warehouse").count, 10)
    // Over a line's end: no line has it alone, and the lines it's over are found.
    for expression in ["\"grew by twelve\"", "\"budget proposal\" OR nothere", "\"steady across\" AND costs", "\"in late\" NOT steady", "\"in late\" NOT (steady OR nothere)"] {
      XCTAssertEqual(try alone(store, expression), [], expression)
      XCTAssertEqual(try search.lines(matching: expression).count, 4, expression)
    }
    // One recording's lines alone, as a statement that names a recording asks.
    let place = try XCTUnwrap(search.numbering.places.last)
    let among = place.first...(place.first + Int64(place.lines) - 1)
    for expression in ["warehouse", "the AND a", "the NOT warehouse", "\"grew by twelve\""] {
      XCTAssertEqual(try search.lines(matching: expression, among: among), try search.lines(matching: expression).filter(among.contains), expression)
    }
    // The app's search: the frames a word's line is on screen, not all its passage's (some line
    // of the paragraph is on every frame; the line about the warehouse, from the third on).
    func frames(_ query: String) -> [Int] {
      guard let bits = search.bits(query)[1] else { return [] }
      return (0..<8).filter { bits.v[$0 >> 6] >> UInt64($0 & 63) & 1 == 1 }
    }
    XCTAssertEqual(frames("warehouse"), Array(2..<8))
    XCTAssertEqual(frames("quarterly revenue"), [0, 1])
    XCTAssertEqual(frames("revenue shipments"), [], "never on screen together")
    XCTAssertEqual(frames("costs fire"), [2, 3])
    XCTAssertEqual(frames("budget file"), Array(0..<8))
    XCTAssertThrowsError(try search.lines(matching: "warehouse AND AND"))
    XCTAssertThrowsError(try search.lines(matching: "\"unfinished"))
  }

  /// Asked in SQL, as an agent asks: a phrase the screen wrapped comes back as the lines it's on,
  /// once the recording is sealed (the app's own sealing makes the passages).
  func testAPhraseOverALineEndIsFoundInSQL() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-passages-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    let start = 1_767_261_600.0
    for (i, boxes) in frames().enumerated() {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-01-01/10-00-00.mp4", segmentStart: start, index: i, time: start + Double(i) * 2, context: nil))
      db.setText(frameID: id, boxes: (boxes ?? []).map { TextDatabase.TextBox(text: $0.text, rect: $0.rect) })
    }
    // Still open: its lines are found, a phrase over the end of one isn't yet.
    XCTAssertEqual(try db.agentSQL("SELECT DISTINCT text FROM screen_text WHERE query = '\"warehouse fire\"'").rows, [[paragraph[3]]])
    XCTAssertEqual(try db.agentSQL("SELECT DISTINCT text FROM screen_text WHERE query = '\"grew by twelve percent\"'").rows, [])
    db.markCompacted(segmentPath: "2026-01-01/10-00-00.mp4")
    while db.sealNext() {}
    _ = db.enterPacksIfReady()
    XCTAssertEqual(db.storeMode, .packs)
    func texts(_ query: String, _ more: String = "") throws -> [String] {
      try db.agentSQL("SELECT DISTINCT text FROM screen_text WHERE query = '\(query)'\(more) ORDER BY text").rows.map { $0[0] ?? "" }
    }
    XCTAssertEqual(try texts("\"grew by twelve percent\""), Array(paragraph[0...1]).sorted())
    // (A recording's lines come as they're read: a passage's one after another.)
    XCTAssertEqual(try db.agentSQL("SELECT DISTINCT text FROM screen_text WHERE segment_id = 1 ORDER BY line").rows.map { $0[0] ?? "" }, paragraph + notes + menu)
    // (`line`: its place among the recording's lines, from 0; the same for each stretch of time it was on screen.)
    XCTAssertEqual(try db.agentSQL("SELECT line, count(*) FROM screen_text WHERE segment_id = 1 AND query = 'warehouse OR file' GROUP BY line ORDER BY line").rows,
                   [["3", "3"], ["9", "1"]], "the paragraph's fourth line, seen at three places as it scrolled; the menu's first, in one")
    XCTAssertEqual(try db.agentSQL("SELECT min(line), max(line), count(DISTINCT line) FROM screen_text WHERE segment_id = 1").rows, [["0", "11", "12"]])
    XCTAssertEqual(try texts("\"steady across every region except the northern division where\""), Array(paragraph[1...3]).sorted())
    XCTAssertEqual(try texts("\"budget proposal\" OR \"warehouse fire\""), ([paragraph[3]] + notes[1...2]).sorted())
    XCTAssertEqual(try texts("\"warehouse fire\""), [paragraph[3]])
    XCTAssertEqual(try texts("revenue AND shipments"), [], "words, not a phrase: a line at a time, as ever")
    XCTAssertEqual(try texts("\"grew by notes from\""), [])
    // More than a phrase: as if the lines it's over were one line, whatever the rest of the passage says.
    XCTAssertEqual(try texts("\"grew by twelve\" AND quarterly"), Array(paragraph[0...1]).sorted())
    XCTAssertEqual(try texts("\"grew by twelve\" AND shipments"), [], "that's two lines further down")
    XCTAssertEqual(try texts("\"grew by twelve\" NOT shipments"), Array(paragraph[0...1]).sorted())
    XCTAssertEqual(try texts("\"grew by twelve\" NOT costs"), [])
    XCTAssertEqual(try texts("^the + quarterly AND \"grew by twelve\""), Array(paragraph[0...1]).sorted())
    XCTAssertEqual(try texts("^\"twelve percent\" AND \"steady across\""), Array(paragraph[1...2]).sorted(), "begins the lines it's over, not the passage")
    XCTAssertEqual(try texts("NEAR(\"by twelve\" costs, 4)"), Array(paragraph[0...1]).sorted())
    XCTAssertEqual(try texts("NEAR(\"by twelve\" costs, 2)"), [])
    XCTAssertEqual(try texts("\"grew by twelve\" OR \"budget proposal\" OR fire"), (paragraph[0...1] + [paragraph[3]] + notes[1...2]).sorted())
    // With a recording or times said too.
    XCTAssertEqual(try texts("\"completed in late autumn\"", " AND segment_id = 1"), Array(paragraph[4...5]).sorted())
    XCTAssertEqual(try texts("\"completed in late autumn\"", " AND segment_id = 2"), [])
    XCTAssertEqual(try texts("\"completed in late autumn\"", " AND start >= 1767261600 AND start <= 1767261700"), Array(paragraph[4...5]).sorted())
    XCTAssertEqual(try db.agentSQL("SELECT count(*) FROM screen_text WHERE query = '\"file edit\"'").rows, [["0"]])
    XCTAssertThrowsError(try db.agentSQL("SELECT count(*) FROM screen_text WHERE query = '\"grew by\" AND AND'"))
  }

  /// A long passage that says the same words on every line: asked for words near each other,
  /// FTS5 leaves the last few places out of what it says of a document with dozens, and every
  /// line is found all the same.
  func testWordsNearEachOtherInALongPassage() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-passages-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("sealed.sqlite").path
    let store = try PackStore.Store(path: path)
    // (Sixty lines: a word of each is in the passage sixty times, which FTS5 keeps as sixty bytes in room for sixty-four.)
    let frame = (0..<60).map { PackStore.Box(text: "alpha item \($0) beta gamma", rect: CGRect(x: 0.1, y: 0.02 + Double($0) * 0.013, width: 0.4, height: 0.01)) }
    try store.add(segment: 1, frames: 2, PackStore.seal(times: [1_767_261_600, 1_767_261_602], frames: [frame, frame]))
    XCTAssertEqual(store.passages(of: 1).map(\.lines.count), [60])
    let search = try PackStore.Search(path: path)
    for expression in ["NEAR(\"alpha\" \"alpha\", 3)", "NEAR(alpha item, 3)", "NEAR(alpha beta gamma, 5)", "NEAR(item gamma, 0)", "NEAR(alpha 59)", "alpha NOT NEAR(alpha 3)", "NEAR(gamma alpha, 2)",
                       "^alpha", "^item", "^\"alpha item 7\"", "^\"alpha item\"*"] {
      XCTAssertEqual(try named(path, try search.lines(matching: expression)), try alone(store, expression), expression)
    }
    XCTAssertEqual(try search.lines(matching: "^\"gamma alpha\"").count, 0)
    XCTAssertEqual(try search.lines(matching: "NEAR(alpha item, 3)").count, 60)
    XCTAssertEqual(try search.lines(matching: "NEAR(gamma alpha, 2)").count, 0, "the end of one line and the start of the next aren't near each other, as lines")
    XCTAssertEqual(try search.lines(matching: "\"gamma alpha\"").count, 60, "though a phrase over the two is found")
  }

  func testHowAnExpressionIsAskedOfPassages() {
    typealias Ask = PackStore.PassageAsk
    // A word or a phrase, or any of several: where it is says which lines.
    for e in ["alpha", "\"two words\"", "alph*", "\"two wor\"*", "a OR b", "\"a b\" OR c* OR \"d\"", " alpha ", "near", "\"\""] {
      XCTAssertEqual(PackStore.ask(for: e), Ask.any, e)
    }
    // All of several: a line has every one.
    for e in ["a b", "a AND b", "\"a b\" c AND d*", "\"one\" \"two\"", "and or not"] {
      XCTAssertEqual(PackStore.ask(for: e), Ask.all, e)
    }
    // One, as the first of its line.
    XCTAssertEqual(PackStore.ask(for: "^alpha"), Ask.first(query: "alpha"))
    XCTAssertEqual(PackStore.ask(for: " ^ \"two words\"* "), Ask.first(query: "\"two words\"*"))
    // Anything else is asked of each line again; of the passages first, the expression itself,
    func other(_ e: String) -> String? {
      if case .other(let candidates, let near) = PackStore.ask(for: e) { return candidates + (near ? " (near)" : "") }
      return nil
    }
    for e in ["a OR b c", "a AND b OR c", "(a OR b) AND c", "text : a", "a + b", "near (a OR b)"] {
      XCTAssertEqual(other(e), e, e)
    }
    for e in ["NEAR(a b, 4)", "NEAR(\"a b\" c)", "x OR NEAR (a b)"] {
      XCTAssertEqual(other(e), e + " (near)", e)
    }
    // Some wanted and one not: where they are says (the passages are asked for the wanted, and told to say where the other is).
    XCTAssertEqual(PackStore.ask(for: "a NOT b"), Ask.except(wanted: 1, query: "(a) AND (a OR b)"))
    XCTAssertEqual(PackStore.ask(for: "\"two words\" c AND d* NOT \"e f\""), Ask.except(wanted: 3, query: "(\"two words\" AND c AND d*) AND (\"two words\" OR \"e f\")"))
    // or, where a passage that doesn't match may have a line that does, any of its words and phrases.
    XCTAssertEqual(other("a NOT b c"), "a OR b OR c")
    XCTAssertEqual(other("a NOT b NOT c"), "a OR b OR c")
    XCTAssertEqual(other("a OR b NOT c"), "a OR b OR c")
    XCTAssertEqual(other("a NOT (b)"), "a OR b")
    XCTAssertEqual(other("^\"two words\" OR \"a b\"* OR \"one\""), "\"two words\" OR \"a b\"* OR \"one\"")
    XCTAssertEqual(PackStore.ask(for: "\"say \"\"so\"\"\" NOT x"), Ask.except(wanted: 1, query: "(\"say \"\"so\"\"\") AND (\"say \"\"so\"\"\" OR x)"))
    XCTAssertEqual(other("^a AND text : b AND NEAR(c d, 5) NOT {text other} : e"), "a OR b OR c OR d OR e (near)")
    XCTAssertEqual(other("\"NOT really\" AND \"one\""), nil, "a word of a phrase isn't an operator")
  }

  /// Things in a column that aren't a text read down: by the rules, not passages.
  func testWhatIsStackedButIsNotRead() {
    func links(_ boxes: [(x: Double, y: Double, w: Double, h: Double)], rules: PackStore.PassageRules = PackStore.PassageRules()) -> [[Int]] {
      let steps = boxes.map { (x: UInt16($0.x * 52428), y: UInt16($0.y * 52428), w: UInt16($0.w * 52428), h: UInt16($0.h * 52428)) }
      let found = PackStore.links(counts: [Int](repeating: 1, count: boxes.count), runs: boxes.map { _ in (f0: 0, n: 4) }, boxes: steps, rules: rules)
      return PackStore.passages(lines: boxes.count, links: found)
    }
    // Two lines of a paragraph.
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.02), (0.1, 0.226, 0.5, 0.02)]), [[0, 1]])
    // The lower set in a little (a list item's second line, under its bullet), or the upper (a paragraph's first line).
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.02), (0.13, 0.226, 0.47, 0.02)]), [[0, 1]])
    XCTAssertEqual(links([(0.13, 0.2, 0.47, 0.02), (0.1, 0.226, 0.5, 0.02)]), [[0, 1]])
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.02), (0.13, 0.226, 0.47, 0.02)], rules: PackStore.PassageRules(indent: 0)), [])
    // Set in further than that; beside it more than under it; a heading over text (another size); a blank line between.
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.02), (0.17, 0.226, 0.5, 0.02)]), [])
    XCTAssertEqual(links([(0.1, 0.2, 0.04, 0.02), (0.13, 0.226, 0.5, 0.02)]), [])
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.03), (0.1, 0.236, 0.5, 0.02)]), [])
    XCTAssertEqual(links([(0.1, 0.2, 0.5, 0.02), (0.1, 0.252, 0.5, 0.02)]), [])
    // A short line over a long one (a paragraph's last line, then the next paragraph): read on, unless the rules ask that a line fill its block.
    XCTAssertEqual(links([(0.1, 0.2, 0.2, 0.02), (0.1, 0.226, 0.5, 0.02)]), [[0, 1]])
    XCTAssertEqual(links([(0.1, 0.2, 0.2, 0.02), (0.1, 0.226, 0.5, 0.02)], rules: PackStore.PassageRules(fill: 0.7)), [])
    // Numbers down a margin.
    XCTAssertEqual(links([(0.1, 0.2, 0.03, 0.02), (0.1, 0.226, 0.03, 0.02)]), [])
    XCTAssertEqual(links([(0.1, 0.2, 0.03, 0.02), (0.1, 0.226, 0.03, 0.02)], rules: PackStore.PassageRules(width: 0)), [[0, 1]])
    // Centred, if asked for.
    XCTAssertEqual(links([(0.2, 0.2, 0.6, 0.02), (0.3, 0.226, 0.4, 0.02)]), [])
    XCTAssertEqual(links([(0.2, 0.2, 0.6, 0.02), (0.3, 0.226, 0.4, 0.02)], rules: PackStore.PassageRules(centred: true)), [[0, 1]])
    // Never on screen together.
    let apart = PackStore.links(counts: [1, 1], runs: [(f0: 0, n: 4), (f0: 4, n: 4)],
                                boxes: [(x: 5000, y: 10000, w: 26000, h: 1000), (x: 5000, y: 11300, w: 26000, h: 1000)])
    XCTAssertTrue(apart.isEmpty)
    // A line with two seen under it: the one seen there longer is the next.
    let two = PackStore.links(counts: [1, 1, 1], runs: [(f0: 0, n: 10), (f0: 0, n: 3), (f0: 3, n: 7)],
                              boxes: [(x: 5000, y: 10000, w: 26000, h: 1000), (x: 5000, y: 11300, w: 26000, h: 1000), (x: 5000, y: 11300, w: 25000, h: 1000)])
    XCTAssertEqual(PackStore.passages(lines: 3, links: two), [[0, 2]])
  }
}
