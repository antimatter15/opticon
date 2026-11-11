import XCTest
@testable import Opticon

/// Speaker colors stay readable: on the captions' backing (black at 72%) even over a white frame, and on
/// the transcript card (white 0.12).
final class CaptionColorTests: XCTestCase {
  private func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
    func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
  }
  private func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

  func testSpeakerColorsHaveGoodContrast() {
    let overWhite = luminance(0.28, 0.28, 0.28)  // black at 72% over white: the worst case for captions
    let card = luminance(0.12, 0.12, 0.12)
    for c in CaptionText.speakerColors {
      let l = luminance(c.r, c.g, c.b)
      print(String(format: "(%.2f, %.2f, %.2f): %.1f:1 over a white frame, %.1f:1 on the card", c.r, c.g, c.b, contrast(l, overWhite), contrast(l, card)))
      XCTAssertGreaterThanOrEqual(contrast(l, overWhite), 4.5)
      XCTAssertGreaterThanOrEqual(contrast(l, card), 7)
    }
    XCTAssertGreaterThanOrEqual(CaptionText.speakerColors.count, 4)
  }

  /// Colors come from voices: the same voice under another number (a later conversation) keeps its
  /// color, and people in one conversation get different ones.
  func testColorsFollowVoices() {
    func voice(_ k: Int, _ noise: Float = 0) -> [Float] {
      SpeakerDiarizer.normalized((0..<128).map { i in (i == k ? 1 : 0.3) + (i % 7 == 0 ? noise : 0) })
    }
    var lines: [Caption] = []
    // A conversation between voices 0, 1 and 2 (numbers 1, 2, 3)…
    for (n, (s, k)) in [(1, 0), (2, 1), (3, 2), (1, 0), (2, 1)].enumerated() {
      lines.append(Caption(start: Double(n) * 5, end: Double(n) * 5 + 4, text: "x", embedding: voice(k, 0.01 * Float(n)), speaker: s))
    }
    // …and an hour later voice 0 again (number 9), with voice 3 (number 10).
    lines.append(Caption(start: 3600, end: 3604, text: "x", embedding: voice(0, 0.02), speaker: 9))
    lines.append(Caption(start: 3605, end: 3609, text: "x", embedding: voice(3), speaker: 10))
    let slots = Caption.speakerSlots(lines, slots: CaptionText.speakerColors.count)
    XCTAssertEqual(Set([slots[1], slots[2], slots[3]]).count, 3, "one conversation, three colors")
    XCTAssertEqual(slots[9], slots[1], "the same voice keeps its color under another number")
    XCTAssertNotEqual(slots[10], slots[9])
    XCTAssertEqual(slots, Caption.speakerSlots(lines.reversed(), slots: CaptionText.speakerColors.count), "deterministic")
  }

  func testSpeakersGetColorsAndUnknownIsWhite() {
    XCTAssertEqual(CaptionText.color(forSpeaker: nil), .white)
    XCTAssertNotEqual(CaptionText.color(forSpeaker: 7), CaptionText.color(forSpeaker: 8))
    XCTAssertEqual(CaptionText.color(forSpeaker: 7), CaptionText.color(forSpeaker: 7 + CaptionText.speakerColors.count))
  }
}
