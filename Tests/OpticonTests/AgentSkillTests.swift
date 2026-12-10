import XCTest
@testable import Opticon

final class AgentSkillTests: XCTestCase {
  func testContentsHaveFrontmatterAndPath() {
    let text = AgentSkill.contents(storage: URL(fileURLWithPath: "/Users/x/Movies/Opticon"))
    XCTAssertTrue(text.hasPrefix("---\nname: opticon\ndescription: "))
    XCTAssertTrue(text.contains("/Users/x/Movies/Opticon/opticon.sqlite"))
    XCTAssertFalse(text.contains("{{"))
    XCTAssertTrue(text.contains("N / 15 s"))
    // Raw-string indentation was stripped.
    XCTAssertFalse(text.contains("\n    # Opticon"))
  }

  /// Every table and column the skill names exists in the real schema.
  func testSchemaMatchesDatabase() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    _ = db
    let text = AgentSkill.contents(storage: dir)
    let expected: [String: [String]] = [
      "segments": ["id", "path", "start", "compacted", "sealed", "display_id"],
      "frames": ["id", "segment_id", "frame_index", "time", "context_id", "ocr_state", "input",
                 "win_x", "win_y", "win_w", "win_h", "display_id"],
      "displays": ["id", "uuid", "cg_id", "name"],
      "agent_tasks": ["id", "prompt", "agent", "asked", "started", "finished", "state", "answer", "steps",
                      "collapsed", "prologue", "transcript", "monitor", "report", "source", "session", "follow_ups"],
      "contexts": ["id", "hash", "app", "bundle_id", "window", "url", "windows_json", "document", "time_zone"],
      "bookmarks": ["id", "segment_id", "time", "x", "y", "w", "h", "kind", "text", "created", "note"],
      "idle_periods": ["segment_id", "start", "end"],
      "captions": ["id", "start", "end", "text", "source", "apps", "embedding", "engine", "speaker", "speaker_name",
                   "speaker_name_source", "original_text", "refine_task", "microphone"],
      "app_switches": ["time", "app", "bundle_id"],
    ]
    // The text on screen: in tables of its own, or (in packs) made as rows when asked for.
    let textTables: [String: [String]] = TextDatabase.textIsInPacks(at: dir) ? [:] : [
      "lines": ["id", "hash", "text"],
      "line_spans": ["id", "line_id", "segment_id", "start", "end", "x", "y", "w", "h", "fast"],
    ]
    let path = dir.appendingPathComponent("opticon.sqlite").path
    for (table, cols) in expected.merging(textTables, uniquingKeysWith: { a, _ in a }) {
      XCTAssertTrue(text.contains("\(table)("), table)
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
      p.arguments = ["-readonly", path, "SELECT name FROM pragma_table_info('\(table)')"]
      let pipe = Pipe()
      p.standardOutput = pipe
      try p.run()
      p.waitUntilExit()
      let actual = Set(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init))
      XCTAssertEqual(actual, Set(cols), table)
    }
  }

  /// Once the text is in packs the skill says to ask Opticon for SQL, and of `screen_text`: every
  /// passage about the tables that are gone has another in its place, and what it says of
  /// `screen_text` is what's there.
  func testSkillForAnIndexInPacks() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-skill-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir, mode: .packs))
    _ = db.insertFrame(segmentPath: "2026-11-04/10-00-00.mp4", segmentStart: 100, index: 0, time: 100, context: nil)
    let tables = AgentSkill.contents(storage: dir, packs: false)
    for (old, _) in AgentSkill.inPacks { XCTAssertTrue(tables.contains(old.replacingOccurrences(of: "{{STORAGE}}", with: dir.path)), "in the skill: \(old.prefix(60))") }
    let text = AgentSkill.contents(storage: dir)
    XCTAssertEqual(text, AgentSkill.contents(storage: dir, packs: true))
    for gone in ["line_spans", "lines_fts", "lines(", "JOIN lines", "{{"] { XCTAssertFalse(text.contains(gone), gone) }
    XCTAssertTrue(text.contains("--sql \"SELECT"))
    XCTAssertTrue(text.contains("screen_text(segment_id,"))
    let reader = try XCTUnwrap(TextDatabase.readOnly(folder: dir))
    XCTAssertEqual(try reader.agentSQL("SELECT * FROM screen_text LIMIT 1").columns, ["segment_id", "start", "end", "text", "x", "y", "w", "h", "line"])
    XCTAssertEqual(try reader.agentSQL("SELECT count(*) FROM frames").rows, [["1"]])
  }

  func testInstallPaths() {
    XCTAssertTrue(AgentSkill.Agent.codex.skillFile.path.hasSuffix("/.agents/skills/opticon/SKILL.md"))
    XCTAssertTrue(AgentSkill.Agent.antigravity.skillFile.path.hasSuffix("/.agents/skills/opticon/SKILL.md"))
    XCTAssertTrue(AgentSkill.Agent.claudeCode.skillFile.path.hasSuffix("/.claude/skills/opticon/SKILL.md"))
  }
}
