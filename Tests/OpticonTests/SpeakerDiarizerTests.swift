import AVFoundation
import XCTest
@testable import Opticon

final class SpeakerDiarizerTests: XCTestCase {
  /// Speech from macOS's `say`, as 16 kHz mono samples.
  private func speech(_ text: String, voice: String) throws -> [Float] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    p.arguments = ["-v", voice, "-o", url.path, text]
    try p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw XCTSkip("voice \(voice) not installed") }
    let file = try AVAudioFile(forReading: url)
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    return SpeakerDiarizer.mono16k([buf])
  }

  static let conversation: [(String, String)] = [
    ("A", "So did you get a chance to look at the quarterly numbers I sent over this morning?"),
    ("B", "Yeah."), ("B", "I did, they look a lot better than last time."),
    ("A", "Right, the churn finally came down."), ("B", "Mm-hmm."),
    ("A", "But I'm still worried about the enterprise pipeline for next quarter."), ("B", "Why is that?"),
    ("A", "Two of the big deals slipped."), ("B", "Okay."), ("B", "Which ones?"),
    ("A", "The logistics company and the bank."), ("B", "Oh no. The bank was supposed to close last week."),
    ("A", "Exactly."), ("B", "Should we move the launch then?"),
    ("A", "No, I think we keep the date but cut the scope a little."), ("B", "That works for me. I'll tell the team this afternoon."),
  ]

  /// A two-voice conversation with quick turns (some under a second, a quarter-second apart): the
  /// diarizer finds two speakers and gives nearly every turn, short ones included, the right one.
  func testQuickTurnsInAConversation() throws {
    let d = SpeakerDiarizer.shared
    guard d.isAvailable else { throw XCTSkip("diarization models not found") }
    let voices = ["A": "Samantha", "B": "Daniel"]
    var audio: [Float] = []
    var turns: [(speaker: String, start: Double, end: Double)] = []
    for (who, text) in Self.conversation {
      let s = try speech(text, voice: voices[who]!)
      let start = Double(audio.count) / 16000
      audio += s
      turns.append((who, start, Double(audio.count) / 16000))
      audio += [Float](repeating: 0, count: 4000)  // 0.25 s of digital silence
    }
    // As captions do: chunks of up to 30 s, the voices matched across chunks.
    let tracker = SpeakerTracker()
    var assigned: [Int?] = Array(repeating: nil, count: turns.count)
    var chunkStart = 0
    while chunkStart < audio.count {
      let end = min(audio.count, chunkStart + 30 * 16000)
      let result = try XCTUnwrap(d.diarize(Array(audio[chunkStart..<end])))
      let ids = tracker.identify(result.voices, at: Date())
      let offset = Double(chunkStart) / 16000
      for (i, t) in turns.enumerated() where t.start >= offset && t.end <= Double(end) / 16000 {
        assigned[i] = result.speaker(from: t.start - offset, to: t.end - offset).map { ids[$0] }
      }
      chunkStart = end
    }
    // Map each number to the speaker it's mostly given to, then count turns that agree.
    var votes: [Int: [String: Int]] = [:]
    for (i, t) in turns.enumerated() { if let a = assigned[i] { votes[a, default: [:]][t.speaker, default: 0] += 1 } }
    let name = votes.mapValues { $0.max { $0.value < $1.value }!.key }
    let right = turns.indices.filter { assigned[$0].flatMap { name[$0] } == turns[$0].speaker }.count
    print("speakers: \(Set(assigned.compactMap { $0 }).count), turns right: \(right)/\(turns.count)")
    XCTAssertEqual(Set(name.values), ["A", "B"])
    XCTAssertGreaterThanOrEqual(right, turns.count - 1)
  }

  /// A speaker change ends a line; unknown words go with the speaker before them.
  func testLinesSplitWhereTheSpeakerChanges() {
    let words: [CaptionTranscriber.Word] = [
      ("Did", 0, 0.2), ("you", 0.2, 0.2), ("see", 0.4, 0.2), ("it?", 0.6, 0.3),
      ("Yeah.", 1.0, 0.3), ("I", 1.4, 0.1), ("did", 1.5, 0.2), ("too.", 1.7, 0.3), ("Great.", 2.1, 0.4),
    ]
    let who: [Int?] = [0, 0, nil, 0, 1, 1, nil, 1, 0]
    let lines = CaptionTranscriber.lines(from: words, startingAt: 100, speakers: who)
    XCTAssertEqual(lines.map(\.text), ["Did you see it?", "Yeah. I did too.", "Great."])
    XCTAssertEqual(lines.map(\.speaker), [0, 1, 0])
    XCTAssertEqual(lines[1].start, 101, accuracy: 0.001)
    // Without speakers: lines carry none.
    XCTAssertTrue(CaptionTranscriber.lines(from: words, startingAt: 0).allSatisfy { $0.speaker == nil })
  }

  /// Lines with speaker numbers merge only with the same number; others still go by embeddings.
  func testMergeUsesSpeakerNumbers() {
    let lines = [
      Caption(start: 0, end: 2, text: "Did you see it?", speaker: 7),
      Caption(start: 2.2, end: 2.6, text: "Yeah.", speaker: 8),
      Caption(start: 2.8, end: 4, text: "It was great.", speaker: 8),
      Caption(start: 4.2, end: 5, text: "Agreed.", speaker: 7),
    ]
    let merged = Caption.mergedBySpeaker(lines)
    XCTAssertEqual(merged.map(\.text), ["Did you see it?", "Yeah. It was great.", "Agreed."])
    XCTAssertEqual(merged.map(\.speaker), [7, 8, 7])
  }

  /// The tracker keeps a voice's number from chunk to chunk, never gives two voices of one chunk the
  /// same number, and forgets voices after a long silence.
  func testTrackerKeepsNumbers() {
    func v(_ k: Int) -> [Float] { (0..<128).map { $0 == k ? 1 : 0 } }
    let t = SpeakerTracker(), now = Date()
    let first = t.identify([v(0), v(1)], at: now)
    XCTAssertNotEqual(first[0], first[1])
    XCTAssertEqual(t.identify([v(1)], at: now.addingTimeInterval(10)), [first[1]])
    let mixed = t.identify([v(0), v(2)], at: now.addingTimeInterval(20))
    XCTAssertEqual(mixed[0], first[0])
    XCTAssertFalse(first.contains(mixed[1]))
    let later = t.identify([v(0)], at: now.addingTimeInterval(20 + SpeakerTracker.forgetAfter + 1))
    XCTAssertFalse(first.contains(later[0]))
  }

  /// Embeddings of either length survive the database; the speaker number does too.
  func testStoresSpeakerNumbers() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    let e = SpeakerDiarizer.normalized((0..<128).map { Float($0) })
    let old = SpeakerDiarizer.normalized((0..<256).map { Float($0 % 7) })  // as stored before 0.4.4
    db.addCaptions([Caption(start: 10, end: 12, text: "hello", embedding: e, speaker: 42),
                    Caption(start: 13, end: 14, text: "hi"),
                    Caption(start: 15, end: 17, text: "older", embedding: old)])
    let back = db.captions(from: 0, to: 100)
    XCTAssertEqual(back.map(\.speaker), [42, nil, nil])
    XCTAssertEqual(back[0].embedding, e)
    XCTAssertNil(back[1].embedding)
    XCTAssertEqual(back[2].embedding, old)
  }
}
