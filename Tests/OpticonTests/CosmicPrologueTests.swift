import AVFoundation
import SwiftUI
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
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.starts[22], epochDate: Date()), "1760")
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.starts[CosmicPrologue.lastHistoryChapter], epochDate: Date()), "1960")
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

  /// The globe glides to a new focus instead of jumping, the short way around.
  func testGlobeCameraEases() {
    let cam = GlobeCamera()
    XCTAssertEqual(cam.update(time: 0, focus: (0, 0)).0, 0)
    let step = cam.update(time: 1.0 / 30, focus: (90, 0)).0
    XCTAssertGreaterThan(step, 0)
    XCTAssertLessThan(step, 10)  // a little way, not all at once
    var lon = step
    for f in 2...60 { lon = cam.update(time: Double(f) / 30, focus: (90, 0)).0 }
    XCTAssertEqual(lon, 90, accuracy: 15)  // most of the way after 2 s
    // Across the date line: from 170° to -170° goes east through 180°, not back through 0°.
    let wrap = GlobeCamera()
    _ = wrap.update(time: 0, focus: (170, 0))
    let next = wrap.update(time: 0.1, focus: (-170, 0)).0
    XCTAssertTrue(next > 170 || next < -170, "\(next)")
  }

  /// Every artifact belongs to a real event, and every picture it shows is bundled.
  func testArtifactsPointAtRealEventsAndPhotos() {
    for (i, events) in Artifacts.table {
      for (k, a) in events {
        XCTAssertTrue(CosmicPrologue.chapters[i].events.indices.contains(k), "\(i):\(k)")
        switch a {
        case .photo(let key, _, _, _), .contact(_, _, _, let key), .music(_, _, let key), .preview(_, let key), .finder(_, _, .some(let key)):
          XCTAssertNotNil(ProloguePhotos.image(key), key)
          XCTAssertNotNil(ProloguePhotos.credits[key], key)
        case .xtinction:
          // Generated for the app (no Commons credit needed).
          for key in XtinctionApp.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .call(_, let people, _):
          for (key, _) in people where key != "camera-off" { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        default: break
        }
      }
    }
    for (i, events) in Artifacts.notifications { for k in events.keys { XCTAssertTrue(CosmicPrologue.chapters[i].events.indices.contains(k), "\(i):\(k)") } }
  }

  /// The search bar finds things in the history too: events, what's written in their windows, posts.
  func testSearchFindsTheHistory() {
    for q in ["Chicxulub", "what hath god wrought", "f1rst p0st", "Hammurabi"] {
      let hits = CosmicPrologue.search(q)
      XCTAssertFalse(hits.isEmpty, q)
      XCTAssertNotNil(hits.first?.prologue, q)
      XCTAssertNotNil(hits.first?.when, q)
    }
    XCTAssertTrue(CosmicPrologue.search("zzqxnotathing").isEmpty)
  }

  /// A selection in the history copies like one in a recording: the scene renders, and its text reads.
  @MainActor
  func testHistoryRendersAndItsTextReads() throws {
    let events = CosmicPrologue.chapters[22].events
    let p = CosmicPrologue.starts[22] + events[..<3].reduce(0) { $0 + $1.weight } * CosmicPrologue.unit + 0.9 * events[3].weight * CosmicPrologue.unit
    let renderer = ImageRenderer(content: CosmicScene(position: p).frame(width: 1440, height: 900))
    renderer.scale = 2
    let img = try XCTUnwrap(renderer.cgImage)
    XCTAssertEqual(img.width, 2880)
    let text = SelectionText.read(img, region: CGRect(x: 0, y: 0, width: 1, height: 1))
    XCTAssertTrue(text.contains("industrial revolution"), text)
  }

  /// A range of the history exports as video: drawn frame by frame, cropped to a region.
  @MainActor
  func testHistoryExportsAsVideo() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-history-test.mp4")
    let start = CosmicPrologue.starts[14]
    let range = start...(start + 0.3)
    XCTAssertEqual(ClipExporter.historyFrameCount(range), 6)
    try await ClipExporter.exportHistory(range, size: CGSize(width: 720, height: 450),
                                         crop: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), to: url) { _ in }
    let asset = AVURLAsset(url: url)
    let track = try await asset.loadTracks(withMediaType: .video).first
    let size = try await XCTUnwrap(track).load(.naturalSize)
    XCTAssertEqual(size.width, 720, accuracy: 2)  // half of 1440 (drawn at 2×)
    try? FileManager.default.removeItem(at: url)
  }

  /// The universe's energy budget: radiation first, matter by ~50,000 years, dark energy now.
  func testCosmicBudget() {
    let yr = 3.15576e7
    let early = CosmicHistory.cosmicBudget(seconds: 1)
    XCTAssertGreaterThan(early.radiation, 0.99)
    // Matter and radiation equal around 50,000 years.
    let eq = CosmicHistory.cosmicBudget(seconds: 5.1e4 * yr)
    XCTAssertEqual(eq.radiation, eq.matter + eq.darkMatter, accuracy: 0.1)
    let now = CosmicHistory.cosmicBudget(seconds: 13.787e9 * yr)
    XCTAssertEqual(now.darkEnergy, 0.685, accuracy: 0.01)
    XCTAssertEqual(now.darkMatter, 0.265, accuracy: 0.01)
    XCTAssertEqual(CosmicHistory.scaleFactor(seconds: 13.787e9 * yr), 1, accuracy: 0.02)
    // Dark energy overtakes matter after the Sun formed (~9.8 billion years).
    let sun = CosmicHistory.cosmicBudget(seconds: 9.2e9 * yr)
    XCTAssertLessThan(sun.darkEnergy, sun.darkMatter + sun.matter)
  }
}
