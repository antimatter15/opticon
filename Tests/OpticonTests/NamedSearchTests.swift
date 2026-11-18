import XCTest
@testable import Opticon

/// Search finds things with names of their own: named transcripts by title or summary, agents' answers and reports.
final class NamedSearchTests: XCTestCase {
  func testTranscriptsAreFoundByTitleAndSummary() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("named-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let t: TimeInterval = 1_762_300_000
    let summary = #"{"blocks":[{"type":"text","text":"Agreed to ship the Hölderlin release on Friday."}]}"#
    db.replaceMeetings(refined: t...(t + 7200), with: [
      Meeting(id: 0, start: t, end: t + 1800, title: "Weekly planning", summary: summary, task: nil, kind: .call),
      Meeting(id: 0, start: t + 3600, end: t + 5400, title: "Design review", summary: nil, task: nil, kind: .call),
    ], task: nil)

    let byTitle = db.searchAll("weekly plan").hits
    XCTAssertEqual(byTitle.count, 1)
    XCTAssertEqual(byTitle.first?.item, .transcript(summary: false))
    XCTAssertEqual(byTitle.first?.start, t)
    XCTAssertEqual(byTitle.first?.snippet, "[Weekly] [planning]")

    // In the summary (accents ignored): the title, then where it matched.
    let bySummary = db.searchAll("holderlin friday").hits
    XCTAssertEqual(bySummary.first?.item, .transcript(summary: true))
    XCTAssertTrue(bySummary.first?.snippet.hasPrefix("Weekly planning — ") == true, bySummary.first?.snippet ?? "")

    XCTAssertTrue(db.searchAll("review design").hits.contains { $0.start == t + 3600 })
    XCTAssertTrue(db.searchAll("quarterly").hits.isEmpty)
  }

  func testEveryWordMustStartAWord() {
    XCTAssertTrue(TextDatabase.hasAll("Daily Activity Report", terms: ["activ", "rep"]))
    XCTAssertFalse(TextDatabase.hasAll("Daily Activity Report", terms: ["tivity"]))
    // A small word among others is that very word: "to" isn't "today".
    XCTAssertFalse(TextDatabase.hasAll("Plans for today", terms: ["to", "plans"]))
    let hit = TextDatabase.namedHit(title: "Follow-ups", text: "Email Dana about\nthe invoice", terms: ["invoice"],
                                    start: 5, end: 5, item: { _ in .report("x") })
    XCTAssertEqual(hit?.item, .report("x"))
    XCTAssertEqual(hit?.snippet, "Follow-ups — Email Dana about the [invoice]")
  }
}
