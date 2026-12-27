import AppKit
import Foundation
import SwiftUI

/// A skill that teaches coding agents (Claude Code, Codex) how to read Opticon's recordings and index.
enum AgentSkill {
  enum Agent: String, CaseIterable, Identifiable {
    /// `appleLocal`: Apple's on-device model (macOS 26+), run in Opticon itself (LocalAgent), not a command.
    case claudeCode, codex, grok, muse, opencode, antigravity, appleLocal
    var id: String { rawValue }

    /// The coding agents, run as commands.
    static let commandLine: [Agent] = [.claudeCode, .codex, .grok, .muse, .opencode, .antigravity]
    var isCommandLine: Bool { self != .appleLocal }
    /// Where the skill is installed, one row each in Settings: Claude Code's folder, and the shared
    /// `~/.agents/skills` that Codex, Grok Build, Muse, OpenCode, Antigravity and Cursor all read.
    static let skillTargets: [Agent] = [.claudeCode, .codex]

    var name: String {
      switch self {
      case .claudeCode: return "Claude Code"
      case .codex: return "Codex"
      case .grok: return "Grok Build"
      case .muse: return "Muse"
      case .opencode: return "OpenCode"
      case .antigravity: return "Antigravity"
      case .appleLocal: return "Local Apple LLM"
      }
    }

    /// In Settings, where the skill is installed: the `~/.agents` folder is shared by ChatGPT, Codex, Grok
    /// Build, Muse, OpenCode, Antigravity and Cursor.
    var settingsName: String {
      switch self {
      case .claudeCode: return "Claude Code"
      case .codex, .grok, .muse, .opencode, .antigravity: return "Codex, ChatGPT, Grok Build, Muse, OpenCode, Antigravity, Cursor"
      case .appleLocal: return "Local Apple LLM"
      }
    }

    /// The agent's config folder; its presence means the agent is set up on this Mac.
    var home: URL {
      let h = FileManager.default.homeDirectoryForCurrentUser
      switch self {
      case .claudeCode: return h.appendingPathComponent(".claude", isDirectory: true)
      case .codex: return h.appendingPathComponent(".codex", isDirectory: true)
      case .grok: return h.appendingPathComponent(".grok", isDirectory: true)
      case .muse: return h.appendingPathComponent(".config/muse", isDirectory: true)
      case .opencode: return h.appendingPathComponent(".config/opencode", isDirectory: true)
      case .antigravity: return h.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
      case .appleLocal: return LocalAgent.marker
      }
    }

    /// Where the skill goes. Codex, Grok Build, Muse, OpenCode and Antigravity read user skills from the shared `~/.agents/skills` folder.
    var skillFile: URL {
      let h = FileManager.default.homeDirectoryForCurrentUser
      switch self {
      case .claudeCode: return home.appendingPathComponent("skills/\(AgentSkill.name)/SKILL.md")
      case .codex, .grok, .muse, .opencode, .antigravity: return h.appendingPathComponent(".agents/skills/\(AgentSkill.name)/SKILL.md")
      case .appleLocal: return LocalAgent.marker  // (no skill: its tools are built in)
      }
    }

    var isInstalledOnMac: Bool { FileManager.default.fileExists(atPath: home.path) }
  }

  /// Whether something Opticon installs for an agent (this skill, the Claude Desktop connector) is there,
  /// and current.
  enum Status: Equatable { case notInstalled, installed, outdated }

  static let name = "opticon"

  static func status(for agent: Agent, storage: URL) -> Status {
    guard let existing = try? String(contentsOf: agent.skillFile, encoding: .utf8) else { return .notInstalled }
    return existing == contents(storage: storage) ? .installed : .outdated
  }

  static func install(for agent: Agent, storage: URL) throws {
    let file = agent.skillFile
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try contents(storage: storage).write(to: file, atomically: true, encoding: .utf8)
  }

  static func uninstall(for agent: Agent) throws {
    try FileManager.default.removeItem(at: agent.skillFile.deletingLastPathComponent())
  }

  /// Rewrites installed skills whose storage path (or text) is out of date. Doesn't install new ones.
  static func refreshInstalled(storage: URL) {
    for agent in Agent.skillTargets where status(for: agent, storage: storage) == .outdated {
      try? install(for: agent, storage: storage)
    }
  }

  static func contents(storage: URL) -> String {
    contents(storage: storage, packs: TextDatabase.textIsInPacks(at: storage))
  }

  /// What the text on screen is asked for by in SQL: the spans' table, or, once the text is in packs, `screen_text`.
  static func textTable(storage: URL) -> String { TextDatabase.textIsInPacks(at: storage) ? "screen_text" : "line_spans" }

  /// `packs`: the index keeps the text on screen in packs (TextStore.swift), not in tables the
  /// sqlite3 tool can read: the skill says to ask Opticon for SQL, and of `screen_text`.
  static func contents(storage: URL, packs: Bool) -> String {
    var text = template
    if packs {
      for (old, new) in inPacks {
        // (Each of these is in the template: `AgentSkillTests` checks none is left behind.)
        text = text.replacingOccurrences(of: old, with: new)
      }
    }
    return text.replacingOccurrences(of: "{{STORAGE}}", with: storage.path)
      .replacingOccurrences(of: "{{FPS}}", with: String(SegmentFormat.playbackFPS))
      .replacingOccurrences(of: "{{OPTICON}}", with: queryTool)
      .replacingOccurrences(of: "{{OPTICON_APP}}", with: appProgram)
  }

  /// The app's own program, for what only it does from the command line (`--frame`).
  static var appProgram: String { Bundle.main.executablePath ?? "/Applications/Opticon.app/Contents/MacOS/Opticon" }

  /// What runs SQL on the index for agents and scripts (`<it> --sql "SELECT …"`): `OpticonQuery`,
  /// beside the app's own program, which is that and nothing else and so starts at once; or,
  /// where there isn't one, the app's own program, which does the same.
  static var queryTool: String {
    let app = Bundle.main.executablePath ?? "/Applications/Opticon.app/Contents/MacOS/Opticon"
    let tool = (app as NSString).deletingLastPathComponent + "/OpticonQuery"
    return FileManager.default.isExecutableFile(atPath: tool) ? tool : app
  }

  /// What the skill says differently once the text is in packs: each passage of the template, and what takes its place.
  static let inPacks: [(String, String)] = passagesInPacks.map { (unindented($0.0), unindented($0.1)) }

  /// (The template's lines lose the indentation they have here; these passages are written with it.)
  private static func unindented(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.hasPrefix("    ") ? String($0.dropFirst(4)) : String($0) }.joined(separator: "\n")
  }

  private static let passagesInPacks: [(String, String)] = [
    (#"""
    - **Open the database read-only.** Opticon is writing to it: `sqlite3 -readonly "{{STORAGE}}/opticon.sqlite"`
      (Python: `sqlite3.connect("file:{{STORAGE}}/opticon.sqlite?mode=ro", uri=True)`). It uses WAL, so
      read-only connections see recent data. Never write, vacuum or delete files.
"""#, #"""
    - **Ask Opticon for SQL.** `"{{OPTICON}}" --sql "SELECT …"` runs one read-only statement on the index and
      prints its rows, a line each, values separated by tabs, the column names first (at most 10,000 rows unless
      `--max-rows N` says otherwise). The `sqlite3` tool can open `{{STORAGE}}/opticon.sqlite` too (read-only,
      please: `sqlite3 -readonly`, or Python's `sqlite3.connect("file:…?mode=ro", uri=True)`), and that's fine for
      `captions`, `contexts`, `bookmarks` and the like, but it doesn't see what Opticon keeps outside those tables:
      the frames of recordings still going or just finished (the last half hour or so of `frames`), and all the
      text on screen (`screen_text`, below). Never write, vacuum or delete files.
"""#),
    (#"""
    lines(id, hash, text TEXT)      -- each distinct line of on-screen text, stored once
    lines_fts(text)                 -- FTS5 over lines (rowid = lines.id)
    line_spans(id, line_id, segment_id,
               start REAL, end REAL,  -- first/last capture time the line was continuously on screen
               x, y, w, h REAL,       -- where: normalized 0–1, top-left origin
               fast INTEGER)          -- 1 if from fast OCR (may be replaced by a better read later)
"""#, #"""
    screen_text(segment_id,         -- a line of on-screen text, each stretch of time it was on screen at a place
                start REAL, end REAL,  -- first/last capture time the line was continuously on screen
                text TEXT,
                x, y, w, h REAL,       -- where: normalized 0–1, top-left origin
                line,                  -- the line's place among its recording's lines, from 0, in the order
                                       -- they're read (a paragraph's lines one after another): `ORDER BY line`
                                       -- reads a recording's text on; the same for every stretch of one line
                query HIDDEN)          -- WHERE query = '…': only lines that match, in FTS5 syntax
                                    -- Not a stored table: its rows are made as they're read (only through
                                    -- `--sql`, above), so say which you want: a `query`, a `segment_id`, or times
                                    -- (`start <= … AND "end" >= …`, `start >= …`). With none of those every
                                    -- recording is read. `ORDER BY start` (or `start DESC`) with a LIMIT reads
                                    -- only the first few; a column you don't select isn't read.
"""#),
    (#"""
    Text isn't stored per frame: a line seen on 300 consecutive frames is one `line_spans` row covering
"""#, #"""
    Text isn't stored per frame: a line seen on 300 consecutive frames is one `screen_text` row covering
"""#),
    (#"""
    Full-text search (FTS5 syntax: `"exact phrase"`, `word*` prefix, `a OR b`, `NEAR(a b)`):
    ```sql
    SELECT datetime(sp.start,'unixepoch','localtime') AS first_seen,
           datetime(sp.end,'unixepoch','localtime')   AS last_seen,
           l.text, s.path, c.app, c.window, c.url
    FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid
    JOIN line_spans sp ON sp.line_id = l.id
    JOIN segments s ON s.id = sp.segment_id
    LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = sp.segment_id AND time >= sp.start ORDER BY time LIMIT 1)
    LEFT JOIN contexts c ON c.id = f.context_id
    WHERE lines_fts MATCH 'kubernetes'
    ORDER BY sp.start DESC LIMIT 30;
    ```
"""#, #"""
    Search the text on screen (FTS5 syntax, asked of each line: `"exact phrase"`, `word*` prefix, `a OR b`,
    `NEAR(a b)`; newest first with a LIMIT, only the newest recordings that have it are read):
    ```sql
    SELECT datetime(st.start,'unixepoch','localtime') AS first_seen,
           datetime(st."end",'unixepoch','localtime') AS last_seen,
           st.text, s.path, c.app, c.window, c.url
    FROM screen_text st
    JOIN segments s ON s.id = st.segment_id
    LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = st.segment_id AND time >= st.start ORDER BY time LIMIT 1)
    LEFT JOIN contexts c ON c.id = f.context_id
    WHERE st.query = 'kubernetes'
    ORDER BY st.start DESC LIMIT 30;
    ```
"""#),
    (#"""
    SELECT l.text FROM line_spans sp JOIN lines l ON l.id = sp.line_id
    WHERE sp.segment_id = :segment_id AND sp.start <= :t AND sp.end >= :t
    ORDER BY round(sp.y, 2), sp.x;
"""#, #"""
    SELECT text FROM screen_text
    WHERE segment_id = :segment_id AND start <= :t AND "end" >= :t
    ORDER BY round(y, 2), x;
"""#),
    (#"""
    Find something that was said (full-text, same syntax as `lines_fts`), with what was on screen:
"""#, #"""
    Find something that was said (full-text, FTS5 syntax: `"exact phrase"`, `word*` prefix, `a OR b`, `NEAR(a b)`),
    with what was on screen:
"""#),
    (#"""
         Read the on-screen text at those moments too (`line_spans`): participant lists, name tags, "X is
"""#, #"""
         Read the on-screen text at those moments too (`screen_text`): participant lists, name tags, "X is
"""#),
    (#"""
    SELECT l.text FROM b
    JOIN line_spans sp ON sp.segment_id = b.segment_id AND sp.start <= b.time + 0.05 AND sp.end >= b.time - 0.05
    JOIN lines l ON l.id = sp.line_id
    WHERE sp.x < b.x + b.w AND sp.x + sp.w > b.x AND sp.y < b.y + b.h AND sp.y + sp.h > b.y
    ORDER BY round(sp.y, 2), sp.x;
"""#, #"""
    SELECT sp.text FROM b
    JOIN screen_text sp ON sp.segment_id = b.segment_id AND sp.start <= b.time + 0.05 AND sp."end" >= b.time - 0.05
    WHERE sp.x < b.x + b.w AND sp.x + sp.w > b.x AND sp.y < b.y + b.h AND sp.y + sp.h > b.y
    ORDER BY round(sp.y, 2), sp.x;
"""#),
    (#"""
    cd "{{STORAGE}}" && sqlite3 -readonly -separator ' ' opticon.sqlite "
"""#, #"""
    cd "{{STORAGE}}" && "{{OPTICON}}" --sql "
"""#),
    (#"""
      SELECT b.id, b.time, b.x, b.y, b.w, b.h FROM bookmarks b" |
    while read -r id t x y w h; do
"""#, #"""
      SELECT b.id, b.time, b.x, b.y, b.w, b.h FROM bookmarks b" | tail -n +2 |
    while IFS=$'\t' read -r id t x y w h; do
"""#),
    (#"""
    - `crop` (optional): `x,y,w,h`, normalized 0–1 with a top-left origin, like `line_spans` and `bookmarks`.
"""#, #"""
    - `crop` (optional): `x,y,w,h`, normalized 0–1 with a top-left origin, like `screen_text` and `bookmarks`.
"""#),
    (#"""
    - `lines_fts` and `contexts_fts` are external-content FTS tables: query them with `MATCH` and join back by rowid.
"""#, #"""
    - `contexts_fts` and `captions_fts` are external-content FTS tables: query them with `MATCH` and join back by rowid.
"""#),
  ]

  private static let template = #"""
    ---
    name: opticon
    description: Search and analyze the user's Opticon screen history — everything on their Mac's screen, recorded every couple of seconds, with OCR'd text, app names, window titles and browser URLs in SQLite. Use when the user asks what they were doing/reading/working on at some time, to find something they saw on screen ("that error", "the doc about X", "the link from yesterday"), how they spent their time, which apps or sites they used, or to pull a screenshot from their past screen.
    ---

    # Opticon screen history

    Opticon is a menu bar app that screenshots the user's screen every ~2 seconds, stores the frames as
    HEVC video, and indexes the text on screen (Vision OCR plus Accessibility text) in SQLite with FTS5.

    Storage folder: `{{STORAGE}}`
    (If that's missing, read `defaults read com.eponymous.opticon storageFolder`; the default is `~/Movies/Opticon`.)

    ## Ground rules

    - This is the user's private screen history. Use it to answer their question; don't copy large amounts of it
      into files, commits or messages, and never send it anywhere off the machine unless they ask.
    - **Open the database read-only.** Opticon is writing to it: `sqlite3 -readonly "{{STORAGE}}/opticon.sqlite"`
      (Python: `sqlite3.connect("file:{{STORAGE}}/opticon.sqlite?mode=ro", uri=True)`). It uses WAL, so
      read-only connections see recent data. Never write, vacuum or delete files.
    - All times are **Unix seconds (UTC)**. Convert with `datetime(time, 'unixepoch', 'localtime')`.
    - Private browsing windows, password managers, excluded apps and websites are never recorded, so gaps
      are normal. OCR text can have typos; search for distinctive words and try variants.

    ## Files

    ```
    {{STORAGE}}/
      opticon.sqlite (+ -wal, -shm)   the index (below)
      2026-11-04/                     one folder per local day
        09-30-12.mp4                  a segment: HEVC timelapse started at 09:30:12 local time
      .ocr-pending/                   internal queue; ignore
      Agents/                         working folder for agents asked from Playback's search bar; ignore
      Audio/2026-11-04/               only if Settings › "Keep raw audio" is on (testing)
        1762275012345-microphone.aac  AAC audio, 16 kHz mono (older ones: .caf, lossless); name = Unix ms of the first sample; source is system or microphone
    ```

    - Frame N of a segment is shown at media time **N / {{FPS}} s** (the video plays at {{FPS}} fps; each frame is
      one capture, ~2 s of real time). The newest segment is still being written but is readable.
    - When each frame was captured is stored only in the database: `frames.frame_index` is the video frame number
      and `frames.time` its capture time. Captures aren't evenly spaced (pauses, locked screen, private windows),
      so always look times up there rather than computing them from the file name.
    - Kept audio files (if any) are continuous from the time in their name, on the same clock as `captions`, so a
      microphone file and a system file can be aligned sample for sample. The file being written can't be read yet.
    - Long stretches where the screen didn't change are compacted: only the first and last frames are kept and
      the stretch is listed in `idle_periods`. Don't read a gap there as "no activity recorded"; the screen was static.

    ### Getting a frame as an image

    Ask Opticon for it (no ffmpeg needed): in a task Opticon runs (and its check scripts) with `opticon-frame`, on
    the PATH; anywhere else with `"{{OPTICON_APP}}" --frame`, which takes the same arguments:
    ```sh
    "{{OPTICON_APP}}" --frame 1762300712.4 frame.png     # or a local time: 2026-11-04T21:58:50
    "{{OPTICON_APP}}" --frame 1762300712.4 --crop 0.1,0.2,0.5,0.4 --max 0 detail.png
    ```
    It saves the nearest captured frame with the mouse's trail over the seconds before it drawn on (moves blue,
    drags orange, clicks as small rings, scrolls as arrows, fainter the longer before; `--no-trail` for the plain
    frame), and prints the image's path, the frame's time, app, window and URL, and each click (with what was
    clicked) and scroll in the trail, at their places in the image. `--crop X,Y,W,H` is normalized 0–1 from the
    top left, like `frames.win_x/y/w/h`; `--max` is the longest side in pixels (default 1568, 0 for full size).
    Look at the image when the user's question is visual or OCR text is ambiguous, and to see what the user did,
    not only what was on screen.

    ### Annotating a frame

    `--overlay marks.svg` draws an SVG over the frame before it's cropped and scaled, so marks stay put whatever
    the crop. Use the full frame's pixels: `viewBox="0 0 W H"` with the size printed as "Full frame: W × H" (run
    once without the overlay to get it). A text box or `win_x/y/w/h` (normalized) is `x*W, y*H, w*W, h*H` there.
    Shapes, text, masks, clip paths and filters are drawn; `marker` isn't, so draw an arrowhead as its own
    triangle. `href="opticon:frame"` is the frame itself (to blur or dim part of it); nothing outside the SVG can be
    referred to. The house style (scale the sizes with W/1600):
    ```svg
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 3200 2000">
      <defs>
        <filter id="blur"><feGaussianBlur stdDeviation="24"/></filter>
        <clipPath id="private"><rect x="2600" y="230" width="540" height="80"/></clipPath>
        <mask id="spot"><rect width="3200" height="2000" fill="white"/><rect x="900" y="400" width="1400" height="300" rx="16" fill="black"/></mask>
      </defs>
      <!-- what the step acts on: an outline, a little outside it -->
      <rect x="1180" y="510" width="420" height="96" rx="16" fill="none" stroke="#FF3B30" stroke-width="8"/>
      <!-- its step number -->
      <circle cx="1180" cy="510" r="34" fill="#FF3B30"/>
      <text x="1180" y="524" text-anchor="middle" font-family="-apple-system, Helvetica" font-size="40" font-weight="700" fill="white">1</text>
      <!-- an arrow (line and head) with a label -->
      <path d="M1900 900 L1640 640" stroke="#FF3B30" stroke-width="8" stroke-linecap="round"/>
      <path d="M1612 612 L1676 636 L1636 676 Z" fill="#FF3B30"/>
      <rect x="1800" y="900" width="420" height="72" rx="36" fill="#FF3B30"/>
      <text x="2010" y="948" text-anchor="middle" font-family="-apple-system, Helvetica" font-size="36" font-weight="600" fill="white">Click Export</text>
      <!-- something private, blurred (or a solid rect over it) -->
      <image href="opticon:frame" width="3200" height="2000" filter="url(#blur)" clip-path="url(#private)"/>
      <!-- optional: dim all but a region -->
      <rect width="3200" height="2000" fill="black" opacity="0.4" mask="url(#spot)"/>
    </svg>
    ```
    Usually with `--no-trail` (keep the trail when what the user clicked is the point). Look at the result.

    ## Database schema

    ```sql
    segments(id, path TEXT,        -- relative to the storage folder, e.g. '2026-11-04/21-58-38.mp4'
             start REAL, compacted INTEGER,
             sealed INTEGER,   -- internal: 1 once its text is also in the text store's packs
             display_id INTEGER)  -- the display it's a recording of (displays.id; each is of one), or NULL
    frames(id, segment_id, frame_index INTEGER, time REAL,
           context_id INTEGER,      -- what was on screen (contexts.id), may be NULL
           ocr_state INTEGER,       -- 0 not read yet, 1 read, 2 failed, 3 read with fast (low-power) OCR
           input,                   -- mouse input since the previous frame (JSONB or JSON; read with json(input)), or NULL
           win_x, win_y, win_w, win_h REAL, -- the front window's bounds in the frame (normalized 0–1, top-left;
                                    -- outside 0–1 = on another display), NULL if unknown or not recorded
           display_id INTEGER)      -- the display it was captured from (displays.id); NULL in older history.
                                    -- One display per frame: the one being worked on (the focused window's,
                                    -- or the pointer's if that was used last). Each display has its own
                                    -- segments, so segments of different displays can overlap in time
    displays(id, uuid TEXT,         -- a monitor, by its persistent ID
             cg_id INTEGER,         -- its CGDirectDisplayID when last seen
             name TEXT)             -- e.g. 'Built-in Retina Display'
    contexts(id, hash, app TEXT,    -- frontmost app name, e.g. 'Google Chrome'
             bundle_id TEXT,        -- e.g. 'com.google.Chrome'
             window TEXT,           -- frontmost window title
             url TEXT,              -- browser page URL when the front app is a browser
             document TEXT,         -- the file open in the front window (path), when the app says (Xcode, Pages,
                                    -- Preview, TextEdit, many editors); NULL otherwise
             windows_json TEXT,     -- every visible window: [{"app":"…","title":"…"}]
             time_zone TEXT)        -- the Mac's time zone when captured, e.g. 'Asia/Tokyo' (the user may have been
                                    -- travelling: 'localtime' in SQL is today's zone, not this one). NULL in older history
    contexts_fts(app, window, url)  -- FTS5 over contexts (rowid = contexts.id)
    lines(id, hash, text TEXT)      -- each distinct line of on-screen text, stored once
    lines_fts(text)                 -- FTS5 over lines (rowid = lines.id)
    line_spans(id, line_id, segment_id,
               start REAL, end REAL,  -- first/last capture time the line was continuously on screen
               x, y, w, h REAL,       -- where: normalized 0–1, top-left origin
               fast INTEGER)          -- 1 if from fast OCR (may be replaced by a better read later)
    bookmarks(id, segment_id, time REAL, x, y, w, h,  -- a region the user saved (normalized, top-left)
              kind TEXT,            -- 'bookmark' | 'text' | 'image' (copied as text/image from Playback)
              text TEXT, created REAL,
              note TEXT)            -- the user's own note on it (NULL if none)
    idle_periods(segment_id, start REAL, end REAL)    -- screen unchanged between these times
    app_switches(time REAL, app TEXT, bundle_id TEXT) -- every change of the frontmost app, at the moment it
                                                      -- happened; app NULL = not recorded from then on (paused,
                                                      -- or an excluded app in front). New: older history has none
    captions(id, start REAL, end REAL, text TEXT,     -- speech, transcribed on device
             source TEXT,          -- 'system' (what the Mac played) or 'microphone' (the user, during a call)
             embedding BLOB,       -- who spoke: voice embedding, little-endian float32, unit length: 128 numbers
                                   -- (newer) or 256 (older lines); compare only equal lengths. NULL = unknown
             engine TEXT,          -- what transcribed it: 'SpeechTranscriber' (Apple's newer model, macOS 26+,
                                   -- better on conversations) or 'SFSpeechRecognizer' (older dictation model)
             speaker INTEGER,      -- the speaker's number: lines with the same number were matched to the same
                                   -- voice while listening; NULL = unknown (and for older lines)
             speaker_name TEXT,    -- who's speaking, by name; NULL = not named
             speaker_name_source TEXT,  -- 'user': the user named this line in the transcript (ground truth, trust
                                   -- it); 'agent': guessed by an agent (Refine Transcript)
             original_text TEXT,   -- what speech recognition heard, when an agent has since cleaned up `text`
                                   -- (Refine Transcript); NULL otherwise. `text` is always the version to use
             refine_task TEXT,     -- the agent task that refined it (agent_tasks.id; its answer summarizes it)
             apps TEXT,            -- the apps it came from, comma-separated bundle IDs: for 'system', the apps
                                   -- playing audio then (output open: not necessarily audible, so possibly several);
                                   -- for 'microphone', the apps recording it (com.eponymous.opticon alone: Opticon
                                   -- recording by itself, from Start Microphone). NULL = unknown (and older lines)
             microphone TEXT)      -- for 'microphone', the name of the microphone recorded ("MacBook Air
                                   -- Microphone", "AirPods Pro"); NULL for 'system' and older lines
    captions_fts(text)                                -- FTS5 over captions (rowid = captions.id)
    meetings(id INTEGER PRIMARY KEY,  -- named transcripts, set by Refine Transcript (a call, a video, an interview)
             start REAL,           -- Unix seconds; its captions are those whose middle is between start and end
             end REAL,             -- NULL: still going on when it was refined (it ends where its captions next
                                   -- pause for 2 minutes)
             title TEXT,
             kind TEXT,            -- 'call' (the user took part: a meeting, call, conversation), 'video', 'lecture',
                                   -- 'podcast' or 'other'; NULL if refined before this was kept
             summary TEXT,         -- JSON {"blocks": […]} like agent_tasks.answer: what was said, decisions,
                                   -- action items, by speaker
             task TEXT,            -- the Refine Transcript task that set it (agent_tasks.id)
             updated REAL)
    sounds(start REAL, end REAL,   -- what kind of sound was playing whenever audio was captured, from the
           source TEXT,            --   Mac's built-in classifier: readings every ~3 s
           label TEXT,             --   joined into stretches. label: 'music', 'speech', 'singing', 'laughter',
           confidence REAL)        --   'typing', 'applause', 'dog_bark', … (~300 kinds); a stretch can overlap
                                   --   others (music under speech). source 'system' | 'microphone'. No silence rows.
    agent_tasks(id TEXT,           -- questions asked of an agent from Opticon (Playback's search bar, suggestions)
                prompt TEXT,       -- the question
                agent TEXT,        -- 'claudeCode' | 'codex'
                asked REAL, started REAL, finished REAL,
                state TEXT,        -- 'queued' | 'running' | 'done' | 'failed' | 'cancelled'
                answer TEXT,       -- JSON {"blocks":[{"type":"text","text":"…"}, {"type":"moment","time":…}, …]};
                                   -- the error message instead when failed
                steps TEXT,        -- JSON [{"kind":"tool"|"thinking"|"info","text":"…"}]: what the agent did
                collapsed INTEGER,
                prologue REAL,     -- asked while Playback showed the history before the recordings; else NULL
                transcript REAL,   -- a Refine Transcript task: when its transcript starts; prompt is the
                                   -- transcript's title and answer its summary
                monitor TEXT,      -- a monitor (a task that keeps watching for something): JSON with its check
                                   -- script, interval and state; NULL for ordinary tasks
                report TEXT,       -- a report a monitor posted (prompt is its title): the URL it opens; else NULL
                source TEXT,       -- a report a monitor posted: that monitor's id; else NULL
                session TEXT,      -- the agent's session or thread id (resumed for a follow-up)
                follow_ups TEXT)   -- JSON [{"question":"…","asked":…,"answer":"<JSON blocks, like answer>","failure":"…"}]:
                                   -- questions the user asked under the answer, in order; NULL if none
    ```

    Text isn't stored per frame: a line seen on 300 consecutive frames is one `line_spans` row covering
    `start..end`. To get "the text on screen at time T": spans with `start <= T AND end >= T`.

    ## Recipes

    Full-text search (FTS5 syntax: `"exact phrase"`, `word*` prefix, `a OR b`, `NEAR(a b)`):
    ```sql
    SELECT datetime(sp.start,'unixepoch','localtime') AS first_seen,
           datetime(sp.end,'unixepoch','localtime')   AS last_seen,
           l.text, s.path, c.app, c.window, c.url
    FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid
    JOIN line_spans sp ON sp.line_id = l.id
    JOIN segments s ON s.id = sp.segment_id
    LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = sp.segment_id AND time >= sp.start ORDER BY time LIMIT 1)
    LEFT JOIN contexts c ON c.id = f.context_id
    WHERE lines_fts MATCH 'kubernetes'
    ORDER BY sp.start DESC LIMIT 30;
    ```

    Search app names, window titles and URLs (e.g. "that GitHub PR", "the Figma file"):
    ```sql
    SELECT c.app, c.window, c.url, datetime(min(f.time),'unixepoch','localtime') AS first,
           datetime(max(f.time),'unixepoch','localtime') AS last, count(*) AS frames
    FROM contexts_fts JOIN contexts c ON c.id = contexts_fts.rowid
    JOIN frames f ON f.context_id = c.id
    WHERE contexts_fts MATCH 'github'
    GROUP BY c.id ORDER BY last DESC LIMIT 30;
    ```

    What was on screen at a moment (nearest frame, then its text top-to-bottom):
    ```sql
    SELECT f.time, s.path, f.frame_index, c.app, c.window, c.url
    FROM frames f JOIN segments s ON s.id = f.segment_id LEFT JOIN contexts c ON c.id = f.context_id
    ORDER BY abs(f.time - strftime('%s','2026-11-04 15:30:00','utc')) LIMIT 1;

    SELECT l.text FROM line_spans sp JOIN lines l ON l.id = sp.line_id
    WHERE sp.segment_id = :segment_id AND sp.start <= :t AND sp.end >= :t
    ORDER BY round(sp.y, 2), sp.x;
    ```
    (`strftime('%s', '<local time>', 'utc')` converts a local wall-clock time to Unix seconds.)

    Timeline of a day (consecutive frames grouped by app/window):
    ```sql
    WITH f AS (
      SELECT f.time, c.app, c.window, c.url,
             f.context_id IS NOT lag(f.context_id) OVER (ORDER BY f.time) AS changed
      FROM frames f LEFT JOIN contexts c ON c.id = f.context_id
      WHERE f.time >= strftime('%s','2026-11-04','utc') AND f.time < strftime('%s','2026-11-05','utc')
    ), g AS (SELECT *, sum(changed) OVER (ORDER BY time) AS grp FROM f)
    SELECT datetime(min(time),'unixepoch','localtime') AS from_, datetime(max(time),'unixepoch','localtime') AS to_,
           app, window, url
    FROM g GROUP BY grp ORDER BY min(time);
    ```

    Time per app (counts gaps between captures up to 10 s, so breaks and unrecorded time don't count;
    compacted idle stretches are excluded the same way):
    ```sql
    WITH f AS (
      SELECT c.app, lead(f.time) OVER (ORDER BY f.time) - f.time AS dt
      FROM frames f LEFT JOIN contexts c ON c.id = f.context_id
      WHERE f.time >= strftime('%s','now','-7 days')
    )
    SELECT app, round(sum(min(dt, 10)) / 3600.0, 2) AS hours
    FROM f WHERE dt IS NOT NULL GROUP BY app ORDER BY hours DESC;
    ```
    Exact time per app from `app_switches` (each row lasts until the next; more precise than counting frames, and
    catches switches between frames). Cap each stretch so a forgotten window overnight doesn't count:
    ```sql
    WITH s AS (
      SELECT app, time, lead(time) OVER (ORDER BY time) - time AS dt FROM app_switches
      WHERE time >= strftime('%s','now','-1 day')
    )
    SELECT app, round(sum(min(dt, 1800)) / 3600.0, 2) AS hours, count(*) AS switches
    FROM s WHERE app IS NOT NULL AND dt IS NOT NULL GROUP BY app ORDER BY hours DESC;
    ```
    Idle time is still in there (the app stays in front); subtract `idle_periods` or cross-check with frames for
    "active" time. Older history has no `app_switches` rows; use the frames recipe above for it.

    Files that were open (documents), with when:
    ```sql
    SELECT c.document, c.app, datetime(min(f.time),'unixepoch','localtime') AS first,
           datetime(max(f.time),'unixepoch','localtime') AS last, count(*) AS frames
    FROM frames f JOIN contexts c ON c.id = f.context_id
    WHERE c.document IS NOT NULL AND f.time >= strftime('%s','now','-7 days')
    GROUP BY c.document ORDER BY last DESC LIMIT 30;
    ```

    The front window alone, as an image: crop its frame to `win_x/y/w/h` (same normalized form as bookmarks,
    `crop=iw*w:ih*h:iw*x:ih*y`; clamp to 0–1 first, the window may reach past the screen edge).

    For websites, group by the host: `substr(url, instr(url,'//')+2, instr(substr(url, instr(url,'//')+2),'/')-1)`.

    ## Mouse input

    Each frame stores what the pointer did since the previous frame in `frames.input`. It's JSONB where SQLite supports it, so always read it through
    `json(input)` / `json_each(input)`. It's a list of compact arrays, one per event:

        [E, T, X, Y, ...]
        E  event: 0 move, 1 drag (moving with a button held), 2 down, 3 up, 4 scroll
        T  milliseconds relative to the frame's capture (negative = before it)
        X Y  position in the saved frame image's pixels (top-left origin); outside the image = another display
        drag, up: [E, T, X, Y, button]                   button: 0 left, 1 right, 2+ other
        down:     [E, T, X, Y, button, clicks, "target"?]  clicks: 2 = double-click; target: what was clicked
        scroll:   [E, T, X, Y, dx, dy, trackpad]          amount in points if trackpad = 1, else lines

    `target` comes from Accessibility, e.g. `"AXButton Send"`, `"AXLink Pricing"`; it's never set for password
    fields, and text fields don't include their contents. Scroll bursts within 50 ms are merged.

    Movement is thinned: points that straight-line interpolation (in time) reproduces within 2 points are dropped,
    so the pointer's position at any moment is the linear interpolation between neighboring events. Nothing is
    recorded over Opticon's own windows, or while recording is paused (including while a private window, password
    manager, excluded app, site or folder, or the Trash is on screen). The keyboard is never recorded.

    Clicks, with what was clicked, newest first:
    ```sql
    SELECT datetime(f.time + e.value ->> '$[1]' / 1000.0, 'unixepoch', 'localtime') AS at,
           e.value ->> '$[6]' AS target, e.value ->> '$[4]' AS button, e.value ->> '$[5]' AS clicks,
           c.app, c.window
    FROM frames f, json_each(f.input) e LEFT JOIN contexts c ON c.id = f.context_id
    WHERE f.input IS NOT NULL AND e.value ->> '$[0]' = 2
    ORDER BY f.time DESC LIMIT 50;
    ```
    How busy the mouse was per hour (clicks and scroll distance), a decent "actively working" signal:
    ```sql
    SELECT strftime('%Y-%m-%d %H:00', f.time, 'unixepoch', 'localtime') AS hour,
           sum(e.value ->> '$[0]' = 2) AS clicks,
           sum(CASE WHEN e.value ->> '$[0]' = 4 THEN abs(e.value ->> '$[5]') ELSE 0 END) AS scrolled
    FROM frames f, json_each(f.input) e WHERE f.input IS NOT NULL
    GROUP BY hour ORDER BY hour DESC LIMIT 48;
    ```
    The pointer's path over a few frames (X/Y draw directly on the extracted frame images):
    ```sql
    SELECT f.frame_index, e.value ->> '$[0]' AS e, e.value ->> '$[1]' AS ms, e.value ->> '$[2]' AS x, e.value ->> '$[3]' AS y
    FROM frames f JOIN segments s ON s.id = f.segment_id, json_each(f.input) e
    WHERE s.path = '2026-11-04/21-58-38.mp4' AND f.frame_index BETWEEN 180 AND 185 ORDER BY f.time, ms;
    ```

    ## Captions (speech in the Mac's audio)

    Two optional sources, both off by default and transcribed on device into `captions` (one row per line of
    speech with its start and end time); the audio itself isn't kept (unless "Keep raw audio" is on, see Files):
    - `system`: "Caption your Mac's system audio", speech in what the Mac plays (videos, the other side of calls).
    - `microphone`: "Caption meeting audio", the user's microphone, only while another app (a call) is recording
      from it, so it's the user's side of meetings. What the speakers play is removed from it first (echo
      cancellation), so the other side of a call isn't repeated here; a stray short line can still slip through.
    Nothing is transcribed while recording is paused or from excluded apps. Captions aren't tied to frames; match
    them by time. Filter with `source = 'microphone'` for what the user said.

    **Refined transcripts.** Where the user ran Refine Transcript, an agent cleaned up `text` (misheard words fixed
    from what was on screen; the recognition it replaced is in `original_text`, for the record) and
    `speaker_name` names who said each line. Use `text` and show `speaker_name` (a name with
    `speaker_name_source = 'user'` was given by the user: trust it).

    **Meetings.** A transcript is normally a stretch of captions with no pause over 2 minutes. Where Refine
    Transcript has run, `meetings` says what the stretches really are: each has a title, a start and end, and a
    summary (`summary` blocks: start from it when asked about a meeting, and check the captions for detail).
    Captions outside every meeting are still grouped by the 2-minute rule.

    **Sounds.** `sounds` says what kind of sound was playing, whether or not anything was said: when music was on
    (`label = 'music'`), laughter, applause, typing. Captions are only speech; a song's lyrics may show up as
    captions, and `sounds` tells you it was music. When music was playing today, and for how long:
    ```sql
    SELECT datetime(start,'unixepoch','localtime') AS from_, datetime(end,'unixepoch','localtime') AS to_,
           round((end - start) / 60, 1) AS minutes, source FROM sounds
    WHERE label = 'music' AND start >= strftime('%s','now','start of day','utc') ORDER BY start;
    ```

    What was being said around a moment, and what was on screen then:
    ```sql
    SELECT datetime(start,'unixepoch','localtime') AS at, speaker_name, text FROM captions
    WHERE end >= strftime('%s','2026-11-05 14:00','utc') AND start <= strftime('%s','2026-11-05 14:30','utc')
    ORDER BY start;
    ```
    Find something that was said (full-text, same syntax as `lines_fts`), with what was on screen:
    ```sql
    SELECT datetime(c.start,'unixepoch','localtime') AS at, c.text, ctx.app, ctx.window, ctx.url
    FROM captions_fts JOIN captions c ON c.id = captions_fts.rowid
    LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE time <= c.end ORDER BY time DESC LIMIT 1)
    LEFT JOIN contexts ctx ON ctx.id = f.context_id
    WHERE captions_fts MATCH '"interest"* "rates"*'
    ORDER BY c.start DESC LIMIT 30;
    ```
    Playback's search covers captions too (results with a waveform icon).

    A meeting as one transcript, both sides in order (`microphone` = the user, `system` = everyone else):
    ```sql
    SELECT time(start,'unixepoch','localtime') AS at,
           COALESCE(speaker_name, CASE source WHEN 'microphone' THEN 'Me' ELSE 'Them' END) AS who,
           text
    FROM captions
    WHERE start >= strftime('%s','2026-11-05 13:00','utc') AND start < strftime('%s','2026-11-05 14:00','utc')
    ORDER BY start;
    ```
    Lines are split at pauses and sentence ends and are at most ~10 s long, so one sentence can span two rows.

    ### Who spoke: speaker numbers and embeddings

    Newer lines are split where the speaker changes, and `captions.speaker` numbers the voice: lines with the
    same number (and source) were matched to the same voice while Opticon listened. Start from it. The numbers
    are matched automatically and can be wrong: one person can get two numbers (their audio changed, or after a
    long gap: a voice not heard for 30 minutes needs a closer match to get its number back, and after a day it
    always gets a new one), and two similar voices can share one.

    `captions.embedding` is the line's voice fingerprint, unit-length little-endian float32, so the dot product
    of two is their cosine similarity. Lines with a `speaker` have 128 numbers (pyannote community-1 WeSpeaker
    embeddings after its PLDA transform): compared as they are, lines at 0.75 or more are the same voice (on
    7,400 lines with names, that grouping put one person's lines together 95% of the time and two people
    together 3%; subtracting the stretch's mean first did worse). Older lines have 256 (raw WeSpeaker
    ResNet34-LM; NULL under 0.5 s): same voice > 0.5, different < 0.3. Never compare embeddings of different
    lengths. Use them to check or merge speaker numbers, to group older lines, or to find where a known voice
    spoke. In JavaScript (`Opticon --js`, see Scripts in JavaScript) there's help for it:
    ```js
    // A stretch's captions, each with its embedding as a Float32Array (null where there's none).
    const lines = opticon.voices(t0, t1, { source: 'system' });
    // Group them by voice: sets line.voice (1, 2, …; most lines first) and returns the voices.
    const voices = opticon.voice.group(lines);          // { threshold } to be stricter or looser
    for (const v of voices) console.log(`Voice ${v.voice}: ${v.lines.length} lines, numbered`,
      [...new Set(v.lines.map(l => l.speaker))].join(', '), '·', v.lines[0].text);
    // Where else a voice spoke: lines like it, most alike first (a line, an embedding or a voice).
    const later = opticon.voices(t1, t1 + 86400);
    for (const { line, similarity } of opticon.voice.like(voices[0], later).slice(0, 5))
      console.log(similarity.toFixed(2), new Date(line.start * 1000).toLocaleString(), line.text);
    // Two lines (or embeddings, or voices) compared; null if their lengths differ.
    opticon.voice.similarity(lines[0], lines[1]);
    ```
    `opticon.voice.mean(lines)` is a voice's average (unit length); `group` and `like` use the most common
    embedding length among the lines given, and leave `voice` null on lines without one of that length.
    Embeddings only say which lines sound alike, not who someone is; the next section is how to name them.

    ### Transcripts: who said what, with names

    When the user asks for a transcript (of a meeting, call, interview, video), don't stop at "Me" and "Them":
    tell the voices apart, then put names to them from evidence.

    1. **The stretch.** Find when it happened: the call app's or meeting page's frames (Zoom, Meet, Teams,
       FaceTime, Webex…) and the captions in that time. `microphone` lines are the user; `system` lines are
       everyone else (or whatever the Mac was playing). If it was refined (`refine_task`, `speaker_name`), start
       from that: names the user gave are settled, and an agent's names are a good first guess to check.
    2. **Voices.** Group the `system` lines by `speaker`, merging numbers whose embeddings match, or for older
       lines with the embedding recipe above. A line without either goes with a neighboring speaker only when the content clearly continues their sentence;
       otherwise leave it unattributed. If two groups turn out to be one person (their mic changed, they moved),
       merge them and say so; don't split or merge voices to fit a guess.
    3. **Names, from evidence (strongest first):**
       - *The call window while they talk.* Zoom, Meet, Teams and FaceTime label video tiles with names and
         highlight whoever is speaking (a colored border, or their name in the top bar). For each voice, pull the
         frames at a few of its longer lines (the frame nearest `captions.start + 1`), look at them, and see whose
         tile is highlighted; one highlighted tile across several of the same voice's lines is strong evidence.
         Read the on-screen text at those moments too (`line_spans`): participant lists, name tags, "X is
         presenting".
       - *What's said.* People address each other ("Thanks, Priya", "Sam, over to you"), introduce themselves
         ("Hi, this is Dana from…") and mention roles. The line right after someone is addressed by name is often
         theirs.
       - *Context on screen.* The calendar event, invite, chat thread or document around the meeting (attendee
         lists), and the window title.
       - *The user.* `microphone` lines are the user; their name may be on screen (the call's self-view label, an
         account menu, an email's "From"), or run `id -F` for the Mac account's full name.
    4. **Confidence.** Name a voice only with evidence, and say briefly why ("Priya: her tile is highlighted at
       2:03 and 2:11 PM; she's thanked by name at 2:05"). Without enough evidence keep "Speaker 2", maybe with a
       guess marked as one ("Speaker 2, possibly Sam"). Speech from a video or podcast isn't a participant: label it
       by its source (the app, window title or URL at the time).
    5. **Layout.** One line per turn: local time, name, what they said, with consecutive lines by the same
       speaker joined. Then, if asked, a summary and action items attributed by name.

    ## Bookmarks

    Bookmarks are regions of a frame the user deliberately saved: in Playback they drag a box over part of the
    screen and press Bookmark (⌘B), and anything they copy from Playback (Copy Text / Copy Image) is bookmarked
    too unless they turned that off. They're strong signals of what mattered to the user; prefer them when the
    question is about something they "saved", "bookmarked", "copied" or found important.

    - `kind`: `bookmark` (saved), `text` (copied as text), `image` (copied as an image).
    - `x, y, w, h`: the region, normalized 0–1 with a top-left origin, in the frame's coordinates.
    - `text`: the region's text, read by OCR shortly after the bookmark is made (briefly NULL for a new one).
    - `time`: the frame's capture time. It can differ from `frames.time` by a fraction of a millisecond, so match
      frames with a small tolerance (as below), never with `=`.
    - In the app the user sees them under tray menu › Bookmarks…, or with the bookmark button in Playback (where the
      search bar filters them). Bookmarked regions are outlined in Playback, and search results inside a bookmarked
      region are listed first.

    List bookmarks with where they were made (app, window title, URL) and their frame:
    ```sql
    SELECT b.id, datetime(b.time,'unixepoch','localtime') AS made, b.kind, b.text, b.note,
           c.app, c.window, c.url, s.path, f.frame_index, b.x, b.y, b.w, b.h
    FROM bookmarks b JOIN segments s ON s.id = b.segment_id
    LEFT JOIN frames f ON f.id = (SELECT f2.id FROM frames f2 WHERE f2.segment_id = b.segment_id
                                  AND f2.time BETWEEN b.time - 0.05 AND b.time + 0.05 LIMIT 1)
    LEFT JOIN contexts c ON c.id = f.context_id
    ORDER BY b.time DESC LIMIT 50;
    ```
    Add `WHERE b.time >= strftime('%s','2026-11-04','utc') AND b.time < strftime('%s','2026-11-05','utc')` for one
    day, or `AND b.kind = 'image'` for one kind.

    Search bookmarks (there's no FTS index on them; there are few, so `LIKE` is fine). Every word must appear in the
    text, the user's note or where it was made:
    ```sql
    SELECT b.id, datetime(b.time,'unixepoch','localtime'), b.text, b.note, c.app, c.url
    FROM bookmarks b
    LEFT JOIN frames f ON f.id = (SELECT f2.id FROM frames f2 WHERE f2.segment_id = b.segment_id
                                  AND f2.time BETWEEN b.time - 0.05 AND b.time + 0.05 LIMIT 1)
    LEFT JOIN contexts c ON c.id = f.context_id
    WHERE lower(coalesce(b.text,'') || ' ' || coalesce(b.note,'') || ' ' || coalesce(c.app,'') || ' ' || coalesce(c.window,'') || ' ' || coalesce(c.url,''))
          LIKE '%invoice%'            -- one LIKE per word, joined with AND
    ORDER BY b.time DESC;
    ```

    All the text inside a bookmarked region, top to bottom (more complete than `b.text` if OCR missed something):
    ```sql
    WITH b AS (SELECT * FROM bookmarks WHERE id = :id)
    SELECT l.text FROM b
    JOIN line_spans sp ON sp.segment_id = b.segment_id AND sp.start <= b.time + 0.05 AND sp.end >= b.time - 0.05
    JOIN lines l ON l.id = sp.line_id
    WHERE sp.x < b.x + b.w AND sp.x + sp.w > b.x AND sp.y < b.y + b.h AND sp.y + sp.h > b.y
    ORDER BY round(sp.y, 2), sp.x;
    ```

    A bookmark as an image: its frame cropped to its region, without the mouse's trail (`opticon-frame` in a task
    Opticon runs):
    ```sh
    "{{OPTICON_APP}}" --frame 1762275534.82 --no-trail --crop 0.328,0.238,0.309,0.0737 --max 0 bookmark-1.png
    ```
    Export every bookmark to PNGs (look at them when the question is visual):
    ```sh
    cd "{{STORAGE}}" && sqlite3 -readonly -separator ' ' opticon.sqlite "
      SELECT b.id, b.time, b.x, b.y, b.w, b.h FROM bookmarks b" |
    while read -r id t x y w h; do
      "{{OPTICON_APP}}" --frame "$t" --no-trail --crop "$x,$y,$w,$h" --max 0 "/tmp/bookmark-$id.png"
    done
    ```

    ## Earlier questions and answers

    The user may have asked this before: day summaries, weekly time reports, meeting transcripts and other
    questions asked from Opticon are kept in `agent_tasks` with their answers. Check before redoing the work, and
    say when you're building on an earlier answer (and from when: the history may have changed since).
    ```sql
    -- Earlier questions or answers mentioning a word, newest first; text blocks of the answer only
    SELECT datetime(asked, 'unixepoch', 'localtime') AS asked, state, prompt,
           (SELECT group_concat(b.value ->> '$.text', char(10)) FROM json_each(answer, '$.blocks') b
            WHERE b.value ->> '$.type' = 'text') AS answer
    FROM agent_tasks
    WHERE state = 'done' AND (prompt LIKE '%standup%' OR answer LIKE '%standup%')
    ORDER BY asked DESC LIMIT 5;
    ```
    (Over the MCP connector, the `agent_tasks` tool does this, with the answers as text.)

    ## Linking to a moment

    Opticon opens links like these in Playback, at that moment (the nearest captured frame), optionally with a
    region of the frame selected:

        opticon://playback?t=1762366512.42
        opticon://playback?t=1762366512.42&crop=0.12,0.30,0.40,0.15
        opticon://playback?t=2026-11-05T14:03:00

    - `t`: Unix seconds (a `frames.time`, span or caption time) or a local time `YYYY-MM-DDTHH:MM:SS`.
    - `crop` (optional): `x,y,w,h`, normalized 0–1 with a top-left origin, like `line_spans` and `bookmarks`.

    When you cite something you found, include its link (as a Markdown link, e.g.
    `[2:03 PM in Zoom](opticon://playback?t=1762366512.42)`) so the user can click straight to it; add `crop` to
    point at the exact region (an error message, a chart, a name). In a terminal, `open "<link>"` opens it.

    ## Scripts in JavaScript: `Opticon --js`

    For anything more than a query or two (a daemon's check script, a report built from several queries, state
    kept between runs), write JavaScript and run it with Opticon's own runtime: nothing to install (no Python, Node
    or jq on a stock Mac), and it can do what Opticon can.
    ```sh
    "{{OPTICON_APP}}" --js script.js [args…]        # or: "{{OPTICON_APP}}" --js -e "console.log(opticon.today())"
    ```
    The script is the body of an async function (`await` works anywhere); everything is synchronous underneath.
    Paths are relative to the working directory. What's there:

    - `opticon.sql(statement, [params])` → rows as objects, numbers as numbers (one read-only statement, `?` params;
      a Date param is Unix seconds). `opticon.value(statement, [params])` → the first column of the first row, or null.
    - `opticon.frame(time, {out, trail, crop: [x,y,w,h], max, overlay})` → `{path, width, height, frameWidth,
      frameHeight, time, app, window, url, description}`: as `--frame` (overlay: an SVG file or the SVG text itself).
    - `opticon.notify(message, {title, url})`, `opticon.report(title, file, {text, url})`, `opticon.wake(message)`:
      print a daemon's `NOTIFY:`, `REPORT:` or wake line (each on one line).
    - `opticon.pdf(page.html[, out.pdf])` and `opticon.refine(start[, end])`: as `opticon-pdf` and `opticon-refine` (in
      a task's folder, with Opticon running).
    - `opticon.link(time[, crop])` → an `opticon://playback` link; `opticon.now()`, `opticon.today()` (local
      midnight), `opticon.ago(seconds)`: Unix seconds. `opticon.storage`: the storage folder.
    - `opticon.voices(start, end, {source})` → captions with their voice embeddings as Float32Arrays, and
      `opticon.voice.group/like/similarity/mean` to compare them (see "Who spoke"). A blob from `opticon.sql` is a
      Uint8Array.
    - `state.get(key, fallback)`, `state.set(key, value)`, `state.delete(key)`, `state.all()`: kept in `state.json`
      in the working directory, between runs.
    - `` html`<td>${value}</td>` `` escapes what's put in (arrays are joined, nested html`` isn't escaped again);
      `html.raw(s)` isn't escaped. `String(html`…`)` for the text.
    - Node's basics: `console.log/warn/error` (warn and error to stderr), `process.argv/env/exit/cwd`,
      `require('fs')` (readFileSync, writeFileSync, appendFileSync, existsSync, readdirSync, mkdirSync, rmSync,
      renameSync, statSync, and `fs.readJSON(path, fallback)`, `fs.writeJSON(path, value)`), `require('path')`,
      `require('child_process')` (execSync, spawnSync), `require('os')`, `fetch` (and `fetchSync`), `sleep(ms)`,
      and `exec(command[, input])` → `{stdout, stderr, status}` without throwing. No packages, no `import`.
    - An error prints `script.js:LINE: …` and ends it with status 1; `process.exit(n)` ends it with n.
    - Run by a button in a report's page (the page's `opticon.run` and `opticon.runFile` in the report viewer):
      `opticon.input` is what the page passed (undefined otherwise), and what the script returns (`return {…}` at its
      top level, anything JSON) goes back to the page.

    A daemon's check in JavaScript:
    ```js
    // Notify once a day when YouTube passes an hour.
    const mins = opticon.value(`SELECT count(*) * 2 / 60.0 FROM frames f JOIN contexts c ON c.id = f.context_id
      WHERE f.time >= ? AND c.url LIKE '%youtube.com%'`, [opticon.today()]);
    if (mins >= 60 && state.get('told') !== opticon.today()) {
      state.set('told', opticon.today());
      opticon.notify(`${Math.round(mins)} minutes on YouTube today`, { title: 'YouTube' });
    }
    ```
    (A real check counts time by frame gaps, as in Recipes, not frames × 2.)

    ## Tips

    - Start narrow (a time range, an app, a distinctive word), then widen. Results can be large; always `LIMIT`.
    - `lines_fts` and `contexts_fts` are external-content FTS tables: query them with `MATCH` and join back by rowid.
    - Recent frames may not be OCR'd yet (`ocr_state = 0`); look at the image if text is missing.
    - When you cite something, give the local time and app/window, and an `opticon://playback?t=…` link (above) so
      the user can jump to it in Playback.
    """#
}


/// The agents, the same in setup and Settings: the skill for Claude Code and ChatGPT + Codex, and the
/// Claude Desktop connector.
struct AgentIntegrationRows: View {
  @ObservedObject var settings: Settings

  var body: some View {
    AgentSkillsList(storage: settings.storageFolder)
    ClaudeDesktopConnectorRow()
  }
}

/// Playback's suggested questions switch (Settings › Agents only; on by default).
struct SuggestedQuestionsToggle: View {
  @ObservedObject var settings: Settings

  var body: some View {
    Toggle(isOn: $settings.suggestedActions) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Suggest questions in Playback")
        Text("Pills above the search bar like “Transcribe recent meeting”, “Summarize my day” and “Weekly time report”.")
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Install / remove buttons for the Opticon skill, one row per agent.
struct AgentSkillsList: View {
  let storage: URL
  @State private var statuses: [AgentSkill.Agent: AgentSkill.Status] = [:]
  @State private var error: String?

  var body: some View {
    ForEach(AgentSkill.Agent.skillTargets) { agent in
      HStack(spacing: 10) {
        Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 20, height: 20)
        VStack(alignment: .leading, spacing: 2) {
          Text(agent.settingsName)
          Text(subtitle(agent)).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        switch statuses[agent] ?? .notInstalled {
        case .installed:
          Label("Installed", systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green).labelStyle(.titleAndIcon).font(.callout)
          Button { act { try AgentSkill.uninstall(for: agent) } } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .help("Remove the skill")
        case .outdated:
          Button("Update") { act { try AgentSkill.install(for: agent, storage: storage) } }
        case .notInstalled:
          Button("Install") { act { try AgentSkill.install(for: agent, storage: storage) } }
        }
      }
    }
    .onAppear(perform: refresh)
    if let error {
      Text(error).font(.caption).foregroundStyle(.red)
    }
  }

  private func subtitle(_ agent: AgentSkill.Agent) -> String {
    let path = agent.skillFile.deletingLastPathComponent().path
      .replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    let onMac = agent == .claudeCode ? agent.isInstalledOnMac : ([.codex, .grok, .muse, .opencode, .antigravity] as [AgentSkill.Agent]).contains { $0.isInstalledOnMac }
    if statuses[agent] == .notInstalled && !onMac { return "Not found on this Mac · \(path)" }
    return path
  }

  private func act(_ f: () throws -> Void) {
    do {
      try f()
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
    refresh()
  }

  private func refresh() {
    var s: [AgentSkill.Agent: AgentSkill.Status] = [:]
    for a in AgentSkill.Agent.skillTargets { s[a] = AgentSkill.status(for: a, storage: storage) }
    statuses = s
  }
}

/// Example questions and a "Show Skill…" button, shown under the agent list.
struct AgentSkillsFooter: View {
  let storage: URL

  var body: some View {
    HStack(alignment: .top) {
      Text("Then ask things like “what was that error I saw this morning?” or “how much time did I spend in Figma this week?”")
        .font(.caption).foregroundStyle(.secondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
      Spacer()
      Button("Show Skill…") { preview() }.fixedSize()
    }
  }

  /// Writes the skill to a temporary file and opens it, so the user can read what an agent will see.
  private func preview() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Opticon SKILL.md")
    try? AgentSkill.contents(storage: storage).write(to: url, atomically: true, encoding: .utf8)
    if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
      NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    } else {
      NSWorkspace.shared.open(url)
    }
  }
}
