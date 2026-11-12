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

  /// While a transcript is coming in, people keep the color they have, however the voices' averages
  /// shift; a new voice gets one nobody in the conversation has; a name keeps its color too.
  func testColorsStayAsLinesComeIn() {
    func voice(_ k: Int, _ noise: Float) -> [Float] {
      SpeakerDiarizer.normalized((0..<128).map { i in (i == k ? 1 : 0.3) + Float((i * 31 + k * 7) % 11) * noise })
    }
    let count = CaptionText.speakerColors.count
    var lines: [Caption] = []
    var shown: [Int: Int] = [:]
    var recolored = false
    for n in 0..<60 {
      let s = n < 6 ? 1 + n % 2 : 1 + n % 4  // (two people, then two more join)
      lines.append(Caption(start: Double(n) * 5, end: Double(n) * 5 + Double(1 + n % 5), text: "x",
                           embedding: voice(s * 9, 0.02 * Float(n % 13)), speaker: s))
      let fresh = Caption.speakerSlots(lines, slots: count)
      let kept = Caption.speakerSlots(lines, slots: count, keeping: shown)
      for (speaker, slot) in shown {
        XCTAssertEqual(kept[speaker], slot, "speaker \(speaker) at line \(n)")
        if fresh[speaker] != slot { recolored = true }
      }
      XCTAssertEqual(Set(kept.values).count, kept.count, "no two in the conversation alike, line \(n)")
      shown = kept
    }
    XCTAssertEqual(shown.count, 4)
    XCTAssertTrue(recolored, "(worked out afresh each time, someone would have changed color: what keeping prevents)")
    // Names: "Priya" keeps slot 2 though most of her lines are now voice 5's (slot 4).
    let named = [Caption(start: 0, end: 1, text: "a", speaker: 1, speakerName: "Priya", speakerNameSource: .user)]
      + (1...3).map { Caption(start: Double($0), end: Double($0) + 1, text: "b", speaker: 5, speakerName: "Priya", speakerNameSource: .user) }
    let names = SpeakerNames(named)
    XCTAssertEqual(SpeakerColors(slots: [1: 2, 5: 4], captions: named, names: names).byName["Priya"], 4)
    XCTAssertEqual(SpeakerColors(slots: [1: 2, 5: 4], captions: named, names: names, keeping: ["Priya": 2, "Gone": 1]).byName, ["Priya": 2])
  }

  /// A name colors every line it's on (given or suggested) alike, even across voice numbers: the color
  /// its voice has most often. The microphone stays white.
  func testNamesSetTheColor() {
    let lines = [
      Caption(start: 0, end: 1, text: "a", speaker: 1, speakerName: "Priya", speakerNameSource: .user),
      Caption(start: 1, end: 2, text: "b", speaker: 1),
      Caption(start: 2, end: 3, text: "c", speaker: 1),
      Caption(start: 3, end: 4, text: "d", speaker: 5, speakerName: "Priya", speakerNameSource: .agent),
      Caption(start: 4, end: 5, text: "e", source: .microphone, speakerName: "Me", speakerNameSource: .user),
    ]
    let names = SpeakerNames(lines)
    let colors = SpeakerColors(slots: [1: 2, 5: 4], captions: lines, names: names)
    XCTAssertEqual(colors.byName["Priya"], 2)
    XCTAssertEqual(colors.color(for: lines[3], name: "Priya"), CaptionText.color(slot: 2), "the name's color, not voice 5's")
    XCTAssertEqual(colors.color(for: lines[1], name: names.name(for: lines[1])?.name), CaptionText.color(slot: 2))
    XCTAssertEqual(colors.color(for: lines[4], name: "Me"), .white)
    XCTAssertEqual(colors.color(for: Caption(start: 6, end: 7, text: "f", speaker: 5), name: nil), CaptionText.color(slot: 4))
  }

  func testSpeakersGetColorsAndUnknownIsGray() {
    // (White is the user's own voice; a line nobody could be put to is gray.)
    XCTAssertEqual(CaptionText.color(forSpeaker: nil), CaptionText.unknownSpeaker)
    XCTAssertNotEqual(CaptionText.unknownSpeaker, .white)
    XCTAssertNotEqual(CaptionText.color(forSpeaker: 7), CaptionText.color(forSpeaker: 8))
    XCTAssertEqual(CaptionText.color(forSpeaker: 7), CaptionText.color(forSpeaker: 7 + CaptionText.speakerColors.count))
  }
}
