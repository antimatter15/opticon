import XCTest
@testable import Opticon

final class PointedSplitTests: XCTestCase {
  /// The pointer going round a place, `turns` times, from `from` to `to`.
  private func circle(at x: Double, _ y: Double, radius: Double = 60, from: TimeInterval, to: TimeInterval, turns: Double = 3) -> [PointedSplit.Sample] {
    stride(from: from, through: to, by: 1.0 / 60).map { t in
      let a = (t - from) / (to - from) * turns * 2 * .pi
      return .init(time: t, x: x + radius * cos(a), y: y + radius * sin(a))
    }
  }
  /// A straight move.
  private func move(from a: (Double, Double), to b: (Double, Double), at t0: TimeInterval, for d: TimeInterval) -> [PointedSplit.Sample] {
    stride(from: 0.0, through: d, by: 1.0 / 60).map { t in .init(time: t0 + t, x: a.0 + (b.0 - a.0) * t / d, y: a.1 + (b.1 - a.1) * t / d) }
  }
  private func words(_ list: [(String, Double, Double)], at origin: TimeInterval = 0) -> [PointedSplit.Word] {
    list.map { (text: $0.0, start: origin + $0.1, duration: $0.2) }
  }

  func testAGestureIsMovementKeptToOnePlace() {
    // Circling is one; arriving somewhere, however far, isn't, nor a pointer left where it is.
    let circled = PointedSplit.gestures(in: move(from: (100, 100), to: (800, 600), at: 0, for: 0.5) + circle(at: 860, 600, from: 0.52, to: 3))
    XCTAssertEqual(circled.count, 1)
    XCTAssertEqual(circled[0].x, 860, accuracy: 30)
    XCTAssertEqual(circled[0].y, 600, accuracy: 30)
    XCTAssertGreaterThan(circled[0].start, 0.3, "the way there isn't part of it")
    XCTAssertTrue(PointedSplit.gestures(in: move(from: (100, 100), to: (900, 700), at: 0, for: 1.2)).isEmpty)
    XCTAssertTrue(PointedSplit.gestures(in: []).isEmpty)
    // Two circles with a rest between are two, at different things; one over the other isn't.
    let two = PointedSplit.gestures(in: circle(at: 300, 300, from: 0, to: 2) + circle(at: 900, 500, from: 2.6, to: 4.5))
    XCTAssertEqual(two.count, 2)
    XCTAssertTrue(PointedSplit.distinct(two[0], two[1]))
    let again = PointedSplit.gestures(in: circle(at: 300, 300, from: 0, to: 2) + circle(at: 330, 310, from: 2.6, to: 4.5))
    XCTAssertFalse(PointedSplit.distinct(again[0], again[1]))
  }

  /// As recorded on November 27: "I'm not sure, and this cloud button, um," with the pointer still where the last
  /// thing was until "and", then round the button. The line ends at "sure,".
  func testTheEndOfTheThoughtBeforeIsCutFromWhatsPointedAt() {
    let said = words([("I'm", 11.2, 0.25), ("not", 11.5, 0.25), ("sure,", 11.8, 0.4), ("and", 12.24, 0.3), ("this", 12.7, 0.9),
                      ("cloud", 14.2, 0.4), ("button,", 14.9, 0.5), ("um,", 15.5, 0.4)])
    let pointer = circle(at: 1220, 812, radius: 90, from: 7.1, to: 10.7) + move(from: (1324, 822), to: (1045, 985), at: 12.6, for: 0.15)
      + circle(at: 1045, 985, radius: 50, from: 12.76, to: 15.0, turns: 2)
    let gestures = PointedSplit.gestures(in: pointer)
    XCTAssertEqual(gestures.count, 2)
    XCTAssertEqual(PointedSplit.cuts(said, gestures: gestures), [2])
    // In the lines themselves: two, the second from "and".
    let lines = CaptionTranscriber.lines(from: said.map { (text: $0.text, start: $0.start, duration: $0.duration) }, startingAt: 0, pointer: pointer)
    XCTAssertEqual(lines.map(\.text), ["I'm not sure,", "and this cloud button, um,"])
    XCTAssertEqual(lines[1].start, 12.24, accuracy: 0.01)
    // Without the pointer, one line, as before.
    XCTAssertEqual(CaptionTranscriber.lines(from: said.map { (text: $0.text, start: $0.start, duration: $0.duration) }, startingAt: 0).count, 1)
  }

  /// Said in one breath, two things circled: a line for each, cut at the comma between the circles.
  func testTwoThingsCircledInOneLine() {
    let said = words([("This", 0.0, 0.3), ("header", 0.35, 0.4), ("is", 0.8, 0.15), ("too", 1.0, 0.2), ("big,", 1.25, 0.35),
                      ("and", 1.75, 0.2), ("this", 2.0, 0.3), ("sidebar", 2.35, 0.5), ("should", 2.9, 0.3), ("be", 3.25, 0.15), ("narrower.", 3.45, 0.6)])
    let pointer = circle(at: 600, 80, radius: 70, from: 0.0, to: 1.5, turns: 2) + move(from: (670, 80), to: (120, 500), at: 1.55, for: 0.3)
      + circle(at: 100, 520, radius: 60, from: 1.9, to: 3.9, turns: 2)
    XCTAssertEqual(PointedSplit.cuts(said, gestures: PointedSplit.gestures(in: pointer)), [4])
    // Circling one thing all the way through cuts nothing; nor does a pointer that only travels.
    XCTAssertEqual(PointedSplit.cuts(said, gestures: PointedSplit.gestures(in: circle(at: 600, 80, from: 0, to: 4, turns: 5))), [])
    XCTAssertEqual(PointedSplit.cuts(said, gestures: PointedSplit.gestures(in: move(from: (0, 0), to: (900, 600), at: 1, for: 1))), [])
    // "that" as in "is that it is" isn't pointing; a comma before it isn't a place to cut.
    let filler = words([("So", 0, 0.2), ("the", 0.25, 0.1), ("thing", 0.4, 0.3), ("about", 0.75, 0.3), ("the", 1.1, 0.1), ("design,", 1.25, 0.5),
                        ("uh,", 1.8, 0.2), ("is", 2.05, 0.15), ("that", 2.25, 0.2), ("it", 2.5, 0.1), ("is", 2.65, 0.3)])
    XCTAssertEqual(PointedSplit.cuts(filler, gestures: PointedSplit.gestures(in: circle(at: 500, 500, from: 1.9, to: 3.2))), [])
  }

  /// A transcript joins what one person says, a breath apart, into one line: not across things they circled. As
  /// said on November 30: a circle through the first two lines, another at "Congress", another at "Alexander",
  /// then nothing pointed at.
  func testLinesSaidOverDifferentThingsStayApartInATranscript() {
    func line(_ a: Double, _ b: Double, _ text: String, _ source: Caption.Source = .microphone) -> Caption {
      var c = Caption(start: a, end: b, text: text)
      c.source = source
      return c
    }
    let lines = [line(0.4, 5.8, "it does this sort of audio mode where I can"), line(5.8, 7.7, "circle stuff and it tracks my mouse movements."),
                 line(11.7, 15.6, "here I'm circling the word Congress."), line(16.5, 22.1, "And then here I'm circling the word Alexander,"),
                 line(23.4, 30.8, "I can then hit this copy recent transcript button,"), line(30.9, 34.3, "and paste the transcript.")]
    let pointer = circle(at: 158, 182, from: 3.9, to: 6.8) + circle(at: 700, 573, from: 12.8, to: 15.1) + circle(at: 270, 789, from: 17.6, to: 19.6)
    let gestures = PointedSplit.gestures(in: pointer)
    XCTAssertEqual(gestures.count, 3)
    XCTAssertEqual(Caption.mergedBySpeaker(lines).count, 2, "by the pauses alone")
    XCTAssertEqual(Caption.mergedBySpeaker(lines, gestures: gestures).map(\.text), [
      "it does this sort of audio mode where I can circle stuff and it tracks my mouse movements.",
      "here I'm circling the word Congress.",
      "And then here I'm circling the word Alexander,",
      "I can then hit this copy recent transcript button, and paste the transcript.",
    ])
    // What the Mac played isn't anyone pointing: joined as ever.
    let played = lines.map { line($0.start, $0.end, $0.text, .system) }
    XCTAssertEqual(Caption.mergedBySpeaker(played, gestures: gestures).count, 2)
  }

  /// Copying a transcript with its screenshots: the same screen is shown again for a line during which the pointer
  /// did something.
  func testALineThePointerMovedInGetsItsScreenAgain() {
    let size = CGSize(width: 1600, height: 1000)
    func at(_ ms: Int, _ x: Double, _ y: Double) -> InputRecorder.StoredEvent { .init(kind: .move, ms: ms, x: x, y: y) }
    let before = [at(-3000, 100, 100), at(-2500, 900, 700)]   // (the seconds before the line: its fading lead-in)
    XCTAssertFalse(PlaybackModel.pointed(before, from: -1000, frameSize: size))
    XCTAssertFalse(PlaybackModel.pointed(before + [at(-500, 905, 702), at(0, 910, 700)], from: -1000, frameSize: size), "barely moved")
    XCTAssertTrue(PlaybackModel.pointed(before + [at(-500, 950, 760), at(0, 880, 800), at(300, 900, 700)], from: -1000, frameSize: size))
    XCTAssertTrue(PlaybackModel.pointed([.init(kind: .down, ms: 10, x: 5, y: 5, button: 0, clicks: 1)], from: 0, frameSize: size))
  }
}
