import XCTest
@testable import Opticon

final class CosmicPrologueTests: XCTestCase {
  func testStartsAtTheBigBangAndEndsAtTheRecordings() {
    XCTAssertEqual(CosmicPrologue.yearText(at: 0, epochDate: Date()), "13,787,000,000 BC")
    XCTAssertEqual(CosmicPrologue.locate(0).index, 0)
    XCTAssertEqual(CosmicPrologue.locate(CosmicPrologue.epoch).index, CosmicPrologue.chapters.count - 1)
    XCTAssertEqual(CosmicPrologue.elapsedText(at: CosmicPrologue.epoch), "The beginning of your recordings")
    // Time only moves forward along the axis, through every event.
    var last = -1.0
    for p in stride(from: 0.0, through: CosmicPrologue.end, by: 0.05) {
      let t = CosmicPrologue.time(at: p)
      XCTAssertGreaterThanOrEqual(t, last, "at \(p): \(CosmicPrologue.yearText(at: p, epochDate: Date()))")
      last = t
    }
    var lastEvent = -1.0
    for c in CosmicHistory.chapters {
      for e in c {
        XCTAssertGreaterThanOrEqual(e.t, lastEvent, e.text)
        lastEvent = e.t
      }
    }
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.starts[CosmicPrologue.lastHistoryChapter], epochDate: Date()), "1760")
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
    model.scroll(delta: -1_000_000, precise: true)
    XCTAssertEqual(model.prologue, CosmicPrologue.end)
    model.scroll(delta: 1_000_000, precise: true)
    XCTAssertEqual(model.prologue, 0)
  }

  /// Every event in a diorama chapter says what it does.
  func testEveryEventHasADepiction() {
    for (i, c) in CosmicPrologue.chapters.enumerated() {
      guard case .events = c.scene else { continue }
      XCTAssertEqual(Diorama.acts[i]?.count, c.events.count, c.title)
    }
    for (_, chapter) in Diorama.acts {
      for acts in chapter {
        for act in acts {
          if case .map(.route(let points, _)) = act { for p in points { XCTAssertNotNil(Diorama.places[p], p) } }
          if case .map(.spread(let p, _, _, _)) = act { XCTAssertNotNil(Diorama.places[p], p) }
          if case .map(.dot(let p, _)) = act { XCTAssertNotNil(Diorama.places[p], p) }
          if case .map(.plague(let p)) = act { XCTAssertNotNil(Diorama.places[p], p) }
        }
      }
    }
  }

  func testReconstructedCoastlinesLoad() {
    let slices = PaleoCoastlines.slices
    XCTAssertEqual(slices.first?.ma, 0)
    XCTAssertEqual(slices.last?.ma, 1000)
    XCTAssertGreaterThan(slices.count, 40)
    XCTAssertTrue(slices.allSatisfy { $0.mask.contains(1) })
    // Today: London's on land, the middle of the Pacific isn't.
    XCTAssertGreaterThan(PaleoCoastlines.land(slices[0], lon: 0, lat: 52), 0.5)
    XCTAssertLessThan(PaleoCoastlines.land(slices[0], lon: -150, lat: 0), 0.5)
    // A point between slices is between them.
    let (a, b, f) = PaleoCoastlines.around(330)!
    XCTAssertEqual(a.ma, 320)
    XCTAssertEqual(b.ma, 340)
    XCTAssertEqual(f, 0.5, accuracy: 1e-9)
  }
}
