import SQLite3
import XCTest
@testable import Opticon

/// The pack store prototype (`PackStoreLab.swift`) against `TextDatabase` on made-up recordings: it
/// must find what the app finds, and show the boxes the app shows.
final class PackStoreTests: XCTestCase {
  private struct Random {
    var state: UInt64
    mutating func next(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(below))
    }
  }

  private static let vocabulary = ["alpha", "alphabet", "bravo", "bravado", "charlie", "chart", "delta", "echo", "foxtrot", "golf", "hotel", "india",
                                   "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform",
                                   "victor", "whiskey", "xray", "yankee", "zulu", "café", "Zürich", "naïve"]

  private struct Library {
    var folder: URL
    var db: TextDatabase
    /// Each recording's path and frames (time, boxes).
    var recordings: [(path: String, frames: [(time: TimeInterval, boxes: [TextDatabase.TextBox])])]
  }

  /// A few recordings through `insertFrame` and `setText`: lines of a few words each, coming and
  /// going from frame to frame, some of them at two places at once.
  private static let contexts = [
    AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Alpha report", url: "https://example.com/reports/alpha"),
    AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Quarterly numbers", url: "https://numbers.example.org/q3"),
    AppContext(app: "Xcode", bundleID: "com.apple.dt.Xcode", window: "bravo.swift", url: nil),
    AppContext(app: "Terminal", bundleID: "com.apple.Terminal", window: "zsh", url: nil),
  ]

  /// `contexts`: each frame is given an app, window and URL, changing every few frames (and none at all now and then).
  private func makeLibrary(recordings count: Int = 5, frames: Int = 40, seed: UInt64 = 7, contexts: Bool = false,
                           vocabulary: [String] = PackStoreTests.vocabulary, words: ClosedRange<Int> = 2...5) throws -> Library {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-pack-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    // (The tables as they were: what these compare the packs with.)
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .legacy))
    var random = Random(state: seed)
    var out = Library(folder: folder, db: db, recordings: [])
    for r in 0..<count {
      let path = "2026-01-0\(r + 1)/10-00-00.mp4"
      let start = 1_767_261_600.0 + Double(r) * 86400
      var pool: [TextDatabase.TextBox] = []
      for i in 0..<30 {
        let text = (0..<(words.lowerBound + random.next(words.count))).map { _ in vocabulary[random.next(vocabulary.count)] }.joined(separator: " ")
        pool.append(.init(text: text, rect: CGRect(x: 0.05 + Double(random.next(4)) * 0.2, y: 0.02 + Double(i) * 0.03, width: 0.15, height: 0.02)))
      }
      pool.append(.init(text: pool[0].text, rect: CGRect(x: 0.6, y: 0.95, width: 0.15, height: 0.02)))  // the same line, somewhere else
      var on = pool.map { _ in random.next(3) == 0 }
      var list: [(time: TimeInterval, boxes: [TextDatabase.TextBox])] = []
      var context: AppContext?
      for i in 0..<frames {
        for k in on.indices where random.next(5) == 0 { on[k].toggle() }
        let boxes = zip(pool, on).filter(\.1).map(\.0)
        let time = start + Double(i) * 2
        if contexts, random.next(4) == 0 {
          let pick = random.next(Self.contexts.count + 1)
          context = pick < Self.contexts.count ? Self.contexts[pick] : nil
        }
        let id = try XCTUnwrap(db.insertFrame(segmentPath: path, segmentStart: start, index: i, time: time, context: context))
        db.setText(frameID: id, boxes: boxes)
        list.append((time, boxes))
      }
      out.recordings.append((path, list))
    }
    return out
  }

  private func index(_ library: Library) throws -> OpaquePointer {
    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(library.folder.appendingPathComponent("opticon.sqlite").path, &raw, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
    addTeardownBlock { sqlite3_close_v2(raw) }
    return try XCTUnwrap(raw)
  }

  private func packStore(of library: Library, perPart: Int = 2) throws -> String {
    let path = library.folder.appendingPathComponent("packs-\(UUID()).sqlite").path
    try PackStore.build(from: library.folder.appendingPathComponent("opticon.sqlite").path, to: path, perPart: perPart)
    return path
  }

  private func assertSame(_ a: [PackStore.Stretch], _ b: [PackStore.Stretch], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, what, file: file, line: line)
    for (x, y) in zip(a, b) {
      XCTAssertEqual(x.start, y.start, accuracy: 0.002, what, file: file, line: line)
      XCTAssertEqual(x.end, y.end, accuracy: 0.002, what, file: file, line: line)
    }
  }

  private var queries: [String] {
    var random = Random(state: 99)
    let pairs = (0..<40).map { _ in Self.vocabulary[random.next(Self.vocabulary.count)] + " " + Self.vocabulary[random.next(Self.vocabulary.count)] }
    return Self.vocabulary + ["al", "br", "ch", "cafe", "zurich", "naive", "nothere"] + pairs
  }

  func testFindsTheStretchesTheAppFinds() throws {
    let library = try makeLibrary()
    let search = try PackStore.Search(path: try packStore(of: library))
    let raw = try index(library)
    var found = 0
    for q in queries {
      let got = search.stretches(q)
      // The app's own answer (what Playback's timeline is given), and the same thing read off the tables.
      assertSame(got, library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, "“\(q)” against TextDatabase")
      assertSame(got, PackStore.stretchesAsItIs(index: raw, q), "“\(q)” against line_spans")
      found += got.count
    }
    XCTAssertGreaterThan(found, 500, "the queries find things")
    XCTAssertTrue(search.stretches("nothere").isEmpty)
  }

  /// Frames kept as runs of contexts in each recording: a search of app names, window titles and
  /// URLs finds what the app's does, alone and together with the text.
  func testFindsAppsTitlesAndURLsAsTheAppDoes() throws {
    let library = try makeLibrary(recordings: 4, contexts: true)
    let path = try packStore(of: library)
    let store = try PackStore.Store(path: path, readOnly: true)
    let search = try PackStore.Search(path: path)
    let raw = try index(library)
    // Each frame's context is the one the app's index has for it.
    for segment in 1...4 {
      var expected: [Int64?] = []
      var s: OpaquePointer?
      XCTAssertEqual(sqlite3_prepare_v2(raw, "SELECT context_id FROM frames WHERE segment_id = \(segment) ORDER BY frame_index", -1, &s, nil), SQLITE_OK)
      while sqlite3_step(s) == SQLITE_ROW { expected.append(sqlite3_column_type(s, 0) == SQLITE_NULL ? nil : sqlite3_column_int64(s, 0)) }
      sqlite3_finalize(s)
      XCTAssertEqual(store.contexts(of: Int64(segment)), expected)
      XCTAssertTrue(expected.contains { $0 != nil })
    }
    var found = 0, ofContexts = 0
    for q in ["safari", "xcode", "terminal", "example.com", "numbers.example.org", "report", "quarterly", "swift", "zsh", "alpha", "bravo", "alpha report",
              "bravo xcode", "nothere"] + Self.vocabulary.prefix(8) {
      // The contexts that match, asked of the app's own tables as `searchAll` asks.
      var ids = Set<Int64>()
      if let match = TextDatabase.ftsQuery(q) {
        var s: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(raw, "SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?1 UNION SELECT id FROM contexts WHERE url LIKE ?2 ESCAPE '\\'", -1, &s, nil), SQLITE_OK)
        sqlite3_bind_text(s, 1, match, -1, PackStore.transient)
        if let part = TextDatabase.urlPart(q) { sqlite3_bind_text(s, 2, TextDatabase.likePattern(part), -1, PackStore.transient) }
        while sqlite3_step(s) == SQLITE_ROW { ids.insert(sqlite3_column_int64(s, 0)) }
        sqlite3_finalize(s)
      }
      let shown = store.stretches(showingContexts: ids, times: search.allTimes)
      var joined: [PackStore.Stretch] = []
      for r in (PackStore.stretches(search.bits(q), times: search.allTimes, gap: -1) + shown).sorted(by: { $0.start < $1.start }) {
        if let last = joined.last, r.start - last.end <= 5 {
          if r.end > last.end { joined[joined.count - 1].end = r.end }
        } else {
          joined.append(r)
        }
      }
      assertSame(joined, library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, q)
      found += joined.count
      ofContexts += shown.count
    }
    XCTAssertGreaterThan(found, 80)
    XCTAssertGreaterThan(ofContexts, 30, "apps, titles and URLs were found")
    // Deleting a recording takes its frames' contexts with it.
    let writable = try PackStore.Store(path: path)
    try writable.delete(segment: 2)
    XCTAssertTrue(writable.contexts(of: 2).isEmpty)
    XCTAssertEqual(writable.scalar("SELECT count(*) FROM context_segments WHERE segment_id = 2"), 0)
    XCTAssertFalse(writable.contexts(of: 3).isEmpty)
  }

  func testOnePartOrManyFindTheSame() throws {
    let library = try makeLibrary()
    let many = try PackStore.Search(path: try packStore(of: library, perPart: 1))
    let one = try PackStore.Search(path: try packStore(of: library, perPart: 100))
    for q in queries { assertSame(many.stretches(q), one.stretches(q), q) }
  }

  func testShowsTheBoxesTheAppShows() throws {
    let library = try makeLibrary(recordings: 2)
    let store = try PackStore.Store(path: try packStore(of: library), readOnly: true)
    for (r, recording) in library.recordings.enumerated() {
      for i in recording.frames.indices {
        let expected = library.db.boxes(segmentPath: recording.path, frameIndex: i).map { PackStore.Box(text: $0.text, rect: $0.rect).packed }
        let got = store.boxes(segment: Int64(r + 1), frame: i)
        XCTAssertEqual(got.count, expected.count)
        XCTAssertEqual(Set(got), Set(expected), "recording \(r + 1), frame \(i)")
        // A box comes back within an eighth of a 16-bit step of where it was: far less than a pixel.
        for b in got.prefix(3) {
          let original = try XCTUnwrap(recording.frames[i].boxes.first { $0.text == b.text && abs($0.rect.minX - b.rect.minX) < 0.001 && abs($0.rect.minY - b.rect.minY) < 0.001 })
          XCTAssertEqual(b.rect.width, original.rect.width, accuracy: 0.0002)
        }
      }
    }
  }

  func testSealingARecordingFromItsFramesIsTheSameAsFromItsSpans() throws {
    let library = try makeLibrary(recordings: 3)
    let built = try packStore(of: library)
    // As capturing would: each frame's text as it's read, then the recording sealed.
    let path = library.folder.appendingPathComponent("captured.sqlite").path
    let store = try PackStore.Store(path: path, perPart: 2)
    for (r, recording) in library.recordings.enumerated() {
      let segment = Int64(r + 1)
      for (i, f) in recording.frames.enumerated() { try store.put(frame: i, of: segment, time: f.time, boxes: f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) }) }
      XCTAssertEqual(store.scalar("SELECT count(*) FROM frame_text"), Int64(recording.frames.count))
      let frames: [[PackStore.Box]?] = recording.frames.map { $0.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) } }
      try store.add(segment: segment, frames: frames.count, PackStore.seal(times: recording.frames.map(\.time), frames: frames))
      XCTAssertEqual(store.scalar("SELECT count(*) FROM frame_text"), 0, "a sealed recording's frames keep no text of their own")
    }
    let a = try PackStore.Search(path: built), b = try PackStore.Search(path: path)
    for q in queries { assertSame(b.stretches(q), a.stretches(q), q) }
    let fromSpans = try PackStore.Store(path: built, readOnly: true)
    for i in 0..<library.recordings[0].frames.count {
      XCTAssertEqual(Set(store.boxes(segment: 1, frame: i)), Set(fromSpans.boxes(segment: 1, frame: i)))
    }
  }

  /// What's one sighting is decided as the app decides it: text that wobbles a pixel or two is the
  /// same sighting, a frame that wasn't read doesn't break one, and a long pause does.
  func testSealingFollowsTheAppsRulesForWhatIsOneSighting() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-pack-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    // (The tables as they were: what these compare the packs with.)
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .legacy))
    let start = 1_767_261_600.0
    func box(_ text: String, x: Double = 0.1, y: Double = 0.2) -> TextDatabase.TextBox { .init(text: text, rect: CGRect(x: x, y: y, width: 0.2, height: 0.02)) }
    // (time after the start, what was read; nil: captured but never read)
    let script: [(Double, [TextDatabase.TextBox]?)] = [
      (0, [box("steady alpha"), box("  padded bravo  ", y: 0.3), box("leaves soon", y: 0.4)]),
      (2, [box("steady alpha", x: 0.1012, y: 0.2018), box("padded bravo", y: 0.3)]),   // wobbles a little: the same sighting
      (4, nil),                                                                          // not read: doesn't break what's either side
      (6, [box("steady alpha", x: 0.0995, y: 0.199), box("padded bravo", y: 0.3), box("moved charlie", y: 0.5)]),
      (8, [box("steady alpha"), box("moved charlie", y: 0.52), box("leaves soon", y: 0.4), box("")]),  // charlie moved: a new sighting
      (40, [box("steady alpha"), box("moved charlie", y: 0.52)]),                       // half a minute on: new sightings
      (42, [box("steady alpha"), box("steady alpha", x: 0.6)]),                         // the same line in two places
      (44, [box("steady alpha", x: 0.6)]),
    ]
    var frames: [[PackStore.Box]?] = []
    for (i, (after, boxes)) in script.enumerated() {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-01-01/10-00-00.mp4", segmentStart: start, index: i, time: start + after, context: nil))
      if let boxes { db.setText(frameID: id, boxes: boxes) }
      frames.append(boxes.map { $0.map { PackStore.Box(text: $0.text, rect: $0.rect) } })
    }
    let path = folder.appendingPathComponent("sealed.sqlite").path
    let store = try PackStore.Store(path: path)
    let sealed = PackStore.seal(times: script.map { start + $0.0 }, frames: frames)
    try store.add(segment: 1, frames: frames.count, sealed)
    let search = try PackStore.Search(path: path)
    for q in ["steady", "alpha", "padded", "bravo", "leaves", "moved charlie", "steady charlie", "padded leaves", "soon"] {
      assertSame(search.stretches(q), db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, q)
    }
    XCTAssertEqual(search.stretches("steady").count, 2, "across the frame that wasn't read, but not across the pause")
    for i in script.indices {
      let expected = db.boxes(segmentPath: "2026-01-01/10-00-00.mp4", frameIndex: i).map { PackStore.Box(text: $0.text, rect: $0.rect).packed }
      XCTAssertEqual(Set(store.boxes(segment: 1, frame: i)), Set(expected), "frame \(i)")
      XCTAssertEqual(store.boxes(segment: 1, frame: i).count, expected.count, "frame \(i)")
    }
    // As many sightings as the app has spans.
    let (_, sightings) = PackStore.unpack(try XCTUnwrap(store.pack(1)))
    XCTAssertEqual(sightings.count, db.spanCount())
  }

  /// One search over everything captured so far: recordings that are sealed, through the index, and
  /// the frames of one still open, by reading them. The same answer as the app's, before the open
  /// recording is sealed and after.
  func testASearchCoversSealedRecordingsAndFramesNotSealedYet() throws {
    let library = try makeLibrary(recordings: 4)
    let path = library.folder.appendingPathComponent("live.sqlite").path
    let store = try PackStore.Store(path: path, perPart: 2)
    func boxes(_ f: (time: TimeInterval, boxes: [TextDatabase.TextBox])) -> [PackStore.Box] { f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) } }
    // Three recordings sealed; the fourth still open, its frames as they were read.
    for (r, recording) in library.recordings.enumerated() {
      for (i, f) in recording.frames.enumerated() { try store.put(frame: i, of: Int64(r + 1), time: f.time, boxes: boxes(f)) }
      if r < 3 {
        try store.add(segment: Int64(r + 1), frames: recording.frames.count,
                      PackStore.seal(times: recording.frames.map(\.time), frames: recording.frames.map { Optional(boxes($0)) }))
      }
    }
    XCTAssertEqual(store.scalar("SELECT count(*) FROM frame_text"), Int64(library.recordings[3].frames.count))
    // (A line has a word that starts with this one, as the index would say: the app's own test, the
    // word folded as the index folds it — "café" is looked for as "cafe".)
    let matches: (String, String) -> Bool = { line, word in
      TextDatabase.wordStarts(in: line, of: [Array(word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().utf8)])[0]
    }
    func check(_ what: String) throws {
      let search = try PackStore.Search(path: path)
      var found = 0, inTheOpenOne = 0
      for q in queries {
        let got = search.stretches(q, unsealedIn: store, matches: matches)
        assertSame(got, library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, "\(what): “\(q)”")
        found += got.count
        inTheOpenOne += got.filter { $0.start >= library.recordings[3].frames[0].time }.count
      }
      XCTAssertGreaterThan(found, 400, what)
      XCTAssertGreaterThan(inTheOpenOne, 80, "\(what): results in the newest recording")
    }
    try check("one recording still open")
    let last = library.recordings[3]
    try store.add(segment: 4, frames: last.frames.count, PackStore.seal(times: last.frames.map(\.time), frames: last.frames.map { Optional(boxes($0)) }))
    XCTAssertEqual(store.scalar("SELECT count(*) FROM frame_text"), 0)
    try check("all sealed")
  }

  /// Small words ("to", "the", "is") are on every screen, so the app asks more of them: one among
  /// other words is left out, and several must be close together on some line, most of the query
  /// with them. The same stretches here, where the index doesn't keep a word's place in a line (the
  /// packs of the recordings that could have it are read), sealed or not.
  func testLooksForSmallWordsAsTheAppDoes() throws {
    let prose = ["to", "be", "or", "not", "the", "of", "is", "it", "what", "that", "today", "order", "notes", "being", "theory", "island",
                 "alpha", "bravo", "café", "question", "To", "The", "isn't", "to-be", "“to", "be”", "—", "•", "it’s", "the…", "→", "naïve", "Zürich", "ⓘ"]
    // (The characters a line is read past without being folded are ones that end a word and that folding leaves as they are.)
    for v in UInt32(0x80)...0x2800 where PackStore.isKnownSeparator(v) {
      guard let scalar = Unicode.Scalar(v) else { continue }
      XCTAssertFalse(CharacterSet.alphanumerics.contains(scalar), String(v, radix: 16))
      XCTAssertEqual(PackStore.folded(String(scalar)), String(scalar), String(v, radix: 16))
    }
    let library = try makeLibrary(recordings: 4, seed: 21, vocabulary: prose, words: 3...14)
    let queries = ["to be or not to be", "to be", "be or", "not to", "is it the", "what is to be", "that is the question", "the alpha", "of bravo",
                   "the alpha of bravo", "be the bravo of", "of the alpha or bravo", "to be or not to be that is the question", "To Be Or Not",
                   "cafe of the", "the question is not what", "to", "the", "it is what it is", "no such words at all"]
    let matches: (String, String) -> Bool = { line, word in TextDatabase.wordStarts(in: line, of: [Array(PackStore.folded(word).utf8)])[0] }
    func expected(_ q: String) -> [PackStore.Stretch] { library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) } }
    func boxes(_ f: (time: TimeInterval, boxes: [TextDatabase.TextBox])) -> [PackStore.Box] { f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) } }

    // All sealed.
    let search = try PackStore.Search(path: try packStore(of: library))
    search.small = MatchWords.small
    var found = 0, differently = 0
    for q in queries {
      let got = search.stretches(q)
      assertSame(got, expected(q), "“\(q)”")
      found += got.count
      // (The rule matters: every word merely on screen at once is something else.)
      search.small = []
      if search.stretches(q) != got { differently += 1 }
      search.small = MatchWords.small
    }
    XCTAssertGreaterThan(found, 80, "the queries find things")
    XCTAssertGreaterThan(differently, 8, "and not what every word anywhere on screen would")

    // The newest recording not sealed yet: its frames are read.
    let path = library.folder.appendingPathComponent("live.sqlite").path
    let store = try PackStore.Store(path: path, perPart: 2)
    for (r, recording) in library.recordings.enumerated() {
      if r < 3 {
        try store.add(segment: Int64(r + 1), frames: recording.frames.count,
                      PackStore.seal(times: recording.frames.map(\.time), frames: recording.frames.map { Optional(boxes($0)) }))
      } else {
        for (i, f) in recording.frames.enumerated() { try store.put(frame: i, of: Int64(r + 1), time: f.time, boxes: boxes(f)) }
      }
    }
    let live = try PackStore.Search(path: path)
    live.small = MatchWords.small
    var inTheOpenOne = 0
    for q in queries {
      let got = live.stretches(q, unsealedIn: store, matches: matches)
      assertSame(got, expected(q), "one recording still open: “\(q)”")
      inTheOpenOne += got.filter { $0.start >= library.recordings[3].frames[0].time }.count
    }
    XCTAssertGreaterThan(inTheOpenOne, 20, "results in the newest recording")
  }

  /// Open recordings kept in a file of their own, a frame's text as what changed since the frame
  /// before: every frame reads back as it was written, whatever order they were read in, through a
  /// restart, and when one is read again.
  func testOpenRecordingsInTheirOwnFileReadBackAsWritten() throws {
    let library = try makeLibrary(recordings: 2)
    let path = library.folder.appendingPathComponent("hot.sqlite").path
    var hot: PackStore.Hot? = try PackStore.Hot(path: path)
    func boxes(_ f: (time: TimeInterval, boxes: [TextDatabase.TextBox])) -> [PackStore.Box] { f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) } }
    let frames = library.recordings[0].frames
    for (i, f) in frames.enumerated() { try hot!.captured(frame: i, of: 1, time: f.time) }
    // In order, but: 7 isn't read at all, 12 is read late (after 13 to 15), and the file is closed and opened again at 20.
    for i in frames.indices where i != 7 && i != 12 {
      if i == 16 { try hot!.read(frame: 12, of: 1, boxes: boxes(frames[12])) }
      if i == 20 {
        hot = nil
        hot = try PackStore.Hot(path: path)
      }
      try hot!.read(frame: i, of: 1, boxes: boxes(frames[i]))
    }
    func check(_ what: String, changed: Int? = nil) {
      let back = hot!.frames()[1] ?? []
      XCTAssertEqual(back.map(\.frame), Array(frames.indices), what)
      for (i, f) in back.enumerated() {
        XCTAssertEqual(f.time, frames[i].time, what)
        if i == 7 { XCTAssertNil(f.boxes, what) } else if i != changed { XCTAssertEqual(f.boxes.map(Set.init), Set(boxes(frames[i])), "\(what): frame \(i)") }
      }
    }
    check("as written")
    // Most frames are kept as what changed, which is smaller.
    var whole = 0, changes = 0
    var sizes: OpaquePointer?
    sqlite3_prepare_v2(hot!.db, "SELECT sum(whole), sum(1 - whole), avg(CASE WHEN whole THEN length(text) END), avg(CASE WHEN NOT whole THEN length(text) END) FROM hot_text", -1, &sizes, nil)
    XCTAssertEqual(sqlite3_step(sizes), SQLITE_ROW)
    whole = Int(sqlite3_column_int64(sizes, 0))
    changes = Int(sqlite3_column_int64(sizes, 1))
    XCTAssertLessThan(sqlite3_column_double(sizes, 3), sqlite3_column_double(sizes, 2) / 2)
    sqlite3_finalize(sizes)
    XCTAssertLessThan(whole, 8)
    XCTAssertGreaterThan(changes, 28)
    // A frame read again, differently: the frame after it, which was kept as what changed since, still reads the same.
    let again = [PackStore.Box(text: "read again", x: 100, y: 200, w: 300, h: 40)]
    try hot!.read(frame: 25, of: 1, boxes: again)
    XCTAssertEqual(hot!.frames()[1]?[25].boxes, again)
    check("after reading one again", changed: 25)
    // Sealed: gone from here.
    try hot!.clear(1)
    XCTAssertTrue(hot!.frames().isEmpty)
  }

  /// The search over everything, with the open recording's frames in their own file.
  func testASearchCoversFramesKeptInTheirOwnFile() throws {
    let library = try makeLibrary(recordings: 3)
    let path = library.folder.appendingPathComponent("live.sqlite").path
    let store = try PackStore.Store(path: path, perPart: 2)
    let hot = try PackStore.Hot(path: library.folder.appendingPathComponent("live-hot.sqlite").path)
    func boxes(_ f: (time: TimeInterval, boxes: [TextDatabase.TextBox])) -> [PackStore.Box] { f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) } }
    let matches: (String, String) -> Bool = { line, word in
      TextDatabase.wordStarts(in: line, of: [Array(word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().utf8)])[0]
    }
    for (r, recording) in library.recordings.enumerated() {
      let segment = Int64(r + 1)
      for (i, f) in recording.frames.enumerated() {
        try hot.captured(frame: i, of: segment, time: f.time)
        try hot.read(frame: i, of: segment, boxes: boxes(f))
      }
      guard r < 2 else { continue }
      // Sealed from what the file of open recordings gives back, which is then cleared.
      let kept = try XCTUnwrap(hot.frames()[segment])
      try store.add(segment: segment, frames: kept.count, PackStore.seal(times: kept.map(\.time), frames: kept.map(\.boxes)))
      try hot.clear(segment)
    }
    let search = try PackStore.Search(path: path)
    var inTheOpenOne = 0
    for q in queries {
      let got = search.stretches(q, unsealed: hot.readFrames(), matches: matches)
      assertSame(got, library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, q)
      inTheOpenOne += got.filter { $0.start >= library.recordings[2].frames[0].time }.count
    }
    XCTAssertGreaterThan(inTheOpenOne, 80)
  }

  func testFramesNotSealedYetAreFoundByReadingThem() throws {
    let library = try makeLibrary(recordings: 1)
    let store = try PackStore.Store(path: library.folder.appendingPathComponent("hot.sqlite").path)
    let frames = library.recordings[0].frames
    for (i, f) in frames.enumerated() { try store.put(frame: i, of: 1, time: f.time, boxes: f.boxes.map { PackStore.Box(text: $0.text, rect: $0.rect) }) }
    for q in ["bravo", "alpha", "br", "tango uniform", "golf hotel", "nothere"] {
      let words = PackStore.words(of: q)
      let expected = frames.indices.filter { i in
        words.allSatisfy { w in frames[i].boxes.contains { $0.text.split(separator: " ").contains { $0.lowercased().hasPrefix(w) } } }
      }
      XCTAssertEqual(store.unsealedFrames(showing: words).map(\.frame).sorted(), expected, q)
    }
  }

  func testDeletingARecordingTakesItOutOfSearch() throws {
    let library = try makeLibrary(recordings: 4)
    let path = try packStore(of: library)
    let before = try PackStore.Search(path: path)
    let found = queries.map { before.stretches($0) }
    let day: (PackStore.Stretch) -> Int = { Int(($0.start - 1_767_261_600) / 86400) }
    let store = try PackStore.Store(path: path)
    try store.delete(segment: 2)
    try store.delete(segment: 2)  // (again: nothing left to delete)
    let after = try PackStore.Search(path: path)
    var compared = 0
    for (q, was) in zip(queries, found) {
      let now = after.stretches(q)
      assertSame(now, was.filter { day($0) != 1 }, q)
      compared += was.count - now.count
    }
    XCTAssertGreaterThan(compared, 50, "the deleted recording had results")
    XCTAssertTrue(store.boxes(segment: 2, frame: 0).isEmpty)
    XCTAssertFalse(store.boxes(segment: 3, frame: 0).isEmpty)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM seg_times"), 3)
  }

  /// Sealed again from its own pack, a recording is what it was (its pack, each frame's app and
  /// window, what's found in it), now in the newest part of the index; the parts that leaves
  /// with nothing in them are dropped, one a call, but never the newest.
  func testSealingAgainKeepsWhatIsThereAndTheEmptiedPartsGo() throws {
    let library = try makeLibrary(recordings: 5, contexts: true)
    let path = try packStore(of: library, perPart: 2)
    let before = try PackStore.Search(path: path)
    let found = queries.map { before.stretches($0) }
    let store = try PackStore.Store(path: path, perPart: 2)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM parts"), 3)
    XCTAssertEqual(store.versions()?.oldest, PackStore.version)
    XCTAssertEqual(store.versions()?.newest, PackStore.version)
    XCTAssertNil(store.outdated())
    XCTAssertFalse(try store.dropEmptyPart(), "every part has recordings")
    let packs = (1...5).map { store.pack(Int64($0)) }
    let contexts = (1...5).map { store.contexts(of: Int64($0)) }
    XCTAssertFalse(contexts[0].isEmpty)

    try store.exec("UPDATE seg_times SET version = \(PackStore.version - 1)")
    XCTAssertEqual(store.outdatedCount(), 5)
    var again: [Int64] = []
    while let segment = store.outdated() {
      try store.reseal(segment: segment)
      again.append(segment)
    }
    XCTAssertEqual(again, [5, 4, 3, 2, 1], "newest first")
    XCTAssertEqual(store.outdatedCount(), 0)
    XCTAssertEqual(store.versions()?.oldest, PackStore.version)
    XCTAssertEqual((1...5).map { store.pack(Int64($0)) }, packs)
    XCTAssertEqual((1...5).map { store.contexts(of: Int64($0)) }, contexts)

    var dropped = 0
    while try store.dropEmptyPart() { dropped += 1 }
    XCTAssertGreaterThan(dropped, 0)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM parts WHERE recordings = 0 AND part < (SELECT max(part) FROM parts)"), 0)
    XCTAssertEqual(store.scalar("SELECT sum(recordings) FROM parts"), 5)
    XCTAssertEqual(store.scalar("SELECT count(*) FROM sqlite_master WHERE sql LIKE 'CREATE VIRTUAL TABLE%' AND name GLOB 'line_fts_[0-9]*'"),
                   store.scalar("SELECT count(*) FROM parts"), "a part's tables go with it")
    XCTAssertEqual(store.scalar("SELECT count(*) FROM sqlite_master WHERE sql LIKE 'CREATE VIRTUAL TABLE%' AND name GLOB 'passage_fts_[0-9]*'"),
                   store.scalar("SELECT count(*) FROM parts"))
    let after = try PackStore.Search(path: path)
    var compared = 0
    for (q, was) in zip(queries, found) {
      assertSame(after.stretches(q), was, q)
      compared += was.count
    }
    XCTAssertGreaterThan(compared, 500)
  }

  /// After the app and the pack store have each had the same frames taken out: the same searches and boxes.
  private func assertStillTheSame(_ library: Library, _ path: String, frames: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    let search = try PackStore.Search(path: path)
    var found = 0
    for q in queries {
      let got = search.stretches(q)
      assertSame(got, library.db.matchingRanges(q).map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }, q, file: file, line: line)
      found += got.count
    }
    XCTAssertGreaterThan(found, 300, file: file, line: line)
    let store = try PackStore.Store(path: path, readOnly: true)
    XCTAssertEqual(search.allTimes[2]?.count, frames, file: file, line: line)
    XCTAssertEqual(search.allTimes[2] ?? [], library.db.frameTimes(segmentPath: library.recordings[1].path), file: file, line: line)
    for i in 0..<frames {
      let expected = library.db.boxes(segmentPath: library.recordings[1].path, frameIndex: i).map { PackStore.Box(text: $0.text, rect: $0.rect).packed }
      XCTAssertEqual(Set(store.boxes(segment: 2, frame: i)), Set(expected), "frame \(i)", file: file, line: line)
    }
  }

  func testDeletingPartOfARecordingAsTheAppDoes() throws {
    let library = try makeLibrary(recordings: 3)
    let path = try packStore(of: library)
    let recording = library.recordings[1]
    // Frames 12 to 20 of the second recording, deleted: in the app's index, and in its pack.
    library.db.deleteFrames(segmentPath: recording.path, from: recording.frames[12].time - 0.001, to: recording.frames[20].time + 0.001)
    let store = try PackStore.Store(path: path, perPart: 2)
    let cut = PackStore.removing(12..<21, collapsed: false, times: recording.frames.map(\.time), pack: try XCTUnwrap(store.pack(2)))
    try store.replace(segment: 2, frames: cut.times.count, cut.sealed)
    try assertStillTheSame(library, path, frames: 31)
  }

  func testCollapsingAnIdleStretchAsTheAppDoes() throws {
    let library = try makeLibrary(recordings: 3)
    let path = try packStore(of: library)
    let recording = library.recordings[1]
    // Everything strictly between frames 5 and 30 collapsed (the screen taken not to have changed).
    library.db.collapseIdle(segmentPath: recording.path, stretches: [(recording.frames[5].time, recording.frames[30].time)])
    let store = try PackStore.Store(path: path, perPart: 2)
    let cut = PackStore.removing(6..<30, collapsed: true, times: recording.frames.map(\.time), pack: try XCTUnwrap(store.pack(2)))
    try store.replace(segment: 2, frames: cut.times.count, cut.sealed)
    try assertStillTheSame(library, path, frames: 16)
  }

  func testAPackComesBackAsItWent() throws {
    let lines: [(text: String, sightings: [PackStore.Sighting])] = [
      ("Zürich — café ☕️", [.init(line: 0, f0: 0, n: 3, x: 8, y: 16, w: 800, h: 240), .init(line: 0, f0: 7, n: 1, x: 8, y: 4000, w: 800, h: 240)]),
      ("hanging over the left edge", [.init(line: 1, f0: 2, n: 5000, x: 0, y: 65528, w: 65528, h: 8)]),
      ("", [.init(line: 2, f0: 2, n: 1, x: 24, y: 24, w: 24, h: 24), .init(line: 2, f0: 2, n: 1, x: 32, y: 24, w: 24, h: 24)]),
    ]
    let sealed = PackStore.seal(times: [10, 12.5, 14, 100], lines: lines)
    let (texts, sightings) = PackStore.unpack(sealed.bytes)
    XCTAssertEqual(texts, lines.map(\.text))
    XCTAssertEqual(sightings, lines.flatMap(\.sightings))
    // Taken apart as it's kept, and put together again: the same, byte for byte.
    let parts = PackStore.Parts(sealed.bytes)
    XCTAssertEqual(parts.lines.map { String(decoding: $0, as: UTF8.self) }, lines.map(\.text))
    XCTAssertEqual(parts.counts, [2, 1, 2])
    let runs = PackStore.Runs.Table(PackStore.Runs.encode(counts: parts.counts, runs: parts.runs))
    XCTAssertEqual(runs.all().counts, parts.counts)
    XCTAssertEqual(runs.all().runs.map { [$0.f0, $0.n] }, lines.flatMap(\.sightings).map { [$0.f0, $0.n] })
    let boxes = try XCTUnwrap(PackStore.kept(parts.boxes).withUnsafeBytes { PackStore.plain($0) })
    XCTAssertEqual(PackStore.boxes(boxes, counts: parts.counts).map { [$0.x, $0.y, $0.w, $0.h] }, lines.flatMap(\.sightings).map { [$0.x, $0.y, $0.w, $0.h] })
    var text: [[UInt8]] = []
    for chunk in PackStore.TextChunks.cut(parts.lines) {
      let back = try XCTUnwrap(chunk.bytes.withUnsafeBytes { PackStore.TextChunks.Chunk($0) })
      XCTAssertEqual(back.count, chunk.lines)
      text += (0..<back.count).map { Array(back.bytes($0)) }
    }
    XCTAssertEqual(text, parts.lines)
    XCTAssertEqual(PackStore.Parts.bytes(lines: text, counts: runs.all().counts, runs: runs.all().runs, boxes: boxes), sealed.bytes)
  }

  /// A line's runs are read without the rest, wherever it is among a great many, and the same as
  /// reading them all; a line on screen for the frames the line before is costs a byte.
  func testALinesRunsAreReadAlone() {
    var state: UInt64 = 99
    func random(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(below))
    }
    var counts: [Int] = [], pairs: [(f0: Int, n: Int)] = []
    for line in 0..<1000 {
      // (Many lines share the runs of the one before; some have none, though a sealed line always has one.)
      if line > 0, random(3) > 0 {
        let k = counts[line - 1]
        counts.append(k)
        pairs += pairs[(pairs.count - k)...]
      } else {
        let k = line == 500 ? 0 : 1 + random(4)
        counts.append(k)
        var f = 0
        for _ in 0..<k {
          f += random(300)
          pairs.append((f, 1 + random(900)))
        }
      }
    }
    let bytes = PackStore.Runs.encode(counts: counts, runs: pairs)
    XCTAssertLessThan(bytes.count, pairs.count * 2)
    let table = PackStore.Runs.Table(bytes)
    XCTAssertEqual(table.lines, 1000)
    XCTAssertEqual(table.all().counts, counts)
    XCTAssertEqual(table.all().runs.map { [$0.f0, $0.n] }, pairs.map { [$0.f0, $0.n] })
    var firsts: [Int] = []
    var at = 0
    for k in counts {
      firsts.append(at)
      at += k
    }
    for line in [0, 1, 15, 16, 17, 499, 500, 501, 998, 999] + (0..<60).map { _ in random(1000) } {
      var got: [[Int]] = []
      let found = table.runs(of: line) { got.append([$0, $1]) }
      XCTAssertEqual(found.count, counts[line], "line \(line)")
      XCTAssertEqual(found.first, firsts[line], "line \(line)")
      XCTAssertEqual(got, pairs[firsts[line]..<(firsts[line] + counts[line])].map { [$0.f0, $0.n] }, "line \(line)")
    }
    // Several lines in order, in one pass: each with which sighting of the recording it is.
    let wanted = Array(Set((0..<200).map { _ in random(1000) })).sorted()
    var got: [[Int]] = []
    table.runs(ofSorted: wanted) { got.append([$0, $1, $2, $3]) }
    var expected: [[Int]] = []
    for line in wanted { for k in 0..<counts[line] { expected.append([line, firsts[line] + k, pairs[firsts[line] + k].f0, pairs[firsts[line] + k].n]) } }
    XCTAssertEqual(got, expected)
    XCTAssertEqual(PackStore.Runs.Table([]).lines, 0)
  }

  /// Text in chunks: each within what fills a page, every line there, in order.
  func testTextIsCutIntoChunksThatFillAPage() throws {
    var state: UInt64 = 7
    func random(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(below))
    }
    let words = ["alpha", "bravo", "charlie", "delta", "echo", "the", "of", "Zürich", "café", "0123456789", "https://example.com/a/b?c=d"]
    var lines: [[UInt8]] = (0..<5000).map { _ in Array((0..<(1 + random(9))).map { _ in words[random(words.count)] + String(random(1000)) }.joined(separator: " ").utf8) }
    lines[40] = []
    // (And one line too long to fit: a chunk of its own.)
    lines[2000] = (0..<20_000).map { _ in UInt8(33 + random(90)) }
    let chunks = PackStore.TextChunks.cut(lines)
    XCTAssertGreaterThan(chunks.count, 10)
    var back: [[UInt8]] = []
    var full = 0
    for c in chunks {
      let chunk = try XCTUnwrap(c.bytes.withUnsafeBytes { PackStore.TextChunks.Chunk($0) })
      XCTAssertEqual(chunk.count, c.lines)
      if c.lines > 1 { XCTAssertLessThanOrEqual(c.bytes.count, PackStore.TextChunks.budget) }
      if c.bytes.count > PackStore.TextChunks.budget * 8 / 10 { full += 1 }
      back += (0..<chunk.count).map { Array(chunk.bytes($0)) }
    }
    XCTAssertEqual(back, lines)
    XCTAssertGreaterThan(full, chunks.count * 7 / 10, "most chunks nearly fill their page")
    XCTAssertTrue(PackStore.TextChunks.cut([]).isEmpty)
  }
}
