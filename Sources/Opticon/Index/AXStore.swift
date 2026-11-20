import Foundation
import SQLite3

/// The text Accessibility gave when a frame was captured, kept until the frame is read at full quality.
///
/// A frame read at capture at full quality has it merged in then (`TextIndexer.merged`) and nothing is kept.
/// One that isn't (on battery: read fast now and again later, or left for when there's power; or Opticon too
/// busy to read it) is read later from the video, where there's no Accessibility to ask: without this, the
/// text it corrects and adds would be lost. So it's kept here, beside the frame (in the file of open
/// recordings, or the index's own file where there's none), and merged in when the frame is read in full
/// (the backlog, or Playback reading the frame it's on), then dropped. A frame deleted takes it with it (a
/// trigger), and what's kept is scrubbed the same way as what's stored, if redaction is on.
extension TextDatabase {
  /// The table it's in on this connection.
  private var axTable: String { hasRecent ? "recent.frame_ax" : "main.frame_ax" }

  /// Keeps a frame's Accessibility text for its full read. Nothing to keep: nothing kept.
  func keepAXText(frameID: Int64, _ items: [AXTextItem]) {
    guard !items.isEmpty, let data = Self.encodeAX(items) else { return }
    queue.sync { _ = run("INSERT OR REPLACE INTO \(axTable)(frame_id, items) VALUES (?,?)", [frameID, data]) }
  }

  /// A frame's kept Accessibility text (none if nothing was kept).
  func keptAXText(frameID: Int64) -> [AXTextItem] {
    queue.sync { keptAXTextLocked(frameID: frameID) }
  }

  /// The same, for the frame at a place in a recording (Playback's full read).
  func keptAXText(segmentPath: String, frameIndex: Int) -> [AXTextItem] {
    queue.sync {
      guard let id = queryOne("""
        SELECT f.id FROM frames f JOIN segments s ON s.id = f.segment_id WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex], { int64($0, 0) }) else { return [] }
      return keptAXTextLocked(frameID: id)
    }
  }

  private func keptAXTextLocked(frameID: Int64) -> [AXTextItem] {
    let items: [AXTextItem]?? = queryOne("SELECT items FROM \(axTable) WHERE frame_id=?", [frameID]) { st in
      Self.decodeAX(Data(bytes: sqlite3_column_blob(st, 0), count: Int(sqlite3_column_bytes(st, 0))))
    }
    return (items ?? nil) ?? []
  }

  /// Read in full: what was kept for it isn't needed any more. On the queue.
  func dropKeptAXTextLocked(frameID: Int64) {
    run("DELETE FROM \(axTable) WHERE frame_id=?", [frameID])
  }

  /// Read in full, the frame at a place in a recording (Playback's full read).
  func dropKeptAXText(segmentPath: String, frameIndex: Int) {
    queue.sync {
      guard let id = queryOne("""
        SELECT f.id FROM frames f JOIN segments s ON s.id = f.segment_id WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex], { int64($0, 0) }) else { return }
      dropKeptAXTextLocked(frameID: id)
    }
  }

  /// What's kept for frames that are gone (a trigger takes it with a frame; this is for frames that went
  /// some other way). On the queue.
  func sweepKeptAXTextLocked() {
    if hasRecent { exec("DELETE FROM recent.frame_ax WHERE frame_id NOT IN (SELECT id FROM recent.frames)") }
    exec("DELETE FROM main.frame_ax WHERE frame_id NOT IN (SELECT id FROM main.frames)")
  }

  /// How many frames have Accessibility text kept (tests, status).
  func keptAXTextCount() -> Int {
    queue.sync { queryOne("SELECT count(*) FROM \(axTable)", []) { Int(int64($0, 0)) } ?? 0 }
  }

  // (JSON, compressed: a screen's worth of Accessibility text is mostly words, and repeats itself.)
  static func encodeAX(_ items: [AXTextItem]) -> Data? {
    guard let json = try? JSONEncoder().encode(items) else { return nil }
    return try? (json as NSData).compressed(using: .lzfse) as Data
  }

  static func decodeAX(_ data: Data) -> [AXTextItem]? {
    guard let json = try? (data as NSData).decompressed(using: .lzfse) as Data else { return nil }
    return try? JSONDecoder().decode([AXTextItem].self, from: json)
  }
}
