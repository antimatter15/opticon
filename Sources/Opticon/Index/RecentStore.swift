import Foundation
import SQLite3

/// Recordings that aren't sealed yet, in a small database of their own beside the index
/// (`opticon-recent.sqlite`, attached to each connection as `recent`).
///
/// SQLite writes whole pages, and a captured frame touches a page of every table and index it's
/// in: in the index's file (4 KB pages, tables of millions of rows, a row per line of text) that
/// came to 195 KB a frame on a library of 2.35 million frames. Here a page is a kilobyte, a
/// frame is one row, and what was read on it is one blob (`frame_text`), written once and only
/// replaced if the frame is read again. Which line goes on from one frame to the next isn't
/// worked out as frames arrive, as `line_spans` are: it's worked out when the recording is
/// sealed, or when something asks, from the frames as they are then (`PackStore.sightings`),
/// by the same rules.
///
/// In `.shadow` everything is still written to the index's tables, and written here as well, so
/// that when a recording is sealed, the pack made from here can be compared with the one made
/// from its spans (`StoreCheck.Kind.capture`). In `.packs` this is the only place a recording is
/// until it's sealed.
extension TextDatabase {
  var recentURL: URL { url.deletingLastPathComponent().appendingPathComponent("opticon-recent.sqlite") }

  /// Attaches the database of open recordings; the writer makes it. On the queue. False if there isn't one to attach.
  func attachRecent() -> Bool {
    let writer = packs != nil
    guard writer || FileManager.default.fileExists(atPath: recentURL.path) else { return false }
    guard run("ATTACH DATABASE ? AS recent", [recentURL.path]) else { return false }
    if writer {
      // (The page size is settled when the file is first written: before its journal mode is.)
      exec("PRAGMA recent.page_size = 1024")
      exec("PRAGMA recent.journal_mode = WAL")
      exec("PRAGMA recent.synchronous = NORMAL")
      // A sealed recording's frames go from here having been copied, not deleted: their pages are
      // freed without each being overwritten first (which wrote as much again as the frames had). What
      // is deleted is gone from the file when it's next tidied (`purgeDeleted`), as soon as it's asked.
      exec("PRAGMA recent.secure_delete = FAST")
      exec("PRAGMA recent.journal_size_limit = 16777216")
      guard exec("""
        -- A frame, as in the index's `frames`, and: `link` 1 if frames were deleted just before it
        -- (nothing on it goes on from the frame before), 2 if an inactive stretch was collapsed
        -- just before it (what's on both sides goes on, however long it was); `stamp`, a number
        -- that's higher each time the frame or its text changes.
        CREATE TABLE IF NOT EXISTS recent.frames(
          id INTEGER PRIMARY KEY, segment_id INTEGER NOT NULL, frame_index INTEGER NOT NULL, time REAL NOT NULL,
          context_id INTEGER, ocr_state INTEGER NOT NULL DEFAULT 0, input,
          win_x REAL, win_y REAL, win_w REAL, win_h REAL, display_id INTEGER,
          link INTEGER NOT NULL DEFAULT 0, stamp INTEGER NOT NULL DEFAULT 0,
          UNIQUE(segment_id, frame_index));
        -- What was read on a frame; `fast`: with fast recognition. Whole (`PackStore.encode(boxes:)`),
        -- or, `base` being another frame of the recording whose text is whole, as what's the same as
        -- there and what isn't (`encode(boxes:against:)`): a screen is mostly as it was a few frames ago.
        CREATE TABLE IF NOT EXISTS recent.frame_text(frame_id INTEGER PRIMARY KEY, fast INTEGER NOT NULL, raw INTEGER NOT NULL, text BLOB NOT NULL, base INTEGER);
        -- The text Accessibility gave at capture, for a frame not yet read at full quality (`AXStore.swift`).
        CREATE TABLE IF NOT EXISTS recent.frame_ax(frame_id INTEGER PRIMARY KEY, items BLOB NOT NULL);
        CREATE TRIGGER IF NOT EXISTS recent.frames_ax_gone AFTER DELETE ON frames BEGIN
          DELETE FROM frame_ax WHERE frame_id = old.id;
        END;
        """)
      else {
        exec("DETACH DATABASE recent")
        return false
      }
    } else if queryOne("SELECT count(*) FROM recent.sqlite_master", [], { int64($0, 0) }) == nil {
      // (It can't be read from here: as if it weren't there.)
      exec("DETACH DATABASE recent")
      return false
    }
    return true
  }

  /// A number higher than any given before (to the microsecond, and never the same twice).
  private func nextStamp() -> Int64 {
    recentStamp = max(recentStamp + 1, Int64(Date().timeIntervalSince1970 * 1_000_000))
    return recentStamp
  }

  // MARK: Writing (each on the queue, inside the caller's transaction if it has one)

  func recentInsertFrame(id: Int64, segmentID: Int64, index: Int, time: TimeInterval, contextID: Int64?, input: String?,
                         window: CGRect?, displayID: Int64?, state: Int = 0) {
    guard hasRecent else { return }
    run(supportsJSONBInRecent
          ? "INSERT OR IGNORE INTO recent.frames(id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id, stamp) VALUES (?,?,?,?,?,?,jsonb(?),?,?,?,?,?,?)"
          : "INSERT OR IGNORE INTO recent.frames(id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id, stamp) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
        [id, segmentID, index, time, contextID, state, input,
         window.map { Double($0.minX) }, window.map { Double($0.minY) }, window.map { Double($0.width) }, window.map { Double($0.height) },
         displayID, nextStamp()])
  }

  /// The frame other frames' text is written as changes from.
  struct RecentKey {
    var id: Int64
    var index: Int
    var fast: Bool
    var boxes: [PackStore.FrameBox]
  }

  /// How many frames on from a whole one text is still written as changes from it.
  static let recentKeySpan = 30

  /// A frame's text as it was read (in full, or `fast`), in place of what it had. Nothing if the frame isn't here.
  func recentSetText(frameID: Int64, boxes: [TextBox], fast: Bool) {
    guard hasRecent, let (segID, index) = queryOne("SELECT segment_id, frame_index FROM recent.frames WHERE id=?", [frameID], { (int64($0, 0), Int(int64($0, 1))) })
    else { return }
    let new = boxes.map { PackStore.FrameBox(text: $0.text, rect: $0.rect) }
    recentMakeWhole(dependingOn: [frameID], in: segID)
    // The whole frame it can be written as changes from: the one in hand, or the latest read the same way, not far back.
    var key = recentKeys[segID]
    if key.map({ $0.fast != fast || $0.id == frameID || $0.index >= index || index - $0.index > Self.recentKeySpan }) ?? true {
      key = queryOne("""
        SELECT f.id, f.frame_index, t.raw, t.text FROM recent.frames f JOIN recent.frame_text t ON t.frame_id = f.id
        WHERE f.segment_id = ? AND f.frame_index < ? AND f.frame_index >= ? AND t.base IS NULL AND t.fast = ? AND f.id <> ?
        ORDER BY f.frame_index DESC LIMIT 1
        """, [segID, index, index - Self.recentKeySpan, fast ? 1 : 0, frameID]) { st in
        RecentKey(id: int64(st, 0), index: Int(int64(st, 1)), fast: fast,
                  boxes: PackStore.decode(boxes: PackStore.decompress(sqlite3_column_blob(st, 3), Int(sqlite3_column_bytes(st, 3)), raw: Int(int64(st, 2)))))
      }
    }
    if let key, !new.isEmpty {
      let changes = PackStore.encode(boxes: new, against: key.boxes)
      // (Worth it when at least half is as it was.)
      if changes.same * 2 >= new.count {
        run("INSERT OR REPLACE INTO recent.frame_text(frame_id, fast, raw, text, base) VALUES (?,?,?,?,?)", [frameID, fast ? 1 : 0, changes.raw, Data(changes.bytes), key.id])
        run("UPDATE recent.frames SET ocr_state=?, stamp=? WHERE id=?", [fast ? OCRState.doneFast.rawValue : OCRState.done.rawValue, nextStamp(), frameID])
        recentKeys[segID] = key
        return
      }
    }
    let blob = PackStore.encode(boxes: new)
    run("INSERT OR REPLACE INTO recent.frame_text(frame_id, fast, raw, text, base) VALUES (?,?,?,?,NULL)", [frameID, fast ? 1 : 0, blob.raw, Data(blob.bytes)])
    run("UPDATE recent.frames SET ocr_state=?, stamp=? WHERE id=?", [fast ? OCRState.doneFast.rawValue : OCRState.done.rawValue, nextStamp(), frameID])
    recentKeys[segID] = RecentKey(id: frameID, index: index, fast: fast, boxes: new)
  }

  /// Before the text of these frames changes or goes: the frames written as changes from one of
  /// them are written whole.
  private func recentMakeWhole(dependingOn frames: [Int64], in segID: Int64) {
    if let kept = recentKeys[segID], frames.contains(kept.id) { recentKeys[segID] = nil }
    for id in frames {
      guard let key = queryOne("SELECT raw, text FROM recent.frame_text WHERE frame_id=? AND base IS NULL", [id], { st in
        PackStore.decode(boxes: PackStore.decompress(sqlite3_column_blob(st, 1), Int(sqlite3_column_bytes(st, 1)), raw: Int(int64(st, 0))))
      }) else { continue }
      let dependents = query("""
        SELECT t.frame_id, t.raw, t.text FROM recent.frames f JOIN recent.frame_text t ON t.frame_id = f.id
        WHERE f.segment_id = ? AND t.base = ?
        """, [segID, id]) { st in
        (int64(st, 0), PackStore.decompress(sqlite3_column_blob(st, 2), Int(sqlite3_column_bytes(st, 2)), raw: Int(int64(st, 1))))
      }
      for (dependent, raw) in dependents {
        let blob = PackStore.encode(boxes: PackStore.decode(boxes: raw, against: key) ?? [])
        run("UPDATE recent.frame_text SET raw=?, text=?, base=NULL WHERE frame_id=?", [blob.raw, Data(blob.bytes), dependent])
      }
    }
  }

  /// The frames of a recording that were read fast wait to be read again: their text goes.
  func recentRequeueFast(segmentID: Int64) {
    guard hasRecent else { return }
    // (Fast-read text is only ever written as changes from fast-read text: it all goes together.)
    recentKeys[segmentID] = nil
    run("DELETE FROM recent.frame_text WHERE fast=1 AND frame_id IN (SELECT id FROM recent.frames WHERE segment_id=?)", [segmentID])
    run("UPDATE recent.frames SET ocr_state=0, stamp=? WHERE segment_id=? AND ocr_state=3", [nextStamp(), segmentID])
  }

  func recentSetState(frameID: Int64, _ state: Int) {
    guard hasRecent else { return }
    run("UPDATE recent.frames SET ocr_state=?, stamp=? WHERE id=?", [state, nextStamp(), frameID])
  }

  /// Frames that couldn't be read are to be tried again (all of them, or a recording's).
  func recentRetryFailed(segmentID: Int64? = nil) {
    guard hasRecent else { return }
    if let segmentID {
      run("UPDATE recent.frames SET ocr_state=0, stamp=? WHERE segment_id=? AND ocr_state=2", [nextStamp(), segmentID])
    } else {
      run("UPDATE recent.frames SET ocr_state=0, stamp=? WHERE ocr_state=2", [nextStamp()])
    }
  }

  func recentSetContext(frameIDs: [Int64], contextID: Int64) {
    guard hasRecent else { return }
    for id in frameIDs { run("UPDATE recent.frames SET context_id=? WHERE id=?", [contextID, id]) }
  }

  /// A recording's frames as the index's `frames` has them, put here too (frames added in one go, not captured one by one).
  func recentCopyFrames(segmentID: Int64) {
    guard hasRecent else { return }
    run("""
      INSERT OR IGNORE INTO recent.frames(id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id, stamp)
      SELECT id, segment_id, frame_index, time, context_id, ocr_state, input, win_x, win_y, win_w, win_h, display_id, ? FROM main.frames WHERE segment_id=?
      """, [nextStamp(), segmentID])
  }

  /// Renumbers what's left of a recording to match its video.
  private func recentRenumber(_ segmentID: Int64) {
    let ids = query("SELECT id FROM recent.frames WHERE segment_id=? ORDER BY frame_index", [segmentID]) { int64($0, 0) }
    // (Ascending: each new index is at most its old one, so they never collide.)
    for (i, id) in ids.enumerated() { run("UPDATE recent.frames SET frame_index=? WHERE id=? AND frame_index<>?", [i, id, i]) }
  }

  /// Deletes a recording's frames from `from` to `to`; the first one after them is marked as cut off from what was before.
  func recentDeleteFrames(segmentID: Int64, from: TimeInterval, to: TimeInterval) {
    guard hasRecent else { return }
    let gone = query("SELECT id FROM recent.frames WHERE segment_id=? AND time BETWEEN ? AND ?", [segmentID, from, to]) { int64($0, 0) }
    guard !gone.isEmpty else { return }
    recentMakeWhole(dependingOn: gone, in: segmentID)
    recentKeys[segmentID] = nil  // (the frames after are renumbered)
    for id in gone {
      run("DELETE FROM recent.frame_text WHERE frame_id=?", [id])
      run("DELETE FROM recent.frames WHERE id=?", [id])
    }
    recentRenumber(segmentID)
    if let next = queryOne("SELECT id FROM recent.frames WHERE segment_id=? AND time > ? ORDER BY frame_index LIMIT 1", [segmentID, to], { int64($0, 0) }) {
      run("UPDATE recent.frames SET link=1, stamp=? WHERE id=?", [nextStamp(), next])
    }
  }

  /// Removes the frames strictly inside each stretch; the frame each stretch ends on is marked as going on from the one it begins on.
  func recentCollapse(segmentID: Int64, stretches: [(first: TimeInterval, last: TimeInterval)]) {
    guard hasRecent else { return }
    var any = false
    for s in stretches {
      let gone = query("SELECT id FROM recent.frames WHERE segment_id=? AND time > ? AND time < ?", [segmentID, s.first + 0.0005, s.last - 0.0005]) { int64($0, 0) }
      guard !gone.isEmpty else { continue }
      any = true
      recentMakeWhole(dependingOn: gone, in: segmentID)
      recentKeys[segmentID] = nil
      for id in gone {
        run("DELETE FROM recent.frame_text WHERE frame_id=?", [id])
        run("DELETE FROM recent.frames WHERE id=?", [id])
      }
      // (Unless it's already cut off from what was before it.)
      run("UPDATE recent.frames SET link=2, stamp=? WHERE segment_id=? AND time BETWEEN ? AND ? AND link=0", [nextStamp(), segmentID, s.last - 0.0005, s.last + 0.0005])
    }
    if any { recentRenumber(segmentID) }
  }

  /// A recording goes from here (it was deleted, or it's sealed).
  func recentClear(segmentID: Int64) {
    guard hasRecent else { return }
    run("DELETE FROM recent.frame_text WHERE frame_id IN (SELECT id FROM recent.frames WHERE segment_id=?)", [segmentID])
    run("DELETE FROM recent.frames WHERE segment_id=?", [segmentID])
    recentLines[segmentID] = nil
    recentKeys[segmentID] = nil
  }

  // MARK: Reading

  /// An open recording's lines and sightings, worked out from its frames at `stamp`.
  struct RecentLines {
    var stamp: Int64
    var ids: [Int64]
    var times: [TimeInterval]
    var lines: [String]
    var sightings: [PackStore.Sighting]
    /// Each sighting's box as it was read where it was first seen.
    var rects: [CGRect]
  }

  /// A recording as it is here: its frames in the video's order, and what was read on each (nil: not read).
  struct RecentRecording {
    var ids: [Int64] = []
    var times: [TimeInterval] = []
    var states: [Int] = []
    var links: [Int] = []
    var fast: [Bool] = []
    var boxes: [[PackStore.FrameBox]?] = []
    /// The highest `stamp` among its frames.
    var stamp: Int64 = 0
  }

  func recentRecording(_ segmentID: Int64) -> RecentRecording? {
    guard hasRecent else { return nil }
    var r = RecentRecording()
    // (Frames whose text is whole, by id: others are changes from one of them, and come after it.)
    var whole: [Int64: [PackStore.FrameBox]] = [:]
    var later: [(at: Int, base: Int64, raw: [UInt8])] = []
    forEach("""
      SELECT f.id, f.time, f.ocr_state, f.link, f.stamp, t.fast, t.raw, t.text, t.base
      FROM recent.frames f LEFT JOIN recent.frame_text t ON t.frame_id = f.id
      WHERE f.segment_id=? ORDER BY f.frame_index
      """, [segmentID]) { st in
      let id = int64(st, 0)
      r.ids.append(id)
      r.times.append(double(st, 1))
      r.states.append(Int(int64(st, 2)))
      r.links.append(Int(int64(st, 3)))
      r.stamp = max(r.stamp, int64(st, 4))
      r.fast.append(int64(st, 5) != 0)
      if sqlite3_column_type(st, 7) == SQLITE_NULL {
        r.boxes.append(nil)
        return true
      }
      let raw = PackStore.decompress(sqlite3_column_blob(st, 7), Int(sqlite3_column_bytes(st, 7)), raw: Int(int64(st, 6)))
      if sqlite3_column_type(st, 8) == SQLITE_NULL {
        let boxes = PackStore.decode(boxes: raw)
        whole[id] = boxes
        r.boxes.append(boxes)
      } else {
        later.append((r.boxes.count, int64(st, 8), raw))
        r.boxes.append([])
      }
      return true
    }
    for l in later { r.boxes[l.at] = whole[l.base].flatMap { PackStore.decode(boxes: l.raw, against: $0) } ?? [] }
    return r.ids.isEmpty ? nil : r
  }

  /// A recording's lines and each one's sightings, worked out from its frames as the index's spans would have been.
  static func lines(of r: RecentRecording) -> [(text: String, sightings: [PackStore.Sighting])] {
    PackStore.sightings(times: r.times, frames: r.boxes.map { $0?.map { (text: $0.text, rect: $0.rect) } }, links: r.links, fast: r.fast)
  }

  /// A recording here as a pack (what sealing it would store), with its frames' times. `collapsing`:
  /// with the frames strictly inside each of these stretches taken out first, as an inactive
  /// stretch is collapsed (what's on screen either side of it goes on).
  /// `read`: which of the frames that are left were read.
  func recentSealed(_ segmentID: Int64, collapsing stretches: [(first: TimeInterval, last: TimeInterval)] = []) -> RecentSealed? {
    guard let r = recentRecording(segmentID) else { return nil }
    var times = r.times
    var read = r.boxes.map { $0 != nil }
    var sealed = PackStore.seal(times: times, lines: Self.lines(of: r))
    for s in stretches {
      let inside = times.indices.filter { times[$0] > s.first + 0.0005 && times[$0] < s.last - 0.0005 }
      guard let first = inside.first, let last = inside.last else { continue }
      let edited = PackStore.removing(first..<(last + 1), collapsed: true, times: times,
                                      pack: sealed.bytes)
      times = edited.times
      sealed = edited.sealed
      read.removeSubrange(first..<(last + 1))
    }
    return RecentSealed(times: times, sealed: sealed, read: read)
  }

  struct RecentSealed {
    var times: [TimeInterval]
    var sealed: PackStore.Sealed
    var read: [Bool]
  }

  /// Whether what's here of a recording is all of it, as the index's tables have it: the same
  /// frames, each read one with its text. (A recording begun before this was kept, or by a version
  /// without it, isn't.)
  func recentMatchesTables(_ segmentID: Int64) -> Bool {
    guard hasRecent else { return false }
    let here = query("SELECT id, frame_index, time, ocr_state, (SELECT 1 FROM recent.frame_text t WHERE t.frame_id = f.id) FROM recent.frames f WHERE segment_id=? ORDER BY frame_index", [segmentID]) {
      (int64($0, 0), int64($0, 1), double($0, 2), int64($0, 3), sqlite3_column_type($0, 4) != SQLITE_NULL)
    }
    let there = query("SELECT id, frame_index, time, ocr_state FROM main.frames WHERE segment_id=? ORDER BY frame_index", [segmentID]) {
      (int64($0, 0), int64($0, 1), double($0, 2), int64($0, 3))
    }
    guard !here.isEmpty, here.count == there.count else { return false }
    for (a, b) in zip(here, there) {
      guard a.0 == b.0, a.1 == b.1, a.2 == b.2, a.3 == b.3 else { return false }
      // (Read, in full or fast: its text is here. Not read, or failed: none.)
      if (a.3 == 1 || a.3 == 3) != a.4 { return false }
    }
    return true
  }
}
