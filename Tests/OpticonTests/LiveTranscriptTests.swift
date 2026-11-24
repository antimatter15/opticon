import XCTest
@testable import Opticon

/// Open Live Transcript keeps taking what's said, however long the pauses: a transcript opened any other way ends at
/// the pause that starts the next one.
@MainActor
final class LiveTranscriptTests: XCTestCase {
  func testLiveTranscriptGoesOnPastLongPauses() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    let morning = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 + 9 * 3600
    let gap = Transcripts.maxGap + 60
    db.addCaptions([
      Caption(start: morning, end: morning + 3, text: "First thing said.", speaker: 0),
      Caption(start: morning + 5, end: morning + 8, text: "Still the first stretch.", speaker: 1),
      Caption(start: morning + 8 + gap, end: morning + 11 + gap, text: "After a long pause.", speaker: 0),
    ])
    for live in [false, true] {
      let model = PlaybackModel()
      model.database = db
      model.followsLive = live
      model.loadStandaloneTranscript(around: morning + 1)
      for _ in 0..<200 where model.transcriptLines.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
      let texts = model.transcriptLines.map(\.text).joined(separator: " ")
      XCTAssertTrue(texts.contains("First thing said."), "live: \(live)")
      XCTAssertEqual(texts.contains("After a long pause."), live, "live: \(live): \(texts)")
    }
  }
}
