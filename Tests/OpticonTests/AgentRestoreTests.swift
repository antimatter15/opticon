import SQLite3
import XCTest
@testable import Opticon

final class AgentRestoreTests: XCTestCase {
  @MainActor
  func testPurgeDuringRestorationDoesNotRestoreDeletedTasks() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let runner = AgentRunner.shared
    runner.attachForTesting(nil)
    defer { runner.attachForTesting(nil); try? FileManager.default.removeItem(at: folder) }
    let task = AgentTask(preview: "delete me", agent: .codex, answer: AgentAnswer.parse("Answer"), steps: [],
                         asked: Date(timeIntervalSince1970: 100))
    db.saveAgentTask(task.record)
    runner.attach(db)
    runner.purge(from: 99, to: 101, db: db)
    try await Task.sleep(nanoseconds: 100_000_000)
    XCTAssertTrue(runner.tasks.isEmpty)
    XCTAssertTrue(db.agentTasks().isEmpty)
  }

  @MainActor
  func testAttachmentReturnsBeforeLoadingAndOnlyRewritesInterruptedTasks() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let runner = AgentRunner.shared
    runner.attachForTesting(nil)
    defer { runner.attachForTesting(nil); try? FileManager.default.removeItem(at: folder) }
    for i in 0..<10 {
      let task = AgentTask(preview: "finished \(i)", agent: .codex, answer: AgentAnswer.parse("Answer"), steps: [])
      db.saveAgentTask(task.record)
    }
    let running = AgentTask(preview: "interrupted", agent: .codex, answer: nil, steps: [], running: true)
    db.saveAgentTask(running.record)
    var sql: OpaquePointer?
    XCTAssertEqual(sqlite3_open(db.url.path, &sql), SQLITE_OK)
    defer { sqlite3_close(sql) }
    XCTAssertEqual(sqlite3_exec(sql, "CREATE TABLE saves(id TEXT); CREATE TRIGGER log_save AFTER INSERT ON agent_tasks BEGIN INSERT INTO saves VALUES(new.id); END;", nil, nil, nil), SQLITE_OK)
    runner.attach(db)
    XCTAssertTrue(runner.tasks.isEmpty, "attachment must yield before loading history on the main actor")
    for _ in 0..<100 where runner.tasks.count != 11 { try await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertEqual(runner.tasks.count, 11)
    let records = db.agentTasks() // also waits for ordered background recovery writes
    XCTAssertEqual(records.first { $0.id == running.id.string }?.state, "failed")
    var statement: OpaquePointer?
    XCTAssertEqual(sqlite3_prepare_v2(sql, "SELECT count(*) FROM saves", -1, &statement, nil), SQLITE_OK)
    defer { sqlite3_finalize(statement) }
    XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
    XCTAssertEqual(sqlite3_column_int(statement, 0), 1, "completed history must not be rewritten at launch")
  }
}
