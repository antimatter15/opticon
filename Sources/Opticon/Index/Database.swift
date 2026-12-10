import Foundation
import os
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
  var db: OpaquePointer?
  let queue: DispatchQueue
  /// A second, read-only connection for Playback's reads, so they don't wait
  /// behind indexing (WAL lets one writer and readers work at the same time). nil on the reader itself.
  var reader: TextDatabase?
  /// Full-history searches must not hold up context, highlights or the timeline on the reader.
  var searchReader: TextDatabase?
  /// Counts the edits that remove frames or segments (deleting, collapsing idle stretches), which
  /// renumber what's left: bumped before each one starts and after it's committed. Something that
  /// listed the frames at one count can add just the newer frames to its list for as long as the
  /// count hasn't moved (new frames are only ever added at the end).
  /// This open index, told apart from any other (also one opened later at the same place in memory).
  let instance = UUID()
  var structureVersion: Int { structure.withLock { $0.version } }
  /// The version, and for the last few changes, the earliest frame time each could have touched.
  private let structure = OSAllocatedUnfairLock(initialState: (version: 0, from: [Int: TimeInterval]()))
  /// `from`: the earliest frame time the change can touch (left out: any).
  func structureChanged(from: TimeInterval = -.greatestFiniteMagnitude) {
    structure.withLock { s in
      s.version += 1
      s.from[s.version] = from
      s.from[s.version - 64] = nil
    }
  }

  /// The earliest frame time changed since `version`: what was worked out from the frames before it is still right (an
  /// infinity: nothing changed). Every frame (-infinity) when that can't be told.
  func changedFrom(since version: Int) -> TimeInterval {
    structure.withLock { s in
      guard version <= s.version else { return -.greatestFiniteMagnitude }
      var earliest = TimeInterval.infinity
      for v in stride(from: version + 1, through: s.version, by: 1) {
        guard let from = s.from[v] else { return -.greatestFiniteMagnitude }
        earliest = min(earliest, from)
      }
      return earliest
    }
  }


  /// `frames.ocr_state`. `doneFast`: read with fast recognition on battery; redone at full quality on
  /// power. (0 is not read yet and 2 failed; those are only ever written as numbers in SQL.)
  enum OCRState: Int { case done = 1, doneFast = 3 }

  /// A line seen this long after the previous sighting (at the same place) continues its span.
  /// Covers slower capture intervals and the odd skipped frame.
  static let spanGap: TimeInterval = 25
  /// Matches closer than this in time are one band on the timeline.
  static let rangeGap: TimeInterval = 5
  /// Matches closer than this in time are one search result.
  static let resultGap: TimeInterval = 120

  struct TextBox: Sendable, Equatable {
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
    /// When the match is inside a region bookmarked during this stretch: that bookmark's time
    /// (Playback goes to that frame, where the bookmark is outlined).
    var bookmarkTime: TimeInterval? = nil
    /// The match was in something said in the Mac's audio (a caption), not on screen.
    var fromCaption = false
    /// The app's bundle ID, for its icon.
    var bundleID: String? = nil
    /// A match in the history before your recordings: where it is there, and its date ("66 million
    /// years ago") in place of a time.
    var prologue: Double? = nil
    var when: String? = nil
    /// The query was a site's address ("ups.com") and this frame was on that very site: listed first.
    var onSearchedSite = false
    /// Something with a name of its own rather than a moment on screen (listed first): a transcript whose title or
    /// summary matched, or an agent's answer, a report or a monitor (`AgentTask.id`) whose title or text did.
    var item: Item? = nil
    enum Item: Sendable, Equatable {
      /// `summary`: the match was in its summary (it opens on that), not its title.
      case transcript(summary: Bool)
      case answer(String), report(String), monitor(String)
    }
    var id: String { "\(segmentPath)#\(frameIndex)#\(start)#\(matchedContext)#\(fromCaption)#\(prologue ?? -1)#\(item.map { "\($0)" } ?? "")" }
  }

  struct PendingFrame: Sendable, Equatable {
    let id: Int64
    let segmentPath: String
    let frameIndex: Int
    let time: TimeInterval
  }

  // MARK: The text store (see TextStore.swift)

  /// Where the text on screen is kept, and read from: what was asked for, once the file is ready for it.
  var storeMode: StoreMode
  /// What was asked for (`.packs` takes effect once the file has moved over: see PacksMode.swift).
  let requestedMode: StoreMode
  /// Frame ids, in `.packs`: the next to give, and the last of those set aside for this connection.
  var nextFrameID: Int64 = 0
  var reservedFrameIDs: Int64 = 0
  /// The last few sealed recordings' packs, unpacked, and the count of changes to what's sealed that they were read at.
  var packCache: [(segment: Int64, raw: [UInt8])] = []
  /// The sealed recordings as a connection that only reads sees them (the writer has `packs`).
  var readStore: PackStore.Store?
  /// The sealed recordings read last (their parts as far as they've been needed), until what's sealed changes.
  var recordingCache: [(segment: Int64, recording: PackStore.Recording)] = []
  var packCacheGeneration: Int64 = -1
  /// Whether `screen_text` has been made on this connection (ScreenTextTable.swift).
  /// The index as SQL asks it (`agentSQL`): a connection of its own, made when first asked.
  var agents: AgentIndex?
  /// Whether it's been logged that the index can't move to `.packs` yet.
  var saidNotReady = false
  /// The sealed recordings, on this connection (the writer's; nil on a reader, and in `.legacy`).
  var packs: PackStore.Store?
  /// A search of the sealed recordings (a reader's): made when first needed, and again once what's sealed has changed.
  var packSearch: PackStore.Search?
  /// Whether the sealed recordings' tables have been seen in the file (a reader's; they're made by the writer).
  var packTablesSeen = false
  /// On a reader: where to send what a comparison of the two ways found (its writer records it).
  var shadowSink: (@Sendable (StoreCheck) -> Void)?
  /// A comparison of a search is going on (one at a time; others are skipped).
  let shadowBusy = OSAllocatedUnfairLock(initialState: false)
  /// Recordings whose frames that couldn't be read have been tried again since the app started.
  var retriedFailures = Set<Int64>()
  /// Recordings sealed in an older version of the format that `resealNext` has taken up since the
  /// app started, and whether it's found there are no more.
  var resealTried = Set<Int64>()
  var resealedAll = false
  /// In `.packs`: whether it's been seen to, since the app started, that the room the old tables
  /// took is gone from the file (`reclaimDroppedRoom`), and how much unused room is too much.
  var checkedRoom = false
  var roomToReclaim: Int64 = 256 << 20
  /// Whether the database of open recordings is attached to this connection (see RecentStore.swift).
  var hasRecent = false
  /// The last `stamp` given to a frame there.
  var recentStamp: Int64 = 0
  /// Open recordings' lines and sightings as last worked out from their frames, by recording.
  var recentLines: [Int64: RecentLines] = [:]
  /// By recording: the frame its newest frames' text is written as changes from, and what it showed.
  var recentKeys: [Int64: RecentKey] = [:]

  init?(folder: URL, mode: StoreMode = .configured) {
    requestedMode = mode
    storeMode = mode == .legacy ? .legacy : .shadow
    url = folder.appendingPathComponent("opticon.sqlite")
    queue = DispatchQueue(label: "opticon.db", qos: .utility)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
    else {
      NSLog("Opticon: could not open \(url.path)")
      return nil
    }
    sqlite3_busy_timeout(db, 3000)
    let ok = onQueue { createSchema() }
    if !ok { return nil }
    supportsJSONB = onQueue { queryOne("SELECT jsonb('[]') IS NOT NULL", []) { int64($0, 0) == 1 } ?? false }
    onQueue {
      // Keep the WAL file from staying large after a big write, and refresh planner statistics
      // that are missing or stale (cheap; the recommended call when opening a long-lived connection).
      exec("PRAGMA journal_size_limit = 67108864")
      // Deleted recordings' text is overwritten in the file, not just marked free.
      exec("PRAGMA secure_delete = ON")
      exec("PRAGMA optimize = 0x10002")
    }
    guard onQueue({ openTextStore() }) else { return nil }
    onQueue { sweepKeptAXTextLocked() }
    reader = TextDatabase(readerFor: url, mode: mode)
    searchReader = TextDatabase(readerFor: url, mode: mode)
    reader?.role = "shared reader"
    searchReader?.role = "search reader"
    let record: @Sendable (StoreCheck) -> Void = { [weak self] check in self?.record(check) }
    reader?.shadowSink = record
    searchReader?.shadowSink = record
  }

  /// Which connection this is, in the log of slow uses (`category == "db"`).
  var role = "writer"

  static let slowLog = Logger(subsystem: "com.eponymous.opticon", category: "db")
  /// Over this, a use of the connection (or the wait for it) is logged: what held it up is found from the log.
  static let slowUse: Double = 0.15

  /// `queue.sync`, logging uses that held the connection, or waited for it, longer than `slowUse`, by function.
  func onQueue<T>(function: String = #function, _ body: () throws -> T) rethrows -> T {
    let asked = DispatchTime.now().uptimeNanoseconds
    return try queue.sync {
      let began = DispatchTime.now().uptimeNanoseconds
      defer {
        let ended = DispatchTime.now().uptimeNanoseconds
        let wait = Double(began - asked) / 1e9, held = Double(ended - began) / 1e9
        if wait > Self.slowUse || held > Self.slowUse {
          Self.slowLog.notice("\(self.role, privacy: .public) \(function, privacy: .public): held \(Int(held * 1000), privacy: .public) ms, waited \(Int(wait * 1000), privacy: .public) ms")
        }
      }
      return try body()
    }
  }

  /// SQLite 3.45+ (macOS 15+) has JSONB, a compact binary JSON; older versions store JSON text.
  private(set) var supportsJSONB = false
  var supportsJSONBInRecent: Bool { supportsJSONB }

  /// A read-only connection to the database in `folder` (for other processes, like the MCP server):
  /// never creates, migrates or writes anything.
  static func readOnly(folder: URL, mode: StoreMode = .configured) -> TextDatabase? {
    let db = TextDatabase(readerFor: folder.appendingPathComponent("opticon.sqlite"), mode: mode)
    db?.role = "read-only"
    return db
  }

  /// The read-only companion connection.
  private init?(readerFor url: URL, mode: StoreMode) {
    requestedMode = mode
    storeMode = mode == .legacy ? .legacy : .shadow
    self.url = url
    queue = DispatchQueue(label: "opticon.db.read", qos: .userInitiated)
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
      sqlite3_close_v2(db)
      db = nil
      return nil
    }
    sqlite3_busy_timeout(db, 3000)
    // (The file says whether its text is in packs, whatever was asked for.)
    let problem: String? = onQueue {
      guard fileIsPacks() else { return nil }
      becomePacks()
      // (Sealed by a newer build than this, or in a version it no longer reads: not misread.)
      return (try? PackStore.Store(adopting: db, path: url.path, create: false))?.unreadable
    }
    if let problem {
      NSLog("Opticon: \(problem); the index is left as it is")
      statements.values.forEach { sqlite3_finalize($0) }
      statements.removeAll()
      sqlite3_close_v2(db)
      db = nil
      return nil
    }
  }

  /// After deleting recordings: merge the search indexes so deleted words don't linger in them,
  /// and with `vacuum`, rebuild the file (after Delete All) so nothing deleted remains anywhere.
  func purgeDeleted(vacuum: Bool = false) {
    onQueue {
      if storeMode != .packs { exec("INSERT INTO lines_fts(lines_fts) VALUES('optimize')") }
      exec("INSERT INTO contexts_fts(contexts_fts) VALUES('optimize')")
      if storeMode != .legacy {
        for part in query("SELECT part FROM parts", [], { int64($0, 0) }) {
          exec("INSERT INTO line_fts_\(part)(line_fts_\(part)) VALUES('optimize')")
          // (And its passages: Passages.swift.)
          exec("INSERT INTO passage_fts_\(part)(passage_fts_\(part)) VALUES('optimize')")
        }
      }
      if vacuum { rebuildFile() }
      // The file of open recordings is small, and its freed pages aren't overwritten as they're
      // freed: rebuilt, it has none (nothing deleted is left in it).
      if hasRecent {
        statements.values.forEach { sqlite3_finalize($0) }
        statements.removeAll()
        exec("VACUUM recent")
        exec("PRAGMA recent.wal_checkpoint(TRUNCATE)")
      }
    }
  }

  /// Makes the file again, without the room that what's gone from it took. On the queue. False if it couldn't.
  @discardableResult
  func rebuildFile() -> Bool {
    statements.values.forEach { sqlite3_finalize($0) }
    statements.removeAll()
    packs?.forgetStatements()
    readStore?.forgetStatements()
    // (In packs `frames` is this connection's view of every frame, and a file isn't made again
    // under it: its indexes on the table of that name are taken to be on the view.)
    if storeMode == .packs { exec("DROP VIEW IF EXISTS temp.frames") }
    let made = exec("VACUUM")
    if storeMode == .packs { usePacksViews() }
    return made
  }

  /// Planner statistics refresh, at most every few hours (called from the indexer's timer).
  private var lastOptimize = Date()
  func maintainIfDue() {
    let interval: TimeInterval = 6 * 3600
    onQueue {
      guard Date().timeIntervalSince(lastOptimize) >= interval else { return }
      lastOptimize = Date()
      exec("PRAGMA analysis_limit = 400")
      exec("PRAGMA optimize")
      exec("PRAGMA wal_checkpoint(PASSIVE)")
    }
  }

  deinit {
    for (_, s) in statements { sqlite3_finalize(s) }
    sqlite3_close_v2(db)
  }

  // MARK: Schema

  private func createSchema() -> Bool {
    exec("PRAGMA journal_mode=WAL")
    exec("PRAGMA synchronous=NORMAL")
    exec("PRAGMA foreign_keys=ON")
    // The tables the text on screen began in aren't made in a file whose text is in packs (or a
    // new one that's to be): see TextStore.swift.
    let textTables = !(fileIsPacks() || (requestedMode == .packs && !tableExists("segments")))
    return exec("""
      CREATE TABLE IF NOT EXISTS segments(
        id INTEGER PRIMARY KEY,
        path TEXT NOT NULL UNIQUE,        -- relative to the storage folder
        start REAL NOT NULL,
        compacted INTEGER NOT NULL DEFAULT 0  -- idle stretches already collapsed
      );
      CREATE TABLE IF NOT EXISTS contexts(
        id INTEGER PRIMARY KEY,
        hash TEXT NOT NULL UNIQUE,
        app TEXT,
        bundle_id TEXT,
        window TEXT,
        url TEXT,
        windows_json TEXT          -- every visible window: [{"app":…,"title":…}]
                                   -- (added later: document, time_zone)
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
        input,                     -- mouse input since the previous frame: JSON(B) list, or NULL
        UNIQUE(segment_id, frame_index)
      );
      CREATE INDEX IF NOT EXISTS frames_context ON frames(context_id, time);
      CREATE INDEX IF NOT EXISTS frames_time ON frames(time);
      CREATE INDEX IF NOT EXISTS frames_seg_time ON frames(segment_id, time);
      -- (An index briefly made for listing every frame: it grew with the library for little gain, and is gone.)
      DROP INDEX IF EXISTS frames_list;
      CREATE TABLE IF NOT EXISTS frame_id_sequence(slot INTEGER PRIMARY KEY CHECK(slot=1), value INTEGER NOT NULL);
      INSERT OR IGNORE INTO frame_id_sequence(slot, value) VALUES (1, 0);
      -- Waiting for OCR / read with fast OCR, by time: the backlog takes the newest first.
      CREATE INDEX IF NOT EXISTS frames_pending_time ON frames(time) WHERE ocr_state = 0;
      CREATE INDEX IF NOT EXISTS frames_fast_time ON frames(time) WHERE ocr_state = 3;
      -- The text Accessibility gave at capture, for a frame not yet read at full quality, where there's no
      -- file of open recordings to keep it in (`AXStore.swift`).
      CREATE TABLE IF NOT EXISTS frame_ax(frame_id INTEGER PRIMARY KEY, items BLOB NOT NULL);
      CREATE TRIGGER IF NOT EXISTS main.frames_ax_gone AFTER DELETE ON frames BEGIN
        DELETE FROM frame_ax WHERE frame_id = old.id;
      END;
      CREATE INDEX IF NOT EXISTS segments_start ON segments(start);

      \(textTables ? Self.textTables : "")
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
      CREATE TABLE IF NOT EXISTS captions(
        id INTEGER PRIMARY KEY,
        start REAL NOT NULL,   -- when a line of speech in the Mac's audio started and ended
        end REAL NOT NULL,
        text TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'system',  -- 'system' (what the Mac played) or 'microphone' (meetings)
        embedding BLOB,        -- speaker voice embedding: 128 (or, older, 256) little-endian float32, unit length
        engine TEXT,           -- what transcribed it: 'SpeechTranscriber' or 'SFSpeechRecognizer'
        speaker INTEGER,       -- the speaker's number: same number, same voice (NULL = unknown)
        speaker_name TEXT,     -- who's speaking, by name (NULL = not named)
        speaker_name_source TEXT,  -- 'user' (named in the transcript: ground truth) or 'agent' (Refine Transcript)
        original_text TEXT,    -- what speech recognition heard, kept when an agent refined `text` (else NULL)
        refine_task TEXT,      -- the agent task (agent_tasks.id) that refined it
        apps TEXT,             -- the apps it came from, bundle IDs, comma-separated (NULL = unknown)
        microphone TEXT        -- for 'microphone', the name of the one recorded (NULL = unknown, or system audio)
      );
      CREATE INDEX IF NOT EXISTS captions_start ON captions(start);
      CREATE VIRTUAL TABLE IF NOT EXISTS captions_fts USING fts5(
        text, content='captions', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
      );
      CREATE TRIGGER IF NOT EXISTS captions_ai AFTER INSERT ON captions BEGIN
        INSERT INTO captions_fts(rowid, text) VALUES (new.id, new.text);
      END;
      CREATE TRIGGER IF NOT EXISTS captions_ad AFTER DELETE ON captions BEGIN
        INSERT INTO captions_fts(captions_fts, rowid, text) VALUES ('delete', old.id, old.text);
      END;
      CREATE TRIGGER IF NOT EXISTS captions_au AFTER UPDATE OF text ON captions BEGIN
        INSERT INTO captions_fts(captions_fts, rowid, text) VALUES ('delete', old.id, old.text);
        INSERT INTO captions_fts(rowid, text) VALUES (new.id, new.text);
      END;
      CREATE TABLE IF NOT EXISTS meetings(
        id INTEGER PRIMARY KEY,  -- a named transcript, set by Refine Transcript (else transcripts are stretches of
        start REAL NOT NULL,     -- speech with no gap over 2 minutes)
        end REAL,                -- NULL: still going on (it ends where its speech next pauses for 2 minutes)
        title TEXT,
        kind TEXT,               -- call | video | lecture | podcast | other
        summary TEXT,            -- JSON {"blocks": […]}, like an agent's answer
        task TEXT,               -- the agent task that set it (agent_tasks.id)
        updated REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS meetings_start ON meetings(start);
      CREATE TABLE IF NOT EXISTS sounds(
        id INTEGER PRIMARY KEY,  -- what kind of sound a source was hearing, from the built-in classifier
        start REAL NOT NULL,     -- (readings every ~3 s, joined into stretches; one stretch can overlap
        end REAL NOT NULL,       -- others: music and speech at once). No silence: it's what's left
        source TEXT NOT NULL,    -- system | microphone
        label TEXT NOT NULL,     -- SoundAnalysis's names: music, speech, singing, laughter, typing, dog_bark, …
        confidence REAL NOT NULL -- the most sure it was over the stretch, 0–1 (at least 0.5)
      );
      CREATE INDEX IF NOT EXISTS sounds_start ON sounds(start);
      CREATE INDEX IF NOT EXISTS sounds_label ON sounds(label, start);
      CREATE TABLE IF NOT EXISTS idle_periods(
        segment_id INTEGER NOT NULL REFERENCES segments(id) ON DELETE CASCADE,
        start REAL NOT NULL,   -- first and last kept frame of a stretch where the screen didn't change
        end REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idle_start ON idle_periods(start);
      CREATE TABLE IF NOT EXISTS agent_tasks(
        id TEXT PRIMARY KEY,   -- questions asked from Playback's search bar (Claude Code / Codex)
        prompt TEXT NOT NULL,
        agent TEXT NOT NULL,   -- claudeCode | codex
        asked REAL NOT NULL, started REAL, finished REAL,
        state TEXT NOT NULL,   -- queued | running | done | failed | cancelled
        answer TEXT,           -- the agent's final message (JSON blocks), or the error if it failed
        steps TEXT,            -- JSON: [{"kind": "tool", "text": "…"}, …]
        collapsed INTEGER NOT NULL DEFAULT 0
      );
      \(textTables ? "CREATE INDEX IF NOT EXISTS spans_seg ON line_spans(segment_id, start);" : "")
      CREATE TABLE IF NOT EXISTS app_switches(
        time REAL NOT NULL,    -- the moment the frontmost app changed (not rounded to frames)
        app TEXT,              -- the app that came to the front; NULL = not recorded from here on
        bundle_id TEXT         -- (recording paused or stopped, or an excluded app came to the front)
      );
      CREATE INDEX IF NOT EXISTS app_switches_time ON app_switches(time);
      CREATE TABLE IF NOT EXISTS displays(
        id INTEGER PRIMARY KEY,
        uuid TEXT NOT NULL UNIQUE,  -- the monitor's persistent ID (CGDisplayCreateUUIDFromDisplayID)
        cg_id INTEGER,              -- its CGDirectDisplayID when last seen (can change across reboots)
        name TEXT                   -- e.g. 'Built-in Retina Display', 'LG UltraFine'
      );
      """) && addColumnIfMissing("captions", "speaker", "INTEGER")
      && addColumnIfMissing("captions", "speaker_name", "TEXT") && addColumnIfMissing("captions", "speaker_name_source", "TEXT")
      && addColumnIfMissing("meetings", "kind", "TEXT")
      && addColumnIfMissing("captions", "original_text", "TEXT") && addColumnIfMissing("captions", "refine_task", "TEXT")
      && addColumnIfMissing("contexts", "document", "TEXT")
      // The Mac's time zone when captured ("Asia/Tokyo"); NULL for contexts from before this was kept.
      && addColumnIfMissing("contexts", "time_zone", "TEXT")
      // The front window's bounds in the frame (normalized, top-left origin; outside 0–1 = another display).
      && addColumnIfMissing("frames", "win_x", "REAL") && addColumnIfMissing("frames", "win_y", "REAL")
      && addColumnIfMissing("frames", "win_w", "REAL") && addColumnIfMissing("frames", "win_h", "REAL")
      && addColumnIfMissing("agent_tasks", "prologue", "REAL") && addColumnIfMissing("agent_tasks", "transcript", "REAL")
      // A task that keeps watching for something (a monitor): its check script, how often it runs, and its state, as JSON.
      && addColumnIfMissing("agent_tasks", "monitor", "TEXT")
      && addColumnIfMissing("bookmarks", "note", "TEXT")
      // A report a daemon posted: that daemon's task (agent_tasks.id), to go from the report to what made it.
      && addColumnIfMissing("agent_tasks", "source", "TEXT")
      // A report a monitor posted (not a question): the URL it opens (a file, a web page, an opticon:// moment).
      && addColumnIfMissing("agent_tasks", "report", "TEXT")
      // A task's agent session (to resume for a follow-up), and the follow-ups asked under its answer.
      && addColumnIfMissing("agent_tasks", "session", "TEXT") && addColumnIfMissing("agent_tasks", "follow_ups", "TEXT")
      // The display the frame was captured from (displays.id); NULL for frames from before this was kept.
      && addColumnIfMissing("frames", "display_id", "INTEGER REFERENCES displays(id)")
      && addCaptionEngine()
      // The apps a line of speech came from (playing it, or recording the microphone); NULL for older lines.
      && addColumnIfMissing("captions", "apps", "TEXT")
      // The name of the microphone a line was recorded from; NULL for system audio and older lines.
      && addColumnIfMissing("captions", "microphone", "TEXT")
      && addSegmentDisplay()
      // (A summary of the timeline, by five minutes, briefly kept: its triggers and tables go.)
      && exec("""
        DROP TRIGGER IF EXISTS main.frames_timeline_ai; DROP TRIGGER IF EXISTS main.frames_timeline_ad;
        DROP TRIGGER IF EXISTS main.frames_timeline_au; DROP TABLE IF EXISTS timeline_buckets; DROP TABLE IF EXISTS timeline_dirty;
        """)
  }

  /// The text on screen as it was first kept: each distinct line once, full-text indexed, and a
  /// span for each stretch of time it was on screen at a place.
  private static let textTables = """
      CREATE TABLE IF NOT EXISTS lines(
        id INTEGER PRIMARY KEY,
        hash TEXT NOT NULL UNIQUE,
        text TEXT NOT NULL
      );
      CREATE VIRTUAL TABLE IF NOT EXISTS lines_fts USING fts5(
        text, content='lines', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
      );
      \(linesInserted);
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
      -- Keep the frequently extended end out of the index: otherwise each unchanged screen
      -- dirties pages scattered across the entire history. Endpoints still commit every frame.
      \(spansByLine);
      DROP INDEX IF EXISTS spans_line_times;
      DROP INDEX IF EXISTS spans_line;
    """

  /// The index a search goes by: each line's spans. (Also made again after a bulk load, which drops it.)
  private static let spansByLine = "CREATE INDEX IF NOT EXISTS spans_line_start ON line_spans(line_id, segment_id, start)"
  /// Puts each new line in the full-text index. (Also made again after a bulk load, which drops it.)
  private static let linesInserted = """
    CREATE TRIGGER IF NOT EXISTS lines_ai AFTER INSERT ON lines BEGIN
      INSERT INTO lines_fts(rowid, text) VALUES (new.id, new.text);
    END
    """

  /// `captions.engine`; every line from before it was kept came from SFSpeechRecognizer (the only
  /// engine then), so those say so.
  private func addCaptionEngine() -> Bool {
    let has = query("SELECT 1 FROM pragma_table_info('captions') WHERE name = 'engine'", []) { _ in true }.first ?? false
    if has { return true }
    return exec("ALTER TABLE captions ADD COLUMN engine TEXT")
      && exec("UPDATE captions SET engine = 'SFSpeechRecognizer' WHERE engine IS NULL")
  }

  /// `segments.display_id`: the display a recording is of (each is of one), so Playback across several screens
  /// doesn't look it up through the frames every time it opens. Filled in from the frames when it's added.
  private func addSegmentDisplay() -> Bool {
    let has = query("SELECT 1 FROM pragma_table_info('segments') WHERE name = 'display_id'", []) { _ in true }.first ?? false
    if has { return true }
    return exec("ALTER TABLE segments ADD COLUMN display_id INTEGER REFERENCES displays(id)")
      && exec("""
        UPDATE segments SET display_id =
          (SELECT f.display_id FROM main.frames f WHERE f.segment_id = segments.id AND f.display_id IS NOT NULL LIMIT 1)
        """)
  }

  /// SQL for "this segment (`s`) isn't one of these paths" (the segments still being written), with a
  /// placeholder per path.
  static func notAmong(_ paths: [String]) -> String {
    paths.isEmpty ? "1" : "s.path NOT IN (" + paths.map { _ in "?" }.joined(separator: ",") + ")"
  }

  /// Adds a column to a table made before it existed.
  private func addColumnIfMissing(_ table: String, _ column: String, _ type: String) -> Bool {
    let has = query("SELECT 1 FROM pragma_table_info(?) WHERE name = ?", [table, column]) { _ in true }.first ?? false
    return has || exec("ALTER TABLE \(table) ADD COLUMN \(column) \(type)")
  }

  // MARK: Frames & context

  /// Records a captured frame (OCR pending). Returns the frame row id.
  @discardableResult
  /// `input`: mouse input since the previous frame (JSON); stored as JSONB where SQLite has it.
  func insertFrame(segmentPath: String, segmentStart: TimeInterval, index: Int, time: TimeInterval,
                   context: AppContext?, input: String? = nil, display: DisplayInfo? = nil) -> Int64? {
    onQueue {
      guard let segID = segmentID(path: segmentPath, start: segmentStart) else { return nil }
      let ctxID = context.flatMap { $0.isEmpty ? nil : contextID($0) }
      let dispID = display.flatMap { displayRowID($0) }
      // (The recording's display, set by its first frame that has one.)
      if let dispID, !segmentsWithDisplay.contains(segID) {
        run("UPDATE segments SET display_id = ? WHERE id = ? AND display_id IS NULL", [dispID, segID])
        segmentsWithDisplay.insert(segID)
      }
      let w = context?.windowFrame
      if storeMode == .packs {
        return packsInsertFrame(segmentID: segID, index: index, time: time, contextID: ctxID, input: input, window: w, displayID: dispID)
      }
      // Persist the high-water mark even when every frame is deleted. Queued OCR writes keep
      // their original IDs and must never be able to address a subsequently captured frame.
      guard let frameID = queryOne("UPDATE frame_id_sequence SET value=max(value,coalesce((SELECT max(id) FROM frames),0))+1 WHERE slot=1 RETURNING value", [], { int64($0, 0) }) else { return nil }
      run(supportsJSONB
            ? "INSERT OR IGNORE INTO frames(id, segment_id, frame_index, time, context_id, input, win_x, win_y, win_w, win_h, display_id) VALUES (?,?,?,?,?,jsonb(?),?,?,?,?,?)"
            : "INSERT OR IGNORE INTO frames(id, segment_id, frame_index, time, context_id, input, win_x, win_y, win_w, win_h, display_id) VALUES (?,?,?,?,?,?,?,?,?,?,?)",
          [frameID, segID, index, time, ctxID, input,
           w.map { Double($0.minX) }, w.map { Double($0.minY) }, w.map { Double($0.width) }, w.map { Double($0.height) },
           dispID])
      recentInsertFrame(id: frameID, segmentID: segID, index: index, time: time, contextID: ctxID, input: input, window: w, displayID: dispID)
      return queryOne("SELECT id FROM frames WHERE segment_id=? AND frame_index=?", [segID, index]) { int64($0, 0) }
    }
  }

  /// Segments whose display has been set (on the queue).
  private var segmentsWithDisplay = Set<Int64>()

  /// Rows of `displays` already looked up, by everything stored in them (so a renamed or renumbered
  /// display gets its row updated once).
  private var displayRows: [DisplayInfo: Int64] = [:]

  /// The `displays` row for a display, added or brought up to date. On the database queue.
  private func displayRowID(_ d: DisplayInfo) -> Int64? {
    if let id = displayRows[d] { return id }
    guard run("""
      INSERT INTO displays(uuid, cg_id, name) VALUES (?,?,?)
      ON CONFLICT(uuid) DO UPDATE SET cg_id = excluded.cg_id, name = excluded.name
      """, [d.uuid, Int64(d.cgID), d.name]),
      let id = queryOne("SELECT id FROM displays WHERE uuid=?", [d.uuid], { int64($0, 0) })
    else { return nil }
    displayRows[d] = id
    return id
  }

  private func contextID(_ c: AppContext) -> Int64? {
    let windowsJSON = (try? JSONEncoder().encode(c.windows)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    // (The document and time zone are only part of the key when there is one, so existing contexts keep
    // their hashes.)
    let key = [c.app, c.bundleID, c.window, c.url].map { $0 ?? "" }.joined(separator: "\u{1}") + "\u{1}" + windowsJSON
      + (c.document.map { "\u{1}" + $0 } ?? "") + (c.timeZone.map { "\u{1}tz:" + $0 } ?? "")
    let hash = Self.hash(key)
    if let id = queryOne("SELECT id FROM contexts WHERE hash=?", [hash], { int64($0, 0) }) { return id }
    // On failure there's no new row: don't hand back the ID of whatever was inserted last.
    guard run("INSERT INTO contexts(hash, app, bundle_id, window, url, windows_json, document, time_zone) VALUES (?,?,?,?,?,?,?,?)",
              [hash, c.app, c.bundleID, c.window, c.url, windowsJSON, c.document, c.timeZone])
    else { return nil }
    return sqlite3_last_insert_rowid(db)
  }

  /// OCR'd frames with no recorded context (e.g. the app info read timed out), for inference.
  func framesNeedingInference(limit: Int) -> [(frameID: Int64, segmentID: Int64, time: TimeInterval)] {
    onQueue {
      query("""
        SELECT id, segment_id, time FROM frames
        WHERE context_id IS NULL AND ocr_state IN (1, 3)
        ORDER BY segment_id, time LIMIT ?
        """, [limit]) { (int64($0, 0), int64($0, 1), double($0, 2)) }
    }
  }

  /// Attaches a context to frames. nil records "couldn't tell" so the frame isn't retried.
  func setContext(frameIDs: [Int64], _ context: AppContext?) {
    onQueue {
      guard let ctxID = contextID(context ?? AppContext()) else { return }
      if storeMode == .packs {
        packsSetContext(frameIDs: frameIDs, contextID: ctxID)
        return
      }
      exec("BEGIN")
      for id in frameIDs { run("UPDATE frames SET context_id=? WHERE id=?", [ctxID, id]) }
      recentSetContext(frameIDs: frameIDs, contextID: ctxID)
      exec("COMMIT")
    }
  }

  struct AppSample: Sendable {
    let time: TimeInterval
    let app: String?
    let bundleID: String?
    let url: String?
  }

  /// Every segment with its frames' capture times in video order, oldest segment first. This is
  /// the only record of when each video frame was captured.
  func segmentFrameTimes() -> [(path: String, times: [TimeInterval])] {
    if let reader { return reader.segmentFrameTimes() }
    return onQueue {
      if storeMode == .packs { return segmentFrames(afterID: 0, bothFiles: true).segments.map { ($0.path, $0.times) } }
      var out: [(path: String, times: [TimeInterval])] = []
      var currentID: Int64 = -1
      for (id, path, t) in query("""
        SELECT s.id, s.path, f.time FROM frames f JOIN segments s ON s.id = f.segment_id
        ORDER BY s.start, s.id, f.frame_index
        """, [], { (int64($0, 0), string($0, 1) ?? "", double($0, 2)) }) {
        if id != currentID {
          out.append((path, []))
          currentID = id
        }
        out[out.count - 1].times.append(t)
      }
      return out
    }
  }

  /// Recent candidates without materializing every frame in the library. First-frame time, rather
  /// than the original segment start, preserves ordering after a prefix has been deleted.
  func recentSegmentPaths(limit: Int, offset: Int = 0) -> [String] {
    if let reader { return reader.recentSegmentPaths(limit: limit, offset: offset) }
    guard limit > 0 else { return [] }
    return onQueue {
      // The recordings whose first frame is latest. Working out every recording's first frame and sorting them took
      // 2.4 s at 20,000 recordings, holding the connection (Playback's first reads waited behind it as it opened,
      // which closes a recording and so starts this). Instead: back from the newest frame, by the time index, a
      // chunk at a time, each recording met has its first frame looked up; no recording not met yet can come before
      // the `want`th best once the frames go back past its first frame (all of such a recording's frames are older).
      let want = offset + limit
      var first: [Int64: TimeInterval] = [:]
      func best() -> [(id: Int64, first: TimeInterval)] {
        first.map { ($0.key, $0.value) }.sorted { $0.first != $1.first ? $0.first > $1.first : $0.id > $1.id }
      }
      // (The `want`th best first frame so far: frames older than it can't bring in a recording that comes before it.)
      var cutoff = -Double.greatestFiniteMagnitude
      for table in framesTables {
        var before = Double.greatestFiniteMagnitude
        walk: while true {
          let rows = query("SELECT time, segment_id FROM \(table) WHERE time < ? ORDER BY time DESC LIMIT 2000", [before]) {
            (double($0, 0), int64($0, 1))
          }
          for (t, id) in rows {
            if t < cutoff { break walk }
            before = t
            if first[id] == nil {
              first[id] = firstFrameTimeLocked(segment: id)
              let ranked = best()
              if ranked.count >= want { cutoff = ranked[want - 1].first }
            }
          }
          if rows.count < 2000 { break }
        }
      }
      let ids = best().dropFirst(offset).prefix(limit).map(\.id)
      let paths = Dictionary(query("SELECT id, path FROM segments WHERE id IN (SELECT value FROM json_each(?))", [Self.jsonList(ids)]) {
        (int64($0, 0), string($0, 1) ?? "")
      }, uniquingKeysWith: { a, _ in a })
      return ids.compactMap { paths[$0] }
    }
  }

  /// A recording's first frame's time (in either of the index's files), on the queue.
  private func firstFrameTimeLocked(segment id: Int64) -> TimeInterval {
    framesTables.compactMap { table in
      queryOne("SELECT time FROM \(table) WHERE segment_id = ? ORDER BY frame_index LIMIT 1", [id]) { double($0, 0) }
    }.min() ?? -.greatestFiniteMagnitude
  }


  /// One segment's frames from `firstIndex` on, in video order.
  struct SegmentFrames {
    var id: Int64
    var path: String
    var firstIndex: Int
    var times: [TimeInterval]
  }

  /// Frames whose row id is above `afterID` (0: every frame), grouped by segment, oldest segment
  /// first, with the highest row id among them (nil if there are none).
  func segmentFrames(afterID: Int64) -> (segments: [SegmentFrames], maxID: Int64?) {
    if let reader { return reader.segmentFrames(afterID: afterID) }
    return onQueue { segmentFrames(afterID: afterID, bothFiles: storeMode == .packs && afterID == 0) }
  }

  /// On the queue. `bothFiles` (every frame, in `.packs`): the index's table and the open
  /// recordings' are each listed in its own order and put together (through the view of both, the
  /// whole of the first would be read before any of it could be put in order).
  private func segmentFrames(afterID: Int64, bothFiles: Bool) -> (segments: [SegmentFrames], maxID: Int64?) {
    // (Each segment's path read once, not with each of its frames: a string per frame is most of the cost.)
    let paths = Dictionary(query("SELECT id, path FROM main.segments", []) { (int64($0, 0), string($0, 1) ?? "") },
                           uniquingKeysWith: { a, _ in a })
    if bothFiles {
      var all: [(start: Double, frames: SegmentFrames)] = []
      var maxID: Int64?
      for table in hasRecent ? ["main.frames", "recent.frames"] : ["main.frames"] {
        for (id, t, index, row, start) in query("""
          SELECT s.id, f.time, f.frame_index, f.id, s.start FROM \(table) f JOIN main.segments s ON s.id = f.segment_id
          \(table == "recent.frames" ? "WHERE s.sealed <> 1" : "") ORDER BY s.start, s.id, f.frame_index
          """, [], { (int64($0, 0), double($0, 1), Int(int64($0, 2)), int64($0, 3), double($0, 4)) }) {
          if all.last?.frames.id != id { all.append((start, SegmentFrames(id: id, path: paths[id] ?? "", firstIndex: index, times: []))) }
          all[all.count - 1].frames.times.append(t)
          maxID = max(maxID ?? row, row)
        }
      }
      return (all.sorted { ($0.start, $0.frames.id) < ($1.start, $1.frames.id) }.map(\.frames), maxID)
    }
    do {
      var out: [SegmentFrames] = []
      var maxID: Int64?
      // (Listing everything walks the segments in order, with no sort; the few new ones are found by id.)
      let sql = afterID > 0
        ? """
          SELECT s.id, f.time, f.frame_index, f.id FROM frames f JOIN segments s ON s.id = f.segment_id
          WHERE f.id > ? ORDER BY s.start, s.id, f.frame_index
          """
        : """
          SELECT s.id, f.time, f.frame_index, f.id FROM frames f JOIN segments s ON s.id = f.segment_id
          ORDER BY s.start, s.id, f.frame_index
          """
      for (id, t, index, row) in query(sql, afterID > 0 ? [afterID] : [], {
        (int64($0, 0), double($0, 1), Int(int64($0, 2)), int64($0, 3))
      }) {
        if out.last?.id != id { out.append(SegmentFrames(id: id, path: paths[id] ?? "", firstIndex: index, times: [])) }
        out[out.count - 1].times.append(t)
        maxID = max(maxID ?? row, row)
      }
      return (out, maxID)
    }
  }

  // MARK: Playback's window (it holds only the recordings around where it is)

  /// Every frame of the recordings with a frame between `lo` and `hi` (whole recordings, so their frame numbers and
  /// times are complete), in the same form and order as `segmentFrames`.
  func framesAround(from lo: TimeInterval, to hi: TimeInterval) -> [SegmentFrames] {
    if let reader { return reader.framesAround(from: lo, to: hi) }
    return onQueue {
      // (In `.packs`, each of the two files the frames are in on its own, put together after: through the view of
      // both, SQLite makes an index of its rows each time.)
      // (`main.frames` the table in either way of storing: in `.packs`, `frames` is the view.)
      let tables = storeMode == .packs && hasRecent ? ["main.frames", "recent.frames"] : ["main.frames"]
      var all: [(start: Double, frames: SegmentFrames)] = []
      for table in tables {
        // The index's own frames (not the open recordings', a few thousand without these indexes): the recordings with
        // frames in the range found by the index of times, and their frames read from the index of each recording's
        // times, never the table, a recording's frames being numbered in the order they were taken, one after another.
        // (Left to itself SQLite found the recordings by looking into that second index once for every recording in the
        // library, 20,000: 17,000 pages read, 70 MB, over a second when they weren't in memory; now 3,700.)
        let sql = table == "recent.frames"
          ? """
            SELECT s.id, s.path, f.time, f.frame_index, s.start FROM recent.frames f JOIN main.segments s ON s.id = f.segment_id
            WHERE f.segment_id IN (SELECT DISTINCT segment_id FROM recent.frames WHERE time BETWEEN ? AND ?) AND s.sealed <> 1
            ORDER BY s.start, s.id, f.frame_index
            """
          : """
            WITH segs AS MATERIALIZED (
              SELECT s.id, s.path, s.start,
                (SELECT frame_index FROM \(table) x WHERE x.segment_id = s.id ORDER BY frame_index LIMIT 1) AS first
              FROM main.segments s
              WHERE s.id IN (SELECT segment_id FROM \(table) INDEXED BY frames_time WHERE time BETWEEN ? AND ?))
            SELECT segs.id, segs.path, f.time, segs.first, segs.start
            FROM segs JOIN \(table) f INDEXED BY frames_seg_time ON f.segment_id = segs.id
            ORDER BY segs.start, segs.id, f.time
            """
        for (id, path, t, index, start) in query(sql, [lo, hi], {
          (int64($0, 0), string($0, 1) ?? "", double($0, 2), Int(int64($0, 3)), double($0, 4))
        }) {
          if all.last?.frames.id != id { all.append((start, SegmentFrames(id: id, path: path, firstIndex: index, times: []))) }
          all[all.count - 1].frames.times.append(t)
        }
      }
      return all.sorted { ($0.start, $0.frames.id) < ($1.start, $1.frames.id) }.map(\.frames)
    }
  }

  /// Every frame's time from `since` on, in order (the per-day activity is worked out from them).
  func frameTimes(since: TimeInterval) -> [TimeInterval] {
    if let reader { return reader.frameTimes(since: since) }
    return onQueue {
      // (In `.packs`, each of the two files on its own, in order by its time index, then merged: through the view of
      // both, millions of times are sorted.)
      guard storeMode == .packs, hasRecent else {
        return query("SELECT time FROM frames WHERE time >= ? ORDER BY time", [since]) { double($0, 0) }
      }
      let main = query("SELECT time FROM main.frames WHERE time >= ? ORDER BY time", [since]) { double($0, 0) }
      let open = query("""
        SELECT r.time FROM recent.frames r WHERE r.time >= ?
        AND NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1) ORDER BY r.time
        """, [since]) { double($0, 0) }
      guard !open.isEmpty else { return main }
      var out: [TimeInterval] = []
      out.reserveCapacity(main.count + open.count)
      var i = 0, j = 0
      while i < main.count || j < open.count {
        if j == open.count || (i < main.count && main[i] <= open[j]) { out.append(main[i]); i += 1 } else { out.append(open[j]); j += 1 }
      }
      return out
    }
  }

  /// How many frames were captured from `lo` to `hi`.
  func frameCount(from lo: TimeInterval, to hi: TimeInterval) -> Int {
    if let reader { return reader.frameCount(from: lo, to: hi) }
    return onQueue { queryOne("SELECT count(*) FROM frames WHERE time BETWEEN ? AND ?", [lo, hi]) { Int(int64($0, 0)) } ?? 0 }
  }

  /// The time of the frame `offset` frames after the oldest (the oldest is 0), if there are that many.
  func frameTime(atOffset offset: Int) -> TimeInterval? {
    if let reader { return reader.frameTime(atOffset: offset) }
    return onQueue { queryOne("SELECT time FROM frames ORDER BY time LIMIT 1 OFFSET ?", [max(0, offset)]) { double($0, 0) } }
  }

  /// The recordings with frames from `lo` to `hi`: each one's path, how many of its frames are in the range, and how
  /// many it has (what deleting the range frees is worked out from them and the files' sizes).
  func recordingShares(from lo: TimeInterval, to hi: TimeInterval) -> [(path: String, inRange: Int, total: Int)] {
    if let reader { return reader.recordingShares(from: lo, to: hi) }
    return onQueue {
      query("""
        SELECT s.path, sum(f.time BETWEEN ? AND ?), count(*) FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.segment_id IN (SELECT DISTINCT segment_id FROM frames WHERE time BETWEEN ? AND ?) GROUP BY s.id
        """, [lo, hi, lo, hi]) { (string($0, 0) ?? "", Int(int64($0, 1)), Int(int64($0, 2))) }
    }
  }

  /// A display's latest frame at or before `time` (its recording's path, the frame's number in it, and when it was
  /// captured), for Playback across several screens when it isn't among the frames Playback holds.
  func latestFrame(ofDisplay uuid: String, atOrBefore time: TimeInterval) -> (path: String, index: Int, time: TimeInterval)? {
    if let reader { return reader.latestFrame(ofDisplay: uuid, atOrBefore: time) }
    return onQueue {
      // (Its latest few recordings that started by then, newest first; the frame in the first that has one.)
      let recordings = query("""
        SELECT s.id, s.path FROM segments s JOIN displays d ON d.id = s.display_id
        WHERE d.uuid = ? AND s.start <= ? ORDER BY s.start DESC LIMIT 4
        """, [uuid, time]) { (int64($0, 0), string($0, 1) ?? "") }
      for (id, path) in recordings {
        if let f = queryOne("""
          SELECT frame_index, time FROM frames WHERE segment_id = ? AND time <= ? ORDER BY time DESC LIMIT 1
          """, [id, time], { (Int(int64($0, 0)), double($0, 1)) }) {
          return (path, f.0, f.1)
        }
      }
      return nil
    }
  }

  /// The displays with recordings started since `since` (their UUIDs).
  func displaysRecorded(since: TimeInterval) -> Set<String> {
    if let reader { return reader.displaysRecorded(since: since) }
    return onQueue {
      Set(query("""
        SELECT DISTINCT d.uuid FROM segments s JOIN displays d ON d.id = s.display_id WHERE s.start >= ?
        """, [since]) { string($0, 0) ?? "" })
    }
  }

  /// When the oldest frame was captured.
  func firstFrameTime() -> TimeInterval? {
    if let reader { return reader.firstFrameTime() }
    return onQueue {
      // (In `.packs`: the oldest of each of the two the frames are in, by its index.)
      queryOne(storeMode == .packs && hasRecent
                 ? "SELECT min(t) FROM (SELECT min(time) AS t FROM main.frames UNION ALL SELECT min(time) FROM recent.frames)"
                 : "SELECT min(time) FROM frames", []) { optionalDouble($0, 0) } ?? nil
    }
  }

  /// When the last frame before `time` was captured (nil if none).
  func lastFrameTime(before time: TimeInterval) -> TimeInterval? {
    if let reader { return reader.lastFrameTime(before: time) }
    // (In this form the time index is walked back from `time`; max() with the bound can read every frame.)
    return onQueue { queryOne("SELECT time FROM frames WHERE time < ? ORDER BY time DESC LIMIT 1", [time]) { double($0, 0) } }
  }

  /// When the `n`th frame before `time` (`n` = 1: the last one before it) was captured, by the time index; nil if
  /// there aren't that many. (In `.packs` the sealed recordings' alone: a view of both would sort them.)
  func frameTime(_ n: Int, before time: TimeInterval) -> TimeInterval? {
    if let reader { return reader.frameTime(n, before: time) }
    return onQueue {
      queryOne("SELECT time FROM \(storeMode == .packs ? "main.frames" : "frames") WHERE time < ? ORDER BY time DESC LIMIT 1 OFFSET ?",
               [time, max(0, n - 1)]) { double($0, 0) }
    }
  }

  /// When the `n`th frame after `time` was captured; nil if there aren't that many (or, in `.packs`, that many sealed).
  func frameTime(_ n: Int, after time: TimeInterval) -> TimeInterval? {
    if let reader { return reader.frameTime(n, after: time) }
    return onQueue {
      queryOne("SELECT time FROM \(storeMode == .packs ? "main.frames" : "frames") WHERE time > ? ORDER BY time LIMIT 1 OFFSET ?",
               [time, max(0, n - 1)]) { double($0, 0) }
    }
  }

  /// When the newest frame was captured.
  func lastFrameTime() -> TimeInterval? {
    if let reader { return reader.lastFrameTime() }
    return onQueue {
      // (In `.packs`: the newest of each of the two the frames are in, by its index.)
      queryOne(storeMode == .packs && hasRecent
                 ? "SELECT max(t) FROM (SELECT max(time) AS t FROM main.frames UNION ALL SELECT max(time) FROM recent.frames)"
                 : "SELECT max(time) FROM frames", []) { optionalDouble($0, 0) } ?? nil
    }
  }

  /// When the first frame after `time` was captured (nil if none).
  func firstFrameTime(after time: TimeInterval) -> TimeInterval? {
    if let reader { return reader.firstFrameTime(after: time) }
    return onQueue { queryOne("SELECT time FROM frames WHERE time > ? ORDER BY time LIMIT 1", [time]) { double($0, 0) } }
  }

  /// Capture times of one segment's frames, in video order.
  func frameTimes(segmentPath: String) -> [TimeInterval] {
    onQueue {
      // (The recording first, then its frames from each of the index's files: joined through the view of both, this
      // took up to half a second.)
      guard let id = queryOne("SELECT id FROM segments WHERE path = ?", [segmentPath], { int64($0, 0) }) else { return [] }
      return framesTables.flatMap { table in
        query("SELECT frame_index, time FROM \(table) WHERE segment_id = ?", [id]) { (int64($0, 0), double($0, 1)) }
      }.sorted { $0.0 < $1.0 }.map(\.1)
    }
  }

  /// Each video with frames in a time range: how many of its frames are in it, and how many it has.
  func segmentFrameCounts(from: TimeInterval, to: TimeInterval) -> [(path: String, inRange: Int, total: Int)] {
    onQueue {
      query("""
        SELECT s.path, COUNT(*), (SELECT COUNT(*) FROM frames f2 WHERE f2.segment_id = s.id)
        FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.time BETWEEN ? AND ? GROUP BY s.id
        """, [from, to]) { (string($0, 0) ?? "", Int(int64($0, 1)), Int(int64($0, 2))) }
    }
  }

  /// The frontmost app/URL at every frame in a time range, oldest first.
  func appSamples(from: TimeInterval, to: TimeInterval) -> [AppSample] {
    if let reader { return reader.appSamples(from: from, to: to) }
    return onQueue {
      query("""
        SELECT f.time, c.app, c.bundle_id, c.url FROM frames f LEFT JOIN contexts c ON c.id = f.context_id
        WHERE f.time BETWEEN ? AND ? ORDER BY f.time
        """, [from, to]) { AppSample(time: double($0, 0), app: string($0, 1), bundleID: string($0, 2), url: string($0, 3)) }
    }
  }

  /// Registers a finished segment's frames in one go, if it isn't known yet. (Live capture adds
  /// frames one at a time with `insertFrame`; this is for tools and tests.)
  func addSegment(path: String, start: TimeInterval, times: [TimeInterval]) {
    onQueue {
      if queryOne("SELECT 1 FROM segments WHERE path=?", [path], { _ in true }) == true { return }
      if storeMode == .packs {
        if let segID = segmentID(path: path, start: start) { packsAddSegment(segmentID: segID, times: times) }
        return
      }
      exec("BEGIN")
      if let segID = segmentID(path: path, start: start) {
        for (i, t) in times.enumerated() {
          run("INSERT OR IGNORE INTO frames(segment_id, frame_index, time) VALUES (?,?,?)", [segID, i, t])
        }
        recentCopyFrames(segmentID: segID)
      }
      exec("COMMIT")
    }
  }

  // MARK: Importing

  /// A frame of a recording made by something else (an import): when it was captured, what was in
  /// front, and the text on screen. `boxes` nil: its text wasn't read; it waits for OCR like any
  /// frame there was no time for.
  struct ImportedFrame: Sendable {
    var time: TimeInterval
    var context: AppContext?
    var boxes: [TextBox]?
  }

  /// Adds a finished recording made elsewhere, whole: `frames` are the video's frames in order
  /// (frame N of the file at `path`, capture times increasing), stored as if each had been captured
  /// and read here in turn, so text that stays on screen becomes one span. All of it or none. False
  /// if the path is already known (nothing changes) or it couldn't be written.
  /// `settled`: not looked through for inactive stretches later (that would re-encode the video).
  @discardableResult
  func importSegment(path: String, frames: [ImportedFrame], settled: Bool = true) -> Bool {
    guard let first = frames.first else { return false }
    // (Frames from the past, among the ones there are: what counts on frames only ever being
    // added at the end, a list of them or a count kept up as they come, starts over.)
    let from = frames.map(\.time).min() ?? first.time
    structureChanged(from: from)
    defer { structureChanged(from: from) }
    return onQueue {
      if queryOne("SELECT 1 FROM segments WHERE path=?", [path], { _ in true }) == true { return false }
      if storeMode == .packs {
        guard let segID = segmentID(path: path, start: first.time) else { return false }
        var contexts: [Int64?] = []
        var last: (context: AppContext, id: Int64?)?
        for f in frames {
          guard let c = f.context, !c.isEmpty else {
            contexts.append(nil)
            continue
          }
          if last?.context != c { last = (c, contextID(c)) }
          contexts.append(last?.id)
        }
        return packsImportSegment(segmentID: segID, frames: frames, contexts: contexts, settled: settled)
      }
      // (A savepoint: a transaction of its own, or a part of the bulk load's that can be undone alone.)
      exec("SAVEPOINT imported")
      var ok = true
      defer {
        // (A rolled-back line's id means nothing.)
        if !ok { lineIDs.removeAll() } else if lineIDs.count > 200_000 { lineIDs.removeAll(keepingCapacity: true) }
      }
      func undo() {
        ok = false
        exec("ROLLBACK TO imported")
        exec("RELEASE imported")
      }
      guard let segID = segmentID(path: path, start: first.time),
        // Frame ids: a run of them above the high-water mark (see insertFrame).
        let base = queryOne("SELECT max(value, coalesce((SELECT max(id) FROM frames), 0)) FROM frame_id_sequence WHERE slot=1", [], { int64($0, 0) }),
        run("UPDATE frame_id_sequence SET value=? WHERE slot=1", [base + Int64(frames.count)])
      else {
        undo()
        return false
      }
      importingSegment = segID
      defer { importingSegment = nil }
      // (Frames in a row mostly share their context: it's looked up when it changes.)
      var lastContext: (context: AppContext, id: Int64?)?
      for (i, f) in frames.enumerated() {
        var ctxID: Int64?
        if let c = f.context, !c.isEmpty {
          if let last = lastContext, last.context == c {
            ctxID = last.id
          } else {
            ctxID = contextID(c)
            lastContext = (c, ctxID)
          }
        }
        ok = run("INSERT INTO frames(id, segment_id, frame_index, time, context_id, ocr_state) VALUES (?,?,?,?,?,?)",
                 [base + Int64(i) + 1, segID, i, f.time, ctxID, f.boxes == nil ? 0 : OCRState.done.rawValue]) && ok
        if let boxes = f.boxes { addLines(segmentID: segID, time: f.time, boxes: boxes) }
      }
      flushSpans(segmentID: segID)
      openSpans[segID] = nil
      openSpansLastTime[segID] = nil
      if settled { ok = run("UPDATE segments SET compacted=1 WHERE id=?", [segID]) && ok }
      guard ok, exec("RELEASE imported") else {
        undo()
        return false
      }
      return true
    }
  }

  /// When there are recordings: each one's stretch of time (its first frame to its last), those
  /// no more than `gap` seconds apart as one. In order.
  func recordedStretches(joining gap: TimeInterval) -> [ClosedRange<TimeInterval>] {
    if let reader { return reader.recordedStretches(joining: gap) }
    let spans = onQueue {
      query("SELECT min(time), max(time) FROM frames GROUP BY segment_id", []) { (double($0, 0), double($0, 1)) }
    }.sorted { $0.0 < $1.0 }
    var out: [ClosedRange<TimeInterval>] = []
    for span in spans {
      if let last = out.last, span.0 - last.upperBound <= gap {
        out[out.count - 1] = last.lowerBound...max(last.upperBound, span.1)
      } else {
        out.append(span.0...max(span.0, span.1))
      }
    }
    return out
  }

  /// When the recording at `path` starts, if there is one.
  func segmentStart(path: String) -> TimeInterval? {
    onQueue { queryOne("SELECT start FROM segments WHERE path=?", [path]) { double($0, 0) } }
  }

  /// Around adding a great many recordings at once (an import). Adding them the way capturing does
  /// gets slower the more there are, for two reasons, both measured importing a real library of 2.3
  /// million frames:
  /// - Each `INSERT INTO lines` runs the trigger that puts the line in the full-text index, under a
  ///   savepoint of its own, and FTS5 writes what it's holding to disk at every savepoint: each new
  ///   line becomes an index segment of one line, to be merged with the rest right away. (86% of the
  ///   time by the 1,200th video, which took sixteen times as long as the first.)
  /// - Each span goes into `spans_line_start` at its line's place, anywhere in an index that's soon
  ///   far bigger than the page cache: a page read, and later written, for nearly every span. (At 1.3
  ///   million frames, over a third of the time was reading those pages, and the rate had fallen
  ///   from 2,500 frames a second to under 300.)
  /// So while it's on:
  /// - the trigger is dropped, and new lines go into the full-text index together, at each
  ///   `bulkCommit` (one statement, so FTS5 writes segments of its usual size);
  /// - `spans_line_start` is dropped, and made again at the end in one sorted pass (nothing reads
  ///   it meanwhile: a recording being imported has its spans in memory);
  /// - everything is one transaction, committed when `bulkCommit` is called (every few hundred
  ///   recordings), and more of the file is kept in memory.
  /// Nothing else may write the index meanwhile, and searches wait for the end. If the process dies
  /// before `bulkLoading(false)`, what was added since the last `bulkCommit` is gone (lines and their
  /// index entries are committed together), and the trigger and the index are made again the next
  /// time the database is opened (the index takes a minute or two for a library that size).
  func bulkLoading(_ on: Bool) {
    onQueue {
      if storeMode == .packs {
        // (Each recording is sealed as it's added, in transactions of its own: only more room to work in.)
        exec("PRAGMA cache_size = -\(on ? min(1 << 30, Int(ProcessInfo.processInfo.physicalMemory / 8)) / 1024 : 2000)")
        return
      }
      if on {
        let cache = min(1 << 30, Int(ProcessInfo.processInfo.physicalMemory / 8))
        exec("PRAGMA cache_size = -\(cache / 1024)")
        exec("PRAGMA wal_autocheckpoint = 16384")
        exec("DROP TRIGGER IF EXISTS lines_ai")
        exec("DROP INDEX IF EXISTS spans_line_start")
        bulkIndexedLine = queryOne("SELECT coalesce(max(id), 0) FROM lines", []) { int64($0, 0) } ?? 0
        exec("BEGIN")
      } else {
        indexBulkLines()
        exec("COMMIT")
        exec(Self.linesInserted)
        exec(Self.spansByLine)
        exec("PRAGMA wal_checkpoint(TRUNCATE)")
        exec("PRAGMA cache_size = -2000")
        exec("PRAGMA wal_autocheckpoint = 1000")
        exec("PRAGMA analysis_limit = 400")
        exec("PRAGMA optimize = 0x10002")
      }
    }
  }

  /// During a bulk load: makes what's been added so far permanent.
  func bulkCommit() {
    onQueue {
      if storeMode == .packs { return }
      indexBulkLines()
      exec("COMMIT")
      exec("BEGIN")
    }
  }

  /// The newest line that's in the full-text index, during a bulk load.
  private var bulkIndexedLine: Int64 = 0

  /// Puts the lines added since the last time in the full-text index. Call on queue.
  private func indexBulkLines() {
    guard let newest = queryOne("SELECT coalesce(max(id), 0) FROM lines", [], { int64($0, 0) }), newest > bulkIndexedLine else { return }
    run("INSERT INTO lines_fts(rowid, text) SELECT id, text FROM lines WHERE id > ?", [bulkIndexedLine])
    bulkIndexedLine = newest
  }

  /// Picks the newest finished segment that has fast-read frames, deletes its fast text, and
  /// marks those frames pending so the backlog re-reads them at full quality. False if none.
  func requeueFastSegment(excluding active: [String] = []) -> Bool {
    onQueue {
      if storeMode == .packs { return packsRequeueFastSegment(excluding: active) }
      guard let segID = queryOne("""
        SELECT f.segment_id FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.ocr_state = 3 AND \(Self.notAmong(active)) ORDER BY f.time DESC LIMIT 1
        """, active, { int64($0, 0) })
      else { return false }
      openSpans[segID] = nil
      exec("BEGIN")
      let lines = Set(query("SELECT DISTINCT line_id FROM line_spans WHERE segment_id=? AND fast=1", [segID]) { int64($0, 0) })
      run("DELETE FROM line_spans WHERE segment_id=? AND fast=1", [segID])
      run("UPDATE frames SET ocr_state=0 WHERE segment_id=? AND ocr_state=3", [segID])
      cleanupOrphans(lines: lines, contexts: [])
      recentRequeueFast(segmentID: segID)
      exec("COMMIT")
      textChanged(in: segID)
      return true
    }
  }

  func fastCount() -> Int {
    onQueue { queryOne("SELECT count(*) FROM frames WHERE ocr_state=3", []) { Int(int64($0, 0)) } ?? 0 }
  }

  func retryFailed() {
    onQueue {
      if storeMode != .packs { exec("UPDATE frames SET ocr_state=0 WHERE ocr_state=2") }
      recentRetryFailed()
    }
  }

  /// True if that frame (matched by ID and capture time, since IDs can be reused) still waits for OCR.
  func isPending(frameID: Int64, time: TimeInterval) -> Bool {
    onQueue {
      queryOne("SELECT 1 FROM frames WHERE id=? AND ocr_state=0 AND abs(time - ?) < 0.002", [frameID, time]) { _ in true } ?? false
    }
  }

  /// Where a frame waiting for OCR is now (its number changes when its segment is edited).
  func pendingFrame(id: Int64) -> PendingFrame? {
    onQueue { pendingFrameLocked(id: id) }
  }

  private func pendingFrameLocked(id: Int64) -> PendingFrame? {
    queryOne("""
      SELECT f.id, s.path, f.frame_index, f.time FROM frames f JOIN segments s ON s.id = f.segment_id
      WHERE f.id = ? AND f.ocr_state = 0
      """, [id]) {
      PendingFrame(id: int64($0, 0), segmentPath: string($0, 1) ?? "", frameIndex: Int(int64($0, 2)), time: double($0, 3))
    }
  }

  /// Every segment's relative path.
  func segmentPaths() -> [String] {
    onQueue { query("SELECT path FROM segments", []) { string($0, 0) ?? "" } }
  }

  func markFailed(frameID: Int64, ifPending expected: PendingFrame? = nil) {
    onQueue {
      if let expected, expected.id != frameID || pendingFrameLocked(id: frameID) != expected { return }
      if storeMode != .packs { run("UPDATE frames SET ocr_state=2 WHERE id=?", [frameID]) }
      recentSetState(frameID: frameID, 2)
    }
  }

  // MARK: Line spans (writes)

  struct OpenSpan {
    let id: Int64
    var start: Double
    var end: Double
    let x: Double, y: Double
    var dirty = false
    var startDirty = false
    /// From fast recognition; only extended by fast frames (so it can be replaced wholesale).
    var fast = false
  }

  /// Recently touched spans per segment and line, so consecutive frames rarely hit the database
  /// to find what to extend. Rebuilt from the database on a miss (e.g. frames OCR'd out of order).
  var openSpans: [Int64: [Int64: [OpenSpan]]] = [:]
  var openSpansLastTime: [Int64: Double] = [:]
  /// The segment `importSegment` is adding right now (new in its transaction), if any.
  private var importingSegment: Int64?
  private var lineIDs: [String: Int64] = [:]

  /// Stores a frame's OCR output: extends the spans of lines still on screen, starts spans for
  /// new or moved lines, and marks the frame indexed.
  func setText(frameID: Int64, boxes: [TextBox], fast: Bool = false, ifPending expected: PendingFrame? = nil) {
    onQueue {
      // Backfill can finish after a deletion, renumbering or on-demand read. Validate on the writer
      // queue together with the write so a separate check cannot race another database operation.
      if let expected, expected.id != frameID || pendingFrameLocked(id: frameID) != expected { return }
      if storeMode == .packs {
        packsSetText(frameID: frameID, boxes: boxes, fast: fast)
        // (Read in full: the Accessibility text kept for that has been merged in, or wasn't there.)
        if !fast { dropKeptAXTextLocked(frameID: frameID) }
        return
      }
      guard let (segID, t) = queryOne("SELECT segment_id, time FROM frames WHERE id=?", [frameID], { (int64($0, 0), double($0, 1)) })
      else { return }
      exec("BEGIN")
      if t < (openSpansLastTime[segID] ?? .infinity) { splitSpans(at: t, segmentID: segID) }
      addLines(segmentID: segID, time: t, boxes: boxes, fast: fast)
      flushSpans(segmentID: segID)
      run("UPDATE frames SET ocr_state=? WHERE id=?", [fast ? OCRState.doneFast.rawValue : OCRState.done.rawValue, frameID])
      recentSetText(frameID: frameID, boxes: boxes, fast: fast)
      if !fast { dropKeptAXTextLocked(frameID: frameID) }
      exec("COMMIT")
      textChanged(in: segID)
      pruneOpenSpans(keeping: segID, now: t)
    }
  }

  /// Stores a full read of one frame, made because someone is looking at it (Playback paused on it),
  /// in place of whatever fast read it had; frames around it keep theirs until the backlog gets to
  /// them. False if the frame is gone or was already read in full.
  @discardableResult
  func setFullText(segmentPath: String, frameIndex: Int, boxes: [TextBox]) -> Bool {
    onQueue {
      if storeMode == .packs { return packsSetFullText(segmentPath: segmentPath, frameIndex: frameIndex, boxes: boxes) }
      guard let (id, segID, t, state) = queryOne("""
        SELECT f.id, f.segment_id, f.time, f.ocr_state FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex], { (int64($0, 0), int64($0, 1), double($0, 2), int64($0, 3)) }),
        state != Int64(OCRState.done.rawValue)
      else { return false }
      let before = queryOne("SELECT max(time) FROM frames WHERE segment_id=? AND time<?", [segID, t - 0.001]) { optionalDouble($0, 0) } ?? nil
      let after = queryOne("SELECT min(time) FROM frames WHERE segment_id=? AND time>?", [segID, t + 0.001]) { optionalDouble($0, 0) } ?? nil
      // The spans kept in memory are from before this: they're read again when next needed.
      flushSpans(segmentID: segID)
      openSpans[segID] = nil
      openSpansLastTime[segID] = nil
      exec("BEGIN")
      // The lines this frame had end before it and start again after it.
      struct Span { var id: Int64, line: Int64, start: Double, end: Double, x: Double, y: Double, w: Double, h: Double, fast: Int64 }
      let covering = query("""
        SELECT id, line_id, start, end, x, y, w, h, fast FROM line_spans WHERE segment_id=? AND start<=? AND end>=?
        """, [segID, t + 0.001, t - 0.001]) {
        Span(id: int64($0, 0), line: int64($0, 1), start: double($0, 2), end: double($0, 3), x: double($0, 4), y: double($0, 5),
             w: double($0, 6), h: double($0, 7), fast: int64($0, 8))
      }
      var gone = Set<Int64>()
      for s in covering {
        let earlier = s.start < t - 0.001 ? before : nil, later = s.end > t + 0.001 ? after : nil
        switch (earlier, later) {
        case let (b?, a?):
          run("UPDATE line_spans SET end=? WHERE id=?", [b, s.id])
          run("INSERT INTO line_spans(line_id, segment_id, start, end, x, y, w, h, fast) VALUES (?,?,?,?,?,?,?,?,?)",
              [s.line, segID, a, s.end, s.x, s.y, s.w, s.h, s.fast])
        case let (b?, nil): run("UPDATE line_spans SET end=? WHERE id=?", [b, s.id])
        case let (nil, a?): run("UPDATE line_spans SET start=? WHERE id=?", [a, s.id])
        case (nil, nil):
          run("DELETE FROM line_spans WHERE id=?", [s.id])
          gone.insert(s.line)
        }
      }
      addLines(segmentID: segID, time: t, boxes: boxes)
      flushSpans(segmentID: segID)
      openSpans[segID] = nil
      openSpansLastTime[segID] = nil
      run("UPDATE frames SET ocr_state=? WHERE id=?", [OCRState.done.rawValue, id])
      cleanupOrphans(lines: gone, contexts: [])
      recentSetText(frameID: id, boxes: boxes, fast: false)
      exec("COMMIT")
      textChanged(in: segID)
      return true
    }
  }

  /// Call on queue.
  private func splitSpans(at t: Double, segmentID: Int64) {
    // An older frame may arrive after a span was extended across it. Remove that
    // assumption before adding what this frame actually contains (including no text).
    let covering = query("SELECT id,start,end FROM line_spans WHERE segment_id=? AND start<? AND end>?", [segmentID, t, t]) {
      (int64($0, 0), double($0, 1), double($0, 2))
    }
    guard !covering.isEmpty else { return }
    flushSpans(segmentID: segmentID)
    openSpans[segmentID] = nil
    openSpansLastTime[segmentID] = nil
    for (id, start, end) in covering {
      let before = queryOne("SELECT max(time) FROM frames WHERE segment_id=? AND time<? AND time>=?", [segmentID, t, start]) { double($0, 0) } ?? start
      let after = queryOne("SELECT min(time) FROM frames WHERE segment_id=? AND time>? AND time<=?", [segmentID, t, end]) { double($0, 0) } ?? end
      run("INSERT INTO line_spans(line_id,segment_id,start,end,x,y,w,h,fast) SELECT line_id,segment_id,?,end,x,y,w,h,fast FROM line_spans WHERE id=?", [after, id])
      run("UPDATE line_spans SET end=? WHERE id=?", [before, id])
    }
  }

  /// Call on queue.
  private func addLines(segmentID segID: Int64, time t: Double, boxes: [TextBox], fast: Bool = false) {
    var claimed = Set<Int64>()
    // A span can extend to the nearest indexed neighbor, but never across an indexed
    // frame outside that span. Resolve these barriers once, not for every OCR line.
    let before = queryOne("SELECT max(time) FROM frames WHERE segment_id=? AND time<? AND ocr_state IN (1,3)", [segID, t]) { optionalDouble($0, 0) } ?? nil
    let after = queryOne("SELECT min(time) FROM frames WHERE segment_id=? AND time>? AND ocr_state IN (1,3)", [segID, t]) { optionalDouble($0, 0) } ?? nil
    for b in boxes {
      let text = b.text.trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty, let lineID = lineID(text) else { continue }
      let cx = Double(b.rect.minX), cy = Double(b.rect.minY)

      if openSpans[segID]?[lineID] == nil {
        // Not seen recently in this segment: load any span this sighting could continue. (A recording
        // being imported has none but what's been added since it began, and those are all in memory.)
        openSpans[segID, default: [:]][lineID] = segID == importingSegment ? [] : query("""
          SELECT id, start, end, x, y, fast FROM line_spans
          WHERE line_id=? AND segment_id=? AND end >= ? AND start <= ?
          """, [lineID, segID, t - Self.spanGap, t + Self.spanGap]) {
          OpenSpan(id: int64($0, 0), start: double($0, 1), end: double($0, 2), x: double($0, 3), y: double($0, 4),
                   fast: int64($0, 5) != 0)
        }
      }
      var spans = openSpans[segID]![lineID]!
      let matching = spans.indices.filter { index in
        let s = spans[index]
        return !claimed.contains(s.id) && s.fast == fast
          && abs(s.x - cx) < 0.003 && abs(s.y - cy) < 0.005  // ~5 px at 1080p: a moved line starts a new span
          && t >= s.start - Self.spanGap && t <= s.end + Self.spanGap
          && (t >= s.start || after.map { $0 >= s.start } != false)
          && (t <= s.end || before.map { $0 <= s.end } != false)
      }
      if let i = matching.first {
        // A newly read middle frame can join two previously separate sightings.
        for j in matching.dropFirst() {
          spans[i].startDirty = spans[i].startDirty || spans[j].start < spans[i].start
          spans[i].start = min(spans[i].start, spans[j].start)
          spans[i].end = max(spans[i].end, spans[j].end)
          spans[i].dirty = true
          run("DELETE FROM line_spans WHERE id=?", [spans[j].id])
        }
        if t < spans[i].start || t > spans[i].end {
          spans[i].startDirty = spans[i].startDirty || t < spans[i].start
          spans[i].start = min(spans[i].start, t)
          spans[i].end = max(spans[i].end, t)
          spans[i].dirty = true
        }
        claimed.insert(spans[i].id)
        for j in matching.dropFirst().reversed() { spans.remove(at: j) }
      } else {
        run("INSERT INTO line_spans(line_id, segment_id, start, end, x, y, w, h, fast) VALUES (?,?,?,?,?,?,?,?,?)",
            [lineID, segID, t, t, cx, cy, Double(b.rect.width), Double(b.rect.height), fast ? 1 : 0])
        let id = sqlite3_last_insert_rowid(db)
        spans.append(OpenSpan(id: id, start: t, end: t, x: cx, y: cy, fast: fast))
        claimed.insert(id)
      }
      openSpans[segID]![lineID] = spans
    }
    openSpansLastTime[segID] = max(openSpansLastTime[segID] ?? t, t)
  }

  private func flushSpans(segmentID segID: Int64) {
    guard var bySeg = openSpans[segID] else { return }
    for (lineID, spans) in bySeg {
      var updated = spans
      for i in updated.indices where updated[i].dirty {
        // Merely mentioning start in SET makes SQLite maintain its indexes, even when unchanged.
        if updated[i].startDirty {
          run("UPDATE line_spans SET start=?, end=? WHERE id=?", [updated[i].start, updated[i].end, updated[i].id])
        } else {
          run("UPDATE line_spans SET end=? WHERE id=?", [updated[i].end, updated[i].id])
        }
        updated[i].dirty = false
        updated[i].startDirty = false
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
    guard run("INSERT INTO lines(hash, text) VALUES (?,?)", [h, text]) else { return nil }
    let id = sqlite3_last_insert_rowid(db)
    lineIDs[text] = id
    return id
  }

  // MARK: Deleting

  /// Deletes frames captured in [from, to] from one segment, trims line spans to the frames that
  /// remain, and renumbers frames to match the rewritten video.
  func deleteFrames(segmentPath: String, from: TimeInterval, to: TimeInterval) {
    structureChanged(from: from)
    defer { structureChanged(from: from) }
    onQueue {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return }
      if storeMode == .packs {
        packsDeleteFrames(segmentID: segID, from: from, to: to)
        return
      }
      openSpans[segID] = nil
      let sealedBefore = sealedBeforeEdit(segID)
      defer { sealedRecordingEdited(segID, before: sealedBefore, stretches: [(from, to)], collapsed: false) }
      exec("BEGIN")
      let ctxs = contextIDs(segmentID: segID, from: from, to: to)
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
      cleanupOrphans(lines: Set(affected.map(\.line)), contexts: ctxs)
      recentDeleteFrames(segmentID: segID, from: from, to: to)
      exec("COMMIT")
    }
  }

  /// Drops rows for segments under a deleted folder or file (relative path prefix).
  /// One segment per transaction, so indexing and searches can run in between on a big delete.
  func deleteSegments(pathPrefix: String) {
    let ids = onQueue {
      query("SELECT id FROM segments WHERE substr(path, 1, length(?)) = ?", [pathPrefix, pathPrefix]) { int64($0, 0) }
    }
    structureChanged()
    defer { structureChanged() }
    for segID in ids {
      onQueue {
        if storeMode == .packs {
          packsDeleteSegment(segID)
          return
        }
        openSpans[segID] = nil
        exec("BEGIN")
        let lines = Set(query("SELECT DISTINCT line_id FROM line_spans WHERE segment_id=?", [segID]) { int64($0, 0) })
        let ctxs = contextIDs(segmentID: segID)
        sealedRecordingDeleted(segID)
        recentClear(segmentID: segID)
        run("DELETE FROM frames WHERE segment_id=?", [segID])
        run("DELETE FROM segments WHERE id=?", [segID])  // spans, bookmarks and idle periods cascade
        cleanupOrphans(lines: lines, contexts: ctxs)
        exec("COMMIT")
      }
    }
  }

  /// Deletes the given lines and contexts if nothing refers to them anymore. Only the candidates
  /// are checked (rows touched by a delete), so this stays cheap however large the index gets.
  private func cleanupOrphans(lines: Set<Int64>, contexts: Set<Int64>) {
    exec("CREATE TEMP TABLE IF NOT EXISTS orphan_lines(id INTEGER PRIMARY KEY)")
    exec("CREATE TEMP TABLE IF NOT EXISTS orphan_contexts(id INTEGER PRIMARY KEY)")
    for id in lines { run("INSERT OR IGNORE INTO orphan_lines(id) VALUES (?)", [id]) }
    for id in contexts { run("INSERT OR IGNORE INTO orphan_contexts(id) VALUES (?)", [id]) }
    exec("""
      DELETE FROM lines WHERE id IN (SELECT id FROM orphan_lines)
        AND NOT EXISTS (SELECT 1 FROM line_spans WHERE line_id = lines.id)
      """)
    exec("""
      DELETE FROM contexts WHERE id IN (SELECT id FROM orphan_contexts)
        AND NOT EXISTS (SELECT 1 FROM frames WHERE context_id = contexts.id)
      """)
    exec("DELETE FROM orphan_lines")
    exec("DELETE FROM orphan_contexts")
    if !lines.isEmpty { lineIDs.removeAll() }
  }

  func contextIDs(segmentID: Int64, from: Double = -.infinity, to: Double = .infinity) -> Set<Int64> {
    Set(query("SELECT DISTINCT context_id FROM frames WHERE segment_id=? AND time BETWEEN ? AND ? AND context_id IS NOT NULL",
              [segmentID, max(from, -1e12), min(to, 1e12)]) { int64($0, 0) })
  }

  // MARK: Reads

  func pendingFrames(limit: Int, excludingSegments active: [String] = []) -> [PendingFrame] {
    onQueue {
      query("""
        SELECT f.id, s.path, f.frame_index, f.time FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE f.ocr_state = 0 AND \(Self.notAmong(active)) ORDER BY f.time DESC LIMIT ?
        """, active + [limit]) {
        PendingFrame(id: int64($0, 0), segmentPath: string($0, 1) ?? "", frameIndex: Int(int64($0, 2)), time: double($0, 3))
      }
    }
  }

  /// A time interval where every query word was on screen, with the lines that matched.
  struct MatchInterval {
    var start: Double
    var end: Double
    var segmentID: Int64
    var lineIDs: [Int64]
  }

  /// Intervals when all words of the query were on screen at once. The rarest word is looked up first:
  /// once it has narrowed things to a few places, the other words are only checked there (so a long
  /// query costs about what its rarest word does, not a full lookup for each "to" and "the").
  /// `since`: only in segments from this one on (the recent ones: a first, quick look), else everywhere.
  func textIntervals(_ allTerms: [String], since: Int64? = nil, cancelled: () -> Bool = { false }) -> [MatchInterval] {
    if storeMode == .packs { return packsTextIntervals(allTerms, since: since, cancelled: cancelled) }
    var seen = Set<String>()
    let unique = allTerms.filter { seen.insert($0).inserted }  // ("to be or not to be": each word once)
    let plan = Self.plan(unique)
    // How many lines have each word, counted only up to a cap (it's the order that matters).
    let words = plan.words.count < 2 ? plan.words : plan.words.map { term -> (String, Int64) in
      (term, queryOne("SELECT count(*) FROM (SELECT 1 FROM lines_fts WHERE lines_fts MATCH ? LIMIT ?)",
                      ["\"\(term)\"*", Self.rarityCap]) { int64($0, 0) } ?? 0)
    }.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.count > $1.0.count }.map(\.0)
    // What's looked up: the lines where the query's words gather (if it has small words), then each word.
    let lookups: [(match: String, word: String?)] = (plan.gathered.map { [($0, nil)] } ?? [])
      + words.map { ("\"\($0)\"*", $0) }  // (terms are letters and digits only)
    var result: [MatchInterval]?
    for (n, lookup) in lookups.enumerated() {
      if cancelled() { return [] }
      if let current = result, current.count <= Self.narrowLimit, lookup.word != nil {
        return narrowed(current, to: lookups[n...].compactMap(\.word), cancelled: cancelled)
      }
      let match = lookup.match
      // Every time the word was on screen, oldest first, across the whole history (a common word is on
      // hundreds of thousands of lines: none are left out, however old). Merged as they're read into one
      // stretch per time it was on screen, however many lines had it: that keeps what's held small, and
      // each further word would otherwise multiply the pairs (a screenful of lines with every word made
      // tens of gigabytes of them).
      var merging = Coalescer()
      var read = 0
      // (The recent segments' spans are read by segment, a few thousand each, not by matching line.)
      forEach(since == nil ? """
        SELECT start, end, segment_id, line_id FROM line_spans
        WHERE line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH ?)
        ORDER BY start
        """ : """
        SELECT start, end, segment_id, line_id FROM line_spans INDEXED BY spans_seg
        WHERE line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH ?) AND segment_id >= ?
        ORDER BY start
        """, since.map { [match, $0] } ?? [match]) { st in
        merging.add(MatchInterval(start: double(st, 0), end: double(st, 1), segmentID: int64(st, 2), lineIDs: [int64(st, 3)]))
        read += 1
        return read % 8192 != 0 || !cancelled()
      }
      if cancelled() { return [] }
      let spans = merging.out
      if spans.isEmpty { return [] }
      guard let current = result else {
        result = spans
        continue
      }
      result = Self.intersect(current, spans)
      if result!.isEmpty { return [] }
    }
    return result ?? []
  }

  /// How a query's words are looked for in the text on screen. Small words ("to", "is", "the":
  /// `MatchWords.small`) are on every screen, so a frame that merely has each of them somewhere isn't a
  /// match:
  /// - none of them, or a query of one word: every word on screen at once, anywhere (`words`);
  /// - one small word among others ("the invoice"): it's left out;
  /// - several: besides the other words, some line must have most of the query's words close together
  ///   (`gathered`: an index query for such lines; three of "to be or not", in any order, with a word or
  ///   two between), so the phrase is found and not every screenful of prose.
  static func plan(_ unique: [String]) -> (gathered: String?, words: [String]) {
    let small = unique.count > 1 ? unique.filter(MatchWords.small.contains) : []
    guard !small.isEmpty else { return (nil, unique) }
    let others = unique.filter { !MatchWords.small.contains($0) }
    guard small.count > 1 else { return (nil, others) }
    // (At most 8 words: the ways of choosing most of them multiply.)
    let among = Array(unique.prefix(8))
    let need = max(2, Int((Double(among.count) * 0.6).rounded(.up)))
    func combinations(_ from: ArraySlice<String>, _ k: Int) -> [[String]] {
      if k == 0 { return [[]] }
      guard let first = from.first, from.count >= k else { return [] }
      return combinations(from.dropFirst(), k - 1).map { [first] + $0 } + combinations(from.dropFirst(), k)
    }
    let near = combinations(among[...], need).map { words in
      "NEAR(" + words.map { MatchWords.small.contains($0) ? "\"\($0)\"" : "\"\($0)\"*" }.joined(separator: " ") + ", \(among.count + 2))"
    }
    return (near.joined(separator: " OR "), others)
  }

  /// Fewer places than this: the remaining words are checked there, not looked up across the history.
  nonisolated(unsafe) static var narrowLimit = 400
  private static let rarityCap = 3000

  /// The overlap of every pair of intervals in the same segment (both lists sorted by start).
  private static func intersect(_ current: [MatchInterval], _ spans: [MatchInterval]) -> [MatchInterval] {
    var out: [MatchInterval] = []
    var j0 = 0
    for a in current {
      while j0 < spans.count, spans[j0].end < a.start - 0.001 && spans[j0].start < a.start { j0 += 1 }
      var j = j0
      while j < spans.count, spans[j].start <= a.end + 0.001 {
        let b = spans[j]
        // (Within the millisecond allowed, one can end at a frame and the other begin at the next, if
        // those are that close: nothing in common, and a stretch that ended before it began can't be a range.)
        let start = max(a.start, b.start), end = min(a.end, b.end)
        if b.end >= a.start - 0.001, b.segmentID == a.segmentID, start <= end {
          out.append(MatchInterval(start: start, end: end, segmentID: a.segmentID, lineIDs: lines(a.lineIDs, b.lineIDs)))
        }
        j += 1
      }
    }
    return out.sorted { $0.start < $1.start }
  }

  /// `candidates` cut down to when every one of `terms` was on screen too, by reading the lines that
  /// were on screen during each candidate (a word matches as in the index: the start of a word).
  private func narrowed(_ candidates: [MatchInterval], to terms: [String], cancelled: () -> Bool) -> [MatchInterval] {
    let wanted = terms.map { Array(Self.folded($0).utf8) }
    var has: [Int64: [Bool]] = [:]  // line → which of the words it has
    func words(of line: Int64) -> [Bool] {
      if let known = has[line] { return known }
      let text = (queryOne("SELECT text FROM lines WHERE id=?", [line]) { string($0, 0) } ?? nil) ?? ""
      let found = Self.wordStarts(in: text, of: wanted)
      has[line] = found
      return found
    }
    var out: [MatchInterval] = []
    for (segment, group) in Dictionary(grouping: candidates, by: \.segmentID) {
      if cancelled() { return [] }
      // Everything on screen in this segment over the candidates' whole stretch, once.
      let from = group.map(\.start).min() ?? 0, to = group.map(\.end).max() ?? 0
      let onScreen: [MatchInterval] = query("""
        SELECT start, end, line_id FROM line_spans WHERE segment_id = ? AND start <= ? AND end >= ? ORDER BY start
        """, [segment, to + 0.001, from - 0.001]) { MatchInterval(start: double($0, 0), end: double($0, 1), segmentID: segment, lineIDs: [int64($0, 2)]) }
      var current = group.sorted { $0.start < $1.start }
      for n in wanted.indices {
        current = Self.intersect(current, Self.coalesce(onScreen.filter { words(of: $0.lineIDs[0])[n] }))
        if current.isEmpty { break }
      }
      out += current
    }
    return out.sorted { $0.start < $1.start }
  }

  /// Which of `words` (lowercase UTF-8) start a word of `text`, as the index's prefix match would say.
  static func wordStarts(in text: String, of words: [[UInt8]]) -> [Bool] { PackStore.wordStarts(in: text, of: words) }

  /// Lowercased, without accents: how the index compares words.
  private static func folded(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
  }

  /// The most matching lines kept for a stretch (enough to show; the rest only cost memory).
  private static let linesKept = 8

  private static func lines(_ a: [Int64], _ b: [Int64]) -> [Int64] {
    var out = a
    for id in b where out.count < linesKept && !out.contains(id) { out.append(id) }
    return out
  }

  /// Spans (given in order of start) with those of a segment that overlap merged into one: disjoint
  /// within a segment, still in order of start.
  private struct Coalescer {
    private(set) var out: [MatchInterval] = []
    private var last: [Int64: Int] = [:]  // segment → index in `out` of its latest stretch

    mutating func add(_ iv: MatchInterval) {
      if let i = last[iv.segmentID], iv.start <= out[i].end + 0.001 {
        if iv.end > out[i].end {
          out[i].end = iv.end
          out[i].lineIDs = TextDatabase.lines(iv.lineIDs, out[i].lineIDs)  // (the lines on screen latest, first)
        } else {
          out[i].lineIDs = TextDatabase.lines(out[i].lineIDs, iv.lineIDs)
        }
      } else {
        last[iv.segmentID] = out.count
        out.append(iv)
      }
    }
  }

  private static func coalesce(_ spans: [MatchInterval]) -> [MatchInterval] {
    var c = Coalescer()
    for iv in spans { c.add(iv) }
    return c.out
  }

  /// Merges intervals that are within `gap` of each other.
  func group(_ intervals: [MatchInterval], gap: Double) -> [MatchInterval] {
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

  /// Full-text search over screen text and app/window/URL: results, newest first (one per stretch of
  /// time the match was on screen), and when it was on screen, for the timeline. One pass over the index.
  /// `cancelled`: asked now and then; once true the search is given up (and returns nothing).
  /// `early`: given what the most recent recordings alone turn up, as soon as that's known (a fraction
  /// of the time the whole history takes for a common word), when there's older history still to read;
  /// what's returned in the end replaces it.
  func searchAll(_ raw: String, limit: Int = 300, cancelled: @escaping () -> Bool = { false },
                 early: (((hits: [SearchHit], ranges: [ClosedRange<TimeInterval>])) -> Void)? = nil)
    -> (hits: [SearchHit], ranges: [ClosedRange<TimeInterval>])
  {
    if let searchReader = searchReader ?? reader {
      return searchReader.searchAll(raw, limit: limit, cancelled: cancelled, early: early)
    }
    let terms = Self.queryTerms(raw)
    guard let match = Self.ftsQuery(raw) else { return ([], []) }
    let urlPart = Self.urlPart(raw)
    return onQueue {
      // (A search waiting behind another may already be out of date: one keystroke later.)
      if cancelled() { return ([], []) }
      if let early, storeMode != .packs, let since = recentSegmentsFloor() {
        let recent = searchLocked(terms: terms, match: match, urlPart: urlPart, limit: limit, since: since, cancelled: cancelled)
        if cancelled() { return ([], []) }
        early(recent)
      }
      return searchLocked(terms: terms, match: match, urlPart: urlPart, limit: limit, since: nil, cancelled: cancelled)
    }
  }

  /// How many of the newest segments the first, quick look of a search covers.
  nonisolated(unsafe) static var recentSegments = 150

  /// The oldest of the `recentSegments` newest segments, if there are older ones still (else nil: a
  /// quick look would be the whole search).
  private func recentSegmentsFloor() -> Int64? {
    guard let floor = (queryOne("SELECT id FROM segments ORDER BY id DESC LIMIT 1 OFFSET ?", [Self.recentSegments - 1]) { int64($0, 0) }),
      (queryOne("SELECT 1 FROM segments WHERE id < ? LIMIT 1", [floor]) { int64($0, 0) }) != nil
    else { return nil }
    return floor
  }

  private func searchLocked(terms: [String], match: String, urlPart: String?, limit: Int, since: Int64?, cancelled: () -> Bool)
    -> (hits: [SearchHit], ranges: [ClosedRange<TimeInterval>])
  {
    do {
      // (A search waiting behind another may already be out of date: one keystroke later.)
      if cancelled() { return ([], []) }
      let textIntervals = textIntervals(terms, since: since, cancelled: cancelled)
      if cancelled() { return ([], []) }
      if since == nil { compareWithPacks(terms: terms, legacy: textIntervals) }
      // Every frame of a matching app, window or page, oldest first, across the whole history (an app's
      // name matches every frame of it). Frames a few seconds apart are merged as they're read.
      var ctxFrames: [MatchInterval] = []
      var read = 0
      forEach("""
        SELECT f.time, f.segment_id FROM frames f
        WHERE f.context_id IN (SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ?
                               UNION SELECT id FROM contexts WHERE url LIKE ? ESCAPE '\\')
          AND f.segment_id >= ?
        ORDER BY f.time
        """, [match, urlPart.map(Self.likePattern), since ?? 0]) { st in
        let t = double(st, 0)
        if let n = ctxFrames.indices.last, t - ctxFrames[n].end <= Self.rangeGap {
          ctxFrames[n].end = t
          ctxFrames[n].segmentID = int64(st, 1)
        } else {
          ctxFrames.append(MatchInterval(start: t, end: t, segmentID: int64(st, 1), lineIDs: []))
        }
        read += 1
        return read % 8192 != 0 || !cancelled()
      }

      if cancelled() { return ([], []) }
      var hits: [SearchHit] = []
      let textGroups = group(textIntervals, gap: Self.resultGap)
      for g in textGroups.reversed().prefix(limit) {
        guard let frame = frameAt(segmentID: g.segmentID, time: g.end) else { continue }
        let placed = storeMode == .packs ? packsPlacedBoxes(segmentID: g.segmentID, time: g.end) : []
        let onScreen = storeMode == .packs ? placed.map(\.box) : boxesLocked(segmentID: g.segmentID, time: g.end)
        let lines = storeMode == .packs ? Self.linesMatching(terms, among: placed)
          : g.lineIDs.compactMap { id in queryOne("SELECT text FROM lines WHERE id=?", [id]) { string($0, 0) } ?? nil }
        let preview = Self.preview(lines: lines, terms: terms, onScreen: onScreen)
        var hit = SearchHit(segmentPath: frame.path, frameIndex: frame.index, start: g.start, time: g.end,
                            app: frame.app, window: frame.window, url: frame.url,
                            snippet: Self.mark(preview, terms: terms), matchedContext: false)
        hit.bundleID = frame.bundleID
        // A bookmark made during this stretch whose region's text contains the query.
        hit.bookmarkTime = query("""
          SELECT time, text FROM bookmarks WHERE segment_id = ? AND time BETWEEN ? AND ? ORDER BY time DESC
          """, [g.segmentID, g.start - 0.5, g.end + 0.5]) { (double($0, 0), string($0, 1)?.lowercased() ?? "") }
          .first { b in terms.allSatisfy { b.1.contains($0) } }?.0
        hits.append(hit)
      }

      // App name, window title or URL.
      let textRanges = textGroups.map { ($0.start - 1)...($0.end + 1) }
      for g in group(ctxFrames, gap: Self.resultGap).reversed().prefix(limit) {
        // Already covered by a screen-text result.
        if textRanges.contains(where: { $0.overlaps(g.start...g.end) }) { continue }
        guard let frame = frameAt(segmentID: g.segmentID, time: g.end) else { continue }
        let label = frame.url.flatMap { u in urlPart.flatMap { u.lowercased().contains($0) ? u : nil } }
          ?? [frame.window, frame.url].compactMap { $0 }.first { s in terms.allSatisfy { s.lowercased().contains($0) } }
          ?? frame.window ?? frame.url ?? frame.app ?? ""
        var hit = SearchHit(segmentPath: frame.path, frameIndex: frame.index, start: g.start, time: g.end,
                            app: frame.app, window: frame.window, url: frame.url,
                            snippet: Self.mark(label, terms: terms), matchedContext: true)
        hit.bundleID = frame.bundleID
        hits.append(hit)
      }
      // Something said in the Mac's audio. Lines said close together are one result.
      var captionGroups: [(start: Double, end: Double, text: String)] = []
      forEach("""
        SELECT c.start, c.end, c.text FROM captions_fts JOIN captions c ON c.id = captions_fts.rowid
        WHERE captions_fts MATCH ? ORDER BY c.start DESC
        """, [match]) { st in  // newest first
        let c = (start: double(st, 0), end: double(st, 1), text: string(st, 2) ?? "")
        if var g = captionGroups.last, g.start - c.end <= Self.resultGap {
          g.start = c.start
          g.text = c.text      // the earliest line of the stretch
          captionGroups[captionGroups.count - 1] = g
        } else if captionGroups.count < limit {
          captionGroups.append(c)
        } else {
          return false         // enough results: older ones wouldn't be shown
        }
        return true
      }
      var captionIntervals: [MatchInterval] = []
      for g in captionGroups.prefix(limit) {
        captionIntervals.append(MatchInterval(start: g.start, end: g.end, segmentID: 0, lineIDs: []))
        // The frame on screen when it was said: the first one captured from its start on (else the
        // nearest before it), within a minute.
        let near = queryOne("""
          SELECT segment_id, time FROM frames WHERE time BETWEEN ? AND ? ORDER BY time < ?, abs(time - ?) LIMIT 1
          """, [g.start - 60, g.end + 60, g.start, g.start], { (int64($0, 0), double($0, 1)) })
        let frame = near.flatMap { frameAt(segmentID: $0.0, time: $0.1) }
        var hit = SearchHit(segmentPath: frame?.path ?? "", frameIndex: frame?.index ?? 0, start: g.start, time: near?.1 ?? g.start,
                            app: frame?.app, window: frame?.window, url: frame?.url,
                            snippet: Self.mark(Self.window(g.text, around: terms), terms: terms), matchedContext: false)
        hit.fromCaption = true
        hit.bundleID = frame?.bundleID
        hits.append(hit)
      }

      // A named transcript: its title or its summary.
      hits += meetingHits(terms: terms, cancelled: cancelled)
      // A bookmark whose note has the words: its frame, the bookmark outlined (listed with matches in bookmarked regions).
      hits += bookmarkNoteHits(terms: terms, cancelled: cancelled)

      // A search for a site's address favors the times that site itself was open, over pages that
      // merely show its name or have it inside a longer address ("groups.com" for "ups.com").
      if let site = urlPart, site.contains(".") {
        for n in hits.indices { hits[n].onSearchedSite = Self.isOnSite(hits[n].url, site) }
      }
      var seen = Set<String>()
      // Named transcripts first, then matches in bookmarked regions (they sit next to the search bar), then the
      // searched site's own pages, then the rest, each newest first.
      let deduped = Array(hits.sorted { a, b in
        if (a.item != nil) != (b.item != nil) { return a.item != nil }
        let am = a.bookmarkTime != nil, bm = b.bookmarkTime != nil
        if am != bm { return am }
        if a.onSearchedSite != b.onSearchedSite { return a.onSearchedSite }
        return a.time > b.time
      }.filter { seen.insert($0.id).inserted }.prefix(limit))
      let ranges = group(textIntervals + ctxFrames + captionIntervals, gap: Self.rangeGap).map { $0.start...$0.end }
      return (deduped, ranges)
    }
  }

  /// Bookmarks whose note has every word of the query, newest first: each its frame, with the note as the snippet.
  private func bookmarkNoteHits(terms: [String], cancelled: () -> Bool) -> [SearchHit] {
    let rows = query("SELECT segment_id, time, note FROM bookmarks WHERE note IS NOT NULL AND note != '' ORDER BY time DESC", []) {
      (segment: int64($0, 0), time: double($0, 1), note: string($0, 2) ?? "")
    }
    var hits: [SearchHit] = []
    for b in rows {
      if cancelled() { return [] }
      guard Self.hasAll(b.note, terms: terms), let f = frameAt(segmentID: b.segment, time: b.time) else { continue }
      let flat = b.note.split(whereSeparator: \.isNewline).joined(separator: " ")
      var hit = SearchHit(segmentPath: f.path, frameIndex: f.index, start: b.time, time: b.time, app: f.app, window: f.window, url: f.url,
                          snippet: "Note: " + Self.mark(Self.window(flat, around: terms), terms: terms), matchedContext: false)
      hit.bookmarkTime = b.time
      hit.bundleID = f.bundleID
      hits.append(hit)
    }
    return hits
  }

  /// Named transcripts (`meetings`) whose title or summary has every word of the query, newest first.
  private func meetingHits(terms: [String], cancelled: () -> Bool) -> [SearchHit] {
    let rows = query("SELECT start, end, title, summary FROM meetings ORDER BY start DESC", []) {
      (start: double($0, 0), end: optionalDouble($0, 1), title: string($0, 2) ?? "", summary: string($0, 3))
    }
    var hits: [SearchHit] = []
    for m in rows {
      if cancelled() { return [] }
      let summary = m.summary.map { AgentAnswer.parse($0).plainText } ?? ""
      guard let hit = Self.namedHit(title: m.title.isEmpty ? "Transcript" : m.title, text: summary, terms: terms,
                                    start: m.start, end: m.end ?? m.start, item: { .transcript(summary: !$0) })
      else { continue }
      hits.append(hit)
    }
    return hits
  }

  /// A result for something with a name (a transcript, an agent's answer, a report), if its title or text has every
  /// word of the query: the title, with where in the text it matched when the title alone doesn't. `item` is told
  /// whether the title matched.
  static func namedHit(title: String, text: String, terms: [String], start: TimeInterval, end: TimeInterval,
                       item: (Bool) -> SearchHit.Item) -> SearchHit? {
    guard !terms.isEmpty, hasAll(title + "\n" + text, terms: terms) else { return nil }
    let inTitle = hasAll(title, terms: terms)
    let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    let snippet = inTitle ? mark(title, terms: terms) : title + " — " + mark(window(flat, around: terms), terms: terms)
    var hit = SearchHit(segmentPath: "", frameIndex: 0, start: start, time: end, app: nil, window: nil, url: nil,
                        snippet: snippet, matchedContext: false)
    hit.item = item(inTitle)
    return hit
  }

  /// Whether every query term starts a word of `text` (a small word among others is that very word), ignoring case
  /// and accents, as the index matches.
  static func hasAll(_ text: String, terms: [String]) -> Bool {
    let words = searchTerms(text.folding(options: .diacriticInsensitive, locale: nil))
    let several = Set(terms).count > 1
    return terms.allSatisfy { t in
      let t = t.folding(options: .diacriticInsensitive, locale: nil)
      return words.contains { several && MatchWords.small.contains(t) ? $0 == t : $0.hasPrefix(t) }
    }
  }

  private func frameAt(segmentID: Int64, time: Double)
    -> (path: String, index: Int, app: String?, window: String?, url: String?, bundleID: String?)?
  {
    queryOne("""
      SELECT s.path, f.frame_index, c.app, c.window, c.url, c.bundle_id FROM frames f
      JOIN segments s ON s.id = f.segment_id LEFT JOIN contexts c ON c.id = f.context_id
      WHERE f.segment_id = ? AND f.time BETWEEN ? AND ? ORDER BY abs(f.time - ?) LIMIT 1
      """, [segmentID, time - 0.01, time + 0.01, time]) {
      (string($0, 0) ?? "", Int(int64($0, 1)), string($0, 2), string($0, 3), string($0, 4), string($0, 5))
    }
  }

  /// Wraps each word that starts with a query term in [brackets] for the UI to highlight.
  static func mark(_ text: String, terms: [String]) -> String {
    // (The words the yellow boxes on the frame would pick: not "together" for "to", nor a stray "not".)
    var out = "", at = text.startIndex
    for r in MatchWords.ranges(in: text, terms: terms, near: MatchWords.near(for: [text], terms: terms)) {
      out += text[at..<r.lowerBound] + "[" + text[r] + "]"
      at = r.upperBound
    }
    return out + text[at...]
  }

  /// Whether a frame's text still needs a full-quality read: not read yet (`ocr_state` 0), or read fast on
  /// battery (3). Nil if the frame isn't known.
  func awaitsFullRead(segmentPath: String, frameIndex: Int) -> Bool? {
    if let reader { return reader.awaitsFullRead(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      queryOne("""
        SELECT f.ocr_state FROM frames f JOIN segments s ON s.id = f.segment_id WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex]) { int64($0, 0) == 0 || int64($0, 0) == 3 }
    }
  }

  func boxes(segmentPath: String, frameIndex: Int) -> [TextBox] {
    if let reader { return reader.boxes(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      guard let (segID, t) = queryOne("""
        SELECT f.segment_id, f.time FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex], { (int64($0, 0), double($0, 1)) }) else { return [] }
      return boxesLocked(segmentID: segID, time: t)
    }
  }

  func boxes(segmentID: Int64, time: TimeInterval) -> [TextBox] {
    if let reader { return reader.boxes(segmentID: segmentID, time: time) }
    return onQueue { boxesLocked(segmentID: segmentID, time: time) }
  }

  private func boxesLocked(segmentID: Int64, time t: Double) -> [TextBox] {
    if storeMode == .packs { return packsBoxes(segmentID: segmentID, time: t) }
    return query("""
      SELECT l.text, s.x, s.y, s.w, s.h FROM line_spans s JOIN lines l ON l.id = s.line_id
      WHERE s.segment_id = ? AND s.start <= ? AND s.end >= ?
      """, [segmentID, t + 0.001, t - 0.001]) {
      TextBox(text: string($0, 0) ?? "", rect: CGRect(x: double($0, 1), y: double($0, 2), width: double($0, 3), height: double($0, 4)))
    }
  }

  /// The mouse input stored with a frame, as JSON text (stored as JSONB where SQLite has it), for the debug view.
  func frameInput(segmentPath: String, frameIndex: Int) -> String? {
    if let reader { return reader.frameInput(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      queryOne("""
        SELECT json(f.input) FROM frames f JOIN segments s ON s.id = f.segment_id
        WHERE s.path = ? AND f.frame_index = ? AND f.input IS NOT NULL
        """, [segmentPath, frameIndex]) { string($0, 0) } ?? nil
    }
  }

  /// Which display each recording is of (its path and the display's UUID; a recording is of one display), with the
  /// display's name: for Playback across several screens.
  func segmentDisplays() -> [(path: String, uuid: String, name: String?)] {
    if let reader { return reader.segmentDisplays() }
    return onQueue {
      query("SELECT s.path, d.uuid, d.name FROM segments s JOIN displays d ON d.id = s.display_id", []) {
        (string($0, 0) ?? "", string($0, 1) ?? "", string($0, 2))
      }
    }
  }

  /// The mouse input of a frame and of the frames on its display in the `reach` seconds before it, each as JSON text
  /// with how long before the frame it was captured (ms, ≤ 0), oldest first: what a cursor trail is drawn from.
  func inputBefore(segmentPath: String, frameIndex: Int, reach: TimeInterval) -> [(offset: Int, json: String)] {
    if let reader { return reader.inputBefore(segmentPath: segmentPath, frameIndex: frameIndex, reach: reach) }
    return onQueue {
      // (The frame first, by its recording and number; then the frames in the seconds before it, by the time index. As
      // one query joined through `frames`, in `.packs` the view of both files, it read far more: 160 ms a frame.)
      guard let c = queryOne("""
        SELECT f.time, f.display_id FROM frames f WHERE f.segment_id = (SELECT id FROM segments WHERE path = ?) AND f.frame_index = ?
        """, [segmentPath, frameIndex], { (double($0, 0), optionalInt($0, 1).map(Int64.init)) })
      else { return [] }
      return query("""
        SELECT CAST(round((time - ?) * 1000) AS INTEGER), json(input) FROM frames
        WHERE time BETWEEN ? AND ? AND display_id IS ? AND input IS NOT NULL ORDER BY time
        """, [c.0, c.0 - reach, c.0, c.1]) { (Int(int64($0, 0)), string($0, 1) ?? "") }
    }
  }

  /// The mouse's input over a stretch (`from`…`to`, Unix times) as `inputBefore` gives it: each frame's, with its
  /// offset in milliseconds from the frame at `segmentPath`/`frameIndex` (on its display). Frames to a little past `to`,
  /// as a frame holds what came before it: the caller keeps the events within the stretch.
  /// Where the pointer was between two times, as kept with the frames (in a frame's pixels: of the display it was
  /// mostly on, when there are several), for telling what was pointed at while something was said (`PointedSplit`).
  func pointerPath(from: TimeInterval, to: TimeInterval) -> [PointedSplit.Sample] {
    if let reader { return reader.pointerPath(from: from, to: to) }
    let rows: [(time: Double, display: Int64, json: String)] = onQueue {
      query("SELECT time, ifnull(display_id, 0), json(input) FROM frames WHERE time BETWEEN ? AND ? AND input IS NOT NULL ORDER BY time",
            [from, to + 10]) { (double($0, 0), int64($0, 1), string($0, 2) ?? "") }
    }
    var byDisplay: [Int64: [PointedSplit.Sample]] = [:]
    for row in rows {
      for e in InputRecorder.stored(row.json) where e.kind == .move || e.kind == .drag {
        let t = row.time + Double(e.ms) / 1000
        if t >= from, t <= to { byDisplay[row.display, default: []].append(.init(time: t, x: e.x, y: e.y)) }
      }
    }
    return (byDisplay.values.max { $0.count < $1.count } ?? []).sorted { $0.time < $1.time }
  }

  func inputSpan(segmentPath: String, frameIndex: Int, from: TimeInterval, to: TimeInterval) -> [(offset: Int, json: String)] {
    if let reader { return reader.inputSpan(segmentPath: segmentPath, frameIndex: frameIndex, from: from, to: to) }
    return onQueue {
      guard let c = queryOne("""
        SELECT f.time, f.display_id FROM frames f WHERE f.segment_id = (SELECT id FROM segments WHERE path = ?) AND f.frame_index = ?
        """, [segmentPath, frameIndex], { (double($0, 0), optionalInt($0, 1).map(Int64.init)) })
      else { return [] }
      return query("""
        SELECT CAST(round((time - ?) * 1000) AS INTEGER), json(input) FROM frames
        WHERE time BETWEEN ? AND ? AND display_id IS ? AND input IS NOT NULL ORDER BY time
        """, [c.0, from, to + 10, c.1]) { (Int(int64($0, 0)), string($0, 1) ?? "") }
    }
  }

  /// What's stored about a frame besides its text and context, for Playback's debug view (Option held).
  func frameDebugInfo(segmentPath: String, frameIndex: Int) -> [(key: String, value: String)] {
    if let reader { return reader.frameDebugInfo(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      queryOne("""
        SELECT f.id, f.time, f.ocr_state, f.context_id, f.win_x, f.win_y, f.win_w, f.win_h, d.name, f.input IS NOT NULL,
               \(storeMode == .packs ? "0" : "(SELECT count(*) FROM line_spans sp WHERE sp.segment_id = f.segment_id AND f.time BETWEEN sp.start AND sp.end)"),
               f.segment_id
        FROM frames f JOIN segments s ON s.id = f.segment_id LEFT JOIN displays d ON d.id = f.display_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex]) { st -> [(key: String, value: String)] in
        let states = [0: "not read yet", 1: "read (accurate)", 2: "read failed", 3: "read (fast, low power)"]
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        var out: [(key: String, value: String)] = [
          ("frame", "#\(int64(st, 0)) · \(segmentPath) [\(frameIndex)]"),
          ("time", f.string(from: Date(timeIntervalSince1970: double(st, 1))) + String(format: " (%.3f)", double(st, 1))),
          ("ocr", states[Int(int64(st, 2))] ?? "state \(int64(st, 2))"),
          ("text lines", String(storeMode == .packs ? packsBoxes(segmentID: int64(st, 11), time: double(st, 1)).count : Int(int64(st, 10)))),
          ("context", sqlite3_column_type(st, 3) == SQLITE_NULL ? "none" : "#\(int64(st, 3))"),
        ]
        if sqlite3_column_type(st, 4) != SQLITE_NULL {
          out.append(("window", String(format: "x %.3f y %.3f w %.3f h %.3f", double(st, 4), double(st, 5), double(st, 6), double(st, 7))))
        }
        if let d = string(st, 8) { out.append(("display", d)) }
        out.append(("input", int64(st, 9) != 0 ? "recorded" : "none"))
        return out
      } ?? []
    }
  }

  /// The front window's bounds on the nearest frame of the same recording where it was a full-size window
  /// (not a download or find bar): where the browser's window is when a frame's front window is a strip.
  func nearestLargeWindow(segmentPath: String, frameIndex: Int) -> CGRect? {
    if let reader { return reader.nearestLargeWindow(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      // (The recording first, then the nearest such frame either side in each of the index's files, by its index of
      // frame numbers: joined through the view of both, every frame in the library was read, up to 1.3 s.)
      guard let id = queryOne("SELECT id FROM segments WHERE path = ?", [segmentPath], { int64($0, 0) }) else { return nil }
      var best: (distance: Int, rect: CGRect)?
      for table in framesTables {
        for (side, order) in [("<=", "DESC"), (">", "ASC")] {
          guard let found = queryOne("""
            SELECT frame_index, win_x, win_y, win_w, win_h FROM \(table)
            WHERE segment_id = ? AND frame_index \(side) ? AND win_h > 0.3 ORDER BY frame_index \(order) LIMIT 1
            """, [id, frameIndex], {
              (abs(Int(int64($0, 0)) - frameIndex), CGRect(x: double($0, 1), y: double($0, 2), width: double($0, 3), height: double($0, 4)))
            })
          else { continue }
          if best == nil || found.0 < best!.distance { best = found }
        }
      }
      return best?.rect
    }
  }

  /// How much was indexed each local day since `since` (text placements plus frames, by day "yyyy-MM-dd"):
  /// how the database's size is shared out among days in Settings › Storage.
  func indexWeightByDay(since: TimeInterval) -> [String: Int] {
    if let reader { return reader.indexWeightByDay(since: since) }
    return onQueue {
      if storeMode == .packs { return packsIndexWeightByDay(since: since) }
      var out: [String: Int] = [:]
      for (day, n) in query("""
        SELECT date(start, 'unixepoch', 'localtime'), count(*) FROM line_spans WHERE start >= ? GROUP BY 1
        UNION ALL
        SELECT date(time, 'unixepoch', 'localtime'), count(*) FROM frames WHERE time >= ? GROUP BY 1
        """, [since, since], { (string($0, 0) ?? "", Int(int64($0, 1))) }) {
        out[day, default: 0] += n
      }
      return out
    }
  }

  /// When every frame with an app or website in front was captured, oldest first; for words, every frame a search
  /// for them finds: with them on screen, or in the app's name, the window's title or the page's address.
  func frameTimes(showing target: ExclusionTarget) -> [TimeInterval] {
    if let reader { return reader.frameTimes(showing: target) }
    return onQueue {
      // (A list sorted once, repeats dropped: an app can have 1.6 million frames, slow to put in a set.)
      var times: [TimeInterval] = []
      if case .text(let raw) = target {
        guard !Self.queryTerms(raw).isEmpty else { return [] }
        for iv in textIntervals(Self.queryTerms(raw)) {
          times += query("SELECT time FROM frames WHERE segment_id=? AND time BETWEEN ? AND ?",
                         [iv.segmentID, iv.start - 0.001, iv.end + 0.001], { double($0, 0) })
        }
      }
      let contexts = contextIDs(showing: target)
      for table in framesTables where !contexts.isEmpty {
        times += query("SELECT time FROM \(table) WHERE context_id IN (SELECT value FROM json_each(?))", [Self.jsonList(contexts)], { double($0, 0) })
      }
      times.sort()
      var out: [TimeInterval] = []
      out.reserveCapacity(times.count)
      for t in times where out.last != t { out.append(t) }
      return out
    }
  }

  /// The contexts (app, window, page) whose frames show `target`: an app or site in front; for words, those a search
  /// finds by the app's name, the window's title or the page's address. On the queue.
  private func contextIDs(showing target: ExclusionTarget) -> [Int64] {
    if case .text(let raw) = target {
      guard let match = Self.ftsQuery(raw) else { return [] }
      return query("""
        SELECT rowid FROM contexts_fts WHERE contexts_fts MATCH ? UNION SELECT id FROM contexts WHERE url LIKE ? ESCAPE '\\'
        """, [match, Self.urlPart(raw).map(Self.likePattern)]) { int64($0, 0) }
    }
    return query("SELECT id, app, bundle_id, url FROM contexts", []) { st -> Int64? in
      let c = AppContext(app: string(st, 1), bundleID: string(st, 2), window: nil, url: string(st, 3))
      return target.isShown(in: c) ? int64(st, 0) : nil
    }.compactMap { $0 }
  }

  /// When what was said that a search for `raw` finds was said: each caption line with every word (as stretches to
  /// delete, with the audio then).
  func saidSpans(matching raw: String) -> [ClosedRange<TimeInterval>] {
    if let reader { return reader.saidSpans(matching: raw) }
    guard let match = Self.ftsQuery(raw) else { return [] }
    return onQueue {
      query("""
        SELECT c.start, c.end FROM captions_fts JOIN captions c ON c.id = captions_fts.rowid WHERE captions_fts MATCH ? ORDER BY c.start
        """, [match]) { double($0, 0)...max(double($0, 0), double($0, 1)) }
    }
  }

  /// Deletes the named transcripts whose title or summary has every word of `raw` (as a search finds them). Returns
  /// how many.
  @discardableResult
  func deleteMeetings(matching raw: String) -> Int {
    let terms = Self.queryTerms(raw)
    guard !terms.isEmpty else { return 0 }
    return onQueue {
      let ids = query("SELECT id, title, summary FROM meetings", []) { st -> Int64? in
        let summary = string(st, 2).map { AgentAnswer.parse($0).plainText } ?? ""
        return Self.hasAll((string(st, 1) ?? "") + "\n" + summary, terms: terms) ? int64(st, 0) : nil
      }.compactMap { $0 }
      for id in ids { run("DELETE FROM meetings WHERE id=?", [id]) }
      return ids.count
    }
  }

  /// The tables the frames are in, each read on its own (through the view of both, SQLite can't use their indexes as
  /// well). On the queue.
  private var framesTables: [String] { storeMode == .packs && hasRecent ? ["main.frames", "recent.frames"] : ["frames"] }

  /// Ids as a JSON array, for `IN (SELECT value FROM json_each(?))`: one query for thousands of them (an app can have
  /// 100,000 contexts, a window title or page each), instead of one each.
  static func jsonList(_ ids: [Int64]) -> String { "[" + ids.map(String.init).joined(separator: ",") + "]" }

  /// The recordings with a frame showing `target` (as `frameTimes(showing:)` finds them): each one's path and how many
  /// frames it has in all, for deleting them whole (Coarse).
  func recordings(showing target: ExclusionTarget) -> [(path: String, frames: Int)] {
    if let reader { return reader.recordings(showing: target) }
    return onQueue {
      var ids = Set<Int64>()
      if case .text(let raw) = target {
        let terms = Self.queryTerms(raw)
        guard !terms.isEmpty else { return [] }
        for iv in textIntervals(terms) { ids.insert(iv.segmentID) }
      }
      let contexts = contextIDs(showing: target)
      if !contexts.isEmpty {
        for table in framesTables {
          ids.formUnion(query("SELECT DISTINCT segment_id FROM \(table) WHERE context_id IN (SELECT value FROM json_each(?))",
                              [Self.jsonList(contexts)]) { int64($0, 0) })
        }
      }
      guard !ids.isEmpty else { return [] }
      // (Every recording's count at once, each of the index's files on its own: 80 ms at 2.6 million frames, where
      // one at a time through the view of both took seconds for an app in 15,000 recordings.)
      var counts: [Int64: Int] = [:]
      for table in framesTables {
        for (id, n) in query("SELECT segment_id, count(*) FROM \(table) GROUP BY segment_id", [], { (int64($0, 0), Int(int64($0, 1))) })
        where ids.contains(id) {
          counts[id, default: 0] += n
        }
      }
      return query("SELECT id, path FROM main.segments", []) { (int64($0, 0), string($0, 1) ?? "") }.compactMap { id, path in
        guard ids.contains(id), let n = counts[id] else { return nil }
        return (path, n)
      }
    }
  }

  /// App, window title and URL recorded for a frame.
  func context(segmentPath: String, frameIndex: Int) -> AppContext? {
    if let reader { return reader.context(segmentPath: segmentPath, frameIndex: frameIndex) }
    return onQueue {
      queryOne("""
        SELECT c.app, c.bundle_id, c.window, c.url, c.windows_json, c.document, f.win_x, f.win_y, f.win_w, f.win_h, c.time_zone
        FROM frames f JOIN segments s ON s.id = f.segment_id JOIN contexts c ON c.id = f.context_id
        WHERE s.path = ? AND f.frame_index = ?
        """, [segmentPath, frameIndex]) { st in
        var c = AppContext(app: string(st, 0), bundleID: string(st, 1), window: string(st, 2), url: string(st, 3),
                           document: string(st, 5))
        c.timeZone = string(st, 10)
        if let j = string(st, 4)?.data(using: .utf8) {
          c.windows = (try? JSONDecoder().decode([AppContext.VisibleWindow].self, from: j)) ?? []
        }
        if sqlite3_column_type(st, 6) != SQLITE_NULL {
          c.windowFrame = CGRect(x: double(st, 6), y: double(st, 7), width: double(st, 8), height: double(st, 9))
        }
        return c
      }
    }
  }

  /// Index progress. Frames captured in the last minute don't count as pending: live OCR normally
  /// handles them within a second or two, and counting them would make progress flicker at 99%.
  /// `pending`: not read yet. `fast`: read with fast recognition, waiting for a full-quality read.
  /// `includingLines: false` leaves the number of distinct lines at 0 (counting them reads them all).
  func stats(includingLines: Bool = true) -> (frames: Int, pending: Int, fast: Int, lines: Int) {
    let settled = Date().timeIntervalSince1970 - 60
    // The frames up to the last count are the same ones (frames are only added at the end) until
    // some are removed: only those since are counted, not the whole table every time.
    let version = structureVersion
    let kept = frameTotal.withLock { $0 }.flatMap { $0.version == version && $0.upTo <= settled ? $0 : nil }
    var s = counts(from: kept?.upTo, settled: settled, includingLines: includingLines)
    s.frames += kept?.count ?? 0
    let total = s.frames
    if structureVersion == version { frameTotal.withLock { $0 = (version, settled, total) } }
    return s
  }

  /// Frames whose text isn't read yet (`ocr_state` 0) and those read only with fast OCR (3): how many, and from when to
  /// when. For an agent answering a question: what's on screen then isn't (fully) searchable yet.
  func unreadText() -> AgentPrompt.Unread {
    if let reader { return reader.unreadText() }
    return onQueue {
      // (By the indexes of each kind's times. In packs, only open recordings' frames wait: sealed ones were read first.)
      let from: String
      if storeMode == .packs {
        guard hasRecent else { return .init() }
        from = "recent.frames r WHERE NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1) AND"
      } else {
        from = "frames WHERE"
      }
      func one(_ state: Int) -> AgentPrompt.Unread.Span? {
        queryOne("SELECT count(*), min(time), max(time) FROM \(from) ocr_state = ?", [state]) { row -> AgentPrompt.Unread.Span? in
          let n = Int(int64(row, 0))
          guard n > 0, let lo = optionalDouble(row, 1), let hi = optionalDouble(row, 2) else { return nil }
          return .init(count: n, from: lo, to: hi)
        } ?? nil
      }
      return .init(pending: one(0), fast: one(3))
    }
  }

  private let frameTotal = OSAllocatedUnfairLock<(version: Int, upTo: TimeInterval, count: Int)?>(initialState: nil)

  private func counts(from: TimeInterval?, settled: TimeInterval, includingLines: Bool) -> (frames: Int, pending: Int, fast: Int, lines: Int) {
    if let reader { return reader.counts(from: from, settled: settled, includingLines: includingLines) }
    return onQueue {
      if storeMode == .packs {
        // (Each of the two the frames are in, by its own index: through the view they're all walked.)
        let from = from ?? -Double.greatestFiniteMagnitude
        var s = queryOne("SELECT count(*) FROM main.frames WHERE time >= ? AND time < ?", [from, settled]) { (Int(int64($0, 0)), 0, 0, 0) } ?? (0, 0, 0, 0)
        if hasRecent, let open = queryOne("""
          SELECT count(*) FILTER (WHERE time >= ?), count(*) FILTER (WHERE ocr_state = 0), count(*) FILTER (WHERE ocr_state = 3)
          FROM recent.frames r WHERE time < ? AND NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1)
          """, [from, settled], { (Int(int64($0, 0)), Int(int64($0, 1)), Int(int64($0, 2))) }) {
          s.0 += open.0
          s.1 = open.1
          s.2 = open.2
        }
        if includingLines { s.3 = packsLineCount() }
        return s
      }
      return queryOne("""
        SELECT (SELECT count(*) FROM frames WHERE time >= ? AND time < ?),
               (SELECT count(*) FROM frames WHERE ocr_state=0 AND time < ?),
               (SELECT count(*) FROM frames WHERE ocr_state=3 AND time < ?),
               \(includingLines ? "(SELECT count(*) FROM lines)" : "0")
        """, [from ?? -Double.greatestFiniteMagnitude, settled, settled, settled]) {
        (Int(int64($0, 0)), Int(int64($0, 1)), Int(int64($0, 2)), Int(int64($0, 3)))
      } ?? (0, 0, 0, 0)
    }
  }

  /// A number that changes whenever something has been written to the database (by the app; nil if
  /// that can't be told): what was read at one number is still what's there at the same number.
  func dataVersion() -> Int? {
    guard let reader else { return nil }
    return reader.onQueue {
      guard let version = reader.queryOne("PRAGMA data_version", [], { Int(reader.int64($0, 0)) }) else { return nil }
      // (Open recordings are in a file of their own, with a number of its own.)
      return version &+ (reader.hasRecent ? reader.queryOne("PRAGMA recent.data_version", [], { Int(reader.int64($0, 0)) }) ?? 0 : 0) &* 1_000_003
    }
  }

  func spanCount() -> Int {
    onQueue { storeMode == .packs ? packsSpanCount() : queryOne("SELECT count(*) FROM line_spans", []) { Int(int64($0, 0)) } ?? 0 }
  }

  // MARK: Inactive stretches

  /// A finished, fully indexed segment that hasn't been checked for inactive stretches yet.
  func nextSegmentToCompact(excluding active: [String] = []) -> String? {
    onQueue {
      queryOne("""
        SELECT s.path FROM segments s
        WHERE s.compacted = 0 AND \(Self.notAmong(active))
          AND NOT EXISTS (SELECT 1 FROM frames f WHERE f.segment_id = s.id AND f.ocr_state IN (0, 3))
        ORDER BY s.start DESC LIMIT 1
        """, active) { string($0, 0) } ?? nil
    }
  }

  func markCompacted(segmentPath: String) {
    onQueue { run("UPDATE segments SET compacted=1 WHERE path=?", [segmentPath]) }
  }

  /// Removes the frames strictly inside each stretch (first, last), keeping text that stayed on
  /// screen, moving bookmarks to the stretch's first frame, and recording the stretch as inactive.
  /// Frames are renumbered to match the rewritten video.
  func collapseIdle(segmentPath: String, stretches: [(first: TimeInterval, last: TimeInterval)]) {
    let before = structureVersion
    let kept = frameTotal.withLock { $0 }
    var removed: Int?
    let from = stretches.map(\.first).min() ?? -.greatestFiniteMagnitude
    structureChanged(from: from)
    defer {
      structureChanged(from: from)
      // The frames counted for stats(), less those removed: not all counted again, a second with the library's index
      // cold, holding the reader that Playback's first frame waits on. (Unless something else changed meanwhile.)
      if let kept, kept.version == before, let removed {
        frameTotal.withLock { t in
          if t?.version == before, structureVersion == before + 2 { t = (before + 2, kept.upTo, kept.count - removed) }
        }
      }
    }
    onQueue {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return }
      if let kept {
        removed = stretches.reduce(0) { n, s in
          n + (queryOne("SELECT count(*) FROM frames WHERE segment_id=? AND time > ? AND time < ? AND time < ?",
                        [segID, s.first + 0.0005, s.last - 0.0005, kept.upTo]) { Int(int64($0, 0)) } ?? 0)
        }
      }
      if storeMode == .packs {
        packsCollapseIdle(segmentID: segID, stretches: stretches)
        return
      }
      openSpans[segID] = nil
      let sealedBefore = sealedBeforeEdit(segID)
      let fromRecent = sealedBefore == nil ? recentBeforeCollapse(segID, stretches: stretches) : nil
      defer {
        sealedRecordingEdited(segID, before: sealedBefore, stretches: stretches.map { ($0.first, $0.last) }, collapsed: true)
        // (Every frame read and now looked through for inactive stretches: it's settled, and sealed here.)
        if let fromRecent { sealFromSpans(segID, fromRecent: fromRecent) }
      }
      exec("BEGIN")
      var lines = Set<Int64>(), ctxs = Set<Int64>()
      for s in stretches {
        let lo = s.first + 0.0005, hi = s.last - 0.0005
        ctxs.formUnion(contextIDs(segmentID: segID, from: lo, to: hi))
        lines.formUnion(query("SELECT line_id FROM line_spans WHERE segment_id=? AND start > ? AND end < ?", [segID, lo, hi]) { int64($0, 0) })
        run("DELETE FROM frames WHERE segment_id=? AND time > ? AND time < ?", [segID, lo, hi])
        // Lines that appeared and vanished entirely inside (a clock tick) have no frame left.
        run("DELETE FROM line_spans WHERE segment_id=? AND start > ? AND end < ?", [segID, lo, hi])
        // Lines that started or ended inside the stretch now start at its last kept frame or end
        // at its first, so every span starts and ends on a frame that exists.
        run("UPDATE line_spans SET start=? WHERE segment_id=? AND start > ? AND start < ?", [s.last, segID, lo, hi])
        run("UPDATE line_spans SET end=? WHERE segment_id=? AND end > ? AND end < ?", [s.first, segID, lo, hi])
        run("UPDATE bookmarks SET time=? WHERE segment_id=? AND time > ? AND time < ?", [s.first, segID, lo, hi])
        // Safe to repeat (crash recovery re-applies interrupted edits).
        run("""
          INSERT INTO idle_periods(segment_id, start, end) SELECT ?, ?, ?
          WHERE NOT EXISTS (SELECT 1 FROM idle_periods WHERE segment_id=? AND start=? AND end=?)
          """, [segID, s.first, s.last, segID, s.first, s.last])
      }
      let ids = query("SELECT id FROM frames WHERE segment_id=? ORDER BY frame_index", [segID]) { int64($0, 0) }
      for (i, id) in ids.enumerated() { run("UPDATE frames SET frame_index=? WHERE id=?", [i, id]) }
      run("UPDATE segments SET compacted=1 WHERE id=?", [segID])
      cleanupOrphans(lines: lines, contexts: ctxs)
      recentCollapse(segmentID: segID, stretches: stretches)
      exec("COMMIT")
    }
  }

  func idlePeriods(from: TimeInterval, to: TimeInterval) -> [ClosedRange<TimeInterval>] {
    if let reader { return reader.idlePeriods(from: from, to: to) }
    return onQueue {
      query("SELECT start, end FROM idle_periods WHERE end >= ? AND start <= ? ORDER BY start", [from, to]) {
        double($0, 0)...double($0, 1)
      }
    }
  }

  // MARK: Captions

  func addCaptions(_ lines: [Caption]) {
    guard !lines.isEmpty else { return }
    onQueue {
      exec("BEGIN")
      for c in lines {
        run("INSERT INTO captions(start, end, text, source, embedding, engine, speaker, apps, microphone) VALUES (?,?,?,?,?,?,?,?,?)",
            [c.start, c.end, c.text, c.source.rawValue, c.embedding.map(SpeakerDiarizer.data), c.engine?.rawValue, c.speaker,
             c.apps.flatMap { $0.isEmpty ? nil : $0.joined(separator: ",") }, c.microphone])
      }
      exec("COMMIT")
    }
  }

  /// Captions overlapping a time range, oldest first.
  func captions(from: TimeInterval, to: TimeInterval) -> [Caption] {
    if let reader { return reader.captions(from: from, to: to) }
    return onQueue {
      query("""
        SELECT start, end, text, source, embedding, engine, speaker, id, speaker_name, speaker_name_source, original_text, refine_task, apps,
          microphone
        FROM captions WHERE end >= ? AND start <= ? ORDER BY start
        """, [from, to]) {
        // (Lines stored before numbers were tidied read as they would be now.)
        Caption(start: double($0, 0), end: double($0, 1), text: SpokenNumbers.tidy(string($0, 2) ?? ""),
                source: Caption.Source(rawValue: string($0, 3) ?? "") ?? .system,
                engine: string($0, 5).flatMap(Caption.Engine.init),
                embedding: blob($0, 4).flatMap(SpeakerDiarizer.vector),
                speaker: optionalInt($0, 6),
                speakerName: string($0, 8), speakerNameSource: string($0, 9).flatMap(Caption.NameSource.init),
                originalText: string($0, 10), refineTask: string($0, 11),
                apps: string($0, 12).map { $0.split(separator: ",").map(String.init) }, microphone: string($0, 13),
                rowIDs: [sqlite3_column_int64($0, 7)])
      }
    }
  }

  /// Named lines in a time range (with their number and voice), for recognizing named voices on other days.
  func namedCaptions(from: TimeInterval, to: TimeInterval) -> [Caption] {
    if let reader { return reader.namedCaptions(from: from, to: to) }
    return onQueue {
      query("""
        SELECT start, end, source, speaker, embedding, speaker_name, speaker_name_source FROM captions
        WHERE speaker_name IS NOT NULL AND start >= ? AND start < ?
        """, [from, to]) {
        Caption(start: double($0, 0), end: double($0, 1), text: "",
                source: Caption.Source(rawValue: string($0, 2) ?? "") ?? .system,
                embedding: blob($0, 4).flatMap(SpeakerDiarizer.vector),
                speaker: optionalInt($0, 3),
                speakerName: string($0, 5), speakerNameSource: string($0, 6).flatMap(Caption.NameSource.init))
      }
    }
  }

  /// Names the speaker of these caption rows (nil: no name). An agent's names never replace the user's.
  func setSpeakerName(_ name: String?, source: Caption.NameSource, rows: [Int64]) {
    guard !rows.isEmpty else { return }
    onQueue {
      exec("BEGIN")
      for id in rows {
        if source == .agent {
          run("UPDATE captions SET speaker_name = ?, speaker_name_source = ? WHERE id = ? AND (speaker_name_source IS NULL OR speaker_name_source <> 'user')",
              [name, name == nil ? nil : source.rawValue, id])
        } else {
          run("UPDATE captions SET speaker_name = ?, speaker_name_source = ? WHERE id = ?", [name, name == nil ? nil : source.rawValue, id])
        }
      }
      exec("COMMIT")
    }
  }

  /// Replaces caption rows' text with an agent's refined text (the recognized text is kept in
  /// `original_text`, from the first refining on), noting the task that refined them.
  func refineCaptions(_ updates: [(row: Int64, text: String)], task: String? = nil) {
    guard !updates.isEmpty else { return }
    onQueue {
      exec("BEGIN")
      for u in updates {
        run("UPDATE captions SET original_text = COALESCE(original_text, text), text = ?, refine_task = ? WHERE id = ?",
            [u.text, task, u.row])
      }
      exec("COMMIT")
    }
  }

  func deleteCaptions(from: TimeInterval, to: TimeInterval) {
    onQueue {
      run("DELETE FROM captions WHERE end >= ? AND start <= ?", [from, to])
      run("DELETE FROM sounds WHERE end >= ? AND start <= ?", [from, to])
      // (A meeting's title and summary tell what was said: they go with any of it.)
      run("DELETE FROM meetings WHERE start <= ? AND (end IS NULL OR end >= ?)", [to, from])
    }
  }

  // MARK: Sounds

  func addSounds(_ spans: [SoundSpan]) {
    guard !spans.isEmpty else { return }
    onQueue {
      exec("BEGIN")
      for sp in spans {
        run("INSERT INTO sounds(start, end, source, label, confidence) VALUES (?,?,?,?,?)",
            [sp.start, sp.end, sp.source.rawValue, sp.label, sp.confidence])
      }
      exec("COMMIT")
    }
  }

  /// Stretches of sound overlapping a time range (of one kind, if `label` is given), oldest first.
  func sounds(from: TimeInterval, to: TimeInterval, label: String? = nil) -> [SoundSpan] {
    if let reader { return reader.sounds(from: from, to: to, label: label) }
    return onQueue {
      query("SELECT start, end, source, label, confidence FROM sounds WHERE end >= ? AND start <= ? AND (? IS NULL OR label = ?) ORDER BY start",
            [from, to, label, label]) {
        SoundSpan(start: double($0, 0), end: double($0, 1), source: Caption.Source(rawValue: string($0, 2) ?? "") ?? .system,
                  label: string($0, 3) ?? "", confidence: double($0, 4))
      }
    }
  }

  /// Meetings overlapping a time range, oldest first. One still going on is taken to reach up to a day past its
  /// start (where it really ends is worked out from its speech: `Transcripts`).
  func meetings(from: TimeInterval, to: TimeInterval) -> [Meeting] {
    if let reader { return reader.meetings(from: from, to: to) }
    return onQueue {
      query("SELECT id, start, end, title, summary, task, kind FROM meetings WHERE start <= ? AND coalesce(end, start + 86400) >= ? ORDER BY start",
            [to, from]) {
        Meeting(id: int64($0, 0), start: double($0, 1), end: optionalDouble($0, 2), title: string($0, 3),
                summary: string($0, 4), task: string($0, 5), kind: string($0, 6).flatMap { Meeting.Kind(rawValue: $0) })
      }
    }
  }

  /// Stores the meetings a refinement found: they replace every meeting they overlap and every one that
  /// started within `refined` (how a refinement splits one meeting or merges several).
  func replaceMeetings(refined: ClosedRange<TimeInterval>, with new: [Meeting], task: String?) {
    onQueue {
      exec("BEGIN")
      run("DELETE FROM meetings WHERE start >= ? AND start <= ?", [refined.lowerBound, refined.upperBound])
      // (One still going on counts from its start: it isn't known yet what it will overlap.)
      for m in new { run("DELETE FROM meetings WHERE start <= ? AND (end IS NULL OR end >= ?)", [m.end ?? m.start, m.start]) }
      let now = Date().timeIntervalSince1970
      for m in new {
        run("INSERT INTO meetings(start, end, title, kind, summary, task, updated) VALUES (?,?,?,?,?,?,?)",
            [m.start, m.end, m.title, m.kind?.rawValue, m.summary, task, now])
      }
      exec("COMMIT")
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
    /// What the user wrote about it (Playback, beside the region), if anything.
    var note: String? = nil
  }

  @discardableResult
  func addBookmark(segmentPath: String, time: TimeInterval, region: CGRect, kind: Bookmark.Kind) -> Int64? {
    onQueue {
      guard let segID = queryOne("SELECT id FROM segments WHERE path=?", [segmentPath], { int64($0, 0) }) else { return nil }
      run("INSERT INTO bookmarks(segment_id, time, x, y, w, h, kind, created) VALUES (?,?,?,?,?,?,?,?)",
          [segID, time, Double(region.minX), Double(region.minY), Double(region.width), Double(region.height),
           kind.rawValue, Date().timeIntervalSince1970])
      return sqlite3_last_insert_rowid(db)
    }
  }

  func setBookmarkText(id: Int64, text: String) {
    onQueue { run("UPDATE bookmarks SET text=? WHERE id=?", [text, id]) }
  }

  /// The note on a bookmark; empty takes it away.
  func setBookmarkNote(id: Int64, note: String) {
    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
    onQueue { run("UPDATE bookmarks SET note=? WHERE id=?", [trimmed.isEmpty ? nil : trimmed, id]) }
  }

  func deleteBookmark(id: Int64) {
    onQueue { run("DELETE FROM bookmarks WHERE id=?", [id]) }
  }

  /// Bookmarks in a time range (or all), newest first.
  func bookmarks(from: TimeInterval = 0, to: TimeInterval = .greatestFiniteMagnitude, limit: Int = 5000) -> [Bookmark] {
    if let reader { return reader.bookmarks(from: from, to: to, limit: limit) }
    return onQueue {
      query("""
        WITH b AS (
          -- Each bookmark's frame: matched with a little tolerance, since stored times can
          -- differ from the frame's by a fraction of a millisecond. (Its number and context taken there, by the
          -- recording and time, which are indexed: joining the frame again by its id goes through every frame.)
          SELECT *,
            (SELECT f.frame_index FROM frames f WHERE f.segment_id = bookmarks.segment_id
             AND f.time BETWEEN bookmarks.time - 0.05 AND bookmarks.time + 0.05 LIMIT 1) AS frame_index,
            (SELECT f.context_id FROM frames f WHERE f.segment_id = bookmarks.segment_id
             AND f.time BETWEEN bookmarks.time - 0.05 AND bookmarks.time + 0.05 LIMIT 1) AS context_id
          FROM bookmarks WHERE time BETWEEN ? AND ?
        )
        SELECT b.id, s.path, coalesce(b.frame_index, 0), b.time, b.x, b.y, b.w, b.h, b.kind, b.text, c.app, c.window, c.url, b.note
        FROM b JOIN segments s ON s.id = b.segment_id
        LEFT JOIN contexts c ON c.id = b.context_id
        ORDER BY b.time DESC LIMIT ?
        """, [from, to, limit]) {
        Bookmark(id: int64($0, 0), segmentPath: string($0, 1) ?? "", frameIndex: Int(int64($0, 2)), time: double($0, 3),
                 region: CGRect(x: double($0, 4), y: double($0, 5), width: double($0, 6), height: double($0, 7)),
                 kind: Bookmark.Kind(rawValue: string($0, 8) ?? "") ?? .bookmark, text: string($0, 9),
                 app: string($0, 10), window: string($0, 11), url: string($0, 12), note: string($0, 13))
      }
    }
  }

  // MARK: Frames by time

  /// The captured frame nearest `t` (two indexed lookups, before and after, rather than a scan);
  /// with `beforeOnly`, the latest one strictly before `t`.
  func nearestFrame(to t: TimeInterval, beforeOnly: Bool = false) -> (path: String, index: Int, time: TimeInterval)? {
    if let reader { return reader.nearestFrame(to: t, beforeOnly: beforeOnly) }
    return onQueue {
      // The first frame at a time that is `comparison` t, going back from it or forward.
      // (In each of the index's files by its own index of times, the recording's name after: joined through the view of
      // both, SQLite went through every recording in the library, 30,000 pages, 120 MB, over a second.)
      func one(_ comparison: String, _ order: String) -> (path: String, index: Int, time: TimeInterval)? {
        let found = framesTables.compactMap { table in
          queryOne("""
            SELECT f.segment_id, f.frame_index, f.time FROM \(table) f WHERE f.time \(comparison) ?
            \(table == "recent.frames" ? "AND NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = f.segment_id AND s.sealed = 1)" : "")
            ORDER BY f.time \(order) LIMIT 1
            """, [t]) { (int64($0, 0), Int(int64($0, 1)), double($0, 2)) }
        }
        guard let best = order == "DESC" ? found.max(by: { $0.2 < $1.2 }) : found.min(by: { $0.2 < $1.2 }),
              let path = queryOne("SELECT path FROM main.segments WHERE id = ?", [best.0], { string($0, 0) }) ?? nil
        else { return nil }
        return (path, best.1, best.2)
      }
      if beforeOnly { return one("<", "DESC") }
      return [one("<=", "DESC"), one(">=", "ASC")].compactMap { $0 }.min { abs($0.time - t) < abs($1.time - t) }
    }
  }

  // MARK: Meetings

  /// The latest meeting (a meeting app in front or on screen) since `since`, if any.
  func recentMeeting(since: TimeInterval) -> MeetingDetector.Sighting? {
    if let reader { return reader.recentMeeting(since: since) }
    return onQueue {
      // Contexts seen since then that show a meeting app (few: contexts are shared by many frames).
      let contexts: [(Int64, String)] = query("""
        SELECT id, bundle_id, url, windows_json FROM contexts
        WHERE id IN (SELECT DISTINCT context_id FROM frames WHERE time >= ? AND context_id IS NOT NULL)
        """, [since]) { st in
        (int64(st, 0), MeetingDetector.label(bundleID: string(st, 1), url: string(st, 2), windowsJSON: string(st, 3)) ?? "")
      }.filter { !$0.1.isEmpty }
      guard !contexts.isEmpty else { return nil }
      let label = Dictionary(contexts, uniquingKeysWith: { a, _ in a })
      // The IDs as one JSON parameter: fixed SQL text (statements are cached by it).
      let ids = "[" + contexts.map { String($0.0) }.joined(separator: ",") + "]"
      let frames: [(time: TimeInterval, app: String)] = query("""
        SELECT time, context_id FROM frames
        WHERE time >= ? AND context_id IN (SELECT value FROM json_each(?)) ORDER BY time DESC LIMIT 20000
        """, [since, ids]) { (double($0, 0), label[int64($0, 1)] ?? "") }
      return MeetingDetector.latest(frames)
    }
  }

  // MARK: App switches

  /// The frontmost app changed (nil app: not recorded from `time` on).
  func addAppSwitch(time: TimeInterval, app: String?, bundleID: String?) {
    onQueue { _ = run("INSERT INTO app_switches(time, app, bundle_id) VALUES (?,?,?)", [time, app, bundleID]) }
  }

  /// Deletes switches in `from...to`; with recordings left before it, marks `from` as "not recorded"
  /// so the app in front before the gap isn't credited with the deleted time.
  func deleteAppSwitches(from: TimeInterval, to: TimeInterval) {
    onQueue {
      let hadEarlier = queryOne("SELECT 1 FROM app_switches WHERE time < ? LIMIT 1", [from]) { _ in true } ?? false
      let hadInRange = queryOne("SELECT 1 FROM app_switches WHERE time BETWEEN ? AND ? LIMIT 1", [from, to]) { _ in true } ?? false
      run("DELETE FROM app_switches WHERE time BETWEEN ? AND ?", [from, to])
      if hadEarlier || hadInRange, from > 0 {
        run("INSERT INTO app_switches(time, app, bundle_id) VALUES (?, NULL, NULL)", [from])
      }
    }
  }

  func appSwitches(from: TimeInterval, to: TimeInterval) -> [(time: TimeInterval, app: String?, bundleID: String?)] {
    onQueue {
      query("SELECT time, app, bundle_id FROM app_switches WHERE time BETWEEN ? AND ? ORDER BY time", [from, to]) {
        (double($0, 0), string($0, 1), string($0, 2))
      }
    }
  }

  // MARK: Agent tasks

  struct AgentTaskRecord: Sendable, Equatable {
    var id: String
    var prompt: String
    var agent: String
    var asked: TimeInterval
    var started: TimeInterval?
    var finished: TimeInterval?
    var state: String
    var answer: String?
    var steps: String?
    var collapsed: Bool
    /// Asked while looking at the history before the recordings: where in it.
    var prologue: Double? = nil
    /// A Refine Transcript task: when its transcript starts (clicking the task opens it).
    var transcript: TimeInterval? = nil
    /// A monitor (a task that keeps watching for something): `AgentTask.Monitor` as JSON.
    var monitor: String? = nil
    /// A report a monitor posted: the URL it opens.
    var report: String? = nil
    /// A report a monitor posted: that monitor's task ID.
    var source: String? = nil
    /// The agent's session or thread, to resume for a follow-up.
    var session: String? = nil
    /// The user's follow-up questions and the answers to them: `AgentTask.FollowUp`s as JSON.
    var followUps: String? = nil
  }

  func saveAgentTask(_ r: AgentTaskRecord) {
    onQueue { saveAgentTaskLocked(r) }
  }

  /// Enqueued before subsequent task edits, so recovery cannot overwrite a newer user change.
  func saveAgentTasks(_ records: [AgentTaskRecord]) {
    guard !records.isEmpty else { return }
    queue.async { [self] in
      exec("BEGIN")
      records.forEach(saveAgentTaskLocked)
      exec("COMMIT")
    }
  }

  private func saveAgentTaskLocked(_ r: AgentTaskRecord) {
    run("""
      INSERT OR REPLACE INTO agent_tasks(id, prompt, agent, asked, started, finished, state, answer, steps, collapsed, prologue, transcript, monitor, report, source,
        session, follow_ups)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
      """, [r.id, r.prompt, r.agent, r.asked, r.started, r.finished, r.state, r.answer, r.steps, r.collapsed ? 1 : 0, r.prologue, r.transcript, r.monitor, r.report, r.source,
            r.session, r.followUps])
  }

  func deleteAgentTask(id: String) {
    onQueue { _ = run("DELETE FROM agent_tasks WHERE id=?", [id]) }
  }

  /// Every saved task, oldest first.
  func agentTasks() -> [AgentTaskRecord] {
    onQueue {
      query("""
        SELECT id, prompt, agent, asked, started, finished, state, answer, steps, collapsed, prologue, transcript, monitor, report, source,
          session, follow_ups
        FROM agent_tasks ORDER BY asked
        """, []) {
        AgentTaskRecord(id: string($0, 0) ?? "", prompt: string($0, 1) ?? "", agent: string($0, 2) ?? "",
                        asked: double($0, 3),
                        started: optionalDouble($0, 4),
                        finished: optionalDouble($0, 5),
                        state: string($0, 6) ?? "", answer: string($0, 7), steps: string($0, 8),
                        collapsed: int64($0, 9) != 0,
                        prologue: optionalDouble($0, 10),
                        transcript: optionalDouble($0, 11),
                        monitor: string($0, 12),
                        report: string($0, 13),
                        source: string($0, 14),
                        session: string($0, 15),
                        followUps: string($0, 16))
      }
    }
  }

  // MARK: Result previews

  /// How well a line matches: whole words count more than prefixes ("bill" in "Bill" beats
  /// "Billion"), every query word present beats some, and the words in order beats scattered.
  static func previewScore(_ line: String, terms: [String]) -> Int {
    let words = searchTerms(line)
    var score = 0, present = 0
    for t in terms {
      if words.contains(t) { score += 3; present += 1 } else if words.contains(where: { $0.hasPrefix(t) }) { score += 1; present += 1 }
    }
    if present == terms.count { score += 4 }
    if terms.count > 1, words.joined(separator: " ").contains(terms.joined(separator: " ")) { score += 4 }
    // Where the query's words gather (most of a phrase, close together) beats a line with one of them.
    return score + 3 * MatchWords.gathered(in: line, terms: terms)
  }

  /// A result's preview: the best-matching line, joined with the lines that continue it on screen
  /// (a wrapped headline or sentence: same left edge, directly above/below, similar text size),
  /// then the next best matching line if there's room.
  static func preview(lines: [String], terms: [String], onScreen boxes: [TextBox], maxLength: Int = 160) -> String {
    let ranked = lines.map { ($0, previewScore($0, terms: terms)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    guard let best = ranked.first?.0 else { return lines.prefix(2).joined(separator: " … ") }

    var block = [best]
    if let anchor = boxes.first(where: { $0.text == best }) {
      func continues(_ a: CGRect, _ b: CGRect) -> Bool {  // b is the line right below a, same block
        abs(a.minX - b.minX) < max(0.01, a.height) && b.minY > a.minY && b.minY - a.maxY < a.height * 0.9
          && abs(a.height - b.height) < a.height * 0.35
      }
      // Also the same kind of text: a ticker or a number column under a headline lines up just as
      // well, but it's mostly digits and symbols, or differs in case (an ALL-CAPS headline vs not).
      func uppercaseShare(_ t: String) -> Double {
        let letters = t.filter(\.isLetter)
        return letters.isEmpty ? 0 : Double(letters.filter(\.isUppercase).count) / Double(letters.count)
      }
      func mostlyWords(_ t: String) -> Bool {
        let chars = t.filter { !$0.isWhitespace }
        return !chars.isEmpty && Double(chars.filter(\.isLetter).count) / Double(chars.count) >= 0.7
      }
      func sameKind(_ t: String) -> Bool { mostlyWords(t) && abs(uppercaseShare(t) - uppercaseShare(best)) < 0.35 }
      var top = anchor.rect, bottom = anchor.rect
      // At most one line above (the start of a wrapped line), a few below.
      if let above = boxes.first(where: { continues($0.rect, top) && $0.text != best && sameKind($0.text) }) {
        block.insert(above.text, at: 0)
        top = above.rect
      }
      for _ in 0..<3 {
        guard let below = boxes.first(where: { continues(bottom, $0.rect) && !block.contains($0.text) && sameKind($0.text) }),
          block.joined(separator: " ").count + below.text.count < maxLength
        else { break }
        block.append(below.text)
        bottom = below.rect
      }
    }
    var out = window(block.joined(separator: " "), around: terms)
    // A second line only if it has every query word too (not "Billion" for "bill ackman").
    let full = terms.count * 1 + 4
    if let next = ranked.dropFirst().first(where: { r in !block.contains(r.0) && r.1 >= full })?.0,
      out.count + next.count < maxLength
    {
      out += " … " + next
    }
    return out
  }

  /// A long line starts a little before its first match (with "…"), so the match is visible in a
  /// one-line preview; short ones are left alone.
  static func window(_ text: String, around terms: [String], lead: Int = 30, maxLength: Int = 160) -> String {
    // (The first word that would be marked.)
    guard let first = MatchWords.ranges(in: text, terms: terms, near: MatchWords.near(for: [text], terms: terms)).first?.lowerBound
    else { return text }
    let offset = text.distance(from: text.startIndex, to: first)
    guard offset > lead else { return String(text.prefix(maxLength)) }
    // Start at a word boundary a little before the match.
    var start = text.index(text.startIndex, offsetBy: offset - lead)
    while start > text.startIndex, !text[text.index(before: start)].isWhitespace { start = text.index(before: start) }
    return "…" + String(text[start...].prefix(maxLength))
  }

  /// Turns user input into an FTS5 query (for window titles, addresses and speech): every word must appear,
  /// each as a prefix match.
  static func ftsQuery(_ raw: String) -> String? {
    let words = queryTerms(raw)
    guard !words.isEmpty else { return nil }
    // (Letters and digits only: nothing to escape. Among other words a small one is that very word,
    // not the start of one: "to" isn't "today".)
    let several = Set(words).count > 1
    return words.map { several && MatchWords.small.contains($0) ? "\"\($0)\"" : "\"\($0)\"*" }.joined(separator: " ")
  }

  /// What to look for anywhere inside a page's address, when the query is one unbroken piece
  /// ("x.com/home", "www.github.com", part of a path): without the scheme, a leading "www." or a
  /// trailing slash, which the address as recorded may not have. The index only finds whole words
  /// from their start, and skips single letters.
  static func urlPart(_ raw: String) -> String? {
    var q = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !q.contains(where: \.isWhitespace) else { return nil }
    if let scheme = q.range(of: "://") { q = String(q[scheme.upperBound...]) }
    if q.hasPrefix("www.") { q.removeFirst(4) }
    while q.hasSuffix("/") { q.removeLast() }
    return q.count >= 3 ? q : nil
  }

  /// Whether the page at `url` is on the site (and under the path, if any) that `part` names: its host
  /// is that one or a subdomain of it ("ups.com": ups.com, www.ups.com, tracking.ups.com; not groups.com).
  static func isOnSite(_ url: String?, _ part: String) -> Bool {
    guard var u = url?.lowercased(), !u.isEmpty else { return false }
    if let scheme = u.range(of: "://") { u = String(u[scheme.upperBound...]) }
    let hostEnd = u.firstIndex { "/?#".contains($0) } ?? u.endIndex
    var host = String(u[..<hostEnd])
    if let port = host.firstIndex(of: ":") { host = String(host[..<port]) }
    let rest = String(u[hostEnd...])
    let slash = part.firstIndex(of: "/") ?? part.endIndex
    let site = String(part[..<slash]), path = String(part[slash...])
    guard host == site || host.hasSuffix("." + site) else { return false }
    return path.isEmpty || rest.hasPrefix(path)
  }

  /// `text` anywhere, for LIKE with ESCAPE '\\'.
  static func likePattern(_ text: String) -> String {
    "%" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%")
      .replacingOccurrences(of: "_", with: "\\_") + "%"
  }

  /// The words actually searched: single letters and digits are skipped (they match nearly
  /// everything); a single non-Latin character (e.g. 中) is kept.
  static func queryTerms(_ raw: String) -> [String] {
    searchTerms(raw).filter { $0.count >= 2 || $0.unicodeScalars.contains { !$0.isASCII } }
  }

  /// False when nothing in the query is long enough to search for.
  static func isSearchable(_ raw: String) -> Bool { !queryTerms(raw).isEmpty }

  static func searchTerms(_ raw: String) -> [String] {
    raw.lowercased()
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
  }

  // MARK: Helpers (call on queue)

  private func segmentID(path: String, start: TimeInterval) -> Int64? {
    run("INSERT OR IGNORE INTO segments(path, start) VALUES (?,?)", [path, start])
    return queryOne("SELECT id FROM segments WHERE path=?", [path]) { int64($0, 0) }
  }

  @discardableResult
  func exec(_ sql: String) -> Bool {
    var err: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
      NSLog("Opticon SQL error: \(err.map { String(cString: $0) } ?? "?") in \(sql.prefix(80))")
      sqlite3_free(err)
      return false
    }
    return true
  }

  /// Prepared statements are cached by SQL text; every query here uses fixed SQL.
  var statements: [String: OpaquePointer] = [:]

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
      case let v as Data:
        _ = v.withUnsafeBytes { sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(v.count), SQLITE_TRANSIENT) }
      default: sqlite3_bind_null(stmt, idx)
      }
    }
    return stmt
  }

  private func finish(_ stmt: OpaquePointer) {
    sqlite3_reset(stmt)
    sqlite3_clear_bindings(stmt)
  }

  @discardableResult
  func run(_ sql: String, _ args: [Any?]) -> Bool {
    guard let stmt = prepare(sql, args) else { return false }
    defer { finish(stmt) }
    if sqlite3_step(stmt) != SQLITE_DONE {
      NSLog("Opticon SQL step error: \(String(cString: sqlite3_errmsg(db))) in \(sql.prefix(80))")
      return false
    }
    return true
  }

  func query<T>(_ sql: String, _ args: [Any?], _ row: (OpaquePointer) -> T) -> [T] {
    guard let stmt = prepare(sql, args) else { return [] }
    defer { finish(stmt) }
    var out: [T] = []
    while sqlite3_step(stmt) == SQLITE_ROW { out.append(row(stmt)) }
    return out
  }

  /// Each row handed over as it's read, nothing kept; `row` returns false to stop early.
  func forEach(_ sql: String, _ args: [Any?], _ row: (OpaquePointer) -> Bool) {
    guard let stmt = prepare(sql, args) else { return }
    defer { finish(stmt) }
    while sqlite3_step(stmt) == SQLITE_ROW { if !row(stmt) { break } }
  }

  func queryOne<T>(_ sql: String, _ args: [Any?], _ row: (OpaquePointer) -> T) -> T? {
    query(sql, args, row).first
  }

  func int64(_ s: OpaquePointer, _ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
  func double(_ s: OpaquePointer, _ i: Int32) -> Double { sqlite3_column_double(s, i) }
  /// (nil for NULL)
  func optionalDouble(_ s: OpaquePointer, _ i: Int32) -> Double? {
    sqlite3_column_type(s, i) == SQLITE_NULL ? nil : sqlite3_column_double(s, i)
  }
  func optionalInt(_ s: OpaquePointer, _ i: Int32) -> Int? {
    sqlite3_column_type(s, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, i))
  }
  func blob(_ s: OpaquePointer, _ i: Int32) -> Data? {
    guard let p = sqlite3_column_blob(s, i) else { return nil }
    return Data(bytes: p, count: Int(sqlite3_column_bytes(s, i)))
  }
  func string(_ s: OpaquePointer, _ i: Int32) -> String? {
    sqlite3_column_text(s, i).map { String(cString: $0) }
  }

  private static func hash(_ s: String) -> String {
    // FNV-1a 64 + length is plenty to dedupe identical text.
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 16) + "-" + String(s.utf8.count)
  }
}
