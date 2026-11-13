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
  func testScrollingPastTheFirstFrameEntersThePrologueAndBack() async {
    let model = PlaybackModel()
    // (Scrolling waits for the recordings to be listed; here there are none.)
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-empty-\(UUID())")
    try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    await model.load(folder: empty)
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

  /// The globe's view is set by the position alone (the same moment always looks the same, nothing
  /// drifts while you watch), and it carries on smoothly from one event into the next.
  func testGlobeFacingFollowsThePositionAlone() {
    for (i, k) in [(13, 5), (17, 11), (20, 9), (21, 7)] {
      let a = DioramaMap.facing(chapter: i, event: k, lu: 0.5), b = DioramaMap.facing(chapter: i, event: k, lu: 0.5)
      XCTAssertEqual(a.0, b.0); XCTAssertEqual(a.1, b.1)
      // Where one event ends is where the next begins.
      let end = DioramaMap.facing(chapter: i, event: k, lu: 1), start = DioramaMap.facing(chapter: i, event: k + 1, lu: 0)
      var d = abs(end.0 - start.0).truncatingRemainder(dividingBy: 360)
      if d > 180 { d = 360 - d }
      XCTAssertLessThan(d, 1, "\(i):\(k) longitude")
      XCTAssertEqual(end.1, start.1, accuracy: 1, "\(i):\(k) latitude")
    }
    // The turning speed changes gradually (no turning, then stopping, then turning again).
    let i = 21
    var lons: [Double] = []
    for k in 3..<9 {
      for step in 0..<40 { lons.append(DioramaMap.facing(chapter: i, event: k, lu: Double(step) / 40).0) }
    }
    func diff(_ a: Double, _ b: Double) -> Double {
      var d = (b - a).truncatingRemainder(dividingBy: 360)
      if d > 180 { d -= 360 } else if d < -180 { d += 360 }
      return d
    }
    let speeds = zip(lons, lons.dropFirst()).map { diff($0, $1) }
    let biggest = speeds.map(abs).max() ?? 0
    let jerk = zip(speeds, speeds.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    XCTAssertLessThan(jerk, max(0.05, biggest * 0.25), "speed jumps: max step \(biggest), max change \(jerk)")
  }

  /// The globe keeps turning the same way where it can: walking through every globe chapter, it seldom
  /// reverses, and never wobbles back and forth around a view.
  func testGlobeSeldomReversesDirection() {
    func diff(_ a: Double, _ b: Double) -> Double {
      var d = (b - a).truncatingRemainder(dividingBy: 360)
      if d > 180 { d -= 360 } else if d < -180 { d += 360 }
      return d
    }
    var lons: [Double] = []
    for i in CosmicPrologue.chapters.indices where Diorama.hasMap(i) {
      for k in CosmicPrologue.chapters[i].events.indices {
        for step in 0..<20 { lons.append(DioramaMap.facing(chapter: i, event: k, lu: Double(step) / 20).0) }
      }
    }
    var dir = 0.0, flips = 0
    for d in zip(lons, lons.dropFirst()).map({ diff($0, $1) }) where abs(d) > 0.05 {
      if dir != 0, (d > 0) != (dir > 0) { flips += 1 }
      dir = d
    }
    let fastest = zip(lons, lons.dropFirst()).map { abs(diff($0, $1)) }.max() ?? 0
    print("globe reversals: \(flips) over \(lons.count) samples, fastest \(fastest)°/step")
    XCTAssertLessThan(flips, 60)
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
        case .flatPack: XCTAssertNotNil(ProloguePhotos.image("stonhenj"))   // generated for the app, too
        case .revolutionShows: for key in RevolutionShows.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .toolCatalog: for key in ToolCatalog.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .creatureDex: for key in CreatureDex.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .newtonLecture: for key in NewtonLecture.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .findMy: for key in FindMyApp.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
        case .dexTransfer: for key in DexTransfer.images { XCTAssertNotNil(ProloguePhotos.image(key), key) }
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
    // What's written in the windows drawn by hand, and in the Setup Assistant and start-up screen.
    for q in ["Ugarit", "Gigantopithecus", "smallpox", "Themistocles", "Xiongnu", "Biblia Latina", "Tennis Court Oath",
              "Privacy & Heresy", "Ea-nasir Fine Copper", "closed 400,000 years ago", "Dependency error", "tallow lamp", "trilobyte", "Flagellants in YOUR area",
              "Permanently closed", "thinnest skull", "McMastodon-Carve", "Professor Extinction", "Thanks for sailing", "Father Geng", "Quickly Set Up Universe", "137.035", "Gaia-Enceladus", "Giant Impact Mutual", "unidentified developer", "Entropy Star", "Good dog"] {
      XCTAssertFalse(CosmicPrologue.search(q).isEmpty, q)
    }
  }

  /// The early universe's dialogs are for events that exist.
  func testEarlyDialogsHaveEvents() {
    for (i, events) in EarlyDialog.table { for k in events.keys { XCTAssertTrue(CosmicPrologue.chapters[i].events.indices.contains(k), "\(i):\(k)") } }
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

  /// A window that has gone out of sight (closed, or covered by others) doesn't come back into view unless
  /// it's the one being used: nothing reappears, showing something from a while ago, when what covered it closes.
  func testWindowsDontComeBackUnused() {
    for size in [CGSize(width: 1440, height: 900), CGSize(width: 1728, height: 1117)] {
      var series: [String: [(c: Int, k: Int, v: Double)]] = [:]
      for i in 10...CosmicPrologue.lastHistoryChapter {
        for k in CosmicPrologue.chapters[i].events.indices {
          for step in 0..<5 {
            let ws = CosmicPrologue.deskWindows(at: CosmicPrologue.position(chapter: i, event: k, lu: 0.02 + Double(step) * 0.2), size: size)
            var seen = Set<String>()
            for (j, w) in ws.enumerated() where !["map", "gadget", "climate"].contains(w.id) {
              // How much of it shows: not under a window drawn over it.
              var free = 0
              for a in 0..<8 {
                for b in 0..<8 {
                  let pt = CGPoint(x: w.rect.minX + w.rect.width * (CGFloat(a) + 0.5) / 8, y: w.rect.minY + w.rect.height * (CGFloat(b) + 0.5) / 8)
                  if !ws[(j + 1)...].contains(where: { $0.opacity > 0.5 && $0.rect.contains(pt) }) { free += 1 }
                }
              }
              series[w.id, default: []].append((i, k, w.opacity * Double(free) / 64))
              seen.insert(w.id)
            }
            for id in series.keys where !seen.contains(id) { series[id]!.append((i, k, 0)) }
          }
        }
      }
      for (id, s) in series {
        var high: Int?, low: Int?
        for (n, x) in s.enumerated() {
          if x.v >= 0.55 {
            let used = Artifacts.table[x.c]?[x.k].map { "app-" + $0.app == id || ($0.app == "maps" && id.hasPrefix("maps-")) } ?? false
            if high != nil, let l = low, !used {
              XCTFail("\(id) went out of sight at \(s[l].c):\(s[l].k) and came back unused at \(x.c):\(x.k) (\(Int(size.width))×\(Int(size.height)))")
            }
            high = n; low = nil
          } else if x.v < 0.25, high != nil, low == nil { low = n }
        }
      }
    }
  }
}
