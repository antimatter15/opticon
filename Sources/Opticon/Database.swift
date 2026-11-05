import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// SQLite + FTS5 index for recorded frames, stored as `<storage>/opticon.sqlite`.
///
/// Screen text is stored as **line spans**: each distinct line of text is stored once (`lines`,
/// full-text indexed), and `line_spans` records each continuous stretch of time it was on screen
/// at a given position. While you edit a document most lines persist, so a new frame only extends
/// the open spans and inserts the few lines that changed. Search intersects the spans of each
/// query word in time, so results are naturally one per stretch rather than one per frame.
///
/// All access goes through one serial queue.
final class TextDatabase: @unchecked Sendable {
  let url: URL
  private var db: OpaquePointer?
  private let queue = DispatchQueue(label: "opticon.db", qos: .utility)

  /// `doneFast`: read with fast recognition on battery; redone at full quality on power.
  enum OCRState: Int { case pending = 0, done = 1, failed = 2, doneFast = 3 }

  /// A line seen this long after the previous sighting (at the same place) continues its span.
  /// Covers slower capture intervals and the odd skipped frame.
  static let spanGap: TimeInterval = 25
  /// Matches closer than this in time are one search result.
  static let resultGap: TimeInterval = 120

  struct TextBox: Sendable {
    let text: String
    /// Normalized, top-left origin.
    let rect: CGRect
  }

  struct SearchHit: Sendable, Identifiable {
    let segmentPath: String
    let frameIndex: Int
    /// First and last moment the match was on screen; `time` is where Playback jumps to.
    let start: TimeInterval
    let time: TimeInterval
    let app: String?
    let window: String?
    let url: String?
    let snippet: String
    /// True when the match came from the app name, window title or URL rather than screen text.
    let matchedContext: Bool
    var id: String { "\(segmentPath)#\(frameIndex)#\(start)#\(matchedContext)" }
  }

  struct PendingFrame: Sendable {
    let id: Int64
    let segmentPath: String
    let frameIndex: Int
  }

  init?(folder: URL) {
    url = folder.appendingPathComponent("opticon.sqlite")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
    else {
      NSLog("Opticon: could not open \(url.path)")
      return nil
    }
    sqlite3_busy_timeout(db, 3000)
    let ok = queue.sync { createSchema() }
    if !ok { return nil }
  }

  deinit {
    for (_, s) in statements { sqlite3_finalize(s) }
    sqlite3_close_v2(db)
  }

  // MARK: Schema

  private func createSchema() -> Bool {
    let ok = createTables()
    // Older databases: line_spans without the `fast` column.
    if ok, query("SELECT 1 FROM pragma_table_info('line_spans') WHERE name='fast'", [], { _ in true }).isEmpty {
      exec("ALTER TABLE line_spans ADD COLUMN fast INTEGER NOT NULL DEFAULT 0")
    }
    exec("CREATE INDEX IF NOT EXISTS frames_fast ON frames(segment_id) WHERE ocr_state = 3")
    if ok, query("SELECT 1 FROM pragma_table_info('segments') WHERE name='compacted'", [], { _ in true }).isEmpty {
      exec("ALTER TABLE segments ADD COLUMN compacted INTEGER NOT NULL DEFAULT 0")
    }
    return ok
  }

  private func createTables() -> Bool {
    exec("PRAGMA journal_mode=WAL")
    exec("PRAGMA synchronous=NORMAL")
    exec("PRAGMA foreign_keys=ON")
    return exec("""
      CREATE TABLE IF NOT EXISTS segments(
        id INTEGER PRIMARY KEY,
        path TEXT NOT NULL UNIQUE,        -- relative to the storage folder
        start REAL NOT NULL
      );
      CREATE TABLE IF NOT EXISTS contexts(
        id INTEGER PRIMARY KEY,
        hash TEXT NOT NULL UNIQUE,
        app TEXT,
        bundle_id TEXT,
        window TEXT,
        url TEXT,
        windows_json TEXT          -- every visible window: [{"app":…,"title":…}]
      );
      CREATE VIRTUAL TABLE IF NOT EXISTS contexts_fts USING fts5(
        app, window, url, content='contexts', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
      );
      CREATE TRIGGER IF NOT EXISTS contexts_ai AFTER INSERT ON contexts BEGIN
        INSERT INTO contexts_fts(rowid, app, window, url) VALUES (new.id, new.app, new.window, new.url);
      END;
      CREATE TRIGGER IF NOT EXISTS contexts_ad AFTER DELETE ON contexts BEGIN
        INSERT INTO contexts_fts(contexts_fts, rowid, app, window, url) VALUES ('delete', old.id, old.app, old.window, old.url);
      END;
      CREATE TABLE IF NOT EXISTS frames(
        id INTEGER PRIMARY KEY,
        segment_id INTEGER NOT NULL REFERENCES segments(id) ON DELETE CASCADE,
        frame_index INTEGER NOT NULL,
        time REAL NOT NULL,
        context_id INTEGER REFERENCES contexts(id),
        ocr_state INTEGER NOT NULL DEFAULT 0,
        UNIQUE(segment_id, frame_index)
      );
      CREATE INDEX IF NOT EXISTS frames_context ON frames(context_id, time);
      CREATE INDEX IF NOT EXISTS frames_time ON frames(time);
      CREATE INDEX IF NOT EXISTS frames_seg_time ON frames(segment_id, time);
      CREATE INDEX IF NOT EXISTS frames_pending ON frames(ocr_state) WHERE ocr_state = 0;

      CREATE TABLE IF NOT EXISTS lines(
        id INTEGER PRIMARY KEY,
        hash TEXT NOT NULL UNIQUE,
        text TEXT NOT NULL
      );
      CREATE VIRTUAL TABLE IF NOT EXISTS lines_fts USING fts5(
        text, content='lines', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
      );
      CREATE TRIGGER IF NOT EXISTS lines_ai AFTER INSERT ON lines BEGIN
        INSERT INTO lines_fts(rowid, text) VALUES (new.id, new.text);
      END;
      CREATE TRIGGER IF NOT EXISTS lines_ad AFTER DELETE ON lines BEGIN
        INSERT INTO lines_fts(lines_fts, rowid, text) VALUES ('delete', old.id, old.text);
      END;
      CREATE TABLE IF NOT EXISTS line_spans(
        id INTEGER PRIMARY KEY,
        line_id INTEGER NOT NULL REFERENCES lines(id),
        segment_id INTEGER NOT NULL REFERENCES segments(id) ON DELETE CASCADE,
        start REAL NOT NULL,        -- first and last frame time the line was seen here
        end REAL NOT NULL,
        x REAL NOT NULL, y REAL NOT NULL, w REAL NOT NULL, h REAL NOT NULL,
        fast INTEGER NOT NULL DEFAULT 0  -- from fast (battery) recognition; replaced later
      );
      CREATE INDEX IF NOT EXISTS spans_line ON line_spans(line_id, segment_id, end);
      CREATE TABLE IF NOT EXISTS bookmarks(
        id INTEGER PRIMARY KEY,
        segment_id INTEGER NOT NULL REFERENCES segments(id) ON DELETE CASCADE,
        time REAL NOT NULL,              -- the frame's capture time
        x REAL NOT NULL, y REAL NOT NULL, w REAL NOT NULL, h REAL NOT NULL,  -- region, normalized
        kind TEXT NOT NULL,              -- bookmark | text | image (how it was made)
        text TEXT,                       -- the region's text, once read
        created REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS bookmarks_time ON bookmarks(time);
      CREATE TABLE IF NOT EXISTS idle_periods(
        segment_id INTEGER NOT NULL REFERENCES segments(id) ON DELETE CASCADE,
        start REAL NOT NULL,   -- first and last kept frame of a stretch where the screen didn't change
        end REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idle_start ON idle_periods(start);
      CREATE INDEX IF NOT EXISTS spans_seg ON line_spans(segment_id, start);
      """)
  }

  // MARK: Frames & context

  /// Records a captured frame (OCR pending). Returns the frame row id.
  @discardableResult
  func insertFrame(segmentPath: String, segmentStart: TimeInterval, index: Int, time: TimeInterval,
                   context: AppContext?) -> Int64? {
    queue.sync {
      guard let segID = segmentID(path: segmentPath, start: segmentStart) else { return nil }
      let ctxID = context.flatMap { $0.isEmpty ? nil : contextID($0) }
      run("INSERT OR IGNORE INTO frames(segment_id, frame_index, time, context_id) VALUES (?,?,?,?)",
          [segID, index, time, ctxID])
      return queryOne("SELECT id FROM frames WHERE segment_id=? AND frame_index=?", [segID, index]) { int64($0, 0) }
    }
  }

  private func contextID(_ c: AppContext) -> Int64? {
    let windowsJSON = (try? JSONEncoder().encode(c.windows)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    let key = [c.app, c.bundleID, c.window, c.url].map { $0 ?? "" }.joined(separator: "\u{1}") + "\u{1}" + windowsJSON
    let hash = Self.hash(key)
    if let id = queryOne("SELECT id FROM contexts WHERE hash=?", [hash], { int64($0, 0) }) { return id }
    run("INSERT INTO contexts(hash, app, bundle_id, window, url, windows_json) VALUES (?,?,?,?,?,?)",
        [hash, c.app, c.bundleID, c.window, c.url, windowsJSON])
    return sqlite3_last_insert_rowid(db)
  }

  /// OCR'd frames with no recorded context (e.g. the app info read timed out), for inference.
  func framesNeedingInference(limit: Int) -> [(frameID: Int64, segmentID: Int64, time: TimeInterval)] {
    queue.sync {
      query("""
        SELECT id, segment_id, time FROM frames
        WHERE context_id IS NULL AND ocr_state IN (1, 3)
        ORDER BY segment_id, time LIMIT ?
        """, [limit]) { (int64($0, 0), int64($0, 1), double($0, 2)) }
    }
  }

  /// Attaches a context to frames. nil records "couldn't tell" so the frame isn't retried.
  func setContext(frameIDs: [Int64], _ context: AppContext?) {
    queue.sync {
      guard let ctxID = contextID(context ?? AppContext()) else { return }
      exec("BEGIN")
      for id in frameIDs { run("UPDATE frames SET context_id=? WHERE id=?", [ctxID, id]) }
      exec("COMMIT")
    }
  }

  struct AppSample: Sendable {
    let time: TimeInterval
    let app: String?
    let bundleID: String?
    let url: String?
  }

  /// The frontmost app/URL at every frame in a time range, oldest first.
  func appSamples(from: TimeInterval, to: TimeInterval) -> [AppSample] {
    queue.sync {
      query("""
        SELECT f.time, c.app, c.bundle_id, c.url FROM frames f LEFT JOIN contexts c ON c.id = f.context_id
        WHERE f.time BETWEEN ? AND ? ORDER BY f.time
        """, [from, to]) { AppSample(time: double($0, 0), app: string($0, 1), bundleID: string($0, 2), url: string($0, 3)) }
    }
  }

  /// Registers frames of an existing segment (e.g. recorded before indexing existed).
  func insertSegmentIfMissing(path: String, start: TimeInterval, times: [TimeInterval]) {
    queue.sync {
      if queryOne("SELECT 1 FROM segments WHERE path=?", [path], { _ in true }) == true { return }
      exec("BEGIN")
      if let segID = segmentID(path: path, start: start) {
        for (i, t) in times.enumerated() {
          run("INSERT OR IGNORE INTO frames(segment_id, frame_index, time) VALUES (?,?,?)", [segID, i, t])
        }
      }
      exec("COMMIT")
    }
  }

  /// Picks the newest finished segment that has fast-read frames, deletes its fast text, and
  /// marks those frames pending so the backlog re-reads them at full quality. False if none.
  func requeueFastSegment(excluding activePath: String?) -> Bool {
    queue.sync {
      guard let segID = queryOne("""
        SELECT f.segment_id FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.ocr_state = 3 AND s.path != ? ORDER BY f.time DESC LIMIT 1
        """, [activePath ?? ""], { int64($0, 0) })
      else { return false }
      openSpans[segID] = nil
      exec("BEGIN")
      run("DELETE FROM line_spans WHERE segment_id=? AND fast=1", [segID])
      run("UPDATE frames SET ocr_state=0 WHERE segment_id=? AND ocr_state=3", [segID])
      cleanupOrphans()
      exec("COMMIT")
      return true
    }
  }

  func fastCount() -> Int {
    queue.sync { queryOne("SELECT count(*) FROM frames WHERE ocr_state=3", []) { Int(int64($0, 0)) } ?? 0 }
  }

  func retryFailed() {
    _ = queue.sync { exec("UPDATE frames SET ocr_state=0 WHERE ocr_state=2") }
  }

  func isPending(frameID: Int64) -> Bool {
    queue.sync { queryOne("SELECT 1 FROM frames WHERE id=? AND ocr_state=0", [frameID]) { _ in true } ?? false }
  }

  func markFailed(frameID: Int64) {
    queue.sync { run("UPDATE frames SET ocr_state=2 WHERE id=?", [frameID]) }
  }

  // MARK: Line spans (writes)

  private struct OpenSpan {
    let id: Int64
    var start: Double
    var end: Double
    let x: Double, y: Double
    var dirty = false
    /// A later frame (in time order) didn't show this line, so it can't be extended past here.
    var closed = false
    /// From fast recognition; only extended by fast frames (so it can be replaced wholesale).
    var fast = false
  }

  /// Recently touched spans per segment and line, so consecutive frames rarely hit the database
  /// to find what to extend. Rebuilt from the database on a miss (e.g. frames OCR'd out of order).
  private var openSpans: [Int64: [Int64: [OpenSpan]]] = [:]
  private var openSpansLastTime: [Int64: Double] = [:]
  private var lineIDs: [String: Int64] = [:]

  /// Stores a frame's OCR output: extends the spans of lines still on screen, starts spans for
  /// new or moved lines, and marks the frame indexed.
  func setText(frameID: Int64, boxes: [TextBox], fast: Bool = false) {
    queue.sync {
      guard let (segID, t) = queryOne("SELECT segment_id, time FROM frames WHERE id=?", [frameID], { (int64($0, 0), double($0, 1)) })
      else { return }
      exec("BEGIN")
      addLines(segmentID: segID, time: t, boxes: boxes, fast: fast)
      flushSpans(segmentID: segID)
      run("UPDATE frames SET ocr_state=? WHERE id=?", [fast ? OCRState.doneFast.rawValue : OCRState.done.rawValue, frameID])
      exec("COMMIT")
      pruneOpenSpans(keeping: segID, now: t)
    }
  }

  /// Call on queue.
  private func addLines(segmentID segID: Int64, time t: Double, boxes: [TextBox], fast: Bool = false) {
    var claimed = Set<Int64>()
    for b in boxes {
      let text = b.text.trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty, let lineID = lineID(text) else { continue }
      let cx = Double(b.rect.minX), cy = Double(b.rect.minY)

      if openSpans[segID]?[lineID] == nil {
        // Not seen recently in this segment: load any span this sighting could continue.
        openSpans[segID, default: [:]][lineID] = query("""
          SELECT id, start, end, x, y, fast FROM line_spans
          WHERE line_id=? AND segment_id=? AND end >= ? AND start <= ?
          """, [lineID, segID, t - Self.spanGap, t + Self.spanGap]) {
          OpenSpan(id: int64($0, 0), start: double($0, 1), end: double($0, 2), x: double($0, 3), y: double($0, 4),
                   fast: int64($0, 5) != 0)
        }
      }
      var spans = openSpans[segID]![lineID]!
      if let i = spans.firstIndex(where: { s in
        !claimed.contains(s.id) && !(s.closed && t > s.end) && s.fast == fast
          && abs(s.x - cx) < 0.003 && abs(s.y - cy) < 0.005  // ~5 px at 1080p: a moved line starts a new span
          && t >= s.start - Self.spanGap && t <= s.end + Self.spanGap
      }) {
        if t < spans[i].start || t > spans[i].end {
          spans[i].start = min(spans[i].start, t)
          spans[i].end = max(spans[i].end, t)
          spans[i].dirty = true
        }
        claimed.insert(spans[i].id)
      } else {
        run("INSERT INTO line_spans(line_id, segment_id, start, end, x, y, w, h, fast) VALUES (?,?,?,?,?,?,?,?,?)",
            [lineID, segID, t, t, cx, cy, Double(b.rect.width), Double(b.rect.height), fast ? 1 : 0])
        let id = sqlite3_last_insert_rowid(db)
        spans.append(OpenSpan(id: id, start: t, end: t, x: cx, y: cy, fast: fast))
        claimed.insert(id)
      }
      openSpans[segID]![lineID] = spans
    }
    // Lines that were on screen just before this frame but aren't in it have ended. Only valid
    // when frames arrive in time order, which is the normal case; out-of-order frames skip this.
    if let bySeg = openSpans[segID], t >= (openSpansLastTime[segID] ?? t) {
      var updated = bySeg
      for (lineID, spans) in bySeg {
        updated[lineID] = spans.map { span in
          var s = span
          if !claimed.contains(s.id), s.end < t { s.closed = true }
          return s
        }
      }
      openSpans[segID] = updated
    }
    openSpansLastTime[segID] = max(openSpansLastTime[segID] ?? t, t)
  }

  private func flushSpans(segmentID segID: Int64) {
    guard var bySeg = openSpans[segID] else { return }
    for (lineID, spans) in bySeg {
      var updated = spans
      for i in updated.indices where updated[i].dirty {
        run("UPDATE line_spans SET start=?, end=? WHERE id=?", [updated[i].start, updated[i].end, updated[i].id])
        updated[i].dirty = false
      }
      bySeg[lineID] = updated
    }
    openSpans[segID] = bySeg
  }

  /// Drops cached spans that can no longer be extended in time order, and caches of other segments.
  private func pruneOpenSpans(keeping segID: Int64, now t: Double) {
    for other in openSpans.keys where other != segID && (openSpansLastTime[other] ?? 0) < t - 300 {
      flushSpans(segmentID: other)
      openSpans[other] = nil
      openSpansLastTime[other] = nil
    }
    guard var bySeg = openSpans[segID] else { return }
    for (lineID, spans) in bySeg {
      let live = spans.filter { $0.end >= t - Self.spanGap * 2 || $0.dirty }
      bySeg[lineID] = live.isEmpty ? nil : live
    }
    openSpans[segID] = bySeg
    if lineIDs.count > 50_000 { lineIDs.removeAll(keepingCapacity: true) }
  }

  private func lineID(_ text: String) -> Int64? {
    if let id = lineIDs[text] { return id }
    let h = Self.hash(text)
    if let id = queryOne("SELECT id FROM lines WHERE hash=?", [h], { int64($0, 0) }) {
      lineIDs[text] = id
      return id
    }
    run("INSERT INTO lines(hash, text) VALUES (?,?)", [h, text])
    let id = sqlite3_last_insert_rowid(db)
    lineIDs[text] = id
    return id
  }

  // MARK: Deleting

  /// Deletes frames captured in [from, to] from one segment, trims line spans to the frames that
  /// remain, and renumbers frames to match the rewritten video.
  func deleteFrames(segmentPath: String, from: TimeInterval, to: TimeInterval) {
    queue.sync {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return }
      openSpans[segID] = nil
      exec("BEGIN")
      run("DELETE FROM frames WHERE segment_id=? AND time BETWEEN ? AND ?", [segID, from, to])
      run("DELETE FROM bookmarks WHERE segment_id=? AND time BETWEEN ? AND ?", [segID, from, to])
      run("DELETE FROM idle_periods WHERE segment_id=? AND end >= ? AND start <= ?", [segID, from, to])
      let ids = query("SELECT id FROM frames WHERE segment_id=? ORDER BY frame_index", [segID]) { int64($0, 0) }
      // Ascending order: each new index is <= its old one, so UNIQUE never collides.
      for (i, id) in ids.enumerated() { run("UPDATE frames SET frame_index=? WHERE id=?", [i, id]) }

      let times = query("SELECT time FROM frames WHERE segment_id=? ORDER BY time", [segID]) { double($0, 0) }
      let affected = query("""
        SELECT id, line_id, start, end, x, y, w, h, fast FROM line_spans WHERE segment_id=? AND end >= ? AND start <= ?
        """, [segID, from, to]) {
        (id: int64($0, 0), line: int64($0, 1), start: double($0, 2), end: double($0, 3),
         x: double($0, 4), y: double($0, 5), w: double($0, 6), h: double($0, 7), fast: int64($0, 8))
      }
      for s in affected {
        let left = times.last { $0 >= s.start && $0 < from }
        let right = times.first { $0 > to && $0 <= s.end }
        switch (left, right) {
        case (nil, nil):
          run("DELETE FROM line_spans WHERE id=?", [s.id])
        case (let l?, nil):
          run("UPDATE line_spans SET end=? WHERE id=?", [l, s.id])
        case (nil, let r?):
          run("UPDATE line_spans SET start=? WHERE id=?", [r, s.id])
        case (let l?, let r?):
          run("UPDATE line_spans SET end=? WHERE id=?", [l, s.id])
          run("INSERT INTO line_spans(line_id, segment_id, start, end, x, y, w, h, fast) VALUES (?,?,?,?,?,?,?,?,?)",
              [s.line, segID, r, s.end, s.x, s.y, s.w, s.h, s.fast])
        }
      }
      cleanupOrphans()
      exec("COMMIT")
    }
  }

  /// Drops rows for segments under a deleted folder or file (relative path prefix).
  func deleteSegments(pathPrefix: String) {
    queue.sync {
      openSpans.removeAll()
      exec("BEGIN")
      run("DELETE FROM frames WHERE segment_id IN (SELECT id FROM segments WHERE path LIKE ? || '%')", [pathPrefix])
      run("DELETE FROM segments WHERE path LIKE ? || '%'", [pathPrefix])  // spans cascade
      cleanupOrphans()
      exec("COMMIT")
    }
  }

  private func cleanupOrphans() {
    exec("DELETE FROM lines WHERE NOT EXISTS (SELECT 1 FROM line_spans WHERE line_id = lines.id)")
    exec("DELETE FROM contexts WHERE id NOT IN (SELECT context_id FROM frames WHERE context_id IS NOT NULL)")
    lineIDs.removeAll()
  }

  // MARK: Reads

  func pendingFrames(limit: Int, excludingSegment active: String?) -> [PendingFrame] {
    queue.sync {
      query("""
        SELECT f.id, s.path, f.frame_index FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.ocr_state = 0 AND s.path != ? ORDER BY f.time DESC LIMIT ?
        """, [active ?? "", limit]) {
        PendingFrame(id: int64($0, 0), segmentPath: string($0, 1) ?? "", frameIndex: Int(int64($0, 2)))
      }
    }
  }

  func pendingCount() -> Int {
    queue.sync { queryOne("SELECT count(*) FROM frames WHERE ocr_state=0", []) { Int(int64($0, 0)) } ?? 0 }
  }

  /// A time interval where every query word was on screen, with the lines that matched.
  private struct MatchInterval {
    var start: Double
    var end: Double
    var segmentID: Int64
    var lineIDs: [Int64]
  }

  /// Intervals when all words of the query were on screen at once.
  private func textIntervals(_ terms: [String]) -> [MatchInterval] {
    var result: [MatchInterval]?
    for term in terms {
      let match = "\"\(term.replacingOccurrences(of: "\"", with: "\"\""))\"*"
      let spans = query("""
        SELECT start, end, segment_id, line_id FROM line_spans
        WHERE line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH ?)
        ORDER BY start LIMIT 200000
        """, [match]) { MatchInterval(start: double($0, 0), end: double($0, 1), segmentID: int64($0, 2), lineIDs: [int64($0, 3)]) }
      if spans.isEmpty { return [] }
      guard let current = result else {
        result = spans
        continue
      }
      // Intersect: keep the overlap of every pair of intervals (both sorted by start).
      var out: [MatchInterval] = []
      var j0 = 0
      for a in current {
        while j0 < spans.count, spans[j0].end < a.start - 0.001 && spans[j0].start < a.start { j0 += 1 }
        var j = j0
        while j < spans.count, spans[j].start <= a.end + 0.001 {
          let b = spans[j]
          if b.end >= a.start - 0.001, b.segmentID == a.segmentID {
            out.append(MatchInterval(start: max(a.start, b.start), end: min(a.end, b.end), segmentID: a.segmentID,
                                     lineIDs: Array(Set(a.lineIDs + b.lineIDs))))
          }
          j += 1
        }
      }
      result = out.sorted { $0.start < $1.start }
      if result!.isEmpty { return [] }
    }
    return result ?? []
  }

  /// Merges intervals that are within `gap` of each other.
  private func group(_ intervals: [MatchInterval], gap: Double) -> [MatchInterval] {
    var out: [MatchInterval] = []
    for iv in intervals.sorted(by: { $0.start < $1.start }) {
      if var last = out.last, iv.start - last.end <= gap {
        if iv.end >= last.end {
          last.end = iv.end
          last.segmentID = iv.segmentID
          last.lineIDs = iv.lineIDs  // lines visible at the latest moment
        }
        out[out.count - 1] = last
      } else {
        out.append(iv)
      }
    }
    return out
  }

  /// Full-text search over screen text and app/window/URL, newest first: one result per stretch
  /// of time the match was on screen.
  func search(_ raw: String, limit: Int = 300) -> [SearchHit] {
    let terms = Self.searchTerms(raw)
    guard let match = Self.ftsQuery(raw) else { return [] }
    return queue.sync {
      var hits: [SearchHit] = []
      let textGroups = group(textIntervals(terms), gap: Self.resultGap)
      for g in textGroups.reversed().prefix(limit) {
        guard let frame = frameAt(segmentID: g.segmentID, time: g.end) else { continue }
        let lines = g.lineIDs.prefix(3).compactMap { id in queryOne("SELECT text FROM lines WHERE id=?", [id]) { string($0, 0) } ?? nil }
        hits.append(SearchHit(segmentPath: frame.path, frameIndex: frame.index, start: g.start, time: g.end,
                              app: frame.app, window: frame.window, url: frame.url,
                              snippet: Self.mark(lines.joined(separator: " … "), terms: terms), matchedContext: false))
      }

      // App name, window title or URL.
      let ctxFrames = query("""
        SELECT f.time, f.segment_id FROM frames f
        WHERE f.context_id IN (SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?)
        ORDER BY f.time LIMIT 200000
        """, [match]) { MatchInterval(start: double($0, 0), end: double($0, 0), segmentID: int64($0, 1), lineIDs: []) }
      let textRanges = textGroups.map { ($0.start - 1)...($0.end + 1) }
      for g in group(ctxFrames, gap: Self.resultGap).reversed().prefix(limit) {
        // Already covered by a screen-text result.
        if textRanges.contains(where: { $0.overlaps(g.start...g.end) }) { continue }
        guard let frame = frameAt(segmentID: g.segmentID, time: g.end) else { continue }
        let label = [frame.window, frame.url].compactMap { $0 }.first { s in terms.allSatisfy { s.lowercased().contains($0) } }
          ?? frame.window ?? frame.url ?? frame.app ?? ""
        hits.append(SearchHit(segmentPath: frame.path, frameIndex: frame.index, start: g.start, time: g.end,
                              app: frame.app, window: frame.window, url: frame.url,
                              snippet: Self.mark(label, terms: terms), matchedContext: true))
      }
      var seen = Set<String>()
      return Array(hits.sorted { $0.time > $1.time }.filter { seen.insert($0.id).inserted }.prefix(limit))
    }
  }

  private func frameAt(segmentID: Int64, time: Double)
    -> (path: String, index: Int, app: String?, window: String?, url: String?)?
  {
    queryOne("""
      SELECT s.path, f.frame_index, c.app, c.window, c.url FROM frames f
      JOIN segments s ON s.id = f.segment_id LEFT JOIN contexts c ON c.id = f.context_id
      WHERE f.segment_id = ? AND f.time BETWEEN ? AND ? ORDER BY abs(f.time - ?) LIMIT 1
      """, [segmentID, time - 0.01, time + 0.01, time]) {
      (string($0, 0) ?? "", Int(int64($0, 1)), string($0, 2), string($0, 3), string($0, 4))
    }
  }

  /// Wraps each word that starts with a query term in [brackets] for the UI to highlight.
  static func mark(_ text: String, terms: [String]) -> String {
    var out = ""
    var word = ""
    func flush() {
      guard !word.isEmpty else { return }
      let lower = word.lowercased()
      out += terms.contains(where: { lower.hasPrefix($0) }) ? "[\(word)]" : word
      word = ""
    }
    for ch in text {
      if ch.isLetter || ch.isNumber { word.append(ch) } else {
        flush()
        out.append(ch)
      }
    }
    flush()
    return out
  }

  /// When the query was on screen (text or context), for timeline markers.
  func matchingRanges(_ raw: String) -> [ClosedRange<TimeInterval>] {
    let terms = Self.searchTerms(raw)
    guard let match = Self.ftsQuery(raw) else { return [] }
    return queue.sync {
      var ivs = textIntervals(terms)
      ivs += query("""
        SELECT time, segment_id FROM frames WHERE context_id IN (SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?)
        ORDER BY time LIMIT 200000
        """, [match]) { MatchInterval(start: double($0, 0), end: double($0, 0), segmentID: int64($0, 1), lineIDs: []) }
      return group(ivs, gap: 5).map { $0.start...$0.end }
    }
  }

  /// Every line on screen at a frame, for highlighting and inference.
  func boxes(segmentPath: String, frameIndex: Int) -> [TextBox] {
    queue.sync {
      guard let (segID, t) = queryOne("""
        SELECT f.segment_id, f.time FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex], { (int64($0, 0), double($0, 1)) }) else { return [] }
      return boxesLocked(segmentID: segID, time: t)
    }
  }

  func boxes(segmentID: Int64, time: TimeInterval) -> [TextBox] {
    queue.sync { boxesLocked(segmentID: segmentID, time: time) }
  }

  private func boxesLocked(segmentID: Int64, time t: Double) -> [TextBox] {
    query("""
      SELECT l.text, s.x, s.y, s.w, s.h FROM line_spans s JOIN lines l ON l.id = s.line_id
      WHERE s.segment_id = ? AND s.start <= ? AND s.end >= ?
      """, [segmentID, t + 0.001, t - 0.001]) {
      TextBox(text: string($0, 0) ?? "", rect: CGRect(x: double($0, 1), y: double($0, 2), width: double($0, 3), height: double($0, 4)))
    }
  }

  /// App, window title and URL recorded for a frame.
  func context(segmentPath: String, frameIndex: Int) -> AppContext? {
    queue.sync {
      queryOne("""
        SELECT c.app, c.bundle_id, c.window, c.url, c.windows_json FROM frames f
        JOIN segments s ON s.id = f.segment_id JOIN contexts c ON c.id = f.context_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex]) { st in
        var c = AppContext(app: string(st, 0), bundleID: string(st, 1), window: string(st, 2), url: string(st, 3))
        if let j = string(st, 4)?.data(using: .utf8) {
          c.windows = (try? JSONDecoder().decode([AppContext.VisibleWindow].self, from: j)) ?? []
        }
        return c
      }
    }
  }

  /// Index progress. Frames captured in the last minute don't count as pending: live OCR normally
  /// handles them within a second or two, and counting them would make progress flicker at 99%.
  /// `pending`: not read yet. `fast`: read with fast recognition, waiting for a full-quality read.
  func stats() -> (frames: Int, pending: Int, fast: Int, lines: Int) {
    let settled = Date().timeIntervalSince1970 - 60
    return queue.sync {
      queryOne("""
        SELECT (SELECT count(*) FROM frames WHERE time < ?),
               (SELECT count(*) FROM frames WHERE ocr_state=0 AND time < ?),
               (SELECT count(*) FROM frames WHERE ocr_state=3 AND time < ?),
               (SELECT count(*) FROM lines)
        """, [settled, settled, settled]) { (Int(int64($0, 0)), Int(int64($0, 1)), Int(int64($0, 2)), Int(int64($0, 3))) }
        ?? (0, 0, 0, 0)
    }
  }

  func spanCount() -> Int {
    queue.sync { queryOne("SELECT count(*) FROM line_spans", []) { Int(int64($0, 0)) } ?? 0 }
  }

  // MARK: Inactive stretches

  /// A finished, fully indexed segment that hasn't been checked for inactive stretches yet.
  func nextSegmentToCompact(excluding activePath: String?) -> String? {
    queue.sync {
      queryOne("""
        SELECT s.path FROM segments s
        WHERE s.compacted = 0 AND s.path != ?
          AND NOT EXISTS (SELECT 1 FROM frames f WHERE f.segment_id = s.id AND f.ocr_state IN (0, 3))
        ORDER BY s.start DESC LIMIT 1
        """, [activePath ?? ""]) { string($0, 0) } ?? nil
    }
  }

  func markCompacted(segmentPath: String) {
    queue.sync { run("UPDATE segments SET compacted=1 WHERE path=?", [segmentPath]) }
  }

  /// Removes the frames strictly inside each stretch (first, last), keeping text that stayed on
  /// screen, moving bookmarks to the stretch's first frame, and recording the stretch as inactive.
  /// Frames are renumbered to match the rewritten video.
  func collapseIdle(segmentPath: String, stretches: [(first: TimeInterval, last: TimeInterval)]) {
    queue.sync {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return }
      openSpans[segID] = nil
      exec("BEGIN")
      for s in stretches {
        let lo = s.first + 0.0005, hi = s.last - 0.0005
        run("DELETE FROM frames WHERE segment_id=? AND time > ? AND time < ?", [segID, lo, hi])
        // Lines that appeared and vanished entirely inside (a clock tick) have no frame left.
        run("DELETE FROM line_spans WHERE segment_id=? AND start > ? AND end < ?", [segID, lo, hi])
        run("UPDATE bookmarks SET time=? WHERE segment_id=? AND time > ? AND time < ?", [s.first, segID, lo, hi])
        run("INSERT INTO idle_periods(segment_id, start, end) VALUES (?,?,?)", [segID, s.first, s.last])
      }
      let ids = query("SELECT id FROM frames WHERE segment_id=? ORDER BY frame_index", [segID]) { int64($0, 0) }
      for (i, id) in ids.enumerated() { run("UPDATE frames SET frame_index=? WHERE id=?", [i, id]) }
      run("UPDATE segments SET compacted=1 WHERE id=?", [segID])
      cleanupOrphans()
      exec("COMMIT")
    }
  }

  func idlePeriods(from: TimeInterval, to: TimeInterval) -> [ClosedRange<TimeInterval>] {
    queue.sync {
      query("SELECT start, end FROM idle_periods WHERE end >= ? AND start <= ? ORDER BY start", [from, to]) {
        double($0, 0)...double($0, 1)
      }
    }
  }

  // MARK: Bookmarks

  struct Bookmark: Sendable, Identifiable, Hashable {
    enum Kind: String, Sendable { case bookmark, text, image }
    let id: Int64
    let segmentPath: String
    let frameIndex: Int
    let time: TimeInterval
    let region: CGRect
    let kind: Kind
    var text: String?
    let app: String?
    let window: String?
    let url: String?
  }

  @discardableResult
  func addBookmark(segmentPath: String, time: TimeInterval, region: CGRect, kind: Bookmark.Kind) -> Int64? {
    queue.sync {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return nil }
      run("INSERT INTO bookmarks(segment_id, time, x, y, w, h, kind, created) VALUES (?,?,?,?,?,?,?,?)",
          [segID, time, Double(region.minX), Double(region.minY), Double(region.width), Double(region.height),
           kind.rawValue, Date().timeIntervalSince1970])
      return sqlite3_last_insert_rowid(db)
    }
  }

  func setBookmarkText(id: Int64, text: String) {
    queue.sync { run("UPDATE bookmarks SET text=? WHERE id=?", [text, id]) }
  }

  func deleteBookmark(id: Int64) {
    queue.sync { run("DELETE FROM bookmarks WHERE id=?", [id]) }
  }

  /// Bookmarks in a time range (or all), newest first.
  func bookmarks(from: TimeInterval = 0, to: TimeInterval = .greatestFiniteMagnitude, limit: Int = 5000) -> [Bookmark] {
    queue.sync {
      query("""
        SELECT b.id, s.path, coalesce(f.frame_index, 0), b.time, b.x, b.y, b.w, b.h, b.kind, b.text, c.app, c.window, c.url
        FROM bookmarks b JOIN segments s ON s.id = b.segment_id
        LEFT JOIN frames f ON f.segment_id = b.segment_id AND f.time = b.time
        LEFT JOIN contexts c ON c.id = f.context_id
        WHERE b.time BETWEEN ? AND ? ORDER BY b.time DESC LIMIT ?
        """, [from, to, limit]) {
        Bookmark(id: int64($0, 0), segmentPath: string($0, 1) ?? "", frameIndex: Int(int64($0, 2)), time: double($0, 3),
                 region: CGRect(x: double($0, 4), y: double($0, 5), width: double($0, 6), height: double($0, 7)),
                 kind: Bookmark.Kind(rawValue: string($0, 8) ?? "") ?? .bookmark, text: string($0, 9),
                 app: string($0, 10), window: string($0, 11), url: string($0, 12))
      }
    }
  }

  /// Turns user input into an FTS5 query: every word must appear, each as a prefix match.
  static func ftsQuery(_ raw: String) -> String? {
    let words = searchTerms(raw)
    guard !words.isEmpty else { return nil }
    return words.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"*" }.joined(separator: " ")
  }

  static func searchTerms(_ raw: String) -> [String] {
    raw.lowercased()
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
  }

  // MARK: Migration from per-frame text (texts/boxes) to line spans

  var needsSpanMigration: Bool {
    queue.sync { queryOne("SELECT 1 FROM sqlite_master WHERE name='boxes'", []) { _ in true } ?? false }
  }

  /// Rebuilds line spans from the old per-frame `texts`/`boxes` tables, one segment at a time so
  /// live indexing keeps going, then drops the old tables and compacts the file.
  func migrateToSpans(progress: ((Int, Int) -> Void)? = nil) {
    guard needsSpanMigration else { return }
    let segments = queue.sync { query("SELECT id FROM segments ORDER BY start", []) { int64($0, 0) } }
    for (i, segID) in segments.enumerated() {
      queue.sync {
        let frames = query("""
          SELECT time, text_id FROM frames WHERE segment_id=? AND text_id IS NOT NULL ORDER BY time
          """, [segID]) { (double($0, 0), int64($0, 1)) }
        guard !frames.isEmpty else { return }
        exec("BEGIN")
        var cache: [Int64: [TextBox]] = [:]
        for (t, textID) in frames {
          let boxes = cache[textID] ?? query("SELECT text, x, y, w, h FROM boxes WHERE text_id=?", [textID]) {
            TextBox(text: string($0, 0) ?? "", rect: CGRect(x: double($0, 1), y: double($0, 2), width: double($0, 3), height: double($0, 4)))
          }
          if cache.count > 64 { cache.removeAll() }
          cache[textID] = boxes
          addLines(segmentID: segID, time: t, boxes: boxes)
          pruneOpenSpans(keeping: segID, now: t)
        }
        flushSpans(segmentID: segID)
        openSpans[segID] = nil
        exec("COMMIT")
      }
      progress?(i + 1, segments.count)
    }
    queue.sync {
      exec("BEGIN")
      exec("UPDATE frames SET text_id = NULL")
      exec("DROP TRIGGER IF EXISTS texts_ai")
      exec("DROP TRIGGER IF EXISTS texts_ad")
      exec("DROP TABLE IF EXISTS texts_fts")
      exec("DROP TABLE IF EXISTS boxes")
      exec("DROP INDEX IF EXISTS frames_text")
      // `frames.text_id` still references `texts`; keep it as an empty table so that stays valid.
      exec("DELETE FROM texts")
      exec("COMMIT")
      exec("VACUUM")
      statements.values.forEach { sqlite3_finalize($0) }
      statements.removeAll()
    }
  }

  // MARK: Helpers (call on queue)

  private func segmentID(path: String, start: TimeInterval) -> Int64? {
    run("INSERT OR IGNORE INTO segments(path, start) VALUES (?,?)", [path, start])
    return queryOne("SELECT id FROM segments WHERE path=?", [path]) { int64($0, 0) }
  }

  @discardableResult
  private func exec(_ sql: String) -> Bool {
    var err: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
      NSLog("Opticon SQL error: \(err.map { String(cString: $0) } ?? "?") in \(sql.prefix(80))")
      sqlite3_free(err)
      return false
    }
    return true
  }

  /// Prepared statements are cached by SQL text; every query here uses fixed SQL.
  private var statements: [String: OpaquePointer] = [:]

  private func prepare(_ sql: String, _ args: [Any?]) -> OpaquePointer? {
    let stmt: OpaquePointer
    if let cached = statements[sql] {
      stmt = cached
    } else {
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
        NSLog("Opticon SQL prepare error: \(String(cString: sqlite3_errmsg(db))) in \(sql.prefix(80))")
        return nil
      }
      statements[sql] = s
      stmt = s
    }
    for (i, a) in args.enumerated() {
      let idx = Int32(i + 1)
      switch a {
      case nil: sqlite3_bind_null(stmt, idx)
      case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
      case let v as Int64: sqlite3_bind_int64(stmt, idx, v)
      case let v as Double: sqlite3_bind_double(stmt, idx, v)
      case let v as String: sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
      case let v as Int64?: if let v { sqlite3_bind_int64(stmt, idx, v) } else { sqlite3_bind_null(stmt, idx) }
      case let v as String?: if let v { sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT) } else { sqlite3_bind_null(stmt, idx) }
      default: sqlite3_bind_null(stmt, idx)
      }
    }
    return stmt
  }

  private func finish(_ stmt: OpaquePointer) {
    sqlite3_reset(stmt)
    sqlite3_clear_bindings(stmt)
  }

  private func run(_ sql: String, _ args: [Any?]) {
    guard let stmt = prepare(sql, args) else { return }
    defer { finish(stmt) }
    if sqlite3_step(stmt) != SQLITE_DONE {
      NSLog("Opticon SQL step error: \(String(cString: sqlite3_errmsg(db))) in \(sql.prefix(80))")
    }
  }

  private func query<T>(_ sql: String, _ args: [Any?], _ row: (OpaquePointer) -> T) -> [T] {
    guard let stmt = prepare(sql, args) else { return [] }
    defer { finish(stmt) }
    var out: [T] = []
    while sqlite3_step(stmt) == SQLITE_ROW { out.append(row(stmt)) }
    return out
  }

  private func queryOne<T>(_ sql: String, _ args: [Any?], _ row: (OpaquePointer) -> T) -> T? {
    query(sql, args, row).first
  }

  private func int64(_ s: OpaquePointer, _ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
  private func double(_ s: OpaquePointer, _ i: Int32) -> Double { sqlite3_column_double(s, i) }
  private func string(_ s: OpaquePointer, _ i: Int32) -> String? {
    sqlite3_column_text(s, i).map { String(cString: $0) }
  }

  private static func hash(_ s: String) -> String {
    // FNV-1a 64 + length is plenty to dedupe identical text.
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 16) + "-" + String(s.utf8.count)
  }
}
