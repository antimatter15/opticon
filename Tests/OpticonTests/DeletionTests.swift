import XCTest
@testable import Opticon

/// Deleting recordings also deletes what was derived from them: app switches and agent answers.
final class DeletionTests: XCTestCase {
  private func tempDB() throws -> TextDatabase {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-del-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return try XCTUnwrap(TextDatabase(folder: folder))
  }

  func testDeletesAppSwitchesInRange() throws {
    let db = try tempDB()
    for (t, app) in [(100.0, "Safari"), (200, "Xcode"), (300, "Mail"), (400, "Safari")] {
      db.addAppSwitch(time: t, app: app, bundleID: nil)
    }
    db.deleteAppSwitches(from: 150, to: 350)
    let left = db.appSwitches(from: 0, to: 1000)
    XCTAssertEqual(left.map(\.time), [100, 150, 400])
    XCTAssertEqual(left.map(\.app), ["Safari", nil, "Safari"], "a gap marker, so Safari isn't credited 150–400")
    // Retention: everything before a cutoff, no marker at 0.
    db.deleteAppSwitches(from: 0, to: 200)
    XCTAssertEqual(db.appSwitches(from: 0, to: 1000).map(\.time), [400])
  }

  @MainActor
  func testPurgesAgentAnswersAboutDeletedTime() throws {
    let db = try tempDB()
    let runner = AgentRunner.shared
    runner.attachForTesting(db)
    defer { runner.attachForTesting(nil) }
    func task(_ prompt: String, asked: TimeInterval, moment: TimeInterval?) -> AgentTask {
      let raw = moment.map { #"{"blocks":[{"type":"text","text":"x"},{"type":"moment","time":\#($0)}]}"# } ?? "plain"
      return AgentTask(preview: prompt, agent: .claudeCode, answer: AgentAnswer.parse(raw), steps: [],
                       asked: Date(timeIntervalSince1970: asked))
    }
    // Realistic Unix times (answers ignore implausible ones).
    let base: TimeInterval = 1_762_000_000
    func task(_ prompt: String, at asked: TimeInterval, moment: TimeInterval?) -> AgentTask {
      task(prompt, asked: base + asked, moment: moment.map { base + $0 })
    }
    let askedInRange = task("asked then", at: 2_000, moment: nil)
    let pointsInto = task("about then", at: 9_000, moment: 2_500)
    let unrelated = task("other", at: 9_000, moment: 8_000)
    for t in [askedInRange, pointsInto, unrelated] { runner.addForPreview(t); db.saveAgentTask(t.record) }
    // Saved but not loaded (e.g. Playback not opened since launch).
    let savedOnly = task("saved only", at: 9_500, moment: 2_100)
    var rec = savedOnly.record
    rec.answer = #"{"blocks":[{"type":"moment","time":\#(base + 2_100)}]}"#  // as a real run saves it
    db.saveAgentTask(rec)

    runner.purge(from: base + 1_500, to: base + 3_000, db: db)
    XCTAssertEqual(runner.tasks.map(\.prompt), ["other"])
    XCTAssertEqual(db.agentTasks().map(\.prompt), ["other"])
  }
}
