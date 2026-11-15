import AVFoundation
import SwiftUI
import XCTest
@testable import Opticon

/// The history before the first recording. It's web/prologue (HTML and JavaScript): these check the app's
/// side of it, which asks that code for everything (PrologueModel.swift, PrologueWeb.swift).
final class CosmicPrologueTests: XCTestCase {
  func testStartsAtTheBigBangAndEndsAtTheRecordings() throws {
    XCTAssertEqual(CosmicPrologue.chapters.count, CosmicPrologue.starts.count)
    XCTAssertGreaterThan(CosmicPrologue.chapters.count, 20)
    XCTAssertEqual(CosmicPrologue.chapters[0].title, "The Big Bang")
    XCTAssertEqual(CosmicPrologue.yearText(at: 0, epochDate: Date()), "13,787,000,000 BC")
    XCTAssertEqual(CosmicPrologue.locate(0).index, 0)
    XCTAssertEqual(CosmicPrologue.locate(CosmicPrologue.epoch).index, CosmicPrologue.chapters.count - 1)
    XCTAssertEqual(CosmicPrologue.elapsedText(at: CosmicPrologue.epoch), "The beginning of your recordings")
    XCTAssertEqual(CosmicPrologue.end, CosmicPrologue.starts.last! + CosmicPrologue.chapters.last!.length, accuracy: 1e-9)
    XCTAssertEqual(CosmicPrologue.cardOpacity(CosmicPrologue.epoch), 1)
    XCTAssertEqual(CosmicPrologue.cardOpacity(0), 0)
    // Time only moves forward along the axis, through every event.
    var last = -1.0
    for p in stride(from: 0.0, through: CosmicPrologue.end, by: 0.05) {
      let t = CosmicPrologue.time(at: p)
      XCTAssertGreaterThanOrEqual(t, last, "at \(p): \(CosmicPrologue.yearText(at: p, epochDate: Date()))")
      last = t
    }
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.starts[21], epochDate: Date()), "1760")
    // The computer-age chapter now starts with Engelbart's 1968 demo.
    let computerAge = try XCTUnwrap(CosmicPrologue.chapters.firstIndex { $0.title == "The computer age" })
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.starts[computerAge], epochDate: Date()), "1968")
    XCTAssertEqual(CosmicPrologue.mark(0), "Big Bang")
    XCTAssertEqual(CosmicPrologue.mark(21), "1760")
    // The first recording's date, at the last stop.
    let day = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12))!
    XCTAssertEqual(CosmicPrologue.yearText(at: CosmicPrologue.epoch, epochDate: day), "March 9, 2026")
    // An event is where its position says it is.
    let p = CosmicPrologue.position(chapter: 11, event: 2, lu: 0.25)
    XCTAssertEqual(CosmicPrologue.locate(p).index, 11)
    XCTAssertEqual(CosmicPrologue.event(in: 11, at: p).index, 2)
    XCTAssertEqual(CosmicPrologue.event(in: 11, at: p).u, 0.25, accuracy: 1e-9)
    XCTAssertTrue(CosmicPrologue.chapters[11].events[1].text.contains("Trilobites"))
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

  /// The search bar finds things in the history too (events, what's written in their windows, posts): asked
  /// of the history's page.
  @MainActor
  func testSearchFindsTheHistory() async {
    let page = PrologueWebPage(offscreenSize: CGSize(width: 1440, height: 900))
    for q in ["Chicxulub", "what hath god wrought", "f1rst p0st", "Hammurabi"] {
      let hits = await page.search(q)
      XCTAssertFalse(hits.isEmpty, q)
      XCTAssertNotNil(hits.first?.prologue, q)
      XCTAssertNotNil(hits.first?.when, q)
      XCTAssertEqual(hits.first?.segmentPath, "prologue")
    }
    let none = await page.search("zzqxnotathing")
    XCTAssertTrue(none.isEmpty)
    // What's written in the windows drawn by hand, and in the Setup Assistant and start-up screen.
    for q in ["Ugarit", "Gigantopithecus", "smallpox", "Tennis Court Oath", "Permanently closed", "Father Geng", "class action settlement"] {
      let hits = await page.search(q)
      XCTAssertFalse(hits.isEmpty, q)
    }
  }

  /// Going to a search result shows its words on the desktop, and the page says where they are.
  @MainActor
  func testSearchMatchesAreFoundOnTheDesktop() async throws {
    let page = PrologueWebPage(offscreenSize: CGSize(width: 1440, height: 900))
    let hits = await page.search("Who Is Included in the Settlement Class")
    let hit = try XCTUnwrap(hits.first)
    let p = try XCTUnwrap(hit.prologue)
    _ = await page.call("settle", [p])
    let boxes = await page.highlights("Who Is Included in the Settlement Class")
    XCTAssertFalse(boxes.isEmpty)
    for b in boxes {
      XCTAssertTrue(CGRect(x: -0.01, y: -0.01, width: 1.02, height: 1.02).contains(b), "\(b)")
      XCTAssertGreaterThan(b.width, 0)
    }
  }

  /// A selection in the history copies like one in a recording: the scene is drawn, and its text reads.
  @MainActor
  func testHistoryRendersAndItsTextReads() async throws {
    let p = CosmicPrologue.position(chapter: 21, event: 3, lu: 0.9)
    let image = await ClipExporter.historyImage(at: p, size: CGSize(width: 1440, height: 900), scale: 2)
    let img = try XCTUnwrap(image)
    XCTAssertEqual(img.width, 2880)
    XCTAssertEqual(img.height, 1800)
    let text = SelectionText.read(img, region: CGRect(x: 0, y: 0, width: 1, height: 1))
    XCTAssertTrue(text.localizedCaseInsensitiveContains("industrial revolution"), text)
    PrologueWebPage.releaseOffscreen()
  }

  /// In Playback the history is its page, filling the screen under the app's own timeline, at the moment
  /// Playback is at.
  @MainActor
  func testPlaybackShowsTheHistorysPage() async throws {
    let model = PlaybackModel()
    let p = CosmicPrologue.position(chapter: 21, event: 3, lu: 0.9)
    model.setPrologue(p)
    let size = NSSize(width: 1440, height: 900)
    let host = NSHostingView(rootView: PlaybackView(model: model, close: {}))
    let win = NSWindow(contentRect: NSRect(origin: CGPoint(x: -30000, y: -30000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = host
    win.orderBack(nil)
    defer { win.close() }
    let page = PrologueWebPage.shared
    let up = await page.whenReady()
    XCTAssertTrue(up)
    XCTAssertTrue(page.view.window === win)
    XCTAssertEqual(page.view.frame.size.width, 1440, accuracy: 1)
    XCTAssertEqual(page.view.frame.size.height, 900, accuracy: 1)
    // Moving through time moves the page.
    let q = CosmicPrologue.position(chapter: 11, event: 1, lu: 0.5)
    model.setPrologue(q)
    try await Task.sleep(nanoseconds: 500_000_000)
    let at = try await page.view.callAsyncJavaScript("return P.app.position;", arguments: [:], in: nil, contentWorld: .page) as? Double
    XCTAssertEqual(try XCTUnwrap(at), q, accuracy: 1e-9)
    // And it's a picture of the desktop: something is drawn, edge to edge.
    let shot = await page.snapshot(scale: 1)
    let image = try XCTUnwrap(shot)
    XCTAssertEqual(image.width, 1440)
    let text = SelectionText.read(image, region: CGRect(x: 0, y: 0, width: 1, height: 1))
    XCTAssertTrue(text.localizedCaseInsensitiveContains("Trilobites"), text)
  }

  /// The page's symbols are drawn (they're pictures used as masks, which a web view only allows from files
  /// when told to): hiding them changes the picture where they are.
  @MainActor
  func testSymbolsAreDrawn() async throws {
    let page = PrologueWebPage(offscreenSize: CGSize(width: 1440, height: 900))
    _ = await page.call("settle", [CosmicPrologue.position(chapter: 21, event: 3, lu: 0.9)])
    let found = try await page.view.callAsyncJavaScript("""
      const out = [];
      for (const n of document.querySelectorAll('.sym')) {
        const r = n.getBoundingClientRect();
        if (r.width >= 8 && r.height >= 8 && r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight
            && document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) === n) out.push([r.left, r.top, r.width, r.height]);
      }
      return out;
      """, arguments: [:], in: nil, contentWorld: .page) as? [[Double]]
    let rects = try XCTUnwrap(found)
    XCTAssertGreaterThan(rects.count, 3)
    let shownShot = await page.snapshot(scale: 1)
    let shown = try XCTUnwrap(shownShot)
    _ = try await page.view.callAsyncJavaScript("for (const n of document.querySelectorAll('.sym')) n.style.visibility = 'hidden'; await new Promise((r) => setTimeout(r, 100));",
                                                arguments: [:], in: nil, contentWorld: .page)
    let hiddenShot = await page.snapshot(scale: 1)
    let hidden = try XCTUnwrap(hiddenShot)
    func bytes(_ image: CGImage) -> [UInt8] {
      var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
      let ctx = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return data
    }
    let a = bytes(shown), b = bytes(hidden)
    var drawn = 0
    for r in rects {
      var differs = false
      for y in Int(r[1])..<Int(r[1] + r[3]) where !differs {
        for x in Int(r[0])..<Int(r[0] + r[2]) where !differs {
          let i = (y * shown.width + x) * 4
          if abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2])) > 40 { differs = true }
        }
      }
      if differs { drawn += 1 }
    }
    XCTAssertGreaterThan(Double(drawn), Double(rects.count) * 0.8, "\(drawn) of \(rects.count) symbols are drawn")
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
}
