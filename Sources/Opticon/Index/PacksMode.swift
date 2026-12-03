import Foundation
import os
import SQLite3

/// `TextDatabase` once the old tables are done with (`StoreMode.packs`): a recording's frames and
/// text are in the file of open recordings (`RecentStore.swift`) until it's sealed, then its frames
/// are in the index's `frames` and its text in a pack (`PackStore.swift`).
///
/// - **Frames.** Each connection has a view, `temp.frames`, of the index's table and the open
///   recordings' together, under the table's own name: everything that reads `frames` goes on
///   reading it. What writes says which of the two it means.
/// - **The move.** A file is in this mode once it says so (`store_state`: mode = packs), which is
///   when its old tables are dropped; an index that still has them is in `.shadow` until every
///   settled recording is sealed, then moves over (`moveToPacksIfReady`), from the indexer's
///   idle loop. There's no way back.
extension TextDatabase {
  // MARK: The file's state

  func tableExists(_ name: String) -> Bool {
    queryOne("SELECT 1 FROM main.sqlite_master WHERE type='table' AND name=?", [name]) { _ in true } == true
  }

  /// Whether the file says its text is in packs (its old tables are gone, or to be swept away).
  func fileIsPacks() -> Bool {
    tableExists("store_state") && queryOne("SELECT value FROM store_state WHERE key='mode'", [], { string($0, 0) }) == "packs"
  }

  /// Whether the index in a storage folder keeps its text in packs (asked of the file, on a
  /// connection of its own; the answer is kept a few seconds: what describes the index to agents
  /// asks often).
  static func textIsInPacks(at storage: URL) -> Bool {
    let path = storage.appendingPathComponent("opticon.sqlite").path
    return packsAnswers.withLock { answers in
      if let kept = answers[path], Date().timeIntervalSince(kept.at) < 5 { return kept.packs }
      var handle: OpaquePointer?
      var packs = false
      if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
        var s: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT value FROM store_state WHERE key='mode'", -1, &s, nil) == SQLITE_OK, sqlite3_step(s) == SQLITE_ROW {
          packs = sqlite3_column_text(s, 0).map { String(cString: $0) } == "packs"
        }
        sqlite3_finalize(s)
      }
      sqlite3_close_v2(handle)
      answers[path] = (Date(), packs)
      return packs
    }
  }

  private static let packsAnswers = OSAllocatedUnfairLock<[String: (at: Date, packs: Bool)]>(initialState: [:])

  /// On a connection in `.packs`: the view of every frame, sealed or not. On the queue.
  func usePacksViews() {
    // (Statements made before this meant the table by `frames`.)
    statements.values.forEach { sqlite3_finalize($0) }
    statements.removeAll()
    exec("DROP VIEW IF EXISTS temp.frames")
    exec(Self.framesView(withRecent: hasRecent))
  }

  /// `temp.frames`: the index's frames and, `withRecent`, the open recordings' (attached as `recent`).
  static func framesView(withRecent: Bool) -> String {
    let columns = "id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id"
    // (A recording that's just been sealed is in both for a moment, and after a crash at that
    // moment until the next launch: it's the index's that count.)
    return withRecent
      ? """
        CREATE TEMP VIEW frames AS SELECT \(columns) FROM main.frames
        UNION ALL SELECT \(columns) FROM recent.frames r
        WHERE NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1)
        """
      : "CREATE TEMP VIEW frames AS SELECT \(columns) FROM main.frames"
  }

  /// For a plain connection to an index (the MCP server's `sql` tool, `Opticon --sql`): if the
  /// index's text is in packs, the open recordings are attached and `frames` made the view of
  /// every frame, so that SQL written for the table finds them all. (Before the connection is
  /// made query-only.)
  static func prepare(connection handle: OpaquePointer?, toIndexAt path: String) {
    func scalar(_ sql: String) -> String? {
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(handle, sql, -1, &s, nil) == SQLITE_OK else { return nil }
      defer { sqlite3_finalize(s) }
      return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_text(s, 0).map { String(cString: $0) } : nil
    }
    guard scalar("SELECT 1 FROM main.sqlite_master WHERE type='table' AND name='store_state'") != nil,
      scalar("SELECT value FROM store_state WHERE key='mode'") == "packs"
    else { return }
    let recent = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("opticon-recent.sqlite").path
    var attached = false
    if FileManager.default.fileExists(atPath: recent) {
      var s: OpaquePointer?
      if sqlite3_prepare_v2(handle, "ATTACH DATABASE ?1 AS recent", -1, &s, nil) == SQLITE_OK {
        sqlite3_bind_text(s, 1, recent, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        attached = sqlite3_step(s) == SQLITE_DONE
      }
      sqlite3_finalize(s)
      if attached, scalar("SELECT count(*) FROM recent.sqlite_master") == nil {
        sqlite3_exec(handle, "DETACH DATABASE recent", nil, nil, nil)
        attached = false
      }
    }
    sqlite3_exec(handle, framesView(withRecent: attached), nil, nil, nil)
  }

  /// A reader's connection takes up `.packs` (its file says so, or its writer has just moved it). On the queue.
  func becomePacks() {
    if !hasRecent { hasRecent = attachRecent() }
    packSearch = nil
    storeMode = .packs
    usePacksViews()
  }

  // MARK: Frame numbers

  /// The next frame id. Ids are taken from the index's sequence a few thousand at a time, so that
  /// it's always above every id in use (a version from before this, opening the file, goes by it)
  /// and isn't written for every frame.
  func allocateFrameID() -> Int64? {
    if nextFrameID == 0 || nextFrameID > reservedFrameIDs {
      guard let top = queryOne("""
        UPDATE main.frame_id_sequence
        SET value = max(value, coalesce((SELECT max(id) FROM main.frames), 0), coalesce((SELECT max(id) FROM recent.frames), 0)) + 4096
        WHERE slot=1 RETURNING value
        """, [], { int64($0, 0) })
      else { return nil }
      reservedFrameIDs = top
      nextFrameID = top - 4095
    }
    defer { nextFrameID += 1 }
    return nextFrameID
  }

  // MARK: Writing (on the queue)

  func packsInsertFrame(segmentID segID: Int64, index: Int, time: TimeInterval, contextID: Int64?, input: String?, window: CGRect?,
                        displayID: Int64?) -> Int64? {
    if let there = queryOne("SELECT id FROM recent.frames WHERE segment_id=? AND frame_index=?", [segID, index], { int64($0, 0) }) { return there }
    guard let id = allocateFrameID() else { return nil }
    recentInsertFrame(id: id, segmentID: segID, index: index, time: time, contextID: contextID, input: input, window: window, displayID: displayID)
    return queryOne("SELECT id FROM recent.frames WHERE segment_id=? AND frame_index=?", [segID, index]) { int64($0, 0) }
  }

  func packsSetContext(frameIDs: [Int64], contextID: Int64) {
    exec("BEGIN")
    for id in frameIDs { run("UPDATE main.frames SET context_id=? WHERE id=?", [contextID, id]) }
    recentSetContext(frameIDs: frameIDs, contextID: contextID)
    exec("COMMIT")
  }

  func packsAddSegment(segmentID segID: Int64, times: [TimeInterval]) {
    exec("BEGIN")
    for (i, t) in times.enumerated() {
      guard let id = allocateFrameID() else { break }
      recentInsertFrame(id: id, segmentID: segID, index: i, time: t, contextID: nil, input: nil, window: nil, displayID: nil)
    }
    exec("COMMIT")
  }

  /// A finished recording made elsewhere, whole: into the file of open recordings, and sealed at once if every frame of it was read.
  func packsImportSegment(segmentID segID: Int64, frames: [ImportedFrame], contexts: [Int64?], settled: Bool) -> Bool {
    exec("BEGIN")
    var ids: [Int64] = []
    for (i, f) in frames.enumerated() {
      guard let id = allocateFrameID() else { break }
      ids.append(id)
      recentInsertFrame(id: id, segmentID: segID, index: i, time: f.time, contextID: contexts[i], input: nil, window: nil, displayID: nil)
      if let boxes = f.boxes { recentSetText(frameID: id, boxes: boxes, fast: false) }
    }
    guard ids.count == frames.count else {
      exec("ROLLBACK")
      recentKeys[segID] = nil
      return false
    }
    if settled { run("UPDATE segments SET compacted=1 WHERE id=?", [segID]) }
    exec("COMMIT")
    if settled, !frames.contains(where: { $0.boxes == nil }) { sealFromRecent(segID) }
    return true
  }

  func packsRequeueFastSegment(excluding active: [String]) -> Bool {
    guard let segID = queryOne("""
      SELECT f.segment_id FROM recent.frames f JOIN main.segments s ON s.id = f.segment_id
      WHERE f.ocr_state = 3 AND \(Self.notAmong(active)) ORDER BY f.time DESC LIMIT 1
      """, active, { int64($0, 0) })
    else { return false }
    exec("BEGIN")
    recentRequeueFast(segmentID: segID)
    exec("COMMIT")
    return true
  }

  func packsSetText(frameID: Int64, boxes: [TextBox], fast: Bool) {
    exec("BEGIN")
    recentSetText(frameID: frameID, boxes: boxes, fast: fast)
    exec("COMMIT")
  }

  /// A full read of one frame, in place of whatever it had. False if the frame is gone, was read in full already, or is sealed.
  func packsSetFullText(segmentPath: String, frameIndex: Int, boxes: [TextBox]) -> Bool {
    guard let (id, state) = queryOne("""
      SELECT f.id, f.ocr_state FROM recent.frames f JOIN main.segments s ON s.id = f.segment_id
      WHERE s.path = ? AND f.frame_index = ? AND s.sealed <> 1
      """, [segmentPath, frameIndex], { (int64($0, 0), int64($0, 1)) }),
      state != Int64(OCRState.done.rawValue)
    else { return false }
    packsSetText(frameID: id, boxes: boxes, fast: false)
    return true
  }

  /// What the index's own tables hold of a sealed recording's frames and what's tied to them, after frames from `from` to `to` go.
  private func deleteSealedFrames(_ segID: Int64, from: TimeInterval, to: TimeInterval) {
    run("DELETE FROM main.frames WHERE segment_id=? AND time BETWEEN ? AND ?", [segID, from, to])
    renumberSealedFrames(segID)
  }

  private func renumberSealedFrames(_ segID: Int64) {
    let ids = query("SELECT id FROM main.frames WHERE segment_id=? ORDER BY frame_index", [segID]) { int64($0, 0) }
    // (Ascending: each new index is at most its old one, so UNIQUE never collides.)
    for (i, id) in ids.enumerated() { run("UPDATE main.frames SET frame_index=? WHERE id=? AND frame_index<>?", [i, id, i]) }
  }

  /// Puts an edited pack in a sealed recording's place, within the caller's transaction (nothing left of it: it's no longer sealed).
  private func replacePack(_ segID: Int64, times: [TimeInterval], sealed: PackStore.Sealed?) {
    guard let packs else { return }
    try? packs.delete(segment: segID, inTransaction: true)
    if let sealed, !times.isEmpty {
      try? packs.add(segment: segID, frames: times.count, sealed, inTransaction: true)
    } else {
      run("UPDATE segments SET sealed=0 WHERE id=?", [segID])
    }
  }

  func packsDeleteFrames(segmentID segID: Int64, from: TimeInterval, to: TimeInterval) {
    let ctxs = contextIDs(segmentID: segID, from: from, to: to)
    exec("BEGIN")
    if isSealed(segID) {
      let times = query("SELECT time FROM main.frames WHERE segment_id=? ORDER BY frame_index", [segID]) { double($0, 0) }
      let removed = times.indices.filter { times[$0] >= from && times[$0] <= to }
      if let first = removed.first, let last = removed.last, let raw = packs?.pack(segID) {
        let edited = PackStore.removing(first..<(last + 1), collapsed: false, times: times, pack: raw)
        replacePack(segID, times: edited.times, sealed: edited.sealed)
      }
      deleteSealedFrames(segID, from: from, to: to)
    } else {
      recentDeleteFrames(segmentID: segID, from: from, to: to)
    }
    run("DELETE FROM bookmarks WHERE segment_id=? AND time BETWEEN ? AND ?", [segID, from, to])
    run("DELETE FROM idle_periods WHERE segment_id=? AND end >= ? AND start <= ?", [segID, from, to])
    cleanupOrphanContexts(ctxs)
    exec("COMMIT")
  }

  func packsDeleteSegment(_ segID: Int64) {
    exec("BEGIN")
    let ctxs = contextIDs(segmentID: segID)
    if isSealed(segID) { try? packs?.delete(segment: segID, inTransaction: true) }
    run("DELETE FROM main.frames WHERE segment_id=?", [segID])
    recentClear(segmentID: segID)
    run("DELETE FROM segments WHERE id=?", [segID])  // bookmarks and idle periods cascade
    cleanupOrphanContexts(ctxs)
    exec("COMMIT")
  }

  func packsCollapseIdle(segmentID segID: Int64, stretches: [(first: TimeInterval, last: TimeInterval)]) {
    let sealed = isSealed(segID)
    // An open recording with every frame read is settled now: it's sealed here, the stretches collapsed
    // in what it's sealed as (from its frames as they are before any go).
    let settled = !sealed && queryOne("SELECT 1 FROM recent.frames WHERE segment_id=? AND ocr_state IN (0, 3) LIMIT 1", [segID], { _ in true }) == nil
    let toSeal = settled ? recentSealed(segID, collapsing: stretches) : nil
    var ctxs = Set<Int64>()
    exec("BEGIN")
    var times = sealed ? query("SELECT time FROM main.frames WHERE segment_id=? ORDER BY frame_index", [segID]) { double($0, 0) } : []
    var raw = sealed ? packs?.pack(segID) : nil
    var edited: PackStore.Sealed?
    for s in stretches {
      let lo = s.first + 0.0005, hi = s.last - 0.0005
      ctxs.formUnion(contextIDs(segmentID: segID, from: lo, to: hi))
      if sealed, let pack = raw {
        let inside = times.indices.filter { times[$0] > lo && times[$0] < hi }
        if let first = inside.first, let last = inside.last {
          let next = PackStore.removing(first..<(last + 1), collapsed: true, times: times, pack: pack)
          times = next.times
          edited = next.sealed
          raw = next.sealed.bytes
        }
        run("DELETE FROM main.frames WHERE segment_id=? AND time > ? AND time < ?", [segID, lo, hi])
      }
      run("UPDATE bookmarks SET time=? WHERE segment_id=? AND time > ? AND time < ?", [s.first, segID, lo, hi])
      // Safe to repeat (crash recovery re-applies interrupted edits).
      run("""
        INSERT INTO idle_periods(segment_id, start, end) SELECT ?, ?, ?
        WHERE NOT EXISTS (SELECT 1 FROM idle_periods WHERE segment_id=? AND start=? AND end=?)
        """, [segID, s.first, s.last, segID, s.first, s.last])
    }
    if sealed {
      renumberSealedFrames(segID)
      if let edited { replacePack(segID, times: times, sealed: edited) }
    } else {
      recentCollapse(segmentID: segID, stretches: stretches)
    }
    run("UPDATE segments SET compacted=1 WHERE id=?", [segID])
    cleanupOrphanContexts(ctxs)
    var sealedNow = false
    if let toSeal, let packs, toSeal.times.count <= PackStore.mostFrames, !toSeal.times.isEmpty {
      moveFramesToIndex(segID)
      if (try? packs.add(segment: segID, frames: toSeal.times.count, toSeal.sealed, inTransaction: true)) != nil {
        run("UPDATE segments SET sealed=1 WHERE id=?", [segID])
        sealedNow = true
      }
    }
    exec("COMMIT")
    if sealedNow { clearSealedFromRecent(segID) }
  }

  /// The contexts among these that no frame shows anymore go.
  func cleanupOrphanContexts(_ contexts: Set<Int64>) {
    for id in contexts {
      run("DELETE FROM contexts WHERE id=? AND NOT EXISTS (SELECT 1 FROM frames WHERE context_id = ?)", [id, id])
    }
  }

  // MARK: Sealing

  /// A recording's frames go from the file of open recordings into the index's table (in the caller's transaction).
  private func moveFramesToIndex(_ segID: Int64) {
    run("""
      INSERT OR REPLACE INTO main.frames(id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id)
      SELECT id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id
      FROM recent.frames WHERE segment_id=? ORDER BY frame_index
      """, [segID])
  }

  /// A sealed recording goes from the file of open recordings: a transaction of its own, after the
  /// one that sealed it (if that's cut short between the two, it's still there, not looked at, and
  /// goes the next time the file is opened).
  private func clearSealedFromRecent(_ segID: Int64) {
    exec("BEGIN")
    recentClear(segmentID: segID)
    exec("COMMIT")
  }

  /// Seals a recording from the file of open recordings: its pack, its frames into the index's table. On the queue.
  func sealFromRecent(_ segID: Int64) {
    guard let packs else { return }
    guard let built = recentSealed(segID), built.times.count <= PackStore.mostFrames else {
      run("UPDATE segments SET sealed=-1 WHERE id=?", [segID])
      return
    }
    exec("BEGIN")
    moveFramesToIndex(segID)
    do {
      try packs.add(segment: segID, frames: built.times.count, built.sealed, inTransaction: true)
      run("UPDATE segments SET sealed=1 WHERE id=?", [segID])
      exec("COMMIT")
    } catch {
      exec("ROLLBACK")
      run("UPDATE segments SET sealed=-1 WHERE id=?", [segID])
      NSLog("Opticon: could not seal a recording: \(error)")
      return
    }
    clearSealedFromRecent(segID)
  }

  /// `sealNext` in `.packs`. On the queue.
  func packsSealNext(excluding active: [String]) -> Bool {
    guard packs != nil, let segID = queryOne("""
      SELECT s.id FROM segments s
      WHERE s.sealed = 0 AND s.compacted = 1 AND \(Self.notAmong(active))
        AND EXISTS (SELECT 1 FROM recent.frames f WHERE f.segment_id = s.id)
        AND NOT EXISTS (SELECT 1 FROM recent.frames f WHERE f.segment_id = s.id AND f.ocr_state IN (0, 3))
      ORDER BY s.start DESC LIMIT 1
      """, active, { int64($0, 0) })
    else { return false }
    if !retriedFailures.contains(segID),
      queryOne("SELECT 1 FROM recent.frames WHERE segment_id=? AND ocr_state=2 LIMIT 1", [segID], { _ in true }) == true {
      retriedFailures.insert(segID)
      recentRetryFailed(segmentID: segID)
      return true
    }
    sealFromRecent(segID)
    return true
  }

  // MARK: Reading (on the queue: a reader's, or the writer's)

  /// An open recording's lines and sightings, worked out from its frames as they are now (kept until a frame of it changes).
  func recentLinesNow(_ segID: Int64) -> RecentLines? {
    guard hasRecent,
      let (count, stamp) = queryOne("SELECT count(*), coalesce(max(stamp), 0) FROM recent.frames WHERE segment_id=?", [segID], { (Int(int64($0, 0)), int64($0, 1)) }),
      count > 0
    else {
      recentLines[segID] = nil
      return nil
    }
    if let kept = recentLines[segID], kept.stamp == stamp, kept.ids.count == count { return kept }
    guard let r = recentRecording(segID) else { return nil }
    var lines: [String] = [], sightings: [PackStore.Sighting] = [], rects: [CGRect] = []
    let placed = PackStore.placedSightings(times: r.times, frames: r.boxes.map { $0?.map { (text: $0.text, rect: $0.rect) } }, links: r.links, fast: r.fast)
    for (n, line) in placed.enumerated() {
      lines.append(line.text)
      for var s in line.sightings {
        s.line = n
        sightings.append(s)
      }
      rects += line.rects
    }
    let made = RecentLines(stamp: r.stamp, ids: r.ids, times: r.times, lines: lines, sightings: sightings, rects: rects)
    recentLines[segID] = made
    return made
  }

  /// The recordings in the file of open recordings.
  func openRecordings() -> [Int64] {
    guard hasRecent else { return [] }
    return query("""
      SELECT DISTINCT r.segment_id FROM recent.frames r
      WHERE NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1)
      """, []) { int64($0, 0) }
  }

  /// The frames of an open recording where the words are on screen, looked for as `PackStore.Plan` says.
  private static func bits(in r: RecentLines, _ plan: PackStore.Plan) -> PackStore.Bits? {
    var all: PackStore.Bits?
    func narrow(to has: (String) -> Bool) {
      var b = PackStore.Bits(frames: r.times.count)
      var matching = [Bool](repeating: false, count: r.lines.count)
      for (n, line) in r.lines.enumerated() where has(line) { matching[n] = true }
      for s in r.sightings where matching[s.line] { b.add(s.f0, s.n) }
      if var both = all {
        both.and(b)
        all = both
      } else {
        all = b
      }
    }
    for word in plan.words {
      let wanted = [Array(PackStore.folded(word).utf8)]
      narrow { wordStarts(in: $0, of: wanted)[0] }
      if all?.isEmpty == true { return nil }
    }
    if let g = plan.gathered { narrow { PackStore.isGathered($0, g) } }
    return all.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// `textIntervals` in `.packs`: sealed recordings by the index of their packs, open ones by reading them.
  func packsTextIntervals(_ allTerms: [String], since: Int64?, cancelled: () -> Bool) -> [MatchInterval] {
    var seen = Set<String>()
    let unique = allTerms.filter { seen.insert($0).inserted }
    guard !unique.isEmpty else { return [] }
    var out: [MatchInterval] = []
    if let search = currentPackSearch() {
      for (seg, b) in search.bits(terms: unique) where since.map({ seg >= $0 }) ?? true {
        guard let t = search.times(of: seg) else { continue }
        for run in PackStore.runs(b, frames: t.count) { out.append(MatchInterval(start: t[run.first], end: t[run.last], segmentID: seg, lineIDs: [])) }
      }
    }
    if cancelled() { return [] }
    let plan = PackStore.plan(unique, small: MatchWords.small)
    for seg in openRecordings() where since.map({ seg >= $0 }) ?? true {
      guard let r = recentLinesNow(seg), let b = Self.bits(in: r, plan) else { continue }
      for run in PackStore.runs(b, frames: r.times.count) { out.append(MatchInterval(start: r.times[run.first], end: r.times[run.last], segmentID: seg, lineIDs: [])) }
    }
    return out.sorted { $0.start < $1.start }
  }

  /// The sealed recordings, to read with this connection: the writer's own store, or one made for a reader.
  var packReader: PackStore.Store? {
    if let packs { return packs }
    if readStore == nil { readStore = try? PackStore.Store(adopting: db, path: url.path, create: false) }
    return readStore
  }

  /// A sealed recording to read parts of (the last few are kept, until what's sealed changes). Nil
  /// if it isn't sealed, or has no text.
  func cachedRecording(_ segID: Int64) -> PackStore.Recording? {
    let generation = queryOne("SELECT generation FROM numbering", [], { int64($0, 0) }) ?? -1
    if generation != packCacheGeneration {
      packCache.removeAll()
      recordingCache.removeAll()
      packCacheGeneration = generation
    }
    if let i = recordingCache.firstIndex(where: { $0.segment == segID }) {
      let kept = recordingCache.remove(at: i)
      recordingCache.append(kept)
      return kept.recording
    }
    guard let store = packReader, let recording = PackStore.Recording(segID, in: store) else { return nil }
    recordingCache.append((segID, recording))
    if recordingCache.count > 8 { recordingCache.removeFirst() }
    return recording
  }

  /// A sealed recording unpacked, put together from its parts (the last few are kept, until what's sealed changes).
  func cachedPack(_ segID: Int64) -> [UInt8]? {
    let generation = queryOne("SELECT generation FROM numbering", [], { int64($0, 0) }) ?? -1
    if generation != packCacheGeneration {
      packCache.removeAll()
      recordingCache.removeAll()
      packCacheGeneration = generation
    }
    if let i = packCache.firstIndex(where: { $0.segment == segID }) {
      let kept = packCache.remove(at: i)
      packCache.append(kept)
      return kept.raw
    }
    guard let raw = packReader?.pack(segID) else { return nil }
    packCache.append((segID, raw))
    if packCache.count > 4 { packCache.removeFirst() }
    return raw
  }

  /// `boxesLocked` in `.packs`: what's on screen at a frame of a recording, by its time.
  func packsBoxes(segmentID segID: Int64, time t: Double) -> [TextBox] { packsPlacedBoxes(segmentID: segID, time: t).map(\.box) }

  /// The same, each with the frame it's been on screen since.
  func packsPlacedBoxes(segmentID segID: Int64, time t: Double) -> [(box: TextBox, since: Int)] {
    if isSealed(segID) {
      guard let index = queryOne("SELECT frame_index FROM main.frames WHERE segment_id=? AND time BETWEEN ? AND ? ORDER BY abs(time - ?) LIMIT 1",
                                 [segID, t - 0.001, t + 0.001, t], { Int(int64($0, 0)) }),
        let store = packReader, let recording = cachedRecording(segID)
      else { return [] }
      return recording.placedBoxes(at: index, in: store).map { (TextBox(text: $0.box.text, rect: $0.box.rect), $0.since) }
    }
    guard let r = recentLinesNow(segID), let frame = r.times.firstIndex(where: { abs($0 - t) <= 0.001 }) else { return [] }
    return r.sightings.indices.filter { frame >= r.sightings[$0].f0 && frame < r.sightings[$0].f0 + r.sightings[$0].n }.map {
      (TextBox(text: r.lines[r.sightings[$0].line], rect: r.rects[$0]), r.sightings[$0].f0)
    }
  }

  /// The lines among what's on screen that have one of the words (a result's preview is made of
  /// them), in the order they first appeared in the recording. (The tables kept a stretch's lines
  /// as they came to it; put the latest to appear first, fewer previews came out the same line.)
  static func linesMatching(_ terms: [String], among boxes: [(box: TextBox, since: Int)], limit: Int = 8) -> [String] {
    let wanted = terms.map { Array(PackStore.folded($0).utf8) }
    var out: [String] = []
    for b in boxes where out.count < limit {
      if wordStarts(in: b.box.text, of: wanted).contains(true), !out.contains(b.box.text) { out.append(b.box.text) }
    }
    return out
  }

  /// How many sightings there are in all (as `line_spans` rows were counted).
  func packsSpanCount() -> Int {
    var n = queryOne("SELECT coalesce(sum(sightings), 0) FROM seg_lines", [], { Int(int64($0, 0)) }) ?? 0
    for seg in openRecordings() { n += recentLinesNow(seg)?.sightings.count ?? 0 }
    return n
  }

  /// How many different lines of text there are in all: every recording's text is read.
  func packsLineCount() -> Int {
    var lines = Set<[UInt8]>()
    for (first, count) in query("SELECT first, lines FROM seg_lines", [], { (int64($0, 0), Int(int64($0, 1))) }) {
      lines.formUnion(packReader?.text(from: first, lines: count) ?? [])
    }
    for seg in openRecordings() { lines.formUnion((recentLinesNow(seg)?.lines ?? []).map { Array($0.utf8) }) }
    return lines.count
  }

  /// `indexWeightByDay` in `.packs`: frames, and as many again as a sealed recording has
  /// sightings or an open one's frames have lines (about), by local day.
  func packsIndexWeightByDay(since: TimeInterval) -> [String: Int] {
    var out: [String: Int] = [:]
    for (day, n) in query("""
      SELECT date(time, 'unixepoch', 'localtime'), count(*) FROM frames WHERE time >= ? GROUP BY 1
      UNION ALL
      SELECT date(s.start, 'unixepoch', 'localtime'), sum(p.sightings) FROM seg_lines p JOIN segments s ON s.id = p.segment_id WHERE s.start >= ? GROUP BY 1
      """, [since, since], { (string($0, 0) ?? "", Int(int64($0, 1))) }) {
      out[day, default: 0] += n
    }
    if hasRecent {
      for (day, n) in query("""
        SELECT date(f.time, 'unixepoch', 'localtime'), sum(t.raw) / 40 FROM recent.frame_text t JOIN recent.frames f ON f.id = t.frame_id
        WHERE f.time >= ? GROUP BY 1
        """, [since], { (string($0, 0) ?? "", Int(int64($0, 1))) }) {
        out[day, default: 0] += n
      }
    }
    return out
  }

  // MARK: The move

  /// The most recordings that aren't sealed that the move to `.packs` takes into the file of open recordings.
  static let mostToAdopt = 500

  /// Whether a recording is settled and not sealed yet: what stands between `.shadow` and
  /// `.packs`. (The first found is enough: on a library that's all still to seal, they aren't counted.)
  private func hasSettledUnsealed() -> Bool {
    queryOne("""
      SELECT 1 FROM segments s
      WHERE s.sealed = 0 AND s.compacted = 1
        AND EXISTS (SELECT 1 FROM main.frames f WHERE f.segment_id = s.id)
        AND NOT EXISTS (SELECT 1 FROM main.frames f WHERE f.segment_id = s.id AND f.ocr_state IN (0, 2, 3))
      LIMIT 1
      """, [], { _ in true }) == true
  }

  /// A recording that isn't sealed, as the old tables have it, goes into the file of open
  /// recordings: its frames, and what each read one shows by its spans. (In its own transaction.)
  private func adoptFromTables(_ segID: Int64) {
    exec("BEGIN")
    if !recentMatchesTables(segID) {
      recentClear(segmentID: segID)
      recentCopyFrames(segmentID: segID)
      for (id, t, state) in query("SELECT id, time, ocr_state FROM main.frames WHERE segment_id=? AND ocr_state IN (1, 3)", [segID], { (int64($0, 0), double($0, 1), int64($0, 2)) }) {
        let boxes = query("""
          SELECT l.text, s.x, s.y, s.w, s.h FROM line_spans s JOIN lines l ON l.id = s.line_id
          WHERE s.segment_id = ? AND s.start <= ? AND s.end >= ? AND s.fast = ?
          """, [segID, t + 0.001, t - 0.001, state == 3 ? 1 : 0]) {
          TextBox(text: string($0, 0) ?? "", rect: CGRect(x: double($0, 1), y: double($0, 2), width: double($0, 3), height: double($0, 4)))
        }
        recentSetText(frameID: id, boxes: boxes, fast: state == 3)
      }
    }
    run("DELETE FROM main.frames WHERE segment_id=?", [segID])
    exec("COMMIT")
  }

  /// Moves the file to `.packs`, if that's what's asked for and every settled recording is sealed,
  /// in the format as it is now (else they go on being sealed in the background, and this is
  /// tried again): the recordings that aren't sealed go into the file of open recordings, and the
  /// old tables are dropped, and the file rebuilt without the room they took. On the queue (the
  /// writer's), which nothing else has meanwhile: for a library of 2.35 million frames, twenty
  /// seconds by itself in a test and about a minute in the app, during which frames captured
  /// wait to be written. True if it's in `.packs` now.
  @discardableResult
  func moveToPacksIfReady() -> Bool {
    if storeMode == .packs {
      reclaimDroppedRoom()
      return true
    }
    guard requestedMode == .packs, storeMode == .shadow, let packs, hasRecent, !hasSettledUnsealed(),
      // (What was sealed in an older version of the format is sealed again from the tables first: `resealNext`.)
      packs.outdated(except: resealTried) == nil
    else { return false }
    // (What isn't sealed goes into the file of open recordings, which is for a few: if there are a
    // great many, something keeps them from settling, and that's to be seen to first.)
    let unsealed = queryOne("SELECT count(*) FROM segments WHERE sealed <> 1 AND EXISTS (SELECT 1 FROM main.frames f WHERE f.segment_id = segments.id)", [], { Int(int64($0, 0)) }) ?? 0
    guard unsealed <= Self.mostToAdopt else {
      if !saidNotReady {
        saidNotReady = true
        NSLog("Opticon: \(unsealed) recordings aren't settled yet; the text store stays as it is until they are")
      }
      return false
    }
    let started = Date()
    // The readers first: from here they look in the packs and the file of open recordings.
    for r in [reader, searchReader].compactMap({ $0 }) { r.onQueue { r.becomePacks() } }
    for seg in query("SELECT id FROM segments WHERE sealed <> 1 AND EXISTS (SELECT 1 FROM main.frames f WHERE f.segment_id = segments.id)", [], { int64($0, 0) }) {
      adoptFromTables(seg)
    }
    statements.values.forEach { sqlite3_finalize($0) }
    statements.removeAll()
    packs.forgetStatements()
    readStore?.forgetStatements()
    openSpans.removeAll()
    openSpansLastTime.removeAll()
    exec("CREATE TABLE IF NOT EXISTS store_state(key TEXT PRIMARY KEY, value)")
    exec("INSERT OR REPLACE INTO store_state(key, value) VALUES ('mode', 'packs')")
    dropTextTables()
    storeMode = .packs
    usePacksViews()
    refreshStatistics()
    NSLog("Opticon: the text store is in packs now (%.1f s)", Date().timeIntervalSince(started))
    return true
  }

  /// The planner's statistics for tables that are new or much changed (after the move, or
  /// recordings sealed again): done now, at idle, they aren't left for the next time the index
  /// is opened, which the app waits for (seconds, then, on a large library). On the queue.
  func refreshStatistics() {
    exec("PRAGMA analysis_limit = 400")
    exec("PRAGMA optimize = 0x10002")
  }

  /// In `.packs`, once a launch (the idle loop asks): if the room the old tables took is still in
  /// the file (it wasn't made again when they were dropped: the app quit meanwhile, or the disk
  /// had no room for the copy), it's made again now. Only for a great deal of room, more than
  /// `roomToReclaim` and a quarter of the file: what's deleted day to day is left to be used
  /// again. On the queue (the writer's).
  func reclaimDroppedRoom() {
    guard storeMode == .packs, !checkedRoom else { return }
    checkedRoom = true
    guard let free = queryOne("PRAGMA freelist_count", [], { int64($0, 0) }),
      let pages = queryOne("PRAGMA page_count", [], { int64($0, 0) }),
      let size = queryOne("PRAGMA page_size", [], { int64($0, 0) }),
      free * size > roomToReclaim, free * 4 > pages
    else { return }
    let started = Date()
    exec("PRAGMA wal_checkpoint(TRUNCATE)")
    let made = rebuildFile()
    exec("PRAGMA wal_checkpoint(TRUNCATE)")
    NSLog(made ? "Opticon: the index was made again without %.1f GB that was unused (%.1f s)" : "Opticon: the index has %.1f GB unused, and couldn't be made again without it (%.1f s)",
          Double(free * size) / 1_073_741_824, Date().timeIntervalSince(started))
  }

  /// The old tables go, and the file is rebuilt without them. (Their pages aren't overwritten one
  /// by one as deleted text's are: there are gigabytes of them, and the rebuilt file has none.)
  func dropTextTables() {
    guard tableExists("line_spans") || tableExists("lines") else { return }
    exec("PRAGMA secure_delete = OFF")
    exec("DROP TRIGGER IF EXISTS lines_ai")
    exec("DROP TRIGGER IF EXISTS lines_ad")
    exec("DROP TABLE IF EXISTS lines_fts")
    exec("DROP TABLE IF EXISTS line_spans")
    exec("DROP TABLE IF EXISTS lines")
    exec("PRAGMA wal_checkpoint(TRUNCATE)")
    exec("VACUUM")
    exec("PRAGMA wal_checkpoint(TRUNCATE)")
    exec("PRAGMA secure_delete = ON")
  }

  /// When a file in `.packs` is opened: what a crash left half done is finished, and anything a
  /// version from before this wrote into the old tables (it makes them again, empty, and records
  /// into them) is taken over. On the queue (the writer's).
  func tidyPacks() {
    // Sealed recordings still in the file of open ones.
    if hasRecent {
      let stale = query("SELECT DISTINCT r.segment_id FROM recent.frames r JOIN main.segments s ON s.id = r.segment_id WHERE s.sealed = 1", []) { int64($0, 0) }
      for seg in stale { clearSealedFromRecent(seg) }
      // Frames of recordings that are gone.
      exec("DELETE FROM recent.frame_text WHERE frame_id IN (SELECT id FROM recent.frames WHERE segment_id NOT IN (SELECT id FROM main.segments))")
      exec("DELETE FROM recent.frames WHERE segment_id NOT IN (SELECT id FROM main.segments)")
    }
    guard tableExists("line_spans"), tableExists("lines") else { return }
    for seg in query("SELECT id FROM segments WHERE sealed <> 1 AND EXISTS (SELECT 1 FROM main.frames f WHERE f.segment_id = segments.id)", [], { int64($0, 0) }) {
      adoptFromTables(seg)
    }
    statements.values.forEach { sqlite3_finalize($0) }
    statements.removeAll()
    packs?.forgetStatements()
    readStore?.forgetStatements()
    dropTextTables()
  }
}
