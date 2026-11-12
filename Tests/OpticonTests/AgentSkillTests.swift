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
      "segments": ["id", "path", "start", "compacted"],
      "frames": ["id", "segment_id", "frame_index", "time", "context_id", "ocr_state", "input",
                 "win_x", "win_y", "win_w", "win_h", "display_id"],
      "displays": ["id", "uuid", "cg_id", "name"],
      "agent_tasks": ["id", "prompt", "agent", "asked", "started", "finished", "state", "answer", "steps",
                      "collapsed", "prologue", "transcript", "monitor", "report"],
      "contexts": ["id", "hash", "app", "bundle_id", "window", "url", "windows_json", "document", "time_zone"],
      "lines": ["id", "hash", "text"],
      "line_spans": ["id", "line_id", "segment_id", "start", "end", "x", "y", "w", "h", "fast"],
      "bookmarks": ["id", "segment_id", "time", "x", "y", "w", "h", "kind", "text", "created"],
      "idle_periods": ["segment_id", "start", "end"],
      "captions": ["id", "start", "end", "text", "source", "embedding", "engine", "speaker", "speaker_name",
                   "speaker_name_source", "original_text", "refine_task"],
      "app_switches": ["time", "app", "bundle_id"],
    ]
    let path = dir.appendingPathComponent("opticon.sqlite").path
    for (table, cols) in expected {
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

  func testInstallPaths() {
    XCTAssertTrue(AgentSkill.Agent.codex.skillFile.path.hasSuffix("/.agents/skills/opticon/SKILL.md"))
    XCTAssertTrue(AgentSkill.Agent.claudeCode.skillFile.path.hasSuffix("/.claude/skills/opticon/SKILL.md"))
  }
}
