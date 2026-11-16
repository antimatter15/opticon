import XCTest
@testable import Opticon

final class MeetingsTests: XCTestCase {
  /// A line every `step` seconds from `from` to `to` (each 5 s long).
  private func lines(_ from: TimeInterval, _ to: TimeInterval, step: TimeInterval = 10) -> [Caption] {
    stride(from: from, through: to, by: step).map { Caption(start: $0, end: $0 + 5, text: "at \(Int($0))") }
  }

  func testWithoutMeetingsAPauseOfTwoMinutesSplits() {
    let all = lines(0, 300) + lines(600, 900)
    let t = Transcripts.split(all, meetings: [])
    XCTAssertEqual(t.count, 2)
    XCTAssertEqual(t[0].lines.last?.start, 300)
    XCTAssertNil(t[0].meeting)
  }

  func testMeetingsSplitWhatThePauseRuleJoins() {
    // One stretch of speech with no pause, but two meetings in it.
    let all = lines(0, 1000)
    let a = Meeting(start: 0, end: 500, title: "A"), b = Meeting(start: 500, end: 1005, title: "B")
    let t = Transcripts.split(all, meetings: [b, a])
    XCTAssertEqual(t.map(\.meeting?.title), ["A", "B"])
    XCTAssertEqual(t[0].lines.last?.start, 490)
    XCTAssertEqual(t[1].lines.first?.start, 500)
    XCTAssertEqual(Transcripts.around(700, lines: all, meetings: [a, b])?.meeting?.title, "B")
  }

  func testAMeetingJoinsWhatThePauseRuleSplits() {
    let all = lines(0, 300) + lines(600, 900)
    let t = Transcripts.split(all, meetings: [Meeting(start: 0, end: 905, title: "Long call")])
    XCTAssertEqual(t.count, 1)
    XCTAssertEqual(t[0].lines.count, all.count)
  }

  func testSpeechOutsideMeetingsKeepsThePauseRule() {
    // Talk before the meeting, with no pause into it: its own transcript, not part of the meeting.
    let all = lines(0, 1000)
    let t = Transcripts.split(all, meetings: [Meeting(start: 400, end: 1005, title: "Standup")])
    XCTAssertEqual(t.count, 2)
    XCTAssertNil(t[0].meeting)
    XCTAssertEqual(t[0].lines.last?.start, 390)
    XCTAssertEqual(t[1].meeting?.title, "Standup")
  }

  func testAMeetingStillGoingOnEndsAtTheNextLongPause() {
    let all = lines(0, 300) + lines(600, 900)
    let open = Meeting(start: 0, end: nil, title: "Going on")
    XCTAssertEqual(Transcripts.ends(all, meetings: [open]), [305])
    let t = Transcripts.split(all, meetings: [open])
    XCTAssertEqual(t.count, 2)
    XCTAssertEqual(t[0].meeting?.title, "Going on")
    XCTAssertNil(t[1].meeting)
    // …or at its last line before the next meeting starts.
    XCTAssertEqual(Transcripts.ends(all, meetings: [open, Meeting(start: 200, end: 305)]).first, 195)
  }

  func testParsesMeetingsFromTheResult() throws {
    let json = """
      {"title": "Two calls", "captions": [{"id": 1, "text": "Hi.", "speaker": "Ann"}],
       "meetings": [{"title": "Design review", "kind": "Meeting", "start": 1762380000, "end": 1762383600,
                     "summary": [{"type": "text", "text": "They chose the blue one."}]},
                    {"title": "1:1", "start": "2026-11-05 15:00:00", "end": null, "summary": "Still talking."}]}
      """
    let r = try XCTUnwrap(TranscriptRefiner.parse(Data(json.utf8), rows: [1]))
    let m = try XCTUnwrap(r.meetings)
    XCTAssertEqual(m.count, 2)
    XCTAssertEqual(m[0].end, 1762383600)
    XCTAssertEqual(AgentAnswer.parse(try XCTUnwrap(m[0].summary)).blocks, [.text("They chose the blue one.")])
    XCTAssertNil(m[1].end)
    XCTAssertEqual(m[0].kind, .call)
    XCTAssertNil(m[1].kind)
    XCTAssertEqual(AgentAnswer.parse(try XCTUnwrap(m[1].summary)).blocks, [.text("Still talking.")])
    // Without "meetings", the meetings are left as they were.
    XCTAssertNil(TranscriptRefiner.parse(Data(#"{"captions": []}"#.utf8), rows: [])?.meetings)
  }

  func testRefiningReplacesTheMeetingsItSplitsOrMerges() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("meetings-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let day: TimeInterval = 1_762_300_000

    // Two meetings, merged into one.
    db.replaceMeetings(refined: day...day + 100, with: [Meeting(start: day, end: day + 100, title: "A", kind: .lecture)], task: "t1")
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).first?.kind, .lecture)
    db.replaceMeetings(refined: day + 200...day + 300, with: [Meeting(start: day + 200, end: day + 300, title: "B")], task: "t2")
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).map(\.title), ["A", "B"])
    db.replaceMeetings(refined: day...day + 300, with: [Meeting(start: day, end: day + 300, title: "A and B")], task: "t3")
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).map(\.title), ["A and B"])
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).first?.task, "t3")

    // …and split again.
    db.replaceMeetings(refined: day...day + 300, with: [Meeting(start: day, end: day + 150, title: "A"),
                                                       Meeting(start: day + 150, end: day + 300, title: "B")], task: "t4")
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).map(\.title), ["A", "B"])

    // One still going on, later finished by refining part of it.
    db.replaceMeetings(refined: day + 500...day + 600, with: [Meeting(start: day + 500, end: nil, title: "Live")], task: "t5")
    XCTAssertNil(db.meetings(from: day + 2000, to: day + 3000).first?.end)
    db.replaceMeetings(refined: day + 550...day + 900, with: [Meeting(start: day + 500, end: day + 900, title: "Live, done")], task: "t6")
    XCTAssertEqual(db.meetings(from: day + 400, to: day + 1000).map(\.title), ["Live, done"])

    // Deleting any of a meeting's speech deletes the meeting (its title and summary tell what was said).
    db.deleteCaptions(from: day + 140, to: day + 145)
    XCTAssertEqual(db.meetings(from: day, to: day + 1000).map(\.title), ["B", "Live, done"])
  }
}
