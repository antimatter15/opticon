import SQLite3
import XCTest
@testable import Opticon

/// The move of the text on screen into packs (`TextStore.swift`), on made-up recordings.
final class TextStoreTests: XCTestCase {
  private struct Random {
    var state: UInt64
    mutating func next(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(below))
    }
  }

  private static let vocabulary = ["alpha", "alphabet", "bravo", "bravado", "charlie", "chart", "delta", "echo", "foxtrot", "golf", "hotel", "india",
                                   "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform",
                                   "the", "of", "to", "is", "café", "Zürich"]
  private static let queries = vocabulary + ["al", "br", "cafe", "alpha bravo", "the alpha", "to the", "of the echo", "kilo lima", "nothere", "is to the"]

  private func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-store-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return folder
  }

  private func path(_ r: Int) -> String { "2026-01-0\(r + 1)/10-00-00.mp4" }
  private func start(_ r: Int) -> TimeInterval { 1_767_261_600 + Double(r) * 86400 }

  /// A few recordings through `insertFrame` and `setText`: lines of a few words each, coming and
  /// going from frame to frame. `settled`: looked through for inactive stretches (ready to seal).
  @discardableResult
  private func fill(_ db: TextDatabase, recordings: Int = 4, frames: Int = 40, seed: UInt64 = 11, settled: Bool = true) throws -> [[TimeInterval]] {
    var random = Random(state: seed)
    var times: [[TimeInterval]] = []
    for r in 0..<recordings {
      var pool: [TextDatabase.TextBox] = []
      for i in 0..<30 {
        let text = (0..<(2 + random.next(5))).map { _ in Self.vocabulary[random.next(Self.vocabulary.count)] }.joined(separator: " ")
        pool.append(.init(text: text, rect: CGRect(x: 0.05 + Double(random.next(4)) * 0.2, y: 0.02 + Double(i) * 0.03, width: 0.15, height: 0.02)))
      }
      var on = pool.map { _ in random.next(3) == 0 }
      times.append([])
      for i in 0..<frames {
        for k in on.indices where random.next(5) == 0 { on[k].toggle() }
        let time = start(r) + Double(i) * 2
        let id = try XCTUnwrap(db.insertFrame(segmentPath: path(r), segmentStart: start(r), index: i, time: time, context: nil))
        db.setText(frameID: id, boxes: zip(pool, on).filter(\.1).map(\.0))
        times[r].append(time)
      }
      if settled { db.markCompacted(segmentPath: path(r)) }
    }
    return times
  }

  private func scalar(_ db: TextDatabase, _ sql: String) -> Int {
    var raw: OpaquePointer?
    guard sqlite3_open_v2(db.url.path, &raw, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return -1 }
    defer { sqlite3_close_v2(raw) }
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(raw, sql, -1, &s, nil) == SQLITE_OK else { return -1 }
    defer { sqlite3_finalize(s) }
    return sqlite3_step(s) == SQLITE_ROW ? Int(sqlite3_column_int64(s, 0)) : -1
  }

  private func counts(_ db: TextDatabase, _ kind: String) -> (ok: Int, failed: Int) {
    let s = db.storeStatus().counts.first { $0.kind == kind }
    return (s?.ok ?? 0, s?.failed ?? 0)
  }

  private func stretches(_ ranges: [ClosedRange<TimeInterval>]) -> [PackStore.Stretch] {
    ranges.map { PackStore.Stretch(start: $0.lowerBound, end: $0.upperBound) }
  }

  private func assertSame(_ a: [PackStore.Stretch], _ b: [PackStore.Stretch], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, what, file: file, line: line)
    for (x, y) in zip(a, b) {
      XCTAssertEqual(x.start, y.start, accuracy: 0.002, what, file: file, line: line)
      XCTAssertEqual(x.end, y.end, accuracy: 0.002, what, file: file, line: line)
    }
  }

  /// In shadow, settled recordings are sealed beside the tables, a recording a call, newest first;
  /// what isn't settled waits; the tables are as they were, and a search of the packs finds what
  /// a search of the tables does.
  func testShadowSealsSettledRecordingsBesideTheTables() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    try fill(db, recordings: 4)
    // A fifth that hasn't been looked through for inactive stretches, and a sixth with a frame not read yet.
    var random = Random(state: 3)
    for r in 4..<6 {
      for i in 0..<10 {
        let id = try XCTUnwrap(db.insertFrame(segmentPath: path(r), segmentStart: start(r), index: i, time: start(r) + Double(i) * 2, context: nil))
        if r == 4 || i != 5 {
          db.setText(frameID: id, boxes: [.init(text: Self.vocabulary[random.next(8)] + " waiting", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
        }
      }
    }
    db.markCompacted(segmentPath: path(5))
    let spans = db.spanCount()
    var sealed = 0
    while db.sealNext() { sealed += 1 }
    XCTAssertEqual(sealed, 4)
    XCTAssertEqual(scalar(db, "SELECT group_concat(sealed, '') FROM (SELECT sealed FROM segments ORDER BY id)"), 111100)
    XCTAssertEqual(db.spanCount(), spans, "the tables are as they were")
    XCTAssertEqual(counts(db, "seal").ok, 4)
    XCTAssertEqual(counts(db, "seal").failed, 0)
    let status = db.storeStatus(sizes: true)
    XCTAssertEqual(status.recordings, 6)
    XCTAssertEqual(status.sealed, 4)
    XCTAssertGreaterThan(status.packBytes, 0)
    XCTAssertTrue(TextStoreCommand.describe(status, folder: db.url).contains("sealed: 4"))

    // The packs' answer is the tables', for the recordings that are sealed.
    let search = try PackStore.Search(path: db.url.path)
    search.small = MatchWords.small
    let sealedFrom = start(0) - 1, sealedTo = start(4) - 1
    var found = 0
    for q in Self.queries {
      let expected = stretches(db.matchingRanges(q)).filter { $0.start > sealedFrom && $0.end < sealedTo }
      let got = PackStore.stretches(search.bits(terms: TextDatabase.queryTerms(q)), times: search.allTimes)
      assertSame(got, expected, "“\(q)”")
      found += got.count
    }
    XCTAssertGreaterThan(found, 200)

    // The sixth's last frame is read: it's settled, and sealed on the next call.
    let late = try XCTUnwrap(db.pendingFrames(limit: 5).first)
    db.setText(frameID: late.id, boxes: [.init(text: "late arrival", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    XCTAssertTrue(db.sealNext())
    XCTAssertFalse(db.sealNext())
    XCTAssertEqual(db.storeStatus().sealed, 5)
  }

  /// A recording with nothing on screen has no runs of its own in the index: the one sealed after
  /// it is still found (its runs' numbers begin where the empty one's would have).
  func testARecordingWithNoTextDoesNotHideTheNext() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    try fill(db, recordings: 2)
    // A third and newest with frames and no text, sealed first; then one older than all, sealed last.
    for i in 0..<5 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: path(2), segmentStart: start(2), index: i, time: start(2) + Double(i) * 2, context: nil))
      db.setText(frameID: id, boxes: [])
    }
    db.markCompacted(segmentPath: path(2))
    var sealed = 0
    while db.sealNext() { sealed += 1 }
    XCTAssertEqual(sealed, 3)
    let search = try PackStore.Search(path: db.url.path)
    search.small = MatchWords.small
    var found = 0
    for q in Self.queries {
      let got = PackStore.stretches(search.bits(terms: TextDatabase.queryTerms(q)), times: search.allTimes)
      assertSame(got, stretches(db.matchingRanges(q)), "“\(q)”")
      found += got.count
    }
    XCTAssertGreaterThan(found, 100)
  }

  /// What capturing writes to the file of open recordings, sealed from there, is exactly what the
  /// spans seal to, when frames are read in the order they're captured: lines that move a little or
  /// a lot, flicker, or are on screen twice; long pauses; frames that can't be read; inactive
  /// stretches collapsed.
  func testWhatCaptureWritesSealsAsTheSpansDo() throws {
    let db = try captured(inOrder: true, deleting: false, unreadable: true)
    let status = db.storeStatus()
    XCTAssertEqual(counts(db, "capture").failed, 0, status.differences.map(\.detail).joined(separator: "\n"))
    XCTAssertEqual(counts(db, "reordered").ok, 0)
    XCTAssertEqual(counts(db, "capture").ok, status.sealed, "every recording was all there to compare")
  }

  /// The same with frames deleted on the way. (Every frame read, and no line creeping: a frame
  /// that wasn't read, next to deleted ones, is still taken by the spans to show what the deleted
  /// frames said it did, and a span cut in two by a deletion keeps the place it was first seen at.)
  func testFramesDeletedOnTheWayLeaveTheSameLinesOnTheSameFrames() throws {
    let db = try captured(inOrder: true, deleting: true, unreadable: false)
    let status = db.storeStatus()
    XCTAssertEqual(counts(db, "capture").failed, 0, status.differences.map(\.detail).joined(separator: "\n"))
    XCTAssertEqual(counts(db, "reordered").ok, 0)
    XCTAssertEqual(counts(db, "capture").ok, status.sealed, "every recording was all there to compare")
  }

  /// And when they aren't (read fast and read again, read late and out of order, read in full on
  /// demand): the spans keep traces of the order, so the two needn't be the same thing, but every
  /// line read on a frame is in the spans at that frame, at about that place.
  func testWhatCaptureWritesAgreesWithTheSpansWhateverOrderFramesAreReadIn() throws {
    let db = try captured(inOrder: false, deleting: true, unreadable: true)
    let status = db.storeStatus()
    XCTAssertEqual(counts(db, "capture").failed, 0, status.differences.map(\.detail).joined(separator: "\n"))
    XCTAssertEqual(counts(db, "capture").ok + counts(db, "reordered").ok, status.sealed, "every recording was all there to compare")
    XCTAssertGreaterThan(counts(db, "reordered").ok, 20, "the order did leave traces")
  }

  /// Seventy recordings captured into a shadow store, with everything that can happen to one on
  /// the way to being sealed; then all sealed. `inOrder`: each frame read as it's captured, or never.
  private func captured(inOrder: Bool, deleting: Bool, unreadable: Bool) throws -> TextDatabase {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    var random = Random(state: 2026)
    var shown: [String: [TimeInterval: [TextDatabase.TextBox]]] = [:]  // by recording, what each frame shows
    let recordings = 70
    for r in 0..<recordings {
      let path = String(format: "2026-02-%02d/%02d-00-00.mp4", r / 24 + 1, r % 24)
      let start = 1_770_000_000 + Double(r) * 3600
      var pool: [(text: String, x: Double, y: Double)] = (0..<24).map { i in
        ((0..<(1 + random.next(4))).map { _ in Self.vocabulary[random.next(Self.vocabulary.count)] }.joined(separator: " "),
         0.05 + Double(random.next(4)) * 0.2, 0.02 + Double(i) * 0.035)
      }
      pool.append((pool[0].text, 0.6, 0.93))  // the same line, somewhere else
      var on = pool.map { _ in random.next(3) == 0 }
      let frames = 12 + random.next(30)
      var times: [TimeInterval] = []
      shown[path] = [:]
      // Each frame as it's captured: read right away (in full or fast), left for later, or unreadable.
      for i in 0..<frames {
        for k in on.indices where random.next(6) == 0 { on[k].toggle() }
        for k in pool.indices {
          // (No creeping where frames are deleted and the lines on each frame are to be exactly the
          // spans': a span cut in two there keeps the place it was first seen at, and what's the same
          // place as that a few frames on is another question than what's the same place as where
          // the line is on the first frame after.)
          switch random.next(40) {
          case 0 where !(inOrder && deleting): pool[k].x += 0.001    // a hair: the same place
          case 1: pool[k].y += 0.02                                    // moved
          case 2 where !(inOrder && deleting): pool[k].x -= 0.0029   // just inside what's the same place
          case 3: pool[k].y += 0.0051                                  // just outside it
          default: break
          }
        }
        // (A long pause now and then: longer than a line is taken to stay.)
        let time = (times.last ?? start - 2) + (random.next(25) == 0 ? 40 : 2)
        var boxes = zip(pool, on).filter(\.1).map { TextDatabase.TextBox(text: $0.0.text, rect: CGRect(x: $0.0.x, y: $0.0.y, width: 0.15, height: 0.02)) }
        if random.next(15) == 0 { boxes = [] }
        shown[path]![time] = boxes
        let id = try XCTUnwrap(db.insertFrame(segmentPath: path, segmentStart: start, index: i, time: time, context: nil))
        times.append(time)
        switch random.next(10) {
        case 5 where !inOrder, 6 where !inOrder: db.setText(frameID: id, boxes: boxes.map { .init(text: $0.text + (random.next(4) == 0 ? "~" : ""), rect: $0.rect) }, fast: true)
        case 7 where unreadable: db.markFailed(frameID: id)
        case 8 where !inOrder, 9 where !inOrder: break
        default: db.setText(frameID: id, boxes: boxes)
        }
      }
      // Then, in any order: frames looked at in Playback are read in full; some of the backlog is read; frames are deleted.
      for _ in 0..<(3 + random.next(6)) {
        switch random.next(4) {
        case 0 where !inOrder:
          let i = random.next(frames)
          if let boxes = shown[path]![times[i]], let index = db.frameTimes(segmentPath: path).firstIndex(of: times[i]) {
            db.setFullText(segmentPath: path, frameIndex: index, boxes: boxes)
          }
        case 1 where !inOrder:
          for f in db.pendingFrames(limit: 3) where random.next(2) == 0 {
            db.setText(frameID: f.id, boxes: shown[f.segmentPath]![f.time] ?? [])
          }
        case 2 where deleting && random.next(3) == 0:
          let a = random.next(frames), b = min(frames - 1, a + random.next(5))
          db.deleteFrames(segmentPath: path, from: times[a], to: times[b])
        default: break
        }
      }
    }
    // The backlog: what's pending is read (newest first, as it is), the fast-read recordings are read again;
    // what couldn't be read is tried again (read in order, that fails again: read now, it would be late).
    func readBacklog() {
      while true {
        let batch = db.pendingFrames(limit: 20)
        if batch.isEmpty {
          if db.requeueFastSegment() { continue }
          return
        }
        for f in batch {
          if inOrder || random.next(12) == 0 { db.markFailed(frameID: f.id) } else { db.setText(frameID: f.id, boxes: shown[f.segmentPath]![f.time] ?? []) }
        }
      }
    }
    if !inOrder { db.retryFailed() }
    readBacklog()
    if inOrder {
      // Before anything is collapsed or sealed: each recording's pack from the file of open recordings is the one from its spans.
      var apart = 0
      for segment in 1...Int64(recordings) {
        db.queue.sync {
          guard let a = PackStore.sealed(index: db.db, segment: segment), let b = db.recentSealed(segment) else { return }
          let rawA = a.sealed.bytes, rawB = b.sealed.bytes
          let d = PackStore.difference(rawB, rawA, placed: !deleting)
          guard d.onlyFirst + d.onlySecond > 0 || a.frames != b.times.count else { return }
          apart += 1
          guard apart <= 3 else { return }
          let r = db.recentRecording(segment)!
          print("recording \(segment): \(d.onlyFirst) only from the file, \(d.onlySecond) only from the spans; frames \(b.times.count) and \(a.frames)")
          print("  states \(r.states.map(String.init).joined()) links \(r.links.map(String.init).joined()) gaps \(zip(r.times.dropFirst(), r.times).map { $0 - $1 > 25 ? "P" : "." }.joined())")
          func list(_ raw: [UInt8]) -> Set<String> {
            let (lines, sightings) = PackStore.unpack(raw)
            return Set(sightings.map { "\(lines[$0.line]) @\($0.f0)+\($0.n) x\($0.x) y\($0.y)" })
          }
          let la = list(rawA), lb = list(rawB)
          for x in la.subtracting(lb).sorted().prefix(5) { print("  spans only: \(x)") }
          for x in lb.subtracting(la).sorted().prefix(5) { print("  file only:  \(x)") }
          if let odd = la.subtracting(lb).sorted().first.map({ String($0[..<$0.range(of: " @")!.lowerBound]) }) {
            print("  “\(odd)” in the file's frames: " + r.boxes.enumerated().map { i, b in
              "\(i):" + (b == nil ? "-" : b!.filter { $0.text.trimmingCharacters(in: .whitespaces) == odd }.map { String(format: "%.4f,%.4f", $0.x, $0.y) }.joined(separator: "/"))
            }.joined(separator: " "))
            let spans = db.query("SELECT sp.start, sp.end, sp.x, sp.y FROM line_spans sp JOIN lines l ON l.id = sp.line_id WHERE sp.segment_id=? AND l.text=? ORDER BY sp.start", [segment, odd]) {
              (db.double($0, 0), db.double($0, 1), db.double($0, 2), db.double($0, 3))
            }
            print("  its spans: " + spans.map { sp in
              String(format: "%d–%d at %.4f,%.4f", r.times.firstIndex(of: sp.0) ?? -1, r.times.firstIndex(of: sp.1) ?? -1, sp.2, sp.3)
            }.joined(separator: "; "))
          }
        }
      }
      XCTAssertEqual(apart, 0, "recordings whose two packs differ before sealing")
    }
    // Looked through for inactive stretches: some have none, some have a few collapsed (which seals them there and then).
    for (n, path) in db.segmentPaths().sorted().enumerated() {
      let t = db.frameTimes(segmentPath: path)
      if n % 3 == 0 || t.count < 8 {
        db.markCompacted(segmentPath: path)
      } else {
        let a = 1 + random.next(t.count / 3), b = a + 2 + random.next(3)
        var stretches = [(first: t[a], last: t[min(b, t.count - 1)])]
        if b + 4 < t.count { stretches.append((first: t[b + 1], last: t[b + 4])) }
        db.collapseIdle(segmentPath: path, stretches: stretches)
      }
    }
    // (Sealing tries a recording's unreadable frames once more first.)
    while db.sealNext() { readBacklog() }
    let status = db.storeStatus()
    XCTAssertEqual(status.sealed, scalar(db, "SELECT count(DISTINCT segment_id) FROM frames"), "every recording that has frames left is sealed")
    XCTAssertGreaterThan(status.sealed, 60)
    XCTAssertEqual(counts(db, "seal").failed, 0)
    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(db.recentURL.path, &raw, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
    defer { sqlite3_close_v2(raw) }
    var st: OpaquePointer?
    XCTAssertEqual(sqlite3_prepare_v2(raw, "SELECT (SELECT count(*) FROM frames) + (SELECT count(*) FROM frame_text)", -1, &st, nil), SQLITE_OK)
    XCTAssertEqual(sqlite3_step(st), SQLITE_ROW)
    XCTAssertEqual(sqlite3_column_int64(st, 0), 0, "sealed recordings are gone from the file of open ones")
    sqlite3_finalize(st)
    return db
  }

  /// Nothing is sealed, compared or added to the file when the store is left out.
  /// After Delete All the file is made again, so that nothing deleted is left anywhere in it: in
  /// packs too, where `frames` is a view on the app's connection (which a file can't be made again under).
  func testTheFileIsMadeAgainAfterDeletingInPacks() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .packs))
    try fill(db)
    while db.sealNext() {}
    _ = db.enterPacksIfReady()
    XCTAssertEqual(db.storeMode, .packs)
    for r in 0..<3 { db.deleteSegments(pathPrefix: String(path(r).prefix(10))) }
    db.purgeDeleted(vacuum: true)
    XCTAssertEqual(scalar(db, "PRAGMA freelist_count"), 0, "no pages left over from what was deleted")
    XCTAssertEqual(db.frameTimes(segmentPath: path(3)).count, 40, "and the frames are still to be read")
    XCTAssertEqual(db.frameTimes(segmentPath: path(0)).count, 0)
  }

  func testLegacyLeavesTheIndexAsItWas() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .legacy))
    try fill(db, recordings: 2)
    XCTAssertFalse(db.sealNext())
    XCTAssertEqual(scalar(db, "SELECT count(*) FROM sqlite_master WHERE name IN ('store_counts', 'seg_lines', 'numbering')"), 0)
    XCTAssertEqual(scalar(db, "SELECT count(*) FROM pragma_table_info('segments') WHERE name = 'sealed'"), 0)
    XCTAssertFalse(db.matchingRanges("alpha").isEmpty)
  }

  /// A search in shadow is answered again from the packs, in the background, and the answers compared.
  func testSearchesAreComparedWithThePacks() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    try fill(db, recordings: 5)
    while db.sealNext() {}
    var compared = 0
    for q in Self.queries {
      _ = db.searchAll(q)
      // (One comparison at a time: the next search waits for it here, so each is compared.)
      let deadline = Date().addingTimeInterval(5)
      while counts(db, "search").ok + counts(db, "search").failed <= compared, Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
      compared = counts(db, "search").ok + counts(db, "search").failed
    }
    XCTAssertEqual(counts(db, "search").failed, 0, db.storeStatus().differences.map(\.detail).joined(separator: "\n"))
    XCTAssertEqual(counts(db, "search").ok, Self.queries.count)
  }

  /// A difference is counted and its particulars kept: here the packs are made to lack a recording's
  /// text (its documents taken out of the index behind the store's back).
  func testADifferenceIsRecorded() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    try fill(db, recordings: 3)
    while db.sealNext() {}
    var raw: OpaquePointer?
    XCTAssertEqual(sqlite3_open_v2(db.url.path, &raw, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
    // (The lines that are in the index alone, and the passages.)
    XCTAssertEqual(sqlite3_exec(raw, """
      INSERT INTO line_fts_0(line_fts_0) VALUES('delete-all'); INSERT INTO passage_fts_0(passage_fts_0) VALUES('delete-all');
      UPDATE numbering SET generation = generation + 1
      """, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(raw)))
    sqlite3_close_v2(raw)
    _ = db.searchAll("alpha")
    let deadline = Date().addingTimeInterval(5)
    while counts(db, "search").failed == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
    XCTAssertEqual(counts(db, "search").failed, 1)
    let difference = try XCTUnwrap(db.storeStatus().differences.first)
    XCTAssertEqual(difference.kind, "search")
    XCTAssertTrue(difference.detail.contains("alpha") && difference.detail.contains("0 stretches from the packs"), difference.detail)
  }

  /// Frames deleted from a sealed recording, and an inactive stretch collapsed: the pack is edited
  /// the new way and agrees with one made afresh from the tables, which then answer the same.
  func testEditsToASealedRecordingKeepItsPackRight() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    let times = try fill(db, recordings: 3)
    while db.sealNext() {}
    db.deleteFrames(segmentPath: path(0), from: times[0][10], to: times[0][14])
    db.collapseIdle(segmentPath: path(1), stretches: [(first: times[1][5], last: times[1][12]), (first: times[1][20], last: times[1][31])])
    db.deleteFrames(segmentPath: path(1), from: times[1][35], to: .greatestFiniteMagnitude)
    XCTAssertEqual(counts(db, "edit").failed, 0, db.storeStatus().differences.map(\.detail).joined(separator: "\n"))
    XCTAssertEqual(counts(db, "edit").ok, 3)
    XCTAssertEqual(db.storeStatus().sealed, 3)
    let search = try PackStore.Search(path: db.url.path)
    search.small = MatchWords.small
    XCTAssertEqual(search.allTimes[1]?.count, 35)
    XCTAssertEqual(search.allTimes[2]?.count, 40 - 6 - 10 - 5)
    for q in Self.queries {
      assertSame(PackStore.stretches(search.bits(terms: TextDatabase.queryTerms(q)), times: search.allTimes), stretches(db.matchingRanges(q)), "“\(q)”")
    }
    // Every frame of a recording deleted: nothing of it is left sealed; and a recording deleted whole.
    db.deleteFrames(segmentPath: path(0), from: 0, to: .greatestFiniteMagnitude)
    db.deleteSegments(pathPrefix: path(2))
    XCTAssertEqual(scalar(db, "SELECT count(*) FROM seg_times"), 1)
    let after = try PackStore.Search(path: db.url.path)
    after.small = MatchWords.small
    for q in Self.queries {
      assertSame(PackStore.stretches(after.bits(terms: TextDatabase.queryTerms(q)), times: after.allTimes), stretches(db.matchingRanges(q)), "after deleting: “\(q)”")
    }
  }

  /// Text that changes in a sealed recording (a frame read again) takes its pack away: it's sealed
  /// anew from the tables the next time round.
  func testAFrameReadAgainUnsealsItsRecording() throws {
    let db = try XCTUnwrap(TextDatabase(folder: try tempFolder(), mode: .shadow))
    try fill(db, recordings: 2)
    while db.sealNext() {}
    XCTAssertEqual(db.storeStatus().sealed, 2)
    let id = Int64(scalar(db, "SELECT id FROM frames WHERE segment_id = 1 AND frame_index = 7"))
    db.setText(frameID: id, boxes: [.init(text: "written over zulu", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    XCTAssertEqual(db.storeStatus().sealed, 1)
    XCTAssertEqual(scalar(db, "SELECT count(*) FROM seg_times"), 1)
    XCTAssertTrue(db.sealNext())
    let search = try PackStore.Search(path: db.url.path)
    assertSame(PackStore.stretches(search.bits(terms: ["zulu"]), times: search.allTimes), stretches(db.matchingRanges("zulu")), "zulu")
    XCTAssertEqual(stretches(db.matchingRanges("zulu")).count, 1)
  }

  // MARK: Packs unless told otherwise, and the format's version (`PackStore.version`)

  /// One statement on the index in a folder, on a connection of its own: its first value (-1 if it gives none).
  @discardableResult
  private func run(_ sql: String, in folder: URL) -> Int {
    var raw: OpaquePointer?
    guard sqlite3_open_v2(folder.appendingPathComponent("opticon.sqlite").path, &raw, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return -1 }
    defer { sqlite3_close_v2(raw) }
    sqlite3_busy_timeout(raw, 3000)
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(raw, sql, -1, &s, nil) == SQLITE_OK else { return -1 }
    defer { sqlite3_finalize(s) }
    return sqlite3_step(s) == SQLITE_ROW ? Int(sqlite3_column_int64(s, 0)) : -1
  }

  /// Every sealed recording's pack, as it's read back from the index in a folder.
  private func sealedPacks(in folder: URL) throws -> [Int64: [UInt8]] {
    let store = try PackStore.Store(path: folder.appendingPathComponent("opticon.sqlite").path, readOnly: true)
    var segments: [Int64] = []
    let s = try store.prepared("SELECT segment_id FROM seg_times")
    while sqlite3_step(s) == SQLITE_ROW { segments.append(sqlite3_column_int64(s, 0)) }
    sqlite3_reset(s)
    var out: [Int64: [UInt8]] = [:]
    for segment in segments { out[segment] = try XCTUnwrap(store.pack(segment)) }
    return out
  }

  private func assertSame(_ a: [[ClosedRange<TimeInterval>]], _ b: [[ClosedRange<TimeInterval>]], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, what, file: file, line: line)
    for (i, (x, y)) in zip(a, b).enumerated() { assertSame(stretches(x), stretches(y), "\(what): “\(Self.queries[i])”", file: file, line: line) }
  }

  /// An index that has the old tables, opened without being told to keep them: it's in shadow
  /// until everything settled is sealed (not moved as it's opened, where the app waits), and
  /// then moves into packs from the idle loop. The tables are gone, with the room they took;
  /// what's found is what was; a recording that wasn't settled is in the file of open recordings.
  func testAnIndexWithTheOldTablesMovesIntoPacksOnceAllIsSealed() throws {
    let environment = ProcessInfo.processInfo.environment
    if environment["OPTICON_TEXT_STORE"] == nil, UserDefaults.standard.string(forKey: "textStore") == nil {
      XCTAssertEqual(TextDatabase.StoreMode.configured, .packs, "packs is what's asked for unless told otherwise")
    }
    let folder = try tempFolder()
    var db: TextDatabase? = try XCTUnwrap(TextDatabase(folder: folder, mode: .legacy))
    try fill(db!, recordings: 4)
    for i in 0..<6 {
      let id = try XCTUnwrap(db!.insertFrame(segmentPath: path(5), segmentStart: start(5), index: i, time: start(5) + Double(i) * 2, context: nil))
      db!.setText(frameID: id, boxes: [.init(text: "still open zulu", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    }
    let found = Self.queries.map { db!.matchingRanges($0) }
    XCTAssertEqual(db!.matchingRanges("zulu").count, 1)
    XCTAssertGreaterThan(run("SELECT count(*) FROM line_spans", in: folder), 100)
    db = nil

    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertEqual(db!.storeMode, .shadow, "opened: the tables are still what's read")
    XCTAssertFalse(db!.enterPacksIfReady(), "not until what's settled is sealed")
    // As the indexer's idle loop goes.
    var sealed = 0
    while db!.sealNext() || db!.resealNext() { sealed += 1 }
    XCTAssertEqual(sealed, 4)
    XCTAssertEqual(db!.storeMode, .shadow)
    assertSame(Self.queries.map { db!.matchingRanges($0) }, found, "sealed, in shadow")
    XCTAssertTrue(db!.enterPacksIfReady())
    XCTAssertEqual(db!.storeMode, .packs)
    XCTAssertEqual(run("SELECT count(*) FROM sqlite_master WHERE name IN ('lines', 'line_spans', 'lines_fts')", in: folder), 0, "the tables are gone")
    XCTAssertEqual(run("PRAGMA freelist_count", in: folder), 0, "and the room they took")
    assertSame(Self.queries.map { db!.matchingRanges($0) }, found, "in packs")
    XCTAssertEqual(db!.matchingRanges("zulu").count, 1, "what wasn't settled is still found")
    XCTAssertEqual(db!.frameTimes(segmentPath: path(5)).count, 6)
    XCTAssertEqual(db!.storeStatus().sealed, 4)

    // Opened again: in packs, whatever is asked for.
    db = nil
    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    XCTAssertEqual(db!.storeMode, .packs)
    assertSame(Self.queries.map { db!.matchingRanges($0) }, found, "opened again")
  }

  /// If the file wasn't made again when the old tables were dropped (the app quit meanwhile, or
  /// the disk had no room), the room they took is still in it: it's made again at a later
  /// launch, when the idle loop asks, once.
  func testRoomTheOldTablesLeftInTheFileIsGivenBackLater() throws {
    let folder = try tempFolder()
    var db: TextDatabase? = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    try fill(db!, recordings: 3)
    while db!.sealNext() {}
    let found = Self.queries.map { db!.matchingRanges($0) }
    db = nil
    // A couple of megabytes of unused pages, as dropped tables leave.
    run("CREATE TABLE left_over(x)", in: folder)
    run("WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 600) INSERT INTO left_over SELECT randomblob(4000) FROM n", in: folder)
    run("DROP TABLE left_over", in: folder)
    let unused = run("PRAGMA freelist_count", in: folder)
    XCTAssertGreaterThan(unused, 400)

    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertTrue(db!.enterPacksIfReady())
    XCTAssertEqual(run("PRAGMA freelist_count", in: folder), unused, "not for so little, as it is in the app")
    db = nil
    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    db!.roomToReclaim = 1 << 20
    XCTAssertTrue(db!.enterPacksIfReady())
    XCTAssertEqual(run("PRAGMA freelist_count", in: folder), 0)
    assertSame(Self.queries.map { db!.matchingRanges($0) }, found, "the file made again")
    XCTAssertEqual(db!.frameTimes(segmentPath: path(1)).count, 40)
    let id = try XCTUnwrap(db!.insertFrame(segmentPath: path(6), segmentStart: start(6), index: 0, time: start(6), context: nil))
    db!.setText(frameID: id, boxes: [.init(text: "written after zulu", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    XCTAssertEqual(db!.matchingRanges("zulu").count, 1, "and it goes on being written and read")
  }

  /// A sealed recording says which version of the format it was sealed in. One sealed in an older
  /// version is sealed again: while the old tables are what's read, its pack goes and it's sealed
  /// from its spans the next time round.
  func testWhatWasSealedInAnOlderFormatIsSealedAgainFromTheTables() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    try fill(db, recordings: 4)
    while db.sealNext() {}
    XCTAssertEqual(run("SELECT count(*) FROM seg_times WHERE version = \(PackStore.version)", in: folder), 4)
    XCTAssertEqual(db.storeStatus().outdated, 0)
    XCTAssertTrue(TextStoreCommand.describe(db.storeStatus(), folder: folder).contains("format: \(PackStore.version)"))
    let before = try sealedPacks(in: folder)
    XCTAssertEqual(before.count, 4)
    // Two of them, as if a build before this version had sealed them.
    run("UPDATE seg_times SET version = \(PackStore.version - 1) WHERE segment_id IN (2, 3)", in: folder)
    XCTAssertEqual(db.storeStatus().outdated, 2)
    XCTAssertTrue(TextStoreCommand.describe(db.storeStatus(), folder: folder).contains("to seal again: 2"))
    // As the indexer's idle loop goes: seal what's ready, else seal one again.
    var steps = 0
    while db.sealNext() || db.resealNext() { steps += 1 }
    XCTAssertEqual(steps, 4, "each has its pack taken away, then is sealed from its spans")
    XCTAssertEqual(run("SELECT count(*) FROM seg_times WHERE version = \(PackStore.version)", in: folder), 4)
    XCTAssertEqual(db.storeStatus().sealed, 4)
    XCTAssertEqual(db.storeStatus().outdated, 0)
    XCTAssertEqual(counts(db, "seal").ok, 6)
    XCTAssertEqual(counts(db, "seal").failed, 0)
    XCTAssertEqual(try sealedPacks(in: folder), before)
  }

  /// Once the text is in packs, a recording sealed in an older version is sealed again from its
  /// own pack: the same lines on the same frames at the same places, found by the same searches.
  func testInPacksARecordingIsSealedAgainFromItsOwnPack() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .packs))
    XCTAssertEqual(db.storeMode, .packs)
    try fill(db, recordings: 4)
    while db.sealNext() {}
    XCTAssertEqual(db.storeStatus().sealed, 4)
    let before = try sealedPacks(in: folder)
    let found = Self.queries.map { db.matchingRanges($0) }
    let boxes = db.boxes(segmentPath: path(1), frameIndex: 7).map { "\($0.text) \($0.rect)" }.sorted()
    XCTAssertFalse(boxes.isEmpty)
    let passages = run("SELECT count(*) FROM seg_passages", in: folder)
    XCTAssertGreaterThan(passages, 0, "(lines that read on from one another, to be put together again)")
    run("UPDATE seg_times SET version = \(PackStore.version - 1)", in: folder)
    XCTAssertEqual(db.storeStatus().outdated, 4)
    var steps = 0
    while db.sealNext() || db.resealNext() { steps += 1 }
    XCTAssertEqual(steps, 4)
    XCTAssertFalse(db.resealNext())
    XCTAssertEqual(db.storeStatus().outdated, 0)
    XCTAssertEqual(run("SELECT count(*) FROM seg_times WHERE version = \(PackStore.version)", in: folder), 4)
    XCTAssertEqual(run("SELECT count(*) FROM segments WHERE sealed = 1", in: folder), 4)
    XCTAssertEqual(run("SELECT count(*) FROM seg_passages", in: folder), passages)
    XCTAssertEqual(try sealedPacks(in: folder), before, "sealed again, a pack is what it was")
    assertSame(Self.queries.map { db.matchingRanges($0) }, found, "sealed again")
    XCTAssertEqual(db.boxes(segmentPath: path(1), frameIndex: 7).map { "\($0.text) \($0.rect)" }.sorted(), boxes)
  }

  /// An index with a recording sealed by a newer build than this one isn't opened, searched or
  /// answered for in SQL, and nothing in it is changed.
  func testWhatANewerBuildSealedIsLeftAlone() throws {
    for mode in [TextDatabase.StoreMode.shadow, .packs] {
      let folder = try tempFolder()
      var db: TextDatabase? = try XCTUnwrap(TextDatabase(folder: folder, mode: mode))
      try fill(db!, recordings: 3)
      while db!.sealNext() {}
      db = nil
      run("UPDATE seg_times SET version = \(PackStore.version + 1) WHERE segment_id = 2", in: folder)
      XCTAssertNil(TextDatabase(folder: folder, mode: mode), "\(mode)")
      XCTAssertThrowsError(try PackStore.Search(path: folder.appendingPathComponent("opticon.sqlite").path), "\(mode)") {
        XCTAssertTrue("\($0)".contains("newer Opticon"), "\($0)")
      }
      if mode == .packs {
        XCTAssertNil(TextDatabase.readOnly(folder: folder))
        let agents = try XCTUnwrap(AgentIndex(folder: folder))
        XCTAssertThrowsError(try agents.run("SELECT count(*) FROM frames")) { XCTAssertTrue("\($0)".contains("newer Opticon"), "\($0)") }
      }
      XCTAssertEqual(run("SELECT count(*) FROM seg_times", in: folder), 3, "\(mode)")
      XCTAssertEqual(run("SELECT count(*) FROM segments WHERE sealed = 1", in: folder), 3, "\(mode)")
      XCTAssertEqual(run("SELECT max(version) FROM seg_times", in: folder), PackStore.version + 1, "\(mode)")
    }
  }

  /// What was sealed in a version this build no longer reads: while the old tables are what's
  /// read, all that's sealed is discarded and sealed again from them; once they're gone there's
  /// nothing to seal it from, and the index isn't opened.
  func testWhatIsTooOldToReadIsSealedAgainFromTheTablesOrLeftAlone() throws {
    let folder = try tempFolder()
    var db: TextDatabase? = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    try fill(db!, recordings: 3)
    while db!.sealNext() {}
    let before = try sealedPacks(in: folder)
    let found = Self.queries.map { db!.matchingRanges($0) }
    db = nil
    run("UPDATE seg_times SET version = \(PackStore.oldestReadable - 1) WHERE segment_id = 1", in: folder)
    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    XCTAssertEqual(run("SELECT count(*) FROM seg_times", in: folder), 0)
    XCTAssertEqual(run("SELECT count(*) FROM sqlite_master WHERE name LIKE 'line_fts%' OR name LIKE 'passage_fts%'", in: folder), 0)
    XCTAssertEqual(db!.storeStatus().sealed, 0)
    assertSame(Self.queries.map { db!.matchingRanges($0) }, found, "the tables are what's read")
    while db!.sealNext() {}
    XCTAssertEqual(db!.storeStatus().sealed, 3)
    XCTAssertEqual(try sealedPacks(in: folder), before)
    let search = try PackStore.Search(path: db!.url.path)
    search.small = MatchWords.small
    for q in ["alpha", "the", "kilo lima"] {
      assertSame(PackStore.stretches(search.bits(terms: TextDatabase.queryTerms(q)), times: search.allTimes), stretches(db!.matchingRanges(q)), "“\(q)”")
    }

    let other = try tempFolder()
    db = try XCTUnwrap(TextDatabase(folder: other, mode: .packs))
    try fill(db!, recordings: 3)
    while db!.sealNext() {}
    db = nil
    run("UPDATE seg_times SET version = \(PackStore.oldestReadable - 1) WHERE segment_id = 1", in: other)
    XCTAssertNil(TextDatabase(folder: other, mode: .packs))
    XCTAssertEqual(run("SELECT count(*) FROM seg_times", in: other), 3, "nothing is discarded")
  }

  /// An index sealed before recordings said which version they were sealed in (no such column):
  /// they're the first version, to whatever reads the file, and say so once it's opened to write.
  func testAnIndexFromBeforeTheVersionWasKeptIsTheFirst() throws {
    let folder = try tempFolder()
    var db: TextDatabase? = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    try fill(db!, recordings: 3)
    while db!.sealNext() {}
    let before = try sealedPacks(in: folder)
    db = nil
    run("DROP INDEX seg_times_version", in: folder)
    run("ALTER TABLE seg_times DROP COLUMN version", in: folder)
    XCTAssertEqual(run("SELECT count(*) FROM pragma_table_info('seg_times') WHERE name = 'version'", in: folder), 0)
    let store = try PackStore.Store(path: folder.appendingPathComponent("opticon.sqlite").path, readOnly: true)
    XCTAssertEqual(store.versions()?.oldest, 1)
    XCTAssertEqual(store.versions()?.newest, 1)
    XCTAssertNil(store.unreadable)
    XCTAssertNil(store.outdated())
    XCTAssertNoThrow(try PackStore.Search(path: folder.appendingPathComponent("opticon.sqlite").path))
    db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    XCTAssertEqual(run("SELECT count(*) FROM seg_times WHERE version = 1", in: folder), 3)
    XCTAssertEqual(db!.storeStatus().outdated, 0)
    XCTAssertEqual(try sealedPacks(in: folder), before)
  }
}
