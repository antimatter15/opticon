import AVFoundation
import XCTest
@testable import Opticon

final class SpeakerEmbedderTests: XCTestCase {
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
    return SpeakerEmbedder.mono16k([buf])
  }

  /// Two lines from one voice are closer than lines from two different voices; embeddings are unit
  /// length, survive the database round trip, and short clips get none.
  func testSameVoiceIsCloserThanDifferentVoices() throws {
    let e = SpeakerEmbedder.shared
    guard e.isAvailable else { throw XCTSkip("speaker model not found") }
    let a1 = try speech("The quarterly numbers came in a little better than we expected.", voice: "Samantha")
    let a2 = try speech("Let's pick this up again after lunch and go over the open questions.", voice: "Samantha")
    let b1 = try speech("The quarterly numbers came in a little better than we expected.", voice: "Daniel")
    let v = e.embed([a1, a2, b1, Array(a1.prefix(4000))])
    let (s1, s2, d1) = (try XCTUnwrap(v[0]), try XCTUnwrap(v[1]), try XCTUnwrap(v[2]))
    XCTAssertNil(v[3], "a quarter-second clip is too short")
    XCTAssertEqual(s1.count, 256)
    XCTAssertEqual(SpeakerEmbedder.cosine(s1, s1), 1, accuracy: 0.001)
    let same = SpeakerEmbedder.cosine(s1, s2), different = SpeakerEmbedder.cosine(s1, d1)
    print("same voice \(same), different voices \(different)")
    XCTAssertGreaterThan(same, different + 0.2)

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    db.addCaptions([Caption(start: 10, end: 14, text: "hello there", source: .microphone, embedding: s1),
                    Caption(start: 20, end: 21, text: "hi", source: .system)])
    let back = db.captions(from: 0, to: 100)
    XCTAssertEqual(back.count, 2)
    XCTAssertEqual(back[0].embedding, s1)
    XCTAssertNil(back[1].embedding)
  }
}
