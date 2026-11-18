import CoreGraphics
import Foundation
import SQLite3
#if canImport(FoundationModels)
import FoundationModels
#endif

/// "Local Apple LLM": answers a question from Playback's search bar with Apple's on-device model
/// (FoundationModels, macOS 26+ with Apple Intelligence on) instead of a coding agent. It has a few fixed,
/// read-only tools over the database (search, activity, calls, transcript, the text on screen at a moment)
/// in place of a shell, and a small context (8K tokens), so tool results are kept short. Good for "when
/// did I…" and "what was…" questions; weaker at long summaries and many-step digging.
enum LocalAgent {
  /// Stands in for an executable in `AgentRunner.available` (nothing is launched).
  static let marker = URL(fileURLWithPath: "/System/Library/Frameworks/FoundationModels.framework")

  /// macOS 26 or newer, and the model is ready (Apple Intelligence on, the model downloaded).
  static var isAvailable: Bool {
    #if canImport(FoundationModels)
    if #available(macOS 26, *) { return SystemLanguageModel.default.isAvailable }
    #endif
    return false
  }

  /// A step to show on the task's card: what it's looking up.
  typealias Report = @MainActor @Sendable (AgentTask.Step.Kind, String) -> Void

  #if canImport(FoundationModels)
  /// The answer, as the JSON blocks the coding agents give (text, then moments to look at).
  @available(macOS 26, *)
  static func answer(_ question: String, storage: URL, viewing: Date?, selected: AgentPrompt.Selected,
                     history: String?, report: @escaping Report) async throws -> String {
    let db = try Reader(storage.appendingPathComponent("opticon.sqlite").path)
    // macOS 27: the model can see images. Pictures a tool returns aren't shown to it, though (only ones in a
    // prompt are), so the screenshot is looked at in a session of its own, and what it saw is told.
    var look: Look?
    var boxed: String?
    if canSee, #available(macOS 27, *) {
      let looker = Looker(db: db, storage: storage)
      look = { t, q in await looker.look(at: t, question: q) }
      // A box drawn on the frame: looked inside first (the question is about it).
      if let region = selected.region, let viewing, history == nil {
        await report(.tool, "Look inside the box you drew")
        boxed = await looker.look(at: viewing.timeIntervalSince1970, question: question, area: region)
      }
    }
    let tools: [any Tool] = [
      SearchTool(db: db, report: report), ActivityTool(db: db, report: report), CallsTool(db: db, report: report),
      TranscriptTool(db: db, report: report), ScreenTool(db: db, look: look, report: report),
    ]
    var told = instructions(viewing: viewing, selected: selected, history: history, sees: look != nil)
    if let boxed { told += "\nInside the box the user drew, the screenshot shows: \(boxed)" }
    let session = LanguageModelSession(tools: tools, instructions: told)
    let response = try await session.respond(to: question, generating: Answer.self)
    return blocksJSON(response.content, db: db)
  }

  @available(macOS 26, *)
  private static func instructions(viewing: Date?, selected: AgentPrompt.Selected, history: String?, sees: Bool) -> String {
    var s = """
      You answer the user's questions about their own Mac's screen history, recorded by Opticon: the text that was on \
      screen, the apps and windows in front, and speech from calls and videos (captions). It is now \(Self.long(Date())) local time.
      Look things up with the tools; never guess or make things up. If a search finds nothing useful, try other words or \
      a longer stretch of days before giving up. For a call or meeting, find it with `calls`, then read it with `transcript`. \
      Answer briefly, with the local times of what you found. If the tools don't show the answer, say so plainly.
      """
    if sees {
      s += "\n`screenAt` also looks at the screenshot itself, for what the text can't tell (pictures, people, layout, "
        + "what's highlighted or selected, colors): give it the specific question."
    }
    if let history {
      s += "\nThe user is looking at Opticon's illustrated history of computing (not their recordings): \(history)."
    } else if let viewing {
      s += "\nThe user is looking at their screen as it was at \(stamp(viewing.timeIntervalSince1970)); \"this\" or \"here\" may mean that moment "
        + "(see `screenAt`)."
      if selected.region != nil { s += " They drew a box on it around what they mean." }
    }
    if let r = selected.range {
      s += "\nThey selected the stretch from \(stamp(r.lowerBound)) to \(stamp(r.upperBound)) on the timeline."
    }
    return s
  }

  @available(macOS 26, *)
  @Generable struct Answer {
    @Guide(description: "The answer in Markdown: short and direct, with local times (like 3:24 PM) of what was found")
    var text: String
    @Guide(description: "Up to three moments worth looking at, with times copied exactly from a tool result", .maximumCount(3))
    var moments: [Moment]
  }

  @available(macOS 26, *)
  @Generable struct Moment {
    @Guide(description: "Time exactly as a tool printed it, 'yyyy-MM-dd HH:mm:ss'")
    var time: String
    @Guide(description: "What's there, in a few words")
    var caption: String
  }

  /// `{"blocks": [...]}`. Moments whose time wasn't recorded (made up, or garbled) are left out.
  @available(macOS 26, *)
  private static func blocksJSON(_ a: Answer, db: Reader) -> String {
    var blocks: [[String: Any]] = [["type": "text", "text": a.text]]
    var seen: Set<Int> = []
    for m in a.moments {
      guard let t = AgentAnswer.time(m.time), seen.insert(Int(t)).inserted,
        db.exists("SELECT 1 FROM frames WHERE time BETWEEN ? AND ? LIMIT 1", t - 90, t + 90)
      else { continue }
      blocks.append(["type": "moment", "time": t, "caption": m.caption])
    }
    let data = (try? JSONSerialization.data(withJSONObject: ["blocks": blocks])) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }

  /// What went wrong, for the task's card.
  static func describe(_ error: Error) -> String {
    #if canImport(FoundationModels)
    if #available(macOS 26, *), let e = error as? LanguageModelSession.GenerationError {
      switch e {
      case .exceededContextWindowSize:
        return "That was more than the on-device model can hold at once (its context is small). Try a narrower question, or ask Claude or Codex."
      case .guardrailViolation:
        return "Apple's on-device model declined to answer (its safety guardrails were triggered)."
      case .assetsUnavailable:
        return "Apple's on-device model isn't ready (Apple Intelligence may be off, or still downloading)."
      case .rateLimited:
        return "Apple's on-device model is busy; try again in a moment."
      default: break
      }
    }
    #endif
    if "\(error)".contains("maximum allowed") {
      return "That was more than the on-device model can hold at once (its context is small). Try a narrower question, or ask Claude or Codex."
    }
    return error.localizedDescription
  }

  /// macOS 27, and the model takes images.
  static var canSee: Bool {
    if #available(macOS 27, *) { return SystemLanguageModel.default.capabilities.contains(.vision) }
    return false
  }

  // MARK: Tools

  @available(macOS 26, *)
  struct SearchTool: Tool {
    let db: Reader, report: Report
    let name = "search"
    let description = "Find words that were on the user's screen or spoken in calls/videos. Returns matches with time, app and window."
    @Generable struct Arguments {
      @Guide(description: "One to five keywords, e.g. 'joel flight land'")
      var keywords: String
      @Guide(description: "How many days back to search (ignored when earliestFirst: all of the history is searched)", .range(1...60))
      var daysBack: Int
      @Guide(description: "true lists the EARLIEST matches in all of the history first (for 'when did I first/start…'); false the best matches")
      var earliestFirst: Bool
    }
    func call(arguments a: Arguments) async throws -> String {
      await report(.tool, "Search for “\(a.keywords)” " + (a.earliestFirst ? "(earliest first)" : "(\(a.daysBack) day\(a.daysBack == 1 ? "" : "s"))"))
      let words = TextDatabase.queryTerms(a.keywords).prefix(6)
      guard !words.isEmpty else { return "No keywords to search for." }
      let match = words.map { "\"\($0)\"*" }.joined(separator: " OR ")
      let since = a.earliestFirst ? 0 : Date().timeIntervalSince1970 - Double(a.daysBack) * 86_400
      let screen = db.rows("""
        SELECT \(Reader.local("sp.start")), c.app, substr(coalesce(c.window, ''), 1, 40), substr(l.text, 1, 100)
        FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id
        LEFT JOIN frames f ON f.id = (SELECT id FROM frames WHERE segment_id = sp.segment_id AND time >= sp.start ORDER BY time LIMIT 1)
        LEFT JOIN contexts c ON c.id = f.context_id
        WHERE lines_fts MATCH ? AND sp.start >= ?
        ORDER BY \(a.earliestFirst ? "sp.start" : "bm25(lines_fts)") LIMIT 10
        """, match, since)
      let spoken = db.rows("""
        SELECT \(Reader.local("c.start")), coalesce(c.speaker_name, 'speaker ' || c.speaker, 'someone'), substr(c.text, 1, 120)
        FROM captions_fts JOIN captions c ON c.id = captions_fts.rowid
        WHERE captions_fts MATCH ? AND c.start >= ?
        ORDER BY \(a.earliestFirst ? "c.start" : "bm25(captions_fts)") LIMIT 6
        """, match, since)
      return "ON SCREEN (time | app | window | text):\n" + Reader.lines(screen)
        + "\nSPOKEN (time | speaker | words):\n" + Reader.lines(spoken)
    }
  }

  @available(macOS 26, *)
  struct ActivityTool: Tool {
    let db: Reader, report: Report
    let name = "activity"
    let description = "What the user did between two local times: minutes in each app, and the windows/pages they spent longest in."
    @Generable struct Arguments {
      @Guide(description: "Start, local time 'yyyy-MM-dd HH:mm'") var from: String
      @Guide(description: "End, local time 'yyyy-MM-dd HH:mm'") var to: String
    }
    func call(arguments a: Arguments) async throws -> String {
      guard let (s, e) = range(a.from, a.to) else { return "Times must be 'yyyy-MM-dd HH:mm'." }
      await report(.tool, "Activity from \(short(s)) to \(short(e))")
      let apps = db.rows("""
        WITH sw AS (SELECT time, app, lead(time) OVER (ORDER BY time) AS nxt FROM app_switches WHERE time < ?2)
        SELECT app, CAST(round(sum(min(coalesce(nxt, ?2), ?2) - max(time, ?1)) / 60) AS INT) AS minutes FROM sw
        WHERE app IS NOT NULL AND coalesce(nxt, ?2) > ?1 GROUP BY app HAVING minutes > 0 ORDER BY minutes DESC LIMIT 8
        """, s, e)
      let windows = db.rows("""
        SELECT c.app, substr(coalesce(c.window, c.url, ''), 1, 60), CAST(round(count(*) * 2 / 60.0) AS INT),
               strftime('%H:%M', min(f.time), 'unixepoch', 'localtime'), strftime('%H:%M', max(f.time), 'unixepoch', 'localtime')
        FROM frames f JOIN contexts c ON c.id = f.context_id WHERE f.time BETWEEN ? AND ?
        GROUP BY c.app, coalesce(c.window, c.url) ORDER BY count(*) DESC LIMIT 14
        """, s, e)
      return "MINUTES PER APP (app | minutes):\n" + Reader.lines(apps)
        + "\nLONGEST WINDOWS (app | window | minutes | first seen | last seen):\n" + Reader.lines(windows)
    }
  }

  @available(macOS 26, *)
  struct CallsTool: Tool {
    let db: Reader, report: Report
    let name = "calls"
    let description = "Calls, meetings and videos with speech between two local times: when each started and ended, and who spoke."
    @Generable struct Arguments {
      @Guide(description: "Start, local time 'yyyy-MM-dd HH:mm'") var from: String
      @Guide(description: "End, local time 'yyyy-MM-dd HH:mm'") var to: String
    }
    func call(arguments a: Arguments) async throws -> String {
      guard let (s, e) = range(a.from, a.to) else { return "Times must be 'yyyy-MM-dd HH:mm'." }
      await report(.tool, "Calls from \(short(s)) to \(short(e))")
      // Stretches of speech with no gap over 2 minutes (as Opticon groups transcripts), and their titles if named.
      let rows = db.rows("""
        WITH c AS (SELECT start, end, speaker_name, CASE WHEN start - lag(end) OVER (ORDER BY start) > 120 THEN 1 ELSE 0 END AS gap
                   FROM captions WHERE start BETWEEN ? AND ?),
             g AS (SELECT *, sum(gap) OVER (ORDER BY start) AS grp FROM c),
             s AS (SELECT min(start) AS a, max(end) AS b, count(*) AS n, group_concat(DISTINCT speaker_name) AS who
                   FROM g GROUP BY grp HAVING count(*) >= 3)
        SELECT \(Reader.local("a")), \(Reader.local("b")), CAST(round((b - a) / 60) AS INT), n, coalesce(who, ''),
               coalesce((SELECT title FROM meetings m WHERE m.start < s.b AND coalesce(m.end, 1e12) > s.a LIMIT 1), '')
        FROM s ORDER BY a DESC LIMIT 12
        """, s, e)
      return "SPEECH (start | end | minutes | lines | speakers named | title):\n" + Reader.lines(rows)
    }
  }

  @available(macOS 26, *)
  struct TranscriptTool: Tool {
    let db: Reader, report: Report
    let name = "transcript"
    let description = "What was said between two local times (captions of a call, meeting or video). Keep the stretch under an hour."
    @Generable struct Arguments {
      @Guide(description: "Start, local time 'yyyy-MM-dd HH:mm'") var from: String
      @Guide(description: "End, local time 'yyyy-MM-dd HH:mm'") var to: String
    }
    func call(arguments a: Arguments) async throws -> String {
      guard let (s, e) = range(a.from, a.to) else { return "Times must be 'yyyy-MM-dd HH:mm'." }
      await report(.tool, "Read the transcript from \(short(s)) to \(short(e))")
      let rows = db.rows("""
        SELECT strftime('%H:%M', start, 'unixepoch', 'localtime'), coalesce(speaker_name, 'speaker ' || speaker, '?'), text
        FROM captions WHERE start BETWEEN ? AND ? ORDER BY start
        """, s, e)
      var text = Reader.lines(rows)
      // (The model's whole context is ~8K tokens, shared with everything else in the session: the rest is cut.)
      if text.count > 4500 { text = String(text.prefix(4500)) + "\n… (cut here: read a later stretch for the rest)" }
      return rows.isEmpty ? "Nothing was said then." : text
    }
  }

  @available(macOS 26, *)
  struct ScreenTool: Tool {
    let db: Reader, look: Look?, report: Report
    let name = "screenAt"
    var description: String {
      "The user's screen at one moment: the app and window, the text on it"
        + (look == nil ? "." : ", and what the screenshot shows (pictures, people, highlights, layout), for a question.")
    }
    @Generable struct Arguments {
      @Guide(description: "Local time 'yyyy-MM-dd HH:mm:ss'") var time: String
      @Guide(description: "What to find out from the screen, as a specific question") var question: String
    }
    func call(arguments a: Arguments) async throws -> String {
      guard let t = AgentAnswer.time(a.time) else { return "Time must be 'yyyy-MM-dd HH:mm:ss'." }
      await report(.tool, "\(look == nil ? "Read" : "Look at") the screen at \(short(t)): \(a.question)")
      let ctx = db.rows("""
        SELECT \(Reader.local("f.time")), c.app, coalesce(c.window, ''), coalesce(c.url, '') FROM frames f
        LEFT JOIN contexts c ON c.id = f.context_id WHERE f.time BETWEEN ? AND ? ORDER BY abs(f.time - ?) LIMIT 1
        """, t - 120, t + 120, t)
      guard let frame = ctx.first, let ft = AgentAnswer.time(frame[0]) else { return "Nothing was recorded then." }
      let lines = db.rows("""
        SELECT substr(l.text, 1, 140) FROM line_spans sp JOIN lines l ON l.id = sp.line_id
        WHERE sp.start <= ?1 + 1 AND sp.end >= ?1 - 1 ORDER BY sp.y, sp.x LIMIT 60
        """, ft)
      var text = "FRAME: " + frame.joined(separator: " | ") + "\nTEXT ON SCREEN:\n" + Reader.lines(lines)
      if text.count > 2500 { text = String(text.prefix(2500)) + "\n…" }
      if let look { text += "\nWHAT THE SCREENSHOT SHOWS:\n" + (await look(ft, a.question)) }
      return text
    }
  }

  /// What the screenshot at a time shows, for a question.
  typealias Look = @Sendable (TimeInterval, String) async -> String

  /// Looks at a screenshot in a session of its own: the given area (a box the user drew), the area around
  /// some text, or the front window, in quarters when it's big (the model sees an image small, and can't
  /// read a whole screen's text).
  @available(macOS 27, *)
  struct Looker: Sendable {
    let db: Reader, storage: URL

    func look(at t: TimeInterval, question: String, near: String = "", area given: CGRect? = nil) async -> String {
      let near = near.trimmingCharacters(in: .whitespacesAndNewlines)
      // The nearest frame that decodes (the newest video may still be being written).
      let frames = db.rows("""
        SELECT s.path, f.frame_index, f.time, coalesce(f.win_x, ''), coalesce(f.win_y, ''), coalesce(f.win_w, ''), coalesce(f.win_h, ''),
               f.segment_id, coalesce(c.app, ''), coalesce(c.window, '')
        FROM frames f JOIN segments s ON s.id = f.segment_id LEFT JOIN contexts c ON c.id = f.context_id
        WHERE f.time BETWEEN ? AND ? ORDER BY abs(f.time - ?) LIMIT 6
        """, t - 120, t + 120, t)
      var found: (row: [String], image: CGImage)?
      for r in frames {
        if let i = Int(r[1]), let img = MCPServer.Server.decode(url: storage.appendingPathComponent(r[0]), index: i) {
          found = (r, img)
          break
        }
      }
      guard let (row, image) = found, let ft = Double(row[2]) else { return "(No screenshot was recorded near then.)" }
      let W = CGFloat(image.width), H = CGFloat(image.height)

      // Where to look, normalized (top-left origin).
      var area = CGRect(x: 0, y: 0, width: 1, height: 1)
      var what = "the whole screen"
      if !near.isEmpty, let box = textBox(near, segment: row[7], time: ft) {
        // Around the text: about a third of the screen across, centered on it.
        let w: CGFloat = 0.34, h: CGFloat = 0.42
        area = CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
        what = "the part of the screen around “\(near)”"
      } else if let given {
        area = given
        what = "the box the user drew"
      } else if let x = Double(row[3]), let y = Double(row[4]), let w = Double(row[5]), let h = Double(row[6]), w > 0.05, h > 0.05 {
        area = CGRect(x: x, y: y, width: w, height: h)
        what = "the front window"
      }
      area = area.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      if area.isNull || area.width < 0.01 || area.height < 0.01 { area = CGRect(x: 0, y: 0, width: 1, height: 1) }
      let pixels = CGRect(x: area.minX * W, y: area.minY * H, width: area.width * W, height: area.height * H).integral

      // Big areas in quarters (overlapping a little, so text on a seam is whole in one of them).
      var tiles: [(String, CGRect)] = [("", pixels)]
      if pixels.width > 760 || pixels.height > 640 {
        let hw = pixels.width * 0.55, hh = pixels.height * 0.55
        tiles = [("top left", CGRect(x: pixels.minX, y: pixels.minY, width: hw, height: hh)),
                 ("top right", CGRect(x: pixels.maxX - hw, y: pixels.minY, width: hw, height: hh)),
                 ("bottom left", CGRect(x: pixels.minX, y: pixels.maxY - hh, width: hw, height: hh)),
                 ("bottom right", CGRect(x: pixels.maxX - hw, y: pixels.maxY - hh, width: hw, height: hh))]
      }
      let context = [row[8], row[9]].filter { !$0.isEmpty }.joined(separator: ", ")
      var out = "(Looking at \(what).)"
      for (label, rect) in tiles {
        guard let crop = image.cropping(to: rect.integral) else { continue }
        let part = label.isEmpty ? "" : "This is the \(label) part of it. "
        let place = context.isEmpty ? "" : " (\(context))"
        let notHere = label.isEmpty ? "" : "If it isn't in this part, say only: not in this part."
        let ask: String = "This is a screenshot of the user's Mac screen at \(stamp(ft))\(place). \(part)\(question)\n"
          + "Describe only what you can actually see in this image, and copy any text you read exactly. \(notHere)"
        let prompt = Prompt {
          ask
          Attachment(crop)
        }
        let seen: String
        do {
          seen = try await LanguageModelSession(instructions: "You look at screenshots and say what is in them, accurately.").respond(to: prompt).content
        } catch {
          seen = "(couldn't look: \(LocalAgent.describe(error)))"
        }
        out += "\n" + (label.isEmpty ? "" : label.uppercased() + ": ") + seen.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      return out.count > 3000 ? String(out.prefix(3000)) + "…" : out
    }

    /// Where on the screen a line with these words was then (normalized, top-left origin).
    private func textBox(_ words: String, segment: String, time: TimeInterval) -> CGRect? {
      let terms = TextDatabase.queryTerms(words).prefix(5)
      guard !terms.isEmpty else { return nil }
      let rows = db.rows("""
        SELECT sp.x, sp.y, sp.w, sp.h FROM lines_fts JOIN lines l ON l.id = lines_fts.rowid JOIN line_spans sp ON sp.line_id = l.id
        WHERE lines_fts MATCH ? AND sp.segment_id = ? AND sp.start <= ? + 2 AND sp.end >= ? - 2 ORDER BY bm25(lines_fts) LIMIT 1
        """, terms.map { "\"\($0)\"*" }.joined(separator: " "), Int(segment) ?? -1, time, time)
      guard let r = rows.first, let x = Double(r[0]), let y = Double(r[1]), let w = Double(r[2]), let h = Double(r[3]) else { return nil }
      return CGRect(x: x, y: y, width: w, height: h)
    }
  }
  #endif

  // MARK: Helpers

  private static func long(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "EEEE yyyy-MM-dd HH:mm"
    return f.string(from: d)
  }

  private static func stamp(_ t: TimeInterval) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.string(from: Date(timeIntervalSince1970: t))
  }

  /// For a step: "Mon 3:24 PM".
  fileprivate static func short(_ t: TimeInterval) -> String {
    let f = DateFormatter()
    f.dateFormat = "EEE h:mm a"
    return f.string(from: Date(timeIntervalSince1970: t))
  }

  /// Two local times as Unix seconds (end after start), never past now.
  fileprivate static func range(_ from: String, _ to: String) -> (TimeInterval, TimeInterval)? {
    guard let s = AgentAnswer.time(from), let e = AgentAnswer.time(to) else { return nil }
    return (min(s, e), min(max(s, e), Date().timeIntervalSince1970))
  }

  /// A read-only connection of its own (the tools run off the main thread, outside the app's queues).
  final class Reader: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()

    init(_ path: String) throws {
      guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
        sqlite3_close_v2(db)
        throw NSError(domain: "Opticon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Couldn't open Opticon's database."])
      }
      sqlite3_busy_timeout(db, 3000)
      sqlite3_exec(db, "PRAGMA query_only = ON", nil, nil, nil)
    }

    deinit { sqlite3_close_v2(db) }

    /// A column's local time, 'yyyy-MM-dd HH:mm:ss'.
    static func local(_ column: String) -> String { "strftime('%Y-%m-%d %H:%M:%S', \(column), 'unixepoch', 'localtime')" }

    static func lines(_ rows: [[String]]) -> String {
      rows.isEmpty ? "(none)" : rows.map { $0.joined(separator: " | ") }.joined(separator: "\n")
    }

    /// Every column as text (newlines flattened).
    func rows(_ sql: String, _ args: Any...) -> [[String]] {
      lock.lock()
      defer { lock.unlock() }
      var stmt: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
      defer { sqlite3_finalize(stmt) }
      let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      for (i, a) in args.enumerated() {
        let n = Int32(i + 1)
        switch a {
        case let d as Double: sqlite3_bind_double(stmt, n, d)
        case let i as Int: sqlite3_bind_int64(stmt, n, Int64(i))
        case let s as String: sqlite3_bind_text(stmt, n, s, -1, transient)
        default: sqlite3_bind_null(stmt, n)
        }
      }
      var out: [[String]] = []
      let cols = sqlite3_column_count(stmt)
      while sqlite3_step(stmt) == SQLITE_ROW {
        out.append((0..<cols).map { c in
          (sqlite3_column_text(stmt, c).map { String(cString: $0) } ?? "")
            .replacingOccurrences(of: "\n", with: " ")
        })
      }
      return out
    }

    func exists(_ sql: String, _ args: Any...) -> Bool {
      lock.lock()
      defer { lock.unlock() }
      var stmt: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
      defer { sqlite3_finalize(stmt) }
      for (i, a) in args.enumerated() { if let d = a as? Double { sqlite3_bind_double(stmt, Int32(i + 1), d) } }
      return sqlite3_step(stmt) == SQLITE_ROW
    }
  }
}
