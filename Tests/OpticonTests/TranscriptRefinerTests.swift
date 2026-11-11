import XCTest
@testable import Opticon

final class TranscriptRefinerTests: XCTestCase {
  func testPromptListsTheRowsAndTheUsersNames() {
    let lines = [
      Caption(start: 1_794_359_189, end: 1_794_359_192, text: "hello", speaker: 3, speakerName: "Priya", speakerNameSource: .user, rowIDs: [10, 11]),
      Caption(start: 1_794_359_193, end: 1_794_359_195, text: "hi", speaker: 4, speakerName: "Sam", speakerNameSource: .agent, rowIDs: [12, 20]),
    ]
    let p = TranscriptRefiner.prompt(lines, scratch: "/tmp/x")
    XCTAssertTrue(p.contains("4 rows of `captions`, ids 10–12, 20"))
    XCTAssertTrue(p.contains("Priya (rows 10, 11)"), "the user's names are ground truth")
    XCTAssertFalse(p.contains("Sam ("), "an agent's earlier guess isn't")
    XCTAssertTrue(p.contains("/tmp/x/transcript.json"))
  }

  func testParsesOnlyTheRowsAsked() throws {
    let json = """
      {"title": " Design review ", "speakers": [{"number": 3, "name": "Priya"}],
       "captions": [{"id": 10, "text": " Hello there. ", "speaker": "Priya"},
                    {"id": 11, "text": "", "speaker": null},
                    {"id": 99, "text": "not ours", "speaker": "Eve"}]}
      """
    let r = try XCTUnwrap(TranscriptRefiner.parse(Data(json.utf8), rows: [10, 11]))
    XCTAssertEqual(r.texts, [10: "Hello there."])
    XCTAssertEqual(r.title, "Design review")
    XCTAssertEqual(r.names, [10: "Priya"])
    XCTAssertNil(TranscriptRefiner.parse(Data("not json".utf8), rows: [10]))
  }

  func testRanges() {
    XCTAssertEqual(TranscriptRefiner.ranges([1, 2, 3, 5, 7, 8]), "1–3, 5, 7–8")
    XCTAssertEqual(TranscriptRefiner.ranges([]), "")
  }

  /// What an agent returns is stored straight in the database (Playback needn't be open), never over
  /// a name the user gave.
  func testStoresResult() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    db.addCaptions([Caption(start: 1, end: 2, text: "helo", speaker: 1), Caption(start: 3, end: 4, text: "hi", speaker: 2)])
    let rows = db.captions(from: 0, to: 10).flatMap(\.rowIDs)
    db.setSpeakerName("Priya", source: .user, rows: [rows[1]])
    TranscriptRefiner.store(.init(texts: [rows[0]: "Hello.", rows[1]: "Hi!"], names: [rows[0]: "Sam", rows[1]: "Pat"]), in: db)
    let back = db.captions(from: 0, to: 10)
    XCTAssertEqual(back.map(\.text), ["Hello.", "Hi!"])
    XCTAssertEqual(back.map(\.originalText), ["helo", "hi"])
    XCTAssertEqual(back.map(\.speakerName), ["Sam", "Priya"])
    XCTAssertEqual(back.map(\.speakerNameSource), [.agent, .user])
  }
}
