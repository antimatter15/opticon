import AppKit
import Foundation
import SwiftUI

/// A skill that teaches coding agents (Claude Code, Codex) how to read Opticon's recordings and index.
enum AgentSkill {
  enum Agent: String, CaseIterable, Identifiable {
    case claudeCode, codex
    var id: String { rawValue }

    var name: String {
      switch self {
      case .claudeCode: return "Claude Code"
      case .codex: return "Codex"
      }
    }

    /// The agent's config folder; its presence means the agent is set up on this Mac.
    var home: URL {
      let h = FileManager.default.homeDirectoryForCurrentUser
      switch self {
      case .claudeCode: return h.appendingPathComponent(".claude", isDirectory: true)
      case .codex: return h.appendingPathComponent(".codex", isDirectory: true)
      }
    }

    /// Where the skill goes. Codex reads user skills from the shared `~/.agents/skills` folder.
    var skillFile: URL {
      let h = FileManager.default.homeDirectoryForCurrentUser
      switch self {
      case .claudeCode: return home.appendingPathComponent("skills/\(AgentSkill.name)/SKILL.md")
      case .codex: return h.appendingPathComponent(".agents/skills/\(AgentSkill.name)/SKILL.md")
      }
    }

    /// Where earlier versions of Opticon put the skill.
    var legacySkillFolder: URL? {
      self == .codex ? home.appendingPathComponent("skills/\(AgentSkill.name)", isDirectory: true) : nil
    }

    var isInstalledOnMac: Bool { FileManager.default.fileExists(atPath: home.path) }
  }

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
    // Move skills from old locations.
    for agent in Agent.allCases {
      guard let old = agent.legacySkillFolder, FileManager.default.fileExists(atPath: old.path) else { continue }
      if status(for: agent, storage: storage) == .notInstalled { try? install(for: agent, storage: storage) }
      try? FileManager.default.removeItem(at: old)
    }
    for agent in Agent.allCases where status(for: agent, storage: storage) == .outdated {
      try? install(for: agent, storage: storage)
    }
  }

  static func contents(storage: URL) -> String {
    template.replacingOccurrences(of: "{{STORAGE}}", with: storage.path)
      .replacingOccurrences(of: "{{FPS}}", with: String(SegmentFormat.playbackFPS))
  }

  private static let template = #"""
    ---
    name: opticon
    description: Search and analyze the user's Opticon screen history — everything on their Mac's screen, recorded every couple of seconds, with OCR'd text, app names, window titles and browser URLs in SQLite. Use when the user asks what they were doing/reading/working on at some time, to find something they saw on screen ("that error", "the doc about X", "the link from yesterday"), how they spent their time, which apps or sites they used, or to pull a screenshot or clip from their past screen.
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
        09-30-12.frames               one capture time per line (Unix seconds, 3 decimals): line N = frame N
      .ocr-pending/                   internal queue; ignore
    ```

    - Frame N of a segment is shown at media time **N / {{FPS}} s** (the video plays at {{FPS}} fps; each frame is
      one capture, ~2 s of real time). The newest segment is still being written but is readable.
    - `frames.frame_index` in the database matches the video frame number and the `.frames` line number.
    - Long stretches where the screen didn't change are compacted: only the first and last frames are kept and
      the stretch is listed in `idle_periods`. Don't read a gap there as "no activity recorded"; the screen was static.

    ### Getting a frame as an image

    ```sh
    # frame 185 of 2026-11-04/21-58-38.mp4  (185 / {{FPS}} = 12.333 s)
    ffmpeg -loglevel error -ss 12.333 -i "{{STORAGE}}/2026-11-04/21-58-38.mp4" -frames:v 1 -y /tmp/frame.png
    ```
    Without ffmpeg (Swift, macOS): `AVAssetImageGenerator` with `requestedTimeToleranceBefore/After = .zero`.
    Look at the image when the user's question is visual or OCR text is ambiguous. A short clip:
    `ffmpeg -ss <start> -to <end> -i seg.mp4 -c copy clip.mp4`.

    ## Database schema

    ```sql
    segments(id, path TEXT,        -- relative to the storage folder, e.g. '2026-11-04/21-58-38.mp4'
             start REAL, compacted INTEGER)
    frames(id, segment_id, frame_index INTEGER, time REAL,
           context_id INTEGER,      -- what was on screen (contexts.id), may be NULL
           ocr_state INTEGER)       -- 0 not read yet, 1 read, 2 failed, 3 read with fast (low-power) OCR
    contexts(id, hash, app TEXT,    -- frontmost app name, e.g. 'Google Chrome'
             bundle_id TEXT,        -- e.g. 'com.google.Chrome'
             window TEXT,           -- frontmost window title
             url TEXT,              -- browser page URL when the front app is a browser
             windows_json TEXT)     -- every visible window: [{"app":"…","title":"…"}]
    contexts_fts(app, window, url)  -- FTS5 over contexts (rowid = contexts.id)
    lines(id, hash, text TEXT)      -- each distinct line of on-screen text, stored once
    lines_fts(text)                 -- FTS5 over lines (rowid = lines.id)
    line_spans(id, line_id, segment_id,
               start REAL, end REAL,  -- first/last capture time the line was continuously on screen
               x, y, w, h REAL,       -- where: normalized 0–1, top-left origin
               fast INTEGER)          -- 1 if from fast OCR (may be replaced by a better read later)
    bookmarks(id, segment_id, time REAL, x, y, w, h,  -- a region the user saved (normalized, top-left)
              kind TEXT,            -- 'bookmark' | 'text' | 'image' (copied as text/image from Playback)
              text TEXT, created REAL)
    idle_periods(segment_id, start REAL, end REAL)    -- screen unchanged between these times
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
    For websites, group by the host: `substr(url, instr(url,'//')+2, instr(substr(url, instr(url,'//')+2),'/')-1)`.

    Bookmarks (regions the user deliberately saved or copied — good signals of what mattered):
    ```sql
    SELECT datetime(b.time,'unixepoch','localtime'), b.kind, b.text, s.path, b.x, b.y, b.w, b.h
    FROM bookmarks b JOIN segments s ON s.id = b.segment_id ORDER BY b.time DESC;
    ```
    To crop a bookmark from its frame, find the frame with `segment_id = b.segment_id AND time = b.time`, extract
    it, then crop `x*W, y*H, w*W, h*H` (top-left origin).

    ## Tips

    - Start narrow (a time range, an app, a distinctive word), then widen. Results can be large; always `LIMIT`.
    - `lines_fts` and `contexts_fts` are external-content FTS tables: query them with `MATCH` and join back by rowid.
    - Recent frames may not be OCR'd yet (`ocr_state = 0`); look at the image if text is missing.
    - When you cite something, give the local time and app/window so the user can find it in Playback (⌘⇧ + scroll).
    """#
}


/// Install / remove buttons for the Opticon skill, one row per agent.
struct AgentSkillsList: View {
  let storage: URL
  @State private var statuses: [AgentSkill.Agent: AgentSkill.Status] = [:]
  @State private var error: String?

  var body: some View {
    ForEach(AgentSkill.Agent.allCases) { agent in
      HStack(spacing: 10) {
        Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 20, height: 20)
        VStack(alignment: .leading, spacing: 2) {
          Text(agent.name)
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
    if statuses[agent] == .notInstalled && !agent.isInstalledOnMac { return "Not found on this Mac · \(path)" }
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
    for a in AgentSkill.Agent.allCases { s[a] = AgentSkill.status(for: a, storage: storage) }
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
