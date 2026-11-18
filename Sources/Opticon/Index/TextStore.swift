import Foundation
import SQLite3

/// How `TextDatabase` moves the text on screen out of the tables it began with (`lines`,
/// `line_spans`, their indexes) and into packs (`PackStore`): a recording that's finished, read
/// in full and looked through for inactive stretches is **sealed**, its text written once as a
/// compressed pack and a few entries of a full-text index whose answers are the frames
/// themselves. Measured on a library of 2.35 million frames, that's a tenth of the size, and a
/// search of a common word takes tens of milliseconds, not seconds (see `PackStore.swift`).
///
/// It goes in steps, by `StoreMode`:
///
/// - `.packs` (what's asked for unless told otherwise): sealed recordings are read from their
///   packs, and the old tables are done with. A new index is so from the start. One that has the
///   old tables gets there in the background: it's in `.shadow`, as below, until every settled
///   recording is sealed, and then moves over (`moveToPacksIfReady`, from the indexer's idle
///   loop): what isn't sealed goes into the file of open recordings, the tables are dropped,
///   and the file is made again without the room they took (if that's cut short, at a later
///   launch: `reclaimDroppedRoom`). There's no way back.
/// - `.shadow`: the old tables are still what everything reads and writes. Beside them, each
///   settled recording is sealed into a pack made from its spans, a recording at a time in the
///   indexer's idle loop, so a library there already moves over in the background; an edit to a
///   sealed recording (frames deleted, an inactive stretch collapsed) is made to its pack the new
///   way and checked against one made afresh from the spans; and a search is answered a second
///   time from the packs, in the background, and the two answers compared. What agreed and what
///   didn't is counted in `store_counts`, with the particulars of what didn't in `store_checks`
///   (in the database, not the log: a search's words are private), and printed by
///   `Opticon --text-store-status`. Asked for by name, it stays so: nothing is dropped.
/// - `.legacy`: none of this; the tables as they were.
///
/// `defaults write com.eponymous.opticon textStore shadow` (or `legacy`, `packs`) chooses; tests
/// and tools can set OPTICON_TEXT_STORE.
///
/// What's sealed says which version of the format it was sealed in (`PackStore.version`): a
/// recording sealed in an older one is sealed again in the background (`resealNext`), and an
/// index sealed by a newer build than this isn't opened.
extension TextDatabase {
  enum StoreMode: String, Sendable {
    case legacy, shadow, packs

    /// What the defaults (or the environment) ask for.
    static var configured: StoreMode {
      let asked = ProcessInfo.processInfo.environment["OPTICON_TEXT_STORE"] ?? UserDefaults.standard.string(forKey: "textStore")
      return asked.flatMap(StoreMode.init(rawValue:)) ?? .packs
    }
  }

  /// One comparison of the new way against the old: what kind, whether they agreed, and if not, how.
  struct StoreCheck: Sendable {
    enum Kind: String, Sendable {
      /// A recording sealed: its pack read back against the spans it was made from.
      case seal
      /// An edit to a sealed recording: its pack edited, against one made afresh from the spans.
      case edit
      /// A search: the packs' answer against the tables'.
      case search
      /// A recording as capturing wrote it to the file of open recordings, sealed from there:
      /// against its pack made from the spans. They're the same thing.
      case capture
      /// The same comparison, where they aren't the same thing and needn't be. The spans keep
      /// traces of what happened to them: one cut in two (around a frame read late, or where frames
      /// were deleted) keeps the place it was first seen at; one read across a frame that was read
      /// later can go on covering it though it turned out not to show the line; and a frame that
      /// was never read, next to deleted ones, is still taken to show what those said it did. The
      /// file of open recordings has only what each frame showed. Agreed: every line read on a
      /// frame is in the spans at that frame, at about that place.
      case reordered
    }
    var kind: Kind
    var ok: Bool
    var detail: String = ""
  }

  // MARK: Setting up

  /// Makes what the store needs in the file (the writer's connection, on its queue), and settles
  /// which mode it's in: what's asked for, but `.packs` only once the file has moved over (and
  /// always from then on). False if it couldn't.
  func openTextStore() -> Bool {
    let packsFile = fileIsPacks()
    guard requestedMode != .legacy || packsFile else {
      storeMode = .legacy
      return true
    }
    if packsFile, requestedMode != .packs { NSLog("Opticon: this index's text is in packs already; that isn't undone") }
    guard exec("""
      CREATE TABLE IF NOT EXISTS store_counts(kind TEXT PRIMARY KEY, ok INTEGER NOT NULL DEFAULT 0, failed INTEGER NOT NULL DEFAULT 0);
      -- Comparisons that didn't agree (the newest few hundred).
      CREATE TABLE IF NOT EXISTS store_checks(id INTEGER PRIMARY KEY, time REAL NOT NULL, kind TEXT NOT NULL, detail TEXT NOT NULL);
      """),
      // 0: not sealed; 1: sealed (its text is in a pack); -1: couldn't be (left as it is).
      addColumn("segments", "sealed", "INTEGER NOT NULL DEFAULT 0"),
      // (The next recording to seal is found among those that aren't, however many are.)
      exec("CREATE INDEX IF NOT EXISTS segments_unsealed ON segments(start) WHERE sealed = 0")
    else { return false }
    do {
      let store = try PackStore.Store(adopting: db, path: url.path)
      // What's sealed, by the version of the format it was sealed in (`PackStore.version`).
      if let v = store.versions(), let problem = store.unreadable {
        // A newer build's isn't touched. Nor is what's too old to read, once it's all there is.
        guard v.newest <= PackStore.version, !packsFile else {
          NSLog("Opticon: \(problem); the index is left as it is")
          return false
        }
        // Too old to read, and the tables are still what's read: it goes, and is sealed again from them.
        NSLog("Opticon: \(problem); they're sealed again from the tables")
        exec("BEGIN")
        try store.discardAll(inTransaction: true)
        run("UPDATE segments SET sealed = 0 WHERE sealed <> 0", [])
        exec("COMMIT")
      }
      packs = store
      hasRecent = attachRecent()
      if packsFile {
        storeMode = .packs
        tidyPacks()
        usePacksViews()
      } else if requestedMode == .packs, hasRecent, queryOne("SELECT count(*) FROM segments", [], { int64($0, 0) }) == 0 {
        // Nothing recorded yet: nothing to move.
        exec("CREATE TABLE IF NOT EXISTS store_state(key TEXT PRIMARY KEY, value)")
        exec("INSERT OR REPLACE INTO store_state(key, value) VALUES ('mode', 'packs')")
        dropTextTables()
        storeMode = .packs
        usePacksViews()
      } else {
        // (If it's to be in packs, it moves over from the indexer's idle loop, once everything
        // settled is sealed: not here, where the app waits for the index to open.)
        storeMode = .shadow
      }
      return true
    } catch {
      if sqlite3_get_autocommit(db) == 0 { exec("ROLLBACK") }
      NSLog("Opticon: could not set up the text store: \(error)")
      return false
    }
  }

  private func addColumn(_ table: String, _ column: String, _ type: String) -> Bool {
    let has = query("SELECT 1 FROM pragma_table_info(?) WHERE name = ?", [table, column]) { _ in true }.first ?? false
    return has || exec("ALTER TABLE \(table) ADD COLUMN \(column) \(type)")
  }

  // MARK: Sealing

  /// Seals one recording that's ready for it, if there is one: finished (not among `active`),
  /// looked through for inactive stretches, every frame read in full. Newest first. False if
  /// there was nothing to do. (A recording with frames that couldn't be read has them tried once
  /// more first: that's the work done by this call, and it's sealed on a later one.)
  @discardableResult
  func sealNext(excluding active: [String] = []) -> Bool {
    guard storeMode != .legacy else { return false }
    return queue.sync {
      if storeMode == .packs { return packsSealNext(excluding: active) }
      guard packs != nil, let segID = queryOne("""
        SELECT s.id FROM segments s
        WHERE s.sealed = 0 AND s.compacted = 1 AND \(Self.notAmong(active))
          AND EXISTS (SELECT 1 FROM frames f WHERE f.segment_id = s.id)
          AND NOT EXISTS (SELECT 1 FROM frames f WHERE f.segment_id = s.id AND f.ocr_state IN (0, 3))
        ORDER BY s.start DESC LIMIT 1
        """, active, { int64($0, 0) })
      else { return false }
      if !retriedFailures.contains(segID),
        queryOne("SELECT 1 FROM frames WHERE segment_id=? AND ocr_state=2 LIMIT 1", [segID], { _ in true }) == true {
        retriedFailures.insert(segID)
        run("UPDATE frames SET ocr_state=0 WHERE segment_id=? AND ocr_state=2", [segID])
        return true
      }
      sealFromSpans(segID)
      return true
    }
  }

  /// Seals again one recording that was sealed in an older version of the format than this
  /// build's (`PackStore.version`), if there is one, newest first: while the old tables are what's
  /// read, its pack goes and `sealNext` seals it from its spans when it's next asked; once the
  /// text is in packs, from its own pack (`PackStore.Store.reseal`). Each is tried once a launch.
  /// When there are none left, the parts of the index that no recording is in any more are
  /// dropped, one a call (sealed again, a recording is in the newest part; and a part's
  /// recordings can all have been deleted). False if there was nothing to do.
  @discardableResult
  func resealNext() -> Bool {
    guard storeMode != .legacy else { return false }
    return queue.sync {
      guard !resealedAll, let packs else { return false }
      guard let segID = packs.outdated(except: resealTried) else {
        if (try? packs.dropEmptyPart()) == true {
          // (Its room is in the file still: a great deal of it, and the file is made again. `reclaimDroppedRoom`.)
          checkedRoom = false
          return true
        }
        // (What's sealed from here on is sealed in this build's version.)
        resealedAll = true
        if !resealTried.isEmpty { refreshStatistics() }
        return false
      }
      resealTried.insert(segID)
      if storeMode == .shadow {
        unseal(segID)
        return true
      }
      do {
        try packs.reseal(segment: segID)
      } catch {
        NSLog("Opticon: recording \(segID) couldn't be sealed again in the format as it is now: \(error)")
      }
      return true
    }
  }

  /// Moves the index over to `.packs` if that's what's asked for and it's ready (see `moveToPacksIfReady`).
  @discardableResult
  func enterPacksIfReady() -> Bool { queue.sync { moveToPacksIfReady() } }

  /// How many recordings are waiting to be sealed (finished or not).
  func unsealedCount() -> Int {
    queue.sync { queryOne("SELECT count(*) FROM segments WHERE sealed = 0", []) { Int(int64($0, 0)) } ?? 0 }
  }

  /// Before an inactive stretch of a recording that isn't sealed is collapsed in the tables: if
  /// every frame of it has been read and all of it is in the file of open recordings too, the
  /// pack that sealing it from there makes, the stretches collapsed the new way (for
  /// `sealFromSpans`, once the tables have collapsed them their way). On the queue.
  func recentBeforeCollapse(_ segID: Int64, stretches: [(first: TimeInterval, last: TimeInterval)]) -> RecentSealed? {
    guard storeMode == .shadow, packs != nil, !isSealed(segID),
      queryOne("SELECT 1 FROM frames WHERE segment_id=? AND ocr_state IN (0, 3) LIMIT 1", [segID], { _ in true }) == nil,
      recentMatchesTables(segID)
    else { return nil }
    return recentSealed(segID, collapsing: stretches)
  }

  /// Makes a recording's pack from its spans and stores it, checked. On the queue.
  /// `fromRecent`: its pack as made from the file of open recordings, if that's been made already
  /// (else it's made here, if all of the recording is there), to compare with the one from the spans.
  func sealFromSpans(_ segID: Int64, fromRecent given: RecentSealed? = nil) {
    guard let packs else { return }
    let candidate = given ?? (recentMatchesTables(segID) ? recentSealed(segID) : nil)
    guard let built = PackStore.sealed(index: db, segment: segID), built.frames <= PackStore.mostFrames else {
      run("UPDATE segments SET sealed=-1 WHERE id=?", [segID])
      return
    }
    // The pack read back: a sighting for every span, a line for every line of them.
    let (lines, sightings) = PackStore.unpack(built.sealed.bytes)
    let expected = queryOne("SELECT count(*), count(DISTINCT line_id) FROM line_spans WHERE segment_id=?", [segID]) { (Int(int64($0, 0)), Int(int64($0, 1))) }
    guard let expected, sightings.count == expected.0, lines.count == expected.1 else {
      record(StoreCheck(kind: .seal, ok: false, detail: "recording \(segID): \(sightings.count) sightings of \(lines.count) lines in the pack, "
                                                         + "\(expected?.0 ?? -1) spans of \(expected?.1 ?? -1) lines in the tables"), locked: true)
      run("UPDATE segments SET sealed=-1 WHERE id=?", [segID])
      return
    }
    exec("BEGIN")
    do {
      try packs.add(segment: segID, frames: built.frames, built.sealed, inTransaction: true)
      run("UPDATE segments SET sealed=1 WHERE id=?", [segID])
      exec("COMMIT")
      record(StoreCheck(kind: .seal, ok: true), locked: true)
      if let candidate {
        record(Self.compare(captured: candidate, spans: built.sealed, frames: built.frames, recording: segID), locked: true)
      }
      // (It's sealed: the copy of it kept while it was open goes, in a transaction of its own.)
      exec("BEGIN")
      recentClear(segmentID: segID)
      exec("COMMIT")
    } catch {
      exec("ROLLBACK")
      run("UPDATE segments SET sealed=-1 WHERE id=?", [segID])
      record(StoreCheck(kind: .seal, ok: false, detail: "recording \(segID): \(error)"), locked: true)
    }
  }

  /// A recording sealed from the file of open recordings against the same sealed from its spans.
  static func compare(captured: RecentSealed, spans: PackStore.Sealed, frames: Int, recording: Int64) -> StoreCheck {
    let mine = captured.sealed.bytes
    let theirs = spans.bytes
    guard captured.times.count == frames else {
      return StoreCheck(kind: .capture, ok: false, detail: "recording \(recording): \(captured.times.count) frames in the open recordings' file, \(frames) in the tables")
    }
    let d = PackStore.difference(mine, theirs)
    if d.onlyFirst == 0 && d.onlySecond == 0 { return StoreCheck(kind: .capture, ok: true) }
    // Not the same sightings. Frame by frame, then: what was read on each must be in the spans there.
    struct Shown {
      var text: String
      var x: Double, y: Double
      var taken = false
    }
    func byFrame(_ raw: [UInt8]) -> [[Shown]] {
      let (lines, sightings) = PackStore.unpack(raw)
      var out = [[Shown]](repeating: [], count: frames)
      for s in sightings {
        let rect = PackStore.Box(text: "", x: s.x, y: s.y, w: s.w, h: s.h).rect
        for f in s.f0..<min(frames, s.f0 + s.n) { out[f].append(Shown(text: lines[s.line], x: Double(rect.minX), y: Double(rect.minY))) }
      }
      return out
    }
    let captured = (frames: byFrame(mine), read: captured.read)
    var tables = byFrame(theirs)
    var missing = 0, first = ""
    for f in 0..<frames where captured.read[f] {
      for line in captured.frames[f] {
        // (Each keeps the place its sighting began at, which is within what counts as the same place of
        // where the line is on this frame: so within twice that of each other, and a step or two of rounding.)
        if let i = tables[f].firstIndex(where: { !$0.taken && $0.text == line.text && abs($0.x - line.x) < 0.0065 && abs($0.y - line.y) < 0.0105 }) {
          tables[f][i].taken = true
        } else {
          missing += 1
          if first.isEmpty { first = "frame \(f), \(line.text.count) characters at \(String(format: "%.4f, %.4f", line.x, line.y))" }
        }
      }
    }
    guard missing == 0 else {
      return StoreCheck(kind: .capture, ok: false, detail: "recording \(recording): \(missing) lines read on a frame aren't in the spans there (the first: \(first)); "
                          + "\(d.onlyFirst) sightings only from the open recordings' file, \(d.onlySecond) only from the spans")
    }
    return StoreCheck(kind: .reordered, ok: true)
  }

  /// Whether a recording is sealed. On the queue.
  func isSealed(_ segID: Int64) -> Bool {
    guard storeMode != .legacy else { return false }
    return queryOne("SELECT sealed FROM segments WHERE id=?", [segID]) { int64($0, 0) } == 1
  }

  /// Something changed a sealed recording's text in the tables (a frame read late, or again):
  /// its pack is out of date, so it goes, and the recording is sealed anew when it's next ready.
  /// On the queue, outside a transaction.
  func textChanged(in segID: Int64) {
    guard storeMode == .shadow, packs != nil, isSealed(segID) else { return }
    unseal(segID)
  }

  private func unseal(_ segID: Int64) {
    try? packs?.delete(segment: segID)
    run("UPDATE segments SET sealed=0 WHERE id=?", [segID])
  }

  /// A recording is being deleted (within the caller's transaction): its pack too.
  func sealedRecordingDeleted(_ segID: Int64) {
    guard packs != nil, isSealed(segID) else { return }
    try? packs?.delete(segment: segID, inTransaction: true)
  }

  /// A sealed recording as it is before an edit, to check the edit by: its frames' times and its pack.
  struct SealedBefore {
    var times: [TimeInterval]
    var raw: [UInt8]
  }

  /// Before frames of a recording are deleted or collapsed: what `sealedRecordingEdited` needs. Nil if it isn't sealed. On the queue.
  func sealedBeforeEdit(_ segID: Int64) -> SealedBefore? {
    guard storeMode == .shadow, packs != nil, isSealed(segID), let raw = packs?.pack(segID) else { return nil }
    return SealedBefore(times: query("SELECT time FROM frames WHERE segment_id=? ORDER BY frame_index", [segID]) { double($0, 0) }, raw: raw)
  }

  /// After the tables have had frames of a sealed recording deleted (`collapsed` false: every frame
  /// from `from` to `to` of each stretch) or an inactive stretch collapsed (true: the frames strictly
  /// between): the same is done to its pack, the new way, and compared with a pack made afresh
  /// from the spans, which is the one kept. On the queue, outside a transaction.
  func sealedRecordingEdited(_ segID: Int64, before: SealedBefore?, stretches: [(from: TimeInterval, to: TimeInterval)], collapsed: Bool) {
    guard let before, let packs else { return }
    var times = before.times, raw = before.raw
    for s in stretches {
      let removed = collapsed
        ? times.indices.filter { times[$0] > s.from + 0.0005 && times[$0] < s.to - 0.0005 }
        : times.indices.filter { times[$0] >= s.from && times[$0] <= s.to }
      guard let first = removed.first, let last = removed.last else { continue }
      let edited = PackStore.removing(first..<(last + 1), collapsed: collapsed, times: times, pack: raw)
      times = edited.times
      raw = edited.sealed.bytes
    }
    guard let truth = PackStore.sealed(index: db, segment: segID) else {
      // (Nothing left of it.)
      unseal(segID)
      record(StoreCheck(kind: .edit, ok: times.isEmpty, detail: times.isEmpty ? "" : "recording \(segID): \(times.count) frames left in the pack, none in the tables"), locked: true)
      return
    }
    let fresh = truth.sealed.bytes
    let d = PackStore.difference(raw, fresh)
    let same = d.onlyFirst == 0 && d.onlySecond == 0 && times.count == truth.frames
    record(StoreCheck(kind: .edit, ok: same, detail: same ? "" : "recording \(segID), \(collapsed ? "collapsed" : "deleted from"): "
                        + "\(d.onlyFirst) sightings only in the edited pack, \(d.onlySecond) only in the tables; \(times.count) and \(truth.frames) frames"),
           locked: true)
    do {
      try packs.replace(segment: segID, frames: truth.frames, truth.sealed)
    } catch {
      unseal(segID)
    }
  }

  // MARK: Searching the sealed recordings

  /// A search of the sealed recordings as they are now (nil if there are none yet). On the queue (a reader's).
  func currentPackSearch() -> PackStore.Search? {
    if !packTablesSeen {
      packTablesSeen = queryOne("SELECT 1 FROM sqlite_master WHERE type='table' AND name='numbering'", []) { _ in true } == true
      guard packTablesSeen else { return nil }
    }
    guard let generation = queryOne("SELECT generation FROM numbering", [], { int64($0, 0) }) else { return nil }
    if packSearch?.generation != generation {
      packSearch = try? PackStore.Search(path: url.path)
      packSearch?.small = MatchWords.small
    }
    return packSearch
  }

  private static let shadowQueue = DispatchQueue(label: "opticon.db.shadow", qos: .utility)

  /// After a search of the tables found `legacy` for `terms`: the sealed recordings are asked the
  /// same, in the background, and what they say is compared with the part of `legacy` that's in
  /// sealed recordings (as the timeline would show each: stretches joined when a few seconds
  /// apart). On the queue (the search reader's).
  func compareWithPacks(terms: [String], legacy: [MatchInterval]) {
    guard storeMode == .shadow, let sink = shadowSink, let search = currentPackSearch(), !search.numbering.places.isEmpty else { return }
    guard shadowBusy.withLock({ busy -> Bool in
      if busy { return false }
      busy = true
      return true
    }) else { return }
    let expected = stretches(of: legacy, in: search)
    Self.shadowQueue.async { [weak self] in
      guard let self else { return }
      defer { self.shadowBusy.withLock { $0 = false } }
      var got = search.stretches(of: search.bits(terms: terms), gap: Self.rangeGap)
      var wanted = expected
      if !Self.same(got, wanted) {
        // Once more, both at one moment: a recording sealed or edited in between isn't a difference.
        let again: (got: [PackStore.Stretch], wanted: [PackStore.Stretch])? = self.queue.sync {
          guard let search = self.currentPackSearch() else { return nil }
          return (search.stretches(of: search.bits(terms: terms), gap: Self.rangeGap),
                  self.stretches(of: self.textIntervals(terms), in: search))
        }
        guard let again else { return }
        (got, wanted) = again
      }
      let ok = Self.same(got, wanted)
      var detail = ""
      if !ok {
        let first = zip(got, wanted).first { abs($0.start - $1.start) >= 0.002 || abs($0.end - $1.end) >= 0.002 }
        detail = "“\(terms.joined(separator: " "))”: \(got.count) stretches from the packs, \(wanted.count) from the tables"
          + (first.map { String(format: "; first apart at %.3f–%.3f against %.3f–%.3f", $0.0.start, $0.0.end, $0.1.start, $0.1.end) } ?? "")
      }
      sink(StoreCheck(kind: .search, ok: ok, detail: detail))
    }
  }

  /// The part of what a search of the tables found that's in sealed recordings, as stretches.
  private func stretches(of legacy: [MatchInterval], in search: PackStore.Search) -> [PackStore.Stretch] {
    group(legacy.filter { search.has($0.segmentID) }, gap: Self.rangeGap).map { PackStore.Stretch(start: $0.start, end: $0.end) }
  }

  private static func same(_ a: [PackStore.Stretch], _ b: [PackStore.Stretch]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0.start - $1.start) < 0.002 && abs($0.end - $1.end) < 0.002 }
  }

  // MARK: What the comparisons found

  /// Counts a comparison, and keeps the particulars of one that didn't agree. `locked`: already on the queue.
  func record(_ check: StoreCheck, locked: Bool = false) {
    let write = { [self] in
      run("INSERT INTO store_counts(kind, ok, failed) VALUES (?,?,?) ON CONFLICT(kind) DO UPDATE SET ok = ok + excluded.ok, failed = failed + excluded.failed",
          [check.kind.rawValue, check.ok ? 1 : 0, check.ok ? 0 : 1])
      if !check.ok {
        run("INSERT INTO store_checks(time, kind, detail) VALUES (?,?,?)", [Date().timeIntervalSince1970, check.kind.rawValue, check.detail])
        run("DELETE FROM store_checks WHERE id <= (SELECT max(id) FROM store_checks) - 500", [])
        NSLog("Opticon: the text store's \(check.kind.rawValue) check found a difference (see store_checks)")
      }
    }
    if locked { write() } else { queue.async(execute: write) }
  }

  /// Where the move to packs stands.
  struct StoreStatus: Sendable {
    var mode: StoreMode
    var recordings = 0, sealed = 0, unsealable = 0
    /// Sealed recordings that were sealed in an older version of the format than this build's
    /// (`PackStore.version`): to be sealed again.
    var outdated = 0
    /// By kind of comparison: how many agreed and how many didn't.
    var counts: [(kind: String, ok: Int, failed: Int)] = []
    /// The newest comparisons that didn't agree.
    var differences: [(time: TimeInterval, kind: String, detail: String)] = []
    var packBytes = 0, tableBytes = 0
  }

  /// `sizes`: with how much of the file the packs and the old tables take (every page of it is
  /// looked at: seconds on a large library).
  func storeStatus(sizes: Bool = false) -> StoreStatus {
    queue.sync {
      var status = StoreStatus(mode: storeMode)
      // (Nothing of it in the file yet: an index no version with the store has opened.)
      guard storeMode != .legacy,
        queryOne("SELECT count(*) FROM sqlite_master WHERE name IN ('store_counts', 'store_checks', 'numbering')", [], { int64($0, 0) }) == 3
      else { return status }
      status.recordings = queryOne("SELECT count(*) FROM segments", []) { Int(int64($0, 0)) } ?? 0
      status.sealed = queryOne("SELECT count(*) FROM segments WHERE sealed = 1", []) { Int(int64($0, 0)) } ?? 0
      status.unsealable = queryOne("SELECT count(*) FROM segments WHERE sealed = -1", []) { Int(int64($0, 0)) } ?? 0
      if queryOne("SELECT 1 FROM pragma_table_info('seg_times') WHERE name = 'version'", [], { _ in true }) == true {
        status.outdated = queryOne("SELECT count(*) FROM seg_times WHERE version < ?", [PackStore.version]) { Int(int64($0, 0)) } ?? 0
      }
      status.counts = query("SELECT kind, ok, failed FROM store_counts ORDER BY kind", []) { (string($0, 0) ?? "", Int(int64($0, 1)), Int(int64($0, 2))) }
      status.differences = query("SELECT time, kind, detail FROM store_checks ORDER BY id DESC LIMIT 20", []) { (double($0, 0), string($0, 1) ?? "", string($0, 2) ?? "") }
      guard sizes else { return status }
      status.packBytes = queryOne("SELECT coalesce(sum(pgsize), 0) FROM dbstat WHERE name LIKE 'seg\\_%' ESCAPE '\\' OR name LIKE 'line\\_fts%' ESCAPE '\\' OR name LIKE 'passage\\_fts%' ESCAPE '\\'", []) { Int(int64($0, 0)) } ?? 0
      status.tableBytes = queryOne("SELECT coalesce(sum(pgsize), 0) FROM dbstat WHERE name IN ('lines', 'line_spans', 'spans_line_start', 'spans_seg') OR name LIKE 'lines\\_fts%' ESCAPE '\\' OR name LIKE 'sqlite_autoindex_lines%'", []) { Int(int64($0, 0)) } ?? 0
      return status
    }
  }
}

extension TextDatabase {
  typealias SQLAnswer = AgentIndex.Answer
  typealias SQLError = AgentIndex.Failure

  /// One read-only statement, as the MCP server's `sql` tool runs it: on a connection of its own
  /// (`AgentIndex`), which sees the index's tables and, once the text is in packs, `screen_text`
  /// and `frames` with the frames of recordings still open too.
  /// `arguments`: what the statement's `?`s stand for, in order.
  func agentSQL(_ statement: String, arguments: [Any] = [], maxRows: Int = 1000) throws -> SQLAnswer {
    try queue.sync {
      // (One opened before the text moved into packs reads tables that are gone: another.)
      if agents == nil || agents?.isStale == true { agents = AgentIndex(folder: url.deletingLastPathComponent()) }
      guard let agents else { throw SQLError(description: "can't open the index") }
      return try agents.run(statement, arguments: arguments, maxRows: maxRows)
    }
  }
}

/// `Opticon --text-store-status [--storage <folder>] [--sizes]`: where the move of the text on
/// screen into packs stands, and what the comparisons of the new way with the old have found.
enum TextStoreCommand {
  static func status() -> Never {
    let args = CommandLine.arguments
    let folder = args.firstIndex(of: "--storage").flatMap { $0 + 1 < args.count ? URL(fileURLWithPath: args[$0 + 1], isDirectory: true) : nil }
      ?? MCPServer.storageFolder()
    guard let db = TextDatabase.readOnly(folder: folder) else {
      print("No index at \(folder.path).")
      exit(1)
    }
    print(describe(db.storeStatus(sizes: args.contains("--sizes")), folder: folder))
    exit(0)
  }

  static func describe(_ s: TextDatabase.StoreStatus, folder: URL) -> String {
    var out = ["Text store of \(folder.path): \(s.mode.rawValue)"]
    guard s.mode != .legacy else { return out[0] + " (the tables as they were; nothing is sealed or compared)" }
    let megabytes = { (bytes: Int) in String(format: "%.0f MB", Double(bytes) / 1_048_576) }
    out.append("  recordings: \(s.recordings), sealed: \(s.sealed)" + (s.unsealable > 0 ? ", couldn't be sealed: \(s.unsealable)" : "")
               + ", still to seal: \(s.recordings - s.sealed - s.unsealable)")
    out.append("  format: \(PackStore.version)" + (s.outdated > 0 ? "; sealed in an older one, to seal again: \(s.outdated)" : ""))
    if s.packBytes + s.tableBytes > 0 { out.append("  packs and their index: \(megabytes(s.packBytes)); the old tables: \(megabytes(s.tableBytes))") }
    if s.counts.isEmpty { out.append("  no comparisons yet") }
    for c in s.counts { out.append("  \(c.kind) checks: \(c.ok) agreed, \(c.failed) didn't") }
    if !s.differences.isEmpty {
      out.append("  the newest that didn't:")
      let f = DateFormatter()
      f.dateFormat = "yyyy-MM-dd HH:mm:ss"
      for d in s.differences { out.append("    \(f.string(from: Date(timeIntervalSince1970: d.time))) \(d.kind): \(d.detail)") }
    }
    return out.joined(separator: "\n")
  }
}
