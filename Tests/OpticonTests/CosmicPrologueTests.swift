import XCTest
@testable import Opticon

final class CosmicPrologueTests: XCTestCase {
  func testStartsAtTheBigBangAndEndsAtTheRecordings() {
    XCTAssertEqual(CosmicPrologue.yearText(at: 0, epochDate: Date()), "13,787,000,000 BC")
    XCTAssertEqual(CosmicPrologue.locate(0).index, 0)
    XCTAssertEqual(CosmicPrologue.locate(CosmicPrologue.epoch).index, CosmicPrologue.chapters.count - 1)
    XCTAssertEqual(CosmicPrologue.elapsedText(at: CosmicPrologue.epoch), "The beginning of your recordings")
    // Time only moves forward along the axis.
    var last = -1.0
    for p in stride(from: 0.0, through: CosmicPrologue.end, by: 0.25) {
      let t = CosmicPrologue.time(at: p)
      XCTAssertGreaterThanOrEqual(t, last, "at \(p)")
      last = t
    }
  }

  func testDurations() {
    XCTAssertEqual(CosmicPrologue.duration(1e-36, short: false), "10⁻³⁶ seconds")
    XCTAssertEqual(CosmicPrologue.duration(1e-3 + 1e-9, short: false), "1 millisecond")
    XCTAssertEqual(CosmicPrologue.duration(180, short: false), "3 minutes")
    XCTAssertEqual(CosmicPrologue.duration(3.8e5 * CosmicPrologue.yr, short: false), "380,000 years")
    XCTAssertEqual(CosmicPrologue.duration(2.24e9 * CosmicPrologue.yr, short: true), "2.24 Gyr")
  }

  @MainActor
  func testScrollingPastTheFirstFrameEntersThePrologueAndBack() {
    let model = PlaybackModel()
    // Nothing recorded: scrolling back goes into the prologue, and forward stops at its end.
    model.scroll(delta: 40, precise: true)
    XCTAssertEqual(model.prologue, CosmicPrologue.end)
    model.scroll(delta: 400, precise: true)
    XCTAssertLessThan(model.prologue!, CosmicPrologue.end)
    model.scroll(delta: -100_000, precise: true)
    XCTAssertEqual(model.prologue, CosmicPrologue.end)
    model.scroll(delta: 100_000, precise: true)
    XCTAssertEqual(model.prologue, 0)
  }
}
