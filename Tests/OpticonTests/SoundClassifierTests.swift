import AVFoundation
import XCTest
@testable import Opticon

final class SoundClassifierTests: XCTestCase {
  /// `seconds` of piano-like music (a little melody of notes with harmonics, each dying away), 48 kHz mono, in
  /// buffers of a tenth of a second.
  private func music(seconds: Double) -> [AVAudioPCMBuffer] {
    let rate = 48_000.0, format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let notes: [Double] = [261.6, 329.6, 392.0, 523.3, 392.0, 329.6, 293.7, 349.2, 440.0, 349.2]
    let step = Int(rate * 0.1)
    var out: [AVAudioPCMBuffer] = []
    var n = 0
    while Double(n) < seconds * rate {
      let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(step))!
      b.frameLength = AVAudioFrameCount(step)
      let p = b.floatChannelData![0]
      for i in 0..<step {
        let t = Double(n + i) / rate
        let beat = t.truncatingRemainder(dividingBy: 0.4), f = notes[Int(t / 0.4) % notes.count]
        var v = 0.0
        for h in 1...5 { v += sin(2 * .pi * f * Double(h) * t) / Double(h * h) }
        v += 0.5 * sin(2 * .pi * f / 2 * t)  // a bass note under it
        p[i] = Float(0.3 * v * exp(-4 * beat))
      }
      out.append(b)
      n += step
    }
    return out
  }

  private func classify(_ buffers: [AVAudioPCMBuffer], from start: TimeInterval, classifier c: SoundClassifier) {
    for (k, b) in buffers.enumerated() {
      c.append(b, at: Date(timeIntervalSince1970: start + Double(k) * Double(b.frameLength) / b.format.sampleRate))
    }
  }

  private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var spans: [SoundSpan] = []
    func add(_ s: [SoundSpan]) { lock.withLock { spans += s } }
    var all: [SoundSpan] { lock.withLock { spans } }
  }

  func testRecognizesMusicOnTheWallClock() {
    let c = SoundClassifier(source: .system), got = Collected()
    c.onSpans = { got.add($0) }
    let t0: TimeInterval = 1_762_300_000
    classify(music(seconds: 12), from: t0, classifier: c)
    c.flush()
    c.waitUntilDone()
    let spans = got.all
    XCTAssertFalse(spans.isEmpty)
    XCTAssertTrue(spans.allSatisfy { $0.start >= t0 - 0.01 && $0.end <= t0 + 12.5 && $0.source == .system && $0.confidence >= SoundClassifier.threshold })
    XCTAssertTrue(spans.contains { $0.label == "music" }, "heard: \(spans.map(\.label))")
    // (One stretch per kind of sound: its readings are joined.)
    XCTAssertEqual(Set(spans.map(\.label)).count, spans.count)
  }

  func testAJumpInTheStreamStartsAnother() {
    let c = SoundClassifier(source: .microphone), got = Collected()
    c.onSpans = { got.add($0) }
    let t0: TimeInterval = 1_762_300_000, later = t0 + 600
    classify(music(seconds: 9), from: t0, classifier: c)
    classify(music(seconds: 9), from: later, classifier: c)
    c.flush()
    c.waitUntilDone()
    let musicSpans = got.all.filter { $0.label == "music" }
    // Not one stretch over the ten minutes between.
    XCTAssertFalse(musicSpans.contains { $0.start < t0 + 10 && $0.end > later })
    XCTAssertTrue(musicSpans.contains { $0.start >= later })
  }

  func testDiscardStoresNothing() {
    let c = SoundClassifier(source: .system), got = Collected()
    c.onSpans = { got.add($0) }
    classify(music(seconds: 2), from: 1_762_300_000, classifier: c)
    c.discard()
    c.flush()
    c.waitUntilDone()
    XCTAssertTrue(got.all.isEmpty)
  }

  func testStoredAndDeletedWithCaptions() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sounds-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let t: TimeInterval = 1_762_300_000
    db.addSounds([SoundSpan(start: t, end: t + 60, source: .system, label: "music", confidence: 0.9),
                  SoundSpan(start: t + 10, end: t + 20, source: .microphone, label: "speech", confidence: 0.8),
                  SoundSpan(start: t + 500, end: t + 560, source: .system, label: "music", confidence: 0.7)])
    XCTAssertEqual(db.sounds(from: t, to: t + 1000).count, 3)
    XCTAssertEqual(db.sounds(from: t, to: t + 1000, label: "music").map(\.start), [t, t + 500])
    // Deleting that stretch (an edit, retention) deletes what was heard in it too.
    db.deleteCaptions(from: t, to: t + 100)
    XCTAssertEqual(db.sounds(from: t, to: t + 1000).map(\.start), [t + 500])
  }
}

final class MusicCaptionTests: XCTestCase {
  private func line(_ start: TimeInterval, _ end: TimeInterval, _ source: Caption.Source = .system) -> Caption {
    Caption(start: start, end: end, text: "la la", source: source)
  }
  private func sound(_ start: TimeInterval, _ end: TimeInterval, _ label: String, _ source: Caption.Source = .system) -> SoundSpan {
    SoundSpan(start: start, end: end, source: source, label: label, confidence: 0.9)
  }

  func testLinesSungOverMusicAreMarked() {
    let lines = [line(0, 4), line(10, 14), line(20, 24)]
    let marked = Caption.markingMusic(lines, sounds: [sound(0, 5, "music"), sound(19, 30, "music"), sound(19, 30, "speech")])
    // Music through the first; none under the second; the third is talk over music.
    XCTAssertEqual(marked.map(\.isMusic), [true, false, false])
  }

  func testSingingCountsEvenWithSpeech() {
    let marked = Caption.markingMusic([line(0, 4)], sounds: [sound(0, 4, "speech"), sound(0, 4, "singing")])
    XCTAssertTrue(marked[0].isMusic)
  }

  func testHalfTheLineAndTheSameSource() {
    let marked = Caption.markingMusic([line(0, 10), line(0, 10, .microphone), line(20, 30)],
                                      sounds: [sound(0, 3, "music"), sound(3, 6, "singing"), sound(20, 23, "music")])
    // 6 of 10 seconds (music and singing together); not the microphone's line; only 3 of 10.
    XCTAssertEqual(marked.map(\.isMusic), [true, false, false])
  }

  /// The way it's worked out (each kind's stretches joined, then searched) marks what looking at every stretch for
  /// every line did, on a day's worth of made-up lines and overlapping stretches.
  func testMarksAsLookingAtEveryStretchDid() {
    var rng = SystemRandomNumberGenerator()
    func r(_ x: Double) -> Double { Double.random(in: 0..<x, using: &rng) }
    let labels = ["music", "singing", "speech", "laughter"]
    let sounds = (0..<600).map { _ -> SoundSpan in
      let a = r(20_000)
      return sound(a, a + 1 + r(r(1) < 0.1 ? 900 : 30), labels.randomElement()!, r(1) < 0.3 ? .microphone : .system)
    }
    let lines = (0..<800).map { _ -> Caption in let a = r(20_000); return line(a, a + r(1) * (r(1) < 0.05 ? 0 : 12), r(1) < 0.3 ? .microphone : .system) }
    func covered(_ c: Caption, by labels: Set<String>) -> Double {
      var spans = sounds.filter { $0.source == c.source && labels.contains($0.label) && $0.end > c.start && $0.start < c.end }
        .map { (max($0.start, c.start), min($0.end, c.end)) }.sorted { $0.0 < $1.0 }
      var total = 0.0, reach = c.start
      while !spans.isEmpty {
        let (a, b) = spans.removeFirst()
        if b > reach { total += b - max(a, reach); reach = b }
      }
      return total / max(c.end - c.start, 0.01)
    }
    let expected = lines.map { c in
      covered(c, by: ["music", "singing"]) >= 0.5 && (covered(c, by: ["speech"]) < 0.5 || covered(c, by: ["singing"]) >= 0.5)
    }
    XCTAssertEqual(Caption.markingMusic(lines, sounds: sounds).map(\.isMusic), expected)
    XCTAssertTrue(expected.contains(true))
  }

  func testSungAndSaidLinesArentMerged() {
    var a = line(0, 3), b = line(3.5, 6)
    a.speaker = 1; b.speaker = 1; a.isMusic = true
    XCTAssertEqual(Caption.mergedBySpeaker([a, b]).count, 2)
  }
}
