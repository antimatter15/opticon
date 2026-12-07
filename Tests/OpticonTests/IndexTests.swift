import AppKit
import XCTest
@testable import Opticon

final class IndexTests: XCTestCase {
  private func tempFolder() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-idx-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: u) }
    return u
  }

  /// A 1600×900 "screen" with lines of text; `extra` is drawn in the bottom-right corner.
  private func screen(_ lines: [String], extra: String? = nil, shade: CGFloat = 1) -> CGImage {
    let w = 1600, h = 900
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: shade, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: NSColor.black]
    for (i, l) in lines.enumerated() {
      (l as NSString).draw(at: NSPoint(x: 80, y: CGFloat(h - 120 - i * 70)), withAttributes: attrs)
    }
    if let extra { (extra as NSString).draw(at: NSPoint(x: 1150, y: 80), withAttributes: attrs) }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
  }

  func testHighlightBoxesLandOnTheWord() throws {
    let lines = ["Alpha Beta Gamma", "illicit little lilies Mammoth WWWW"]
    let image = screen(lines)
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 34)]
    // Where each word really starts/ends (screen() draws lines at x = 80 on a 1600 px canvas).
    func expected(_ line: String, _ word: String) -> (x0: CGFloat, x1: CGFloat) {
      let prefix = String(line[..<line.range(of: word)!.lowerBound])
      let x0 = 80 + (prefix as NSString).size(withAttributes: attrs).width
      return (x0 / 1600, (x0 + (word as NSString).size(withAttributes: attrs).width) / 1600)
    }
    let ocr = try TileOCREngine().recognize(image, context: nil)

    for (line, word) in [(lines[0], "Gamma"), (lines[1], "Mammoth")] {
      let rects = HighlightLocator.locate(in: image, lines: ocr, terms: [word.lowercased()])
      let r = try XCTUnwrap(rects.first, word)
      let e = expected(line, word)
      // Within ~8 px of the true word edges.
      XCTAssertEqual(r.minX, e.x0, accuracy: 0.005, "\(word) left edge")
      XCTAssertEqual(r.maxX, e.x1, accuracy: 0.005, "\(word) right edge")
    }

    // The old character-count estimate is visibly off on narrow/wide text; the exact boxes aren't.
    let estimate = PlaybackModel.matchRects(ocr.filter { $0.text.contains("Mammoth") }, terms: ["mammoth"])[0]
    let e = expected(lines[1], "Mammoth")
    XCTAssertGreaterThan(abs(estimate.minX - e.x0), 0.01, "estimate should be off by >16 px here")
  }

  /// Typing on ("mam" → "mammoth") on the same frame marks the word from what was read the first time,
  /// in the same place, rather than reading the line again; another frame isn't answered from it.
  func testHighlightReadsAreReusedWhileTyping() throws {
    let lines = ["Alpha Beta Gamma", "illicit little lilies Mammoth WWWW"]
    let image = screen(lines)
    let ocr = try TileOCREngine().recognize(image, context: nil)
    let frame = "test-\(UUID().uuidString)#0"
    XCTAssertNil(HighlightLocator.locateIfRead(lines: ocr, terms: ["mam"], frame: frame), "nothing read yet")
    let first = HighlightLocator.locate(in: image, lines: ocr, terms: ["mam"], frame: frame)
    let again = try XCTUnwrap(HighlightLocator.locateIfRead(lines: ocr, terms: ["mammoth"], frame: frame))
    XCTAssertEqual(again, first, "the same word, the same box")
    XCTAssertEqual(again, HighlightLocator.locate(in: image, lines: ocr, terms: ["mammoth"]), "as a fresh read finds it")
    XCTAssertNil(HighlightLocator.locateIfRead(lines: ocr, terms: ["mammoth"], frame: "test-other#1"))
  }

  func testSelectionTextReadsOnlyTheRegionInOrder() {
    // screen() draws line i with its baseline at y = 900 - 120 - 70 i (bottom-left), x from 80.
    let image = screen(["First line of the note", "Second line follows here", "Third line is not selected"])
    // Top-left normalized box covering the first two lines only.
    let text = SelectionText.read(image, region: CGRect(x: 0.03, y: 0.06, width: 0.6, height: 0.16))
    XCTAssertEqual(text.components(separatedBy: "\n"), ["First line of the note", "Second line follows here"], text)
  }

  /// A long line with no spaces (a recovery code), white on black, with the box drawn tight around it: read as the
  /// box was, Vision found nothing at all, and Copy Text was empty.
  func testSelectionTextReadsATightlyBoxedCode() throws {
    let code = "yeoazedl-ebndcdpv-bqzzhvhm-nmrukbtd-cgpqkzyj-cklffqwk-swzxtkze-oeiwefqr"
    let w = 1668, h = 1080
    let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.08, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 26), .foregroundColor: NSColor.white]
    let size = (code as NSString).size(withAttributes: attrs)
    (code as NSString).draw(at: NSPoint(x: 330, y: 500), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    let image = try XCTUnwrap(rep.cgImage)
    let box = CGRect(x: 322 / Double(w), y: (Double(h) - 500 - size.height - 4) / Double(h),
                     width: (size.width + 16) / Double(w), height: (size.height + 8) / Double(h))
    XCTAssertEqual(SelectionText.read(image, region: box), code)
  }

  @MainActor
  func testSelectionImageCropsAtFullResolution() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    _ = try await writeSegment(in: folder, db: db, start: Date(timeIntervalSince1970: 1_700_000_000), count: 2)
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    for _ in 0..<100 where model.image == nil { try await Task.sleep(nanoseconds: 20_000_000) }
    model.selection = CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25)
    let crop = try XCTUnwrap(model.selectedImage())
    XCTAssertEqual(crop.width, 320)   // half of 640
    XCTAssertEqual(crop.height, 90)   // quarter of 360
    model.step(-1)
    XCTAssertNil(model.selection, "moving to another frame clears the selection")
  }

  func testFastRecognitionReadsTextAndSwitchingLevelsResetsCache() throws {
    let engine = TileOCREngine()
    let img = screen(["Battery mode still reads this line", "And this second one too"])
    let fast = try engine.recognize(img, context: "a", level: .fast).map(\.text).joined(separator: " ")
    XCTAssertTrue(fast.localizedCaseInsensitiveContains("battery"), fast)
    XCTAssertEqual(engine.stats.full, 1)
    _ = try engine.recognize(img, context: "a", level: .fast)
    XCTAssertEqual(engine.stats.skipped, 1)       // same level, same screen: cached
    _ = try engine.recognize(img, context: "a", level: .accurate)
    XCTAssertEqual(engine.stats.full, 2)          // level changed: read again, not reused
  }

  /// A note on a bookmark is kept, read back, cleared by an empty one, and found by search: at the bookmark's frame,
  /// with the note as the snippet.
  func testBookmarkNotesAreKeptAndFound() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-04/13-00-00.mp4"
    let ctx = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Docs", url: "https://example.com/docs")
    for i in 0..<6 {
      _ = db.insertFrame(segmentPath: seg, segmentStart: 3000, index: i, time: 3000 + Double(i) * 2, context: ctx)
    }
    let id = try XCTUnwrap(db.addBookmark(segmentPath: seg, time: 3004, region: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1), kind: .bookmark))
    db.setBookmarkNote(id: id, note: "  Ask Priya about the pelican migration figures\n")
    XCTAssertEqual(db.bookmarks().first?.note, "Ask Priya about the pelican migration figures")
    let hit = try XCTUnwrap(db.searchAll("pelican figures").hits.first { $0.snippet.hasPrefix("Note:") })
    XCTAssertEqual(hit.segmentPath, seg)
    XCTAssertEqual(hit.frameIndex, 2)
    XCTAssertEqual(hit.bookmarkTime, 3004)
    XCTAssertTrue(db.searchAll("ostrich").hits.allSatisfy { !$0.snippet.hasPrefix("Note:") })
    db.setBookmarkNote(id: id, note: "   ")
    XCTAssertNil(db.bookmarks().first?.note)
    XCTAssertTrue(db.searchAll("pelican").hits.isEmpty)
  }

  /// The bookmark list marks the words searched for on a bookmark's picture: where they are in its region, as
  /// fractions of it (not matches outside the region); and in its note.
  @MainActor
  func testBookmarkMatchesAreMarkedInTheRegionAndNote() async throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let seg = "2026-11-04/13-00-00.mp4"
    let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 3000, index: 0, time: 3000, context: nil))
    db.setText(frameID: id, boxes: [
      TextDatabase.TextBox(text: "Quarterly budget review", rect: CGRect(x: 0.2, y: 0.3, width: 0.46, height: 0.03)),
      TextDatabase.TextBox(text: "Another budget elsewhere", rect: CGRect(x: 0.75, y: 0.85, width: 0.2, height: 0.03)),
    ])
    let region = CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.3)
    _ = try XCTUnwrap(db.addBookmark(segmentPath: seg, time: 3000, region: region, kind: .bookmark))
    let model = BookmarksModel(db: db, folder: folder)
    let b = try XCTUnwrap(db.bookmarks().first)
    let none = await model.matchRects(for: b)
    XCTAssertTrue(none.isEmpty, "nothing searched for")
    model.filter = "budget"
    let rects = await model.matchRects(for: b)
    XCTAssertEqual(rects.count, 1, "only the match inside the region")
    let r = try XCTUnwrap(rects.first)
    // "budget" is characters 10…16 of the 23 in its line: about 0.4 of the way across the region, a third of the way down.
    XCTAssertEqual(r.minX, (0.2 + 0.46 * 10 / 23 - 0.1) / 0.6, accuracy: 0.01)
    XCTAssertEqual(r.minY, (0.3 - 0.2) / 0.3, accuracy: 0.01)
    let marked = MatchMarks.text("Check the budget numbers", terms: model.terms)
    XCTAssertEqual(marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) }, ["budget"])
  }

  func testBookmarksFollowFramesAndRangeDeletes() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-04/13-00-00.mp4"
    let ctx = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Docs", url: "https://example.com/docs")
    for i in 0..<6 {
      _ = db.insertFrame(segmentPath: seg, segmentStart: 3000, index: i, time: 3000 + Double(i) * 2, context: ctx)
    }
    let region = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1)
    let a = try XCTUnwrap(db.addBookmark(segmentPath: seg, time: 3002, region: region, kind: .bookmark))
    _ = try XCTUnwrap(db.addBookmark(segmentPath: seg, time: 3008, region: region, kind: .text))
    db.setBookmarkText(id: a, text: "Pricing table")

    var all = db.bookmarks()
    XCTAssertEqual(all.map(\.time), [3008, 3002])            // newest first
    XCTAssertEqual(all[1].text, "Pricing table")
    XCTAssertEqual(all[1].region, region)
    XCTAssertEqual(all[1].frameIndex, 1)
    XCTAssertEqual(all[1].url, "https://example.com/docs")
    XCTAssertEqual(all[0].kind, .text)
    XCTAssertEqual(db.bookmarks(from: 3000, to: 3004).count, 1)

    // Deleting 3000–3004 removes the bookmark at 3002; the one at 3008 now sits at frame 1.
    db.deleteFrames(segmentPath: seg, from: 3000, to: 3004)
    all = db.bookmarks()
    XCTAssertEqual(all.map(\.time), [3008])
    XCTAssertEqual(all[0].frameIndex, 1)

    // Deleting the recording removes its bookmarks too.
    db.deleteSegments(pathPrefix: seg)
    XCTAssertTrue(db.bookmarks().isEmpty)
  }

  func testFastTextIsReplacedByFullQualityLater() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-04/12-00-00.mp4"
    var ids: [Int64] = []
    for i in 0..<5 {
      ids.append(try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 2000, index: i, time: 2000 + Double(i) * 2, context: nil)))
    }
    let line = TextDatabase.TextBox(text: "Quarterly roadmap", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))
    let misread = TextDatabase.TextBox(text: "Quarterlv roadrnap", rect: line.rect)  // what fast OCR might produce
    // On battery: frames 0-2 read fast (with a misread); back on power: 3-4 accurate.
    for id in ids[0..<3] { db.setText(frameID: id, boxes: [misread], fast: true) }
    for id in ids[3..<5] { db.setText(frameID: id, boxes: [line]) }
    XCTAssertEqual(db.spanCount(), 2)               // fast and accurate spans never merge
    XCTAssertEqual(db.fastCount(), 3)
    XCTAssertEqual(db.stats().pending, 0)           // fast-read frames are searchable, not pending
    XCTAssertEqual(db.stats().fast, 3)              // …but still count as work in the progress indicator
    XCTAssertFalse(db.search("roadrnap").isEmpty)

    // On power with the backlog clear: the fast segment is queued for a full-quality read.
    XCTAssertTrue(db.requeueFastSegment())
    XCTAssertEqual(db.fastCount(), 0)
    XCTAssertEqual(db.stats().pending, 3)
    XCTAssertTrue(db.search("roadrnap").isEmpty)     // misread text is gone
    for id in ids[0..<3] { db.setText(frameID: id, boxes: [line]) }
    XCTAssertEqual(db.stats().pending, 0)
    XCTAssertEqual(db.spanCount(), 1)               // one accurate span for the whole stretch
    XCTAssertEqual(db.search("roadmap").first?.start, 2000)
    XCTAssertFalse(db.requeueFastSegment())
  }

  /// A frame someone looks at in Playback is read in full on the spot: only that frame's text changes,
  /// and the later full read of the frames around it joins up with it.
  func testOneFrameIsReadInFullOnDemand() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-04/13-00-00.mp4"
    var ids: [Int64] = []
    for i in 0..<5 {
      ids.append(try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 3000, index: i, time: 3000 + Double(i) * 2, context: nil)))
    }
    let line = TextDatabase.TextBox(text: "example.com/roadmap", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))
    let misread = TextDatabase.TextBox(text: "exarnple.corn/roadrnap", rect: line.rect)
    for id in ids { db.setText(frameID: id, boxes: [misread], fast: true) }
    XCTAssertEqual(db.spanCount(), 1)

    XCTAssertTrue(db.setFullText(segmentPath: seg, frameIndex: 2, boxes: [line]))
    XCTAssertEqual(db.boxes(segmentPath: seg, frameIndex: 2).map(\.text), [line.text])
    for i in [0, 1, 3, 4] { XCTAssertEqual(db.boxes(segmentPath: seg, frameIndex: i).map(\.text), [misread.text], "frame \(i)") }
    XCTAssertEqual(db.awaitsFullRead(segmentPath: seg, frameIndex: 2), false)
    XCTAssertEqual(db.awaitsFullRead(segmentPath: seg, frameIndex: 1), true)
    XCTAssertEqual(db.stats().fast, 4)
    XCTAssertFalse(db.setFullText(segmentPath: seg, frameIndex: 2, boxes: [line]), "already read in full")
    XCTAssertFalse(db.setFullText(segmentPath: seg, frameIndex: 9, boxes: [line]), "no such frame")

    // Back on power, the rest is read in full: one span for the whole stretch, nothing twice.
    XCTAssertTrue(db.requeueFastSegment())
    XCTAssertEqual(db.stats().pending, 4)
    for i in [0, 1, 3, 4] { db.setText(frameID: ids[i], boxes: [line]) }
    XCTAssertEqual(db.spanCount(), 1)
    for i in 0..<5 { XCTAssertEqual(db.boxes(segmentPath: seg, frameIndex: i).map(\.text), [line.text], "frame \(i)") }
    XCTAssertTrue(db.search("exarnple").isEmpty)

    // A frame not read at all yet (the backlog waits on battery) can be read on demand too.
    let later = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 3000, index: 5, time: 3010, context: nil))
    XCTAssertEqual(db.awaitsFullRead(segmentPath: seg, frameIndex: 5), true)
    XCTAssertTrue(db.setFullText(segmentPath: seg, frameIndex: 5, boxes: [line]))
    XCTAssertNil(db.pendingFrame(id: later))
    XCTAssertEqual(db.spanCount(), 1)
  }

  /// Settings › General › Battery: on battery, text is read in full, the quick way, or not until there's power.
  func testWaitingForPowerLeavesFramesUnread() async throws {
    let folder = tempFolder()
    let indexer = try XCTUnwrap(TextIndexer(folder: folder))
    indexer.mode = { .waiting }
    indexer.activeSegmentPaths = { ["2026-11-04/14-00-00.mp4"] }
    let db = indexer.db
    let image = screen(["Quarterly planning notes"])
    let segment = folder.appendingPathComponent("2026-11-04/14-00-00.mp4")
    indexer.frameCaptured(image, segment: segment, segmentStart: Date(timeIntervalSince1970: 4000), index: 0,
                          time: Date(timeIntervalSince1970: 4000), context: nil)
    // Text read anyway (to hide secrets before saving) is kept, as a quick read.
    let read = [TextDatabase.TextBox(text: "kept", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.03))]
    indexer.frameCaptured(image, segment: segment, segmentStart: Date(timeIntervalSince1970: 4000), index: 1,
                          time: Date(timeIntervalSince1970: 4002), context: nil, precomputedOCR: read)
    for _ in 0..<30 where db.stats().fast == 0 { try await Task.sleep(nanoseconds: 100_000_000) }
    indexer.runBackfillSoon()
    try await Task.sleep(nanoseconds: 500_000_000)
    XCTAssertEqual(db.stats().pending, 1)
    XCTAssertEqual(db.stats().fast, 1)
    XCTAssertFalse(db.search("kept").isEmpty)
    XCTAssertTrue(db.search("quarterly").isEmpty)
  }

  func testEqualSizeDisplaysRetainIndependentOCRAndMergeCaches() throws {
    let cache = DisplayTextCache()
    let a = DisplayTextCache.Key(displayID: "A", width: 1600, height: 900)
    let b = DisplayTextCache.Key(displayID: "B", width: 1600, height: 900)
    let images = [screen(["Display Alpha stays unchanged"]), screen(["Display Beta stays unchanged"], shade: 0.6)]
    var expected: [[TextDatabase.TextBox]] = []
    for i in 0..<8 {
      let state = cache.state(for: i % 2 == 0 ? a : b)
      let result = try state.engine.recognize(images[i % 2], context: "same-app")
      if i < 2 { expected.append(result) } else { XCTAssertTrue(result == expected[i % 2]) }
      _ = state.merge.merge(result, [])
    }
    for key in [a, b] {
      let state = cache.state(for: key)
      XCTAssertEqual(state.engine.stats.full, 1)
      XCTAssertEqual(state.engine.stats.skipped, 3)
      XCTAssertEqual(state.merge.merges, 1)
    }
    let stateA = cache.state(for: a)
    let resized = DisplayTextCache.Key(displayID: "A", width: 800, height: 450)
    XCTAssertFalse(cache.state(for: resized) === stateA)
    XCTAssertFalse(cache.state(for: a) === stateA, "old resolution buffers are evicted")
    let kept = cache.state(for: a)
    for name in ["C", "D", "E"] { _ = cache.state(for: .init(displayID: name, width: 1600, height: 900)) }
    XCTAssertTrue(cache.state(for: a) === kept, "least recently used display is evicted")
    _ = try kept.engine.recognize(images[0], context: "new-app")
    _ = try kept.engine.recognize(images[0], context: "new-app", level: .fast)
    XCTAssertEqual(kept.engine.stats.full, 2, "app and quality changes invalidate recognition")
  }

  func testTileOCRReusesUnchangedRegions() throws {
    let engine = TileOCREngine()
    let lines = ["Quarterly planning notes for Opticon", "Search should find this sentence", "Third line stays put"]
    let a = try engine.recognize(screen(lines), context: "app")
    let textA = a.map(\.text).joined(separator: " ")
    XCTAssertTrue(textA.contains("Opticon"), textA)
    XCTAssertTrue(textA.contains("sentence"), textA)
    XCTAssertEqual(engine.stats.full, 1)

    // Identical frame: no OCR at all.
    _ = try engine.recognize(screen(lines), context: "app")
    XCTAssertEqual(engine.stats.skipped, 1)

    // A small change: only that region is re-read, the rest comes from the cache.
    let c = try engine.recognize(screen(lines, extra: "Zebra crossing"), context: "app")
    let textC = c.map(\.text).joined(separator: " ")
    XCTAssertEqual(engine.stats.regional, 1)
    XCTAssertEqual(engine.stats.full, 1)
    XCTAssertTrue(textC.contains("Zebra"), textC)
    XCTAssertTrue(textC.contains("Opticon"), textC)

    // A different app invalidates the cache.
    _ = try engine.recognize(screen(lines, extra: "Zebra crossing"), context: "other")
    XCTAssertEqual(engine.stats.full, 2)

    // Boxes are normalized with a top-left origin: the first line is near the top.
    let top = try XCTUnwrap(a.first { $0.text.contains("Quarterly") })
    XCTAssertLessThan(top.rect.minY, 0.2)
  }

  func testInferAppAndURLFromMenuBarAndAddressBar() {
    func box(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 0.05) -> TextDatabase.TextBox {
      .init(text: t, rect: CGRect(x: x, y: y, width: w, height: 0.015))
    }
    // Chrome: menu bar says "Chrome", address bar has the URL below the tab strip.
    let chrome = ContextInference.infer(from: [
      box("Chrome", 0.025, 0.004), box("File", 0.06, 0.004), box("Edit", 0.08, 0.004),
      box("X Home / X", 0.10, 0.035, 0.1), box("example.com/s/alex/21ac6ab2", 0.08, 0.07, 0.3),
      box("Some page text with example.com in it", 0.2, 0.5, 0.4),
    ])
    XCTAssertEqual(chrome?.url, "example.com/s/alex/21ac6ab2")
    XCTAssertEqual(ContextInference.key(app: chrome?.app, url: chrome?.url), "example.com")
    if ContextInference.installedApps["chrome"] != nil || ContextInference.installedApps["google chrome"] != nil {
      XCTAssertEqual(chrome?.app, "Google Chrome")
    }

    // A non-browser never gets a URL even if one is visible near the top.
    let term = ContextInference.infer(from: [box("iTerm2 Shell Edit View", 0.025, 0.004, 0.2),
                                             box("tidal.chat/rooms/648114bd", 0.1, 0.07, 0.3)])
    XCTAssertEqual(term?.app?.lowercased().hasPrefix("iterm"), true)
    XCTAssertNil(term?.url)

    // Truncated tab titles aren't URLs.
    let tabs = ContextInference.infer(from: [box("Chrome", 0.025, 0.004), box("L. Trai", 0.3, 0.035), box("O Lab", 0.1, 0.035)])
    XCTAssertNil(tabs?.url)

    // No menu bar (full-screen app) → unknown.
    XCTAssertNil(ContextInference.infer(from: [box("Just body text", 0.2, 0.4)]))
    XCTAssertEqual(ContextInference.host(of: "https://www.github.com/x"), "github.com")
    XCTAssertEqual(ContextInference.infer(from: [box("Chrome", 0.025, 0.004), box("x.com/home", 0.1, 0.07)])?.url, "x.com/home")
  }

  func testBuildRunsMergesAndSplitsOnGaps() {
    let s: [TextDatabase.AppSample] = [
      .init(time: 0, app: "Google Chrome", bundleID: nil, url: "https://github.com/a"),
      .init(time: 2, app: "Google Chrome", bundleID: nil, url: "https://github.com/b"),
      .init(time: 4, app: "iTerm2", bundleID: nil, url: nil),
      .init(time: 6, app: "iTerm2", bundleID: nil, url: nil),
      .init(time: 1000, app: "iTerm2", bundleID: nil, url: nil),  // long gap → new run
    ]
    let runs = PlaybackModel.buildRuns(s)
    XCTAssertEqual(runs.map(\.key), ["github.com", "iTerm2", "iTerm2"])
    XCTAssertEqual(runs[0].end, 4)
    XCTAssertEqual(PlaybackModel.busiestKeys(runs).first, "iTerm2")
  }

  func testPaletteColorIsTheKeysOwn() {
    XCTAssertEqual(AppPalette.preferred("iTerm2"), AppPalette.preferred("iterm2"))
    XCTAssertEqual(AppPalette.color(for: "Slack"), AppPalette.colors[AppPalette.preferred("Slack")])
  }

  func testBurstOfFramesIsFullyIndexedViaSpill() async throws {
    let folder = tempFolder()
    let idx = try XCTUnwrap(TextIndexer(folder: folder))
    defer { idx.stop(); idx.waitUntilStopped() }
    idx.activeSegmentPaths = { ["2026-01-01/active.mp4"] }  // pretend the segment is still open
    let segment = folder.appendingPathComponent("2026-01-01/active.mp4")
    // 12 frames at once: live OCR takes 3, the rest must be spilled, not left for the segment to close.
    for i in 0..<12 {
      idx.frameCaptured(screen(["Burst frame number \(i) with words"]), segment: segment, segmentStart: Date(timeIntervalSince1970: 1_700_000_000),
                        index: i, time: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 2), context: nil)
    }
    var pending = idx.db.stats().pending
    for _ in 0..<300 where pending > 0 {
      try await Task.sleep(nanoseconds: 100_000_000)
      pending = idx.db.stats().pending
      if pending > 0 { idx.runBackfillSoon() }
    }
    XCTAssertEqual(pending, 0)
    XCTAssertTrue(FileManager.default.fileExists(atPath: idx.spillFolder.path), "burst should have spilled")
    XCTAssertEqual(idx.spilledCount, 0)
    XCTAssertFalse(idx.db.search("burst").isEmpty)
  }

  func testThreeDistantSmallChangesStayRegional() throws {
    let base = screen(["Unchanged text remains searchable", "A second persistent line"])
    let ctx = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    for p in [CGPoint(x: 20, y: 20), CGPoint(x: 1500, y: 20), CGPoint(x: 1500, y: 800)] {
      ctx.fill(CGRect(origin: p, size: CGSize(width: 25, height: 25)))
    }
    let changed = try XCTUnwrap(ctx.makeImage())
    let engine = TileOCREngine()
    let original = try engine.recognize(base, context: "test")
    let start = Date()
    let result = try engine.recognize(changed, context: "test")
    print("three distant changes OCR ms", Date().timeIntervalSince(start) * 1000)
    XCTAssertEqual(engine.stats.full, 1)
    XCTAssertEqual(engine.stats.regional, 1)
    XCTAssertEqual(result.map(\.text), original.map(\.text))
  }

  func testGrowTerminatesWithEmptyBoxes() {
    // A box clamped to zero width (it was entirely off-image) used to make grow() loop forever.
    let empty = CGRect(x: 1, y: 0.25, width: 0, height: 0.02)
    let out = TileOCREngine.grow([CGRect(x: 0.9, y: 0.2, width: 0.1, height: 0.1)], toCover: [empty, CGRect(x: 0.5, y: 0.22, width: 0.45, height: 0.02)])
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].minX, 0.5, accuracy: 1e-9)
  }

  func testRegionsStayInsideImage() {
    // A cached box that pokes just outside the frame (Vision does this) must not push the
    // region of interest out of bounds.
    let grown = TileOCREngine.grow([CGRect(x: 0.0, y: 0.2, width: 0.3, height: 0.1)],
                                   toCover: [CGRect(x: -3.4e-9, y: 0.22, width: 0.5, height: 0.03)])
    let r = TileOCREngine.clampToUnit(grown[0])
    XCTAssertGreaterThanOrEqual(r.minX, 0)
    XCTAssertLessThanOrEqual(r.maxX, 1)
    XCTAssertEqual(r.width, 0.5, accuracy: 1e-6)
  }

  func testLineSpansSearchHighlightsAndDelete() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-04/10-00-00.mp4"
    let ctx = AppContext(app: "Google Chrome", bundleID: "com.google.Chrome", window: "Pricing — Acme",
                         url: "https://acme.example/pricing", windows: [.init(app: "Slack", title: "general")])
    var ids: [Int64] = []
    for i in 0..<6 {
      ids.append(try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 1000, index: i, time: 1000 + Double(i) * 2, context: ctx)))
    }
    let invoice = TextDatabase.TextBox(text: "Invoice total due Friday", rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.04))
    let header = TextDatabase.TextBox(text: "Header line", rect: CGRect(x: 0.1, y: 0.02, width: 0.2, height: 0.03))
    for id in ids[0..<3] { db.setText(frameID: id, boxes: [header, invoice]) }      // 1000–1004
    db.setText(frameID: ids[3], boxes: [.init(text: "Something else", rect: CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.03))])  // 1006
    for id in ids[4..<6] { db.setText(frameID: id, boxes: [invoice]) }             // 1008–1010

    // Three frames of the same screen are one span per line, not three copies.
    XCTAssertEqual(db.stats().lines, 3)
    XCTAssertEqual(db.spanCount(), 4)  // header, invoice ×2 (it vanished at 1006), something else

    // One result for the whole stretch, jumping to the latest moment.
    let hits = db.search("invo")
    XCTAssertEqual(hits.count, 1)
    XCTAssertEqual(hits[0].start, 1000)
    XCTAssertEqual(hits[0].time, 1010)
    XCTAssertEqual(hits[0].frameIndex, 5)
    XCTAssertEqual(hits[0].url, "https://acme.example/pricing")
    XCTAssertTrue(hits[0].snippet.contains("[Invoice]"), hits[0].snippet)

    // All words must be on screen together: "header" left the screen before 1008.
    XCTAssertEqual(db.search("invoice header").first?.time, 1004)
    XCTAssertTrue(db.search("invoice something").isEmpty)

    // The frame where the line wasn't visible doesn't get its box.
    XCTAssertEqual(db.boxes(segmentPath: seg, frameIndex: 3).map(\.text), ["Something else"])
    XCTAssertEqual(Set(db.boxes(segmentPath: seg, frameIndex: 1).map(\.text)), ["Header line", "Invoice total due Friday"])

    // Context (URL/title) matches.
    XCTAssertFalse(db.search("acme pricing").isEmpty)
    XCTAssertEqual(db.context(segmentPath: seg, frameIndex: 0), ctx)
    XCTAssertEqual(db.matchingRanges("invoice").first?.lowerBound, 1000)

    // Delete frames 1–2 (1002–1004): spans are trimmed to the remaining frames, frames renumbered.
    db.deleteFrames(segmentPath: seg, from: 1002, to: 1004)
    XCTAssertEqual(Set(db.boxes(segmentPath: seg, frameIndex: 0).map(\.text)), ["Header line", "Invoice total due Friday"])
    XCTAssertEqual(db.search("invoice header").first?.time, 1000)
    XCTAssertEqual(db.search("invoice").first?.frameIndex, 3)  // old frame 5
    db.deleteFrames(segmentPath: seg, from: 1000, to: 1000)
    XCTAssertTrue(db.search("header").isEmpty)
    XCTAssertEqual(db.stats().lines, 2)  // "Header line" no longer stored

    let rects = PlaybackModel.matchRects([invoice], terms: ["total"])
    XCTAssertEqual(rects.count, 1)
    XCTAssertGreaterThan(rects[0].minX, 0.1)
  }

  func testSingleLettersAreNotSearched() throws {
    XCTAssertFalse(TextDatabase.isSearchable("a"))
    XCTAssertFalse(TextDatabase.isSearchable("a 1"))
    XCTAssertTrue(TextDatabase.isSearchable("ab"))
    XCTAssertTrue(TextDatabase.isSearchable("中"))
    XCTAssertEqual(TextDatabase.queryTerms("plan a"), ["plan"])

    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/10-00-00.mp4"
    let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 100, index: 0, time: 100, context: nil))
    db.setText(frameID: id, boxes: [.init(text: "Plan A for launch", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))])
    XCTAssertTrue(db.search("a").isEmpty)
    XCTAssertEqual(db.search("plan a").count, 1, "a single letter next to a real word is ignored, not required")
  }

  /// A common word is found wherever it was on screen, however many places that is (only the newest
  /// 50,000 used to be read): on its own, and next to a rarer word that's in too many places to check
  /// one by one.
  func testCommonWordsAreFoundAcrossTheWholeHistory() throws {
    let saved = TextDatabase.narrowLimit
    TextDatabase.narrowLimit = 2
    defer { TextDatabase.narrowLimit = saved }
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/11-00-00.mp4"
    // "the" at a new place each time, far apart in time: one span (and one result) each; "deadline"
    // next to it every other time; Mail in front throughout.
    for i in 0..<60 {
      let t = 1000 + Double(i) * 1000
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 1000, index: i, time: t,
                                            context: AppContext(app: "Mail", bundleID: "com.apple.mail", window: nil, url: nil)))
      var boxes: [TextDatabase.TextBox] = [.init(text: "the \(i)th note", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.03))]
      if i % 2 == 0 { boxes.append(.init(text: "deadline \(i)", rect: CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.03))) }
      db.setText(frameID: id, boxes: boxes)
    }
    XCTAssertEqual(db.matchingRanges("the").count, 60)
    XCTAssertEqual(db.search("the", limit: 100).count, 60)
    XCTAssertEqual(db.search("the").first?.time, 60000, "newest first")
    XCTAssertEqual(db.matchingRanges("the deadline").map(\.lowerBound), stride(from: 0, to: 60, by: 2).map { 1000 + Double($0) * 1000 })
    XCTAssertEqual(db.matchingRanges("mail").count, 60, "every frame of an app, not only the newest")
  }

  /// Deleting a segment removes text and contexts only it used, and keeps shared ones.
  /// Two frames a millisecond apart (an imported recording can have them): a word that leaves the
  /// screen at the first and another that appears at the second were never on screen together. The
  /// search allows a millisecond when it compares times, and used to make of that a stretch that
  /// ended before it began, which can't be a range (the search crashed).
  func testWordsOnFramesAMillisecondApartWereNotOnScreenTogether() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-01-02/10-00-00.mp4"
    let alpha = TextDatabase.TextBox(text: "alpha report", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))
    let bravo = TextDatabase.TextBox(text: "bravo summary", rect: CGRect(x: 0.1, y: 0.3, width: 0.3, height: 0.03))
    for (i, (time, boxes)) in [(1000.0, [alpha]), (1002.0, [alpha]), (1002.001, [bravo]), (1004.0, [bravo])].enumerated() {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 1000, index: i, time: time, context: nil))
      db.setText(frameID: id, boxes: boxes)
    }
    XCTAssertEqual(db.matchingRanges("alpha"), [1000...1002])
    XCTAssertEqual(db.matchingRanges("bravo"), [1002.001...1004])
    XCTAssertTrue(db.search("alpha bravo").isEmpty)
    XCTAssertTrue(db.matchingRanges("alpha bravo").isEmpty)
    // (And by the other way of looking, used when the first word is on many screens.)
    let limit = TextDatabase.narrowLimit
    TextDatabase.narrowLimit = 0
    defer { TextDatabase.narrowLimit = limit }
    XCTAssertTrue(db.matchingRanges("alpha bravo").isEmpty)
  }

  func testDeletingASegmentRemovesOnlyItsOrphans() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let ctxA = AppContext(app: "Notes", bundleID: "com.apple.Notes", window: "Groceries", url: nil)
    let ctxB = AppContext(app: "Mail", bundleID: "com.apple.mail", window: "Inbox", url: nil)
    let a = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-04/09-00-00.mp4", segmentStart: 100, index: 0, time: 100, context: ctxA))
    db.setText(frameID: a, boxes: [.init(text: "shared heading", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03)),
                                   .init(text: "only in the old one", rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.03))])
    let b = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-05/09-00-00.mp4", segmentStart: 90000, index: 0, time: 90000, context: ctxB))
    db.setText(frameID: b, boxes: [.init(text: "shared heading", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))])
    XCTAssertEqual(db.stats().lines, 2)

    db.deleteSegments(pathPrefix: "2026-11-04/")
    XCTAssertEqual(db.stats().lines, 1)
    XCTAssertTrue(db.search("only").isEmpty)
    XCTAssertEqual(db.search("shared").count, 1)
    XCTAssertTrue(db.search("groceries").isEmpty, "the deleted segment's context is gone")
    XCTAssertEqual(db.search("inbox").count, 1)
  }

  /// Text that was on screen into an idle stretch ends at the stretch's first kept frame, so the
  /// search still finds a frame for it.
  func testCompactionTrimsSpansThatStraddleAStretch() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/12-00-00.mp4"
    for i in 0..<10 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 100, index: i, time: 100 + Double(i) * 2, context: nil))
      var boxes: [TextDatabase.TextBox] = [.init(text: "steady heading", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))]
      if i <= 5 { boxes.append(.init(text: "toast notification", rect: CGRect(x: 0.6, y: 0.1, width: 0.3, height: 0.03))) }
      db.setText(frameID: id, boxes: boxes)
    }
    // Frames 2...8 (t 104...116) were static: keep 2 and 8, drop 3...7. The toast ended at frame 5.
    db.collapseIdle(segmentPath: seg, stretches: [(104, 116)])
    let toast = try XCTUnwrap(db.search("toast").first)
    XCTAssertEqual(toast.time, 104, "ends on the stretch's first kept frame, not the removed frame 5")
    XCTAssertEqual(db.search("steady").first?.time, 118)
    // Applying it again (crash recovery) changes nothing.
    db.collapseIdle(segmentPath: seg, stretches: [(104, 116)])
    XCTAssertEqual(db.idlePeriods(from: 0, to: 1000).count, 1)
    XCTAssertEqual(db.stats().frames, 5)
  }

  /// The frames counted for the progress indicator are kept across a collapse, less those it removed (not all counted
  /// again, which holds the reader for a second when the index is cold); the same as counting them all again.
  func testFrameCountKeptAcrossCollapse() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/12-00-00.mp4"
    for i in 0..<10 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 100, index: i, time: 100 + Double(i) * 2, context: nil))
      db.setText(frameID: id, boxes: [])
    }
    XCTAssertEqual(db.stats().frames, 10)
    db.collapseIdle(segmentPath: seg, stretches: [(104, 116)])
    XCTAssertEqual(db.stats().frames, 5)
    db.structureChanged()
    XCTAssertEqual(db.stats().frames, 5)
  }

  /// The frames around a time: every recording with a frame in the range, all its frames, from its first frame's number
  /// (after a collapse, renumbered from 0).
  func testFramesAround() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let a = "2026-11-05/12-00-00.mp4", b = "2026-11-05/12-30-00.mp4", c = "2026-11-05/14-00-00.mp4"
    for i in 0..<10 { db.insertFrame(segmentPath: a, segmentStart: 100, index: i, time: 100 + Double(i) * 2, context: nil) }
    for i in 0..<5 { db.insertFrame(segmentPath: b, segmentStart: 110, index: i, time: 110 + Double(i) * 2, context: nil) }
    for i in 0..<5 { db.insertFrame(segmentPath: c, segmentStart: 500, index: i, time: 500 + Double(i) * 2, context: nil) }
    db.collapseIdle(segmentPath: a, stretches: [(104, 110)])
    let rows = db.framesAround(from: 116, to: 120)
    XCTAssertEqual(rows.map(\.path), [a, b])
    XCTAssertEqual(rows.map(\.firstIndex), [0, 0])
    XCTAssertEqual(rows[0].times, [100, 102, 104, 110, 112, 114, 116, 118])
    XCTAssertEqual(rows[1].times, [110, 112, 114, 116, 118])
    XCTAssertTrue(db.framesAround(from: 200, to: 300).isEmpty)
  }

  /// The activity per day kept across changes to the index, counted again from the day of the earliest frame changed:
  /// the same as counting it all again.
  func testDayActivityKeptAcrossChanges() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let day1 = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000)).timeIntervalSince1970 + 3600
    let day2 = day1 + 86400, day3 = day2 + 86400
    for (n, start) in [day1, day2, day3].enumerated() {
      let seg = "2026-11-0\(n + 1)/12-00-00.mp4"
      for i in 0..<20 { db.insertFrame(segmentPath: seg, segmentStart: start, index: i, time: start + Double(i) * 2, context: nil) }
    }
    func fresh() -> [Date: TimeInterval] { PlaybackModel.dailyActivity(times: db.frameTimes(since: -.greatestFiniteMagnitude)) }
    XCTAssertEqual(PlaybackModel.dayActivity(db: db), fresh(), "step 1")
    db.collapseIdle(segmentPath: "2026-11-02/12-00-00.mp4", stretches: [(day2 + 4, day2 + 30)])
    XCTAssertEqual(PlaybackModel.dayActivity(db: db), fresh(), "step 2")
    db.deleteFrames(segmentPath: "2026-11-03/12-00-00.mp4", from: day3 - 1, to: day3 + 100)
    XCTAssertEqual(PlaybackModel.dayActivity(db: db), fresh(), "step 3")
    XCTAssertNil(PlaybackModel.dayActivity(db: db)[Date(timeIntervalSince1970: day3 - 3600)], "a day with nothing left")
    db.deleteSegments(pathPrefix: "2026-11-01")
    XCTAssertEqual(PlaybackModel.dayActivity(db: db), fresh(), "step 4")
  }

  /// Where the browser's window is when a frame's front window is a strip: the nearest full-size one, either side.
  func testNearestLargeWindow() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/12-00-00.mp4"
    let heights: [Double] = [0.9, 0.1, 0.1, 0.1, 0.1, 0.8, 0.1]
    for (i, h) in heights.enumerated() {
      var ctx = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "w", url: "https://example.com")
      ctx.windowFrame = CGRect(x: Double(i) / 10, y: 0, width: 0.5, height: h)
      db.insertFrame(segmentPath: seg, segmentStart: 100, index: i, time: 100 + Double(i) * 2, context: ctx)
    }
    XCTAssertEqual(db.nearestLargeWindow(segmentPath: seg, frameIndex: 1)?.minX, 0)
    XCTAssertEqual(db.nearestLargeWindow(segmentPath: seg, frameIndex: 4)?.minX, 0.5)
    XCTAssertEqual(db.nearestLargeWindow(segmentPath: seg, frameIndex: 6)?.minX, 0.5)
    XCTAssertEqual(db.nearestLargeWindow(segmentPath: seg, frameIndex: 5)?.height, 0.8)
    XCTAssertNil(db.nearestLargeWindow(segmentPath: "2026-11-05/13-00-00.mp4", frameIndex: 0))
  }

  /// A spilled screenshot only fills in the frame it was taken for, even if that frame's ID is reused.
  func testPendingCheckMatchesCaptureTime() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-05/13-00-00.mp4", segmentStart: 500, index: 0, time: 500.25, context: nil))
    XCTAssertTrue(db.isPending(frameID: id, time: 500.25))
    XCTAssertFalse(db.isPending(frameID: id, time: 400.0), "same ID, different frame")
  }

  /// An edit interrupted after the video was swapped is finished at launch; one interrupted before is rolled back.
  func testInterruptedRewritesAreRecovered() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let a = try await writeSegment(in: folder, db: db, start: base, count: 6)
    let b = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(100), count: 4)
    let relA = RecordingEditor.relativePath(a, in: folder), relB = RecordingEditor.relativePath(b, in: folder)
    let journal = RecordingEditor.journalFolder(folder)
    try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)

    // A: video already swapped (no replacement file left), index not updated yet.
    let doneSwap = RecordingEditor.Rewrite(segment: relA, replacement: relA + ".rewrite.mp4",
                                           change: .deleteFrames(from: base.timeIntervalSince1970 + 4, to: base.timeIntervalSince1970 + 6))
    try JSONEncoder().encode(doneSwap).write(to: journal.appendingPathComponent("a.json"))
    // B: crashed before the swap: the new video is still next to the original.
    let tmpB = b.deletingPathExtension().appendingPathExtension("rewrite.mp4")
    try FileManager.default.copyItem(at: b, to: tmpB)
    let notSwapped = RecordingEditor.Rewrite(segment: relB, replacement: RecordingEditor.relativePath(tmpB, in: folder),
                                             change: .removeSegment)
    try JSONEncoder().encode(notSwapped).write(to: journal.appendingPathComponent("b.json"))

    RecordingEditor.recoverInterruptedRewrites(folder: folder, db: db)
    XCTAssertEqual(db.frameTimes(segmentPath: relA).count, 4, "A's index catches up with its video")
    XCTAssertEqual(db.frameTimes(segmentPath: relB).count, 4, "B is untouched")
    XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: tmpB.path))
    XCTAssertTrue((try FileManager.default.contentsOfDirectory(atPath: journal.path)).isEmpty)
  }

  /// A result whose text is inside a region bookmarked during that stretch carries the bookmark's
  /// time; a result for text outside it doesn't.
  func testSearchHitsKnowAboutBookmarkedRegions() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let seg = "2026-11-05/14-00-00.mp4"
    for i in 0..<5 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 100, index: i, time: 100 + Double(i) * 2, context: nil))
      db.setText(frameID: id, boxes: [.init(text: "Quarterly revenue table", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03)),
                                      .init(text: "Sidebar navigation", rect: CGRect(x: 0.7, y: 0.1, width: 0.2, height: 0.03))])
    }
    let bm = try XCTUnwrap(db.addBookmark(segmentPath: seg, time: 104, region: CGRect(x: 0.05, y: 0.05, width: 0.4, height: 0.1), kind: .bookmark))
    db.setBookmarkText(id: bm, text: "Quarterly revenue table")
    XCTAssertEqual(db.search("revenue").first?.bookmarkTime, 104)
    XCTAssertNil(db.search("sidebar").first?.bookmarkTime)

    // Later, the same text shows up again unbookmarked: the bookmarked (older) match still comes first.
    for i in 0..<3 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-05/16-00-00.mp4", segmentStart: 9000, index: i,
                                            time: 9000 + Double(i) * 2, context: nil))
      db.setText(frameID: id, boxes: [.init(text: "Quarterly revenue table", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))])
    }
    let hits = db.search("revenue")
    XCTAssertEqual(hits.count, 2)
    XCTAssertEqual(hits.first?.bookmarkTime, 104)
    XCTAssertEqual(hits.last?.time, 9004)
  }

  /// The preview leads with the line that best matches (whole words, all of them, in order) and
  /// continues a wrapped headline, but not into a ticker that happens to line up under it.
  func testPreviewPrefersBestLineAndWholeHeadline() {
    let boxes: [TextDatabase.TextBox] = [
      .init(text: "I have a lot of confidence in Mark Zuckerberg.", rect: CGRect(x: 0.404, y: 0.282, width: 0.157, height: 0.0113)),
      .init(text: "BILL ACKMAN ON", rect: CGRect(x: 0.388, y: 0.314, width: 0.07, height: 0.0112)),
      .init(text: "OPPORTUNITIES IN THE MARKET", rect: CGRect(x: 0.388, y: 0.325, width: 0.128, height: 0.0139)),
      .init(text: "21k @ 8.93 -0.124 | 1 Bmps 14k@ 8.93 -0.124", rect: CGRect(x: 0.385, y: 0.341, width: 0.222, height: 0.0139)),
      .init(text: "Zipline Raises $1.5 Billion at $21.5 Billion", rect: CGRect(x: 0.05, y: 0.6, width: 0.3, height: 0.012)),
    ]
    let p = TextDatabase.preview(lines: ["Zipline Raises $1.5 Billion at $21.5 Billion", "BILL ACKMAN ON"],
                                 terms: ["bill", "ackman"], onScreen: boxes)
    XCTAssertEqual(p, "BILL ACKMAN ON OPPORTUNITIES IN THE MARKET")
    // A long line starts just before its match.
    let long = String(repeating: "lorem ipsum ", count: 20) + "the error was here"
    XCTAssertTrue(TextDatabase.window(long, around: ["error"]).hasPrefix("…"))
    XCTAssertTrue(TextDatabase.window(long, around: ["error"]).contains("error was here"))
    XCTAssertEqual(TextDatabase.window("short error line", around: ["error"]), "short error line")
  }

  /// Writes a segment and records its frames' capture times in `db`, as live capture does.
  private func writeSegment(in folder: URL, db: TextDatabase, start: Date, count: Int, step: TimeInterval = 2,
                            contexts: [AppContext]? = nil) async throws -> URL {
    let url = SegmentFormat.newSegmentURL(in: folder, at: start)
    let w = try XCTUnwrap(SegmentWriter(url: url, width: 640, height: 360))
    for i in 0..<count {
      var ok = false
      for _ in 0..<100 where !ok {
        ok = w.append(screen(["Frame number \(i)"], shade: CGFloat(i) / CGFloat(count)))
        if !ok { try await Task.sleep(nanoseconds: 5_000_000) }
      }
      XCTAssertTrue(ok)
    }
    w.finish()
    let path = RecordingEditor.relativePath(url, in: folder)
    if let contexts {
      for i in 0..<count {
        XCTAssertNotNil(db.insertFrame(segmentPath: path, segmentStart: start.timeIntervalSince1970, index: i,
                                       time: start.timeIntervalSince1970 + Double(i) * step, context: contexts[i]))
      }
      return url
    }
    db.addSegment(path: path, start: start.timeIntervalSince1970,
                  times: (0..<count).map { start.timeIntervalSince1970 + Double($0) * step })
    return url
  }

  /// "Exclude & Delete": every frame with an app or a website in front goes (not ones where it's in a
  /// window behind another app), in one rewrite per video however many separate stretches it loses.
  func testEveryFrameOfAnAppOrSiteIsRemoved() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let t0 = base.timeIntervalSince1970
    let notes = AppContext(app: "Notes", bundleID: "com.apple.Notes", window: "Ideas", url: nil)
    let bank = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Accounts", url: "https://www.chase.com/accounts")
    let news = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "News", url: "https://news.example.com/")
    let signal = AppContext(app: "Signal", bundleID: "org.signal.desktop", window: "Chat", url: nil)
    var behind = notes
    behind.windows = [.init(app: "Notes", title: "Ideas"), .init(app: "Signal", title: "Chat")]
    // Signal in front: frames 1 and 7 (in frame 4 it's behind Notes, which stays). The bank: frames 2 and 8.
    let a = try await writeSegment(in: folder, db: db, start: base, count: 10,
                                   contexts: [notes, signal, bank, news, behind, notes, news, signal, bank, notes])
    let b = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(100), count: 3,
                                   contexts: [signal, signal, signal])
    db.addCaptions([Caption(start: t0 + 2, end: t0 + 2.5, text: "said over Signal"),
                    Caption(start: t0 + 10, end: t0 + 10.5, text: "said over Notes")])

    let app = try XCTUnwrap(ExclusionTarget(signal))
    XCTAssertEqual(app, .app(bundleID: "org.signal.desktop", name: "Signal"))
    XCTAssertEqual(ExclusionTarget(bank), .site("chase.com"))
    XCTAssertNil(ExclusionTarget(AppContext()))
    let times = db.frameTimes(showing: app)
    XCTAssertEqual(times, [2, 14, 100, 102, 104].map { t0 + $0 })
    XCTAssertEqual(RecordingEditor.stretches(of: Set(times), among: (0..<10).map { t0 + Double($0) * 2 } + [100, 102, 104].map { t0 + $0 }),
                   [t0 + 2...t0 + 2, t0 + 14...t0 + 14, t0 + 100...t0 + 104])

    var steps: [Double] = []
    let r = try RecordingEditor.deleteFrames(at: Set(times), folder: folder, db: db) { steps.append($0) }
    XCTAssertEqual(r.result.framesDeleted, 5)
    XCTAssertEqual(r.result.segmentsTrimmed, 1)
    XCTAssertEqual(r.result.segmentsDeleted, 1)
    XCTAssertEqual(steps, [0.5, 1])
    XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))
    var segs = RecordingsLibrary.loadSegments(in: folder, db: db)
    XCTAssertEqual(segs.map(\.url.lastPathComponent), [a.lastPathComponent])
    XCTAssertEqual(segs[0].frameTimes, [0, 4, 6, 8, 10, 12, 16, 18].map { t0 + $0 })
    XCTAssertTrue(db.frameTimes(showing: app).isEmpty)
    XCTAssertEqual(db.captions(from: t0, to: t0 + 200).map(\.text), ["said over Notes"])
    // The rewritten video still decodes through its last frame.
    let decoder = await FrameDecoder()
    let lastFrame = await decoder.image(segment: segs[0], index: 7)
    XCTAssertNotNil(lastFrame)

    // The website: subdomains too, and only pages on it.
    let site = ExclusionTarget.site("chase.com")
    XCTAssertEqual(db.frameTimes(showing: site), [4, 16].map { t0 + $0 })
    XCTAssertEqual(db.recordings(showing: site).map(\.frames), [8])  // (A, as it is now: 8 frames)
    _ = try RecordingEditor.deleteFrames(at: Set(db.frameTimes(showing: site)), folder: folder, db: db)
    segs = RecordingsLibrary.loadSegments(in: folder, db: db)
    XCTAssertEqual(segs[0].frameTimes, [0, 6, 8, 10, 12, 18].map { t0 + $0 })
    // Nothing to remove: nothing is touched.
    XCTAssertEqual(try RecordingEditor.deleteFrames(at: [], folder: folder, db: db).result.framesDeleted, 0)

    // Words on screen: the frames a search for them finds (every word at once), whatever was in front.
    let c = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(500), count: 4, contexts: [notes, news, notes, news])
    let ids = Array(db.pendingFrames(limit: 100).map(\.id).sorted().suffix(4))  // (the four just added)
    let box = { (t: String, y: Double) in TextDatabase.TextBox(text: t, rect: CGRect(x: 0.1, y: y, width: 0.4, height: 0.03)) }
    for (id, lines) in zip(ids.sorted(), [["quarterly budget"], ["budget", "secret plan"], ["nothing here"], ["the secret", "a budget"]]) {
      db.setText(frameID: id, boxes: lines.enumerated().map { box($0.element, 0.1 + 0.1 * Double($0.offset)) })
    }
    XCTAssertFalse(ExclusionTarget.text("budget").excludes)
    XCTAssertEqual(db.frameTimes(showing: .text("budget")), [500, 502, 506].map { t0 + $0 })
    XCTAssertEqual(db.frameTimes(showing: .text("secret budget")), [502, 506].map { t0 + $0 })
    XCTAssertTrue(db.frameTimes(showing: .text("zzz")).isEmpty)
    // Coarse would delete the whole recording they're in: its four frames.
    let whole = db.recordings(showing: .text("secret budget"))
    XCTAssertEqual(whole.map(\.frames), [4])
    XCTAssertEqual(whole.first?.path, RecordingEditor.relativePath(c, in: folder))
    XCTAssertTrue(db.recordings(showing: .text("zzz")).isEmpty)
    _ = try RecordingEditor.deleteFrames(at: Set(db.frameTimes(showing: .text("secret budget"))), folder: folder, db: db)
    let left = try XCTUnwrap(RecordingsLibrary.loadSegments(in: folder, db: db).first { $0.url.lastPathComponent == c.lastPathComponent })
    XCTAssertEqual(left.frameTimes, [500, 504].map { t0 + $0 })
    XCTAssertTrue(db.search("secret").isEmpty)
    XCTAssertEqual(db.search("budget").count, 1)

    // Everything else a search finds them in: a window's title, what was said, a transcript's title.
    let review = AppContext(app: "Keynote", bundleID: "com.apple.Keynote", window: "Pricing review", url: nil)
    _ = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(800), count: 2, contexts: [review, notes])
    db.addCaptions([Caption(start: t0 + 900, end: t0 + 902, text: "the pricing is final"),
                    Caption(start: t0 + 950, end: t0 + 951, text: "something else")])
    // (A transcript at another time, named for it: it goes by its title, not by when.)
    db.replaceMeetings(refined: (t0 + 1100)...(t0 + 1300), with: [Meeting(start: t0 + 1100, end: t0 + 1110, title: "Pricing call"),
                                                                Meeting(start: t0 + 1200, end: t0 + 1210, title: "Standup")], task: nil)
    XCTAssertEqual(db.frameTimes(showing: .text("pricing")), [t0 + 800])
    XCTAssertEqual(db.saidSpans(matching: "pricing"), [(t0 + 900)...(t0 + 902)])
    _ = try RecordingEditor.deleteFrames(at: Set(db.frameTimes(showing: .text("pricing"))), said: db.saidSpans(matching: "pricing"),
                                         folder: folder, db: db)
    XCTAssertEqual(db.deleteMeetings(matching: "pricing"), 1)
    XCTAssertTrue(db.frameTimes(showing: .text("pricing")).isEmpty)
    XCTAssertEqual(db.captions(from: t0 + 800, to: t0 + 1000).map(\.text), ["something else"])
    XCTAssertEqual(db.meetings(from: t0, to: t0 + 2000).map(\.title), ["Standup"])
  }

  func testDeleteRangeTrimsAndRemovesSegments() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let a = try await writeSegment(in: folder, db: db, start: base, count: 10)
    let b = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(100), count: 5)
    XCTAssertEqual(db.stats().frames, 15)
    // Brightness of every original frame of A, decoded before editing.
    let before = await FrameDecoder()
    let segA = try XCTUnwrap(RecordingsLibrary.loadSegments(in: folder, db: db).first { $0.url.lastPathComponent == a.lastPathComponent })
    var original: [CGFloat] = []
    for i in 0..<10 {
      let im = await before.image(segment: segA, index: i)
      original.append(gray(try XCTUnwrap(im)))
    }

    // Frames 3,4,5 of A (t+6...t+10) and all of B.
    let r1 = try RecordingEditor.deleteRange(base.addingTimeInterval(6)...base.addingTimeInterval(10), folder: folder, db: db)
    XCTAssertEqual(r1.framesDeleted, 3)
    XCTAssertEqual(r1.segmentsTrimmed, 1)
    let r2 = try RecordingEditor.deleteRange(base.addingTimeInterval(90)...base.addingTimeInterval(200), folder: folder, db: db)
    XCTAssertEqual(r2.segmentsDeleted, 1)
    XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))

    let segs = RecordingsLibrary.loadSegments(in: folder, db: db)
    XCTAssertEqual(segs.count, 1)
    XCTAssertEqual(segs[0].url.lastPathComponent, a.lastPathComponent)
    XCTAssertEqual(segs[0].frameTimes, [0, 2, 4, 12, 14, 16, 18].map { base.timeIntervalSince1970 + $0 })
    XCTAssertEqual(db.stats().frames, 7)

    // The rewritten video has exactly the kept frames, in order: frame 3 is old frame 6.
    let decoder = await FrameDecoder()
    for (newIndex, oldIndex) in [(0, 0), (2, 2), (3, 6), (6, 9)] {
      let decoded = await decoder.image(segment: segs[0], index: newIndex)
      let img = try XCTUnwrap(decoded)
      XCTAssertEqual(gray(img), original[oldIndex], accuracy: 0.02, "new frame \(newIndex)")
    }
  }

  /// Stopped after the first of the two videos it re-encodes: that one's done, the second left as it was.
  func testStoppedDeleteKeepsWhatItDid() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let a = try await writeSegment(in: folder, db: db, start: base, count: 10)
    let b = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(30), count: 10)
    let bBefore = try Data(contentsOf: b)
    let stop = StopFlag()
    // Frames 5...9 of A and 0...4 of B.
    let r = try RecordingEditor.deleteRange(base.addingTimeInterval(10)...base.addingTimeInterval(38), folder: folder, db: db, stop: stop) { _ in stop.set() }
    XCTAssertTrue(r.stopped)
    XCTAssertEqual(r.segmentsTrimmed, 1)
    XCTAssertEqual(r.framesDeleted, 5)
    XCTAssertEqual(r.doneUntil, base.timeIntervalSince1970 + 30)
    XCTAssertEqual(db.stats().frames, 15)
    XCTAssertEqual(db.frameTimes(segmentPath: RecordingEditor.relativePath(a, in: folder)).count, 5)
    XCTAssertEqual(try Data(contentsOf: b), bBefore)
    let files = try FileManager.default.contentsOfDirectory(atPath: a.deletingLastPathComponent().path)
    XCTAssertEqual(files.filter { $0.hasSuffix(".rewrite.mp4") }, [])

    // Again, not stopped: the rest goes.
    let done = try RecordingEditor.deleteRange(base.addingTimeInterval(10)...base.addingTimeInterval(38), folder: folder, db: db)
    XCTAssertEqual(done.segmentsTrimmed, 1)
    XCTAssertEqual(done.framesDeleted, 5)
    XCTAssertEqual(db.stats().frames, 10)
  }

  /// Coarse: the videos with a frame in the range go whole, nothing re-encoded; what was said goes only in the range.
  func testCoarseDeleteRemovesWholeVideos() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let a = try await writeSegment(in: folder, db: db, start: base, count: 10)
    let b = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(30), count: 10)
    let c = try await writeSegment(in: folder, db: db, start: base.addingTimeInterval(100), count: 10)
    // Said during A before the range, during B after it, and during C.
    let t0 = base.timeIntervalSince1970
    db.addCaptions([Caption(start: t0 + 2, end: t0 + 3, text: "early in A"), Caption(start: t0 + 45, end: t0 + 46, text: "late in B"),
                    Caption(start: t0 + 105, end: t0 + 106, text: "during C")])
    let r = try RecordingEditor.deleteRange(base.addingTimeInterval(10)...base.addingTimeInterval(38), folder: folder, db: db, coarse: true)
    XCTAssertEqual(r.wholeSpans, [base.timeIntervalSince1970...(base.timeIntervalSince1970 + 18),
                                  (base.timeIntervalSince1970 + 30)...(base.timeIntervalSince1970 + 48)])
    // What was said goes with the whole recordings, not only the range.
    XCTAssertEqual(db.captions(from: 0, to: .greatestFiniteMagnitude).map(\.text), ["during C"])
    XCTAssertEqual(r.segmentsDeleted, 2)
    XCTAssertEqual(r.segmentsTrimmed, 0)
    XCTAssertEqual(r.framesDeleted, 20)
    XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: c.path))
    XCTAssertEqual(db.stats().frames, 10)
  }

  /// Stopped partway through re-encoding a video: the new file is thrown away and the video left as it was.
  func testStopDuringReencodeLeavesTheVideo() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let a = try await writeSegment(in: folder, db: db, start: base, count: 10)
    let before = try Data(contentsOf: a)
    let stop = StopFlag()
    stop.set()
    let tmp = folder.appendingPathComponent("stopped.mp4")
    XCTAssertThrowsError(try RecordingEditor.reencode(source: a, keep: [0, 1, 2], to: tmp, stop: stop))
    XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path))
    XCTAssertEqual(try Data(contentsOf: a), before)
    let r = try RecordingEditor.deleteRange(base.addingTimeInterval(4)...base.addingTimeInterval(8), folder: folder, db: db, stop: stop)
    XCTAssertTrue(r.stopped)
    XCTAssertEqual(r.framesDeleted, 0)
    XCTAssertEqual(db.stats().frames, 10)
    XCTAssertEqual(try Data(contentsOf: a), before)
  }

  /// Brightness of a background pixel (bottom-left corner area, away from text).
  private func gray(_ img: CGImage) -> CGFloat {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -20, y: -20, width: CGFloat(img.width), height: CGFloat(img.height)))
    return CGFloat(px[1]) / 255
  }

  @MainActor
  func testSearchSelectionSurvivesRefreshedResults() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    // Three separate sessions (far apart in time) mentioning "budget".
    for k in 0..<3 {
      let start = base.addingTimeInterval(Double(k) * 1000)
      let url = try await writeSegment(in: folder, db: db, start: start, count: 3)
      let rel = RecordingEditor.relativePath(url, in: folder)
      for i in 0..<3 {
        let id = try XCTUnwrap(db.insertFrame(segmentPath: rel, segmentStart: start.timeIntervalSince1970, index: i,
                                              time: start.timeIntervalSince1970 + Double(i) * 2, context: nil))
        db.setText(frameID: id, boxes: [.init(text: "Budget review \(k)", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))])
      }
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    model.query = "budget"
    for _ in 0..<100 where model.hits.count < 3 { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertEqual(model.hits.count, 3)
    XCTAssertEqual(Set(model.hits.map(\.id)).count, 3)

    model.selectHit(1)
    let selectedID = model.hits[1].id
    // Results refresh (e.g. typing a trailing space) after the selection was made.
    model.query = "budget "
    try await Task.sleep(nanoseconds: 600_000_000)
    XCTAssertEqual(model.selectedHit.map { model.hits[$0].id }, selectedID)
  }

}

@MainActor
final class BookmarkSelectionTests: XCTestCase {
  func testClickCommandShiftArrowsAndDelete() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-bm-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let seg = "2026-11-04/14-00-00.mp4"
    for i in 0..<5 {
      _ = db.insertFrame(segmentPath: seg, segmentStart: 4000, index: i, time: 4000 + Double(i), context: nil)
      db.addBookmark(segmentPath: seg, time: 4000 + Double(i), region: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), kind: .bookmark)
    }
    let m = BookmarksModel(db: db, folder: folder)
    m.reload()
    for _ in 0..<50 where m.bookmarks.count < 5 { try await Task.sleep(nanoseconds: 10_000_000) }
    let b = m.bookmarks  // newest first
    XCTAssertEqual(b.count, 5)

    m.click(b[1], modifiers: [])
    XCTAssertEqual(m.selection, [b[1].id])
    m.click(b[3], modifiers: .shift)                   // range 1...3
    XCTAssertEqual(m.selection, Set(b[1...3].map(\.id)))
    m.click(b[2], modifiers: .command)                 // toggle one off
    XCTAssertEqual(m.selection, [b[1].id, b[3].id])
    m.move(1)                                          // single selection after the last selected
    XCTAssertEqual(m.selection, [b[4].id])
    m.move(1)                                          // clamps at the end
    XCTAssertEqual(m.selection, [b[4].id])
    m.selectAll()
    XCTAssertEqual(m.selection.count, 5)

    // Filtering (Playback's search bar in bookmarks mode) matches the bookmark's text and app.
    db.setBookmarkText(id: b[1].id, text: "Invoice total 4,210")
    m.reload()
    for _ in 0..<50 where m.allBookmarks.first(where: { $0.id == b[1].id })?.text == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    m.filter = "invoice"
    XCTAssertEqual(m.bookmarks.map(\.id), [b[1].id])
    m.filter = "nothing like this"
    XCTAssertTrue(m.bookmarks.isEmpty)
    m.filter = ""
    XCTAssertEqual(m.bookmarks.count, 5)

    m.selection = [b[0].id, b[2].id]
    m.deleteSelected()
    XCTAssertEqual(m.bookmarks.map(\.id), [b[1].id, b[3].id, b[4].id])
    // The index is updated in the background.
    for _ in 0..<100 where db.bookmarks().count != 3 { try await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertEqual(db.bookmarks().count, 3)
    XCTAssertTrue(m.selection.isEmpty)
  }
}

final class SkylineLayoutTests: XCTestCase {
  func testPacksWithoutOverlapOrShrinking() {
    let layout = SkylineLayout(spacing: 10)
    let sizes = [CGSize(width: 500, height: 300), CGSize(width: 200, height: 80), CGSize(width: 200, height: 80),
                 CGSize(width: 300, height: 120), CGSize(width: 1400, height: 200), CGSize(width: 150, height: 60)]
    let (frames, height) = layout.place(sizes: sizes, width: 1000)

    // Kept at full size, except the one wider than the container (narrowed, same shape).
    for (f, s) in zip(frames, sizes) where s.width <= 1000 { XCTAssertEqual(f.size, s) }
    XCTAssertEqual(frames[4].width, 1000)
    XCTAssertEqual(frames[4].height, 200 * 1000 / 1400, accuracy: 0.01)

    // Nothing overlaps and everything stays inside the width.
    for i in frames.indices {
      XCTAssertLessThanOrEqual(frames[i].maxX, 1000.5)
      for j in frames.indices where j > i { XCTAssertFalse(frames[i].intersects(frames[j]), "\(i) overlaps \(j)") }
    }
    // The small items sit beside the tall first one (filling the gap), not below it.
    XCTAssertEqual(frames[1].minY, 0)
    XCTAssertEqual(frames[2].minY, 0)
    XCTAssertLessThan(frames[3].minY, frames[0].maxY)
    // Roughly ordered: the full-width one comes after the first row.
    XCTAssertGreaterThanOrEqual(frames[4].minY, frames[0].maxY)
    XCTAssertEqual(height, frames.map(\.maxY).max()!)
  }
}

final class IdleCompactionTests: XCTestCase {
  private func sig(_ v: UInt8, count: Int = 400, poke: Int? = nil) -> IdleCompactor.Signature {
    var b = [UInt8](repeating: v, count: count)
    if let poke { b[poke] = v &+ 80 }  // one block changed, like the cursor moving
    return IdleCompactor.Signature(blocks: b)
  }

  func testFindsLongUnchangedStretchesOnly() {
    // 0-4 changing, 5-74 the same (with the "cursor" moving), 75-79 changing; 2 s apart.
    var sigs: [IdleCompactor.Signature] = (0..<5).map { sig(UInt8($0 * 40)) }
    sigs += (0..<70).map { sig(200, poke: $0 % 3 == 0 ? $0 % 400 : nil) }
    sigs += (0..<5).map { sig(UInt8(10 + $0 * 30)) }
    let times = (0..<80).map { Double($0) * 2 }
    XCTAssertEqual(IdleCompactor.staticRuns(sigs, times: times), [5...74])

    // Under two minutes: not compacted.
    XCTAssertEqual(IdleCompactor.staticRuns(Array(sigs[0..<50]), times: Array(times[0..<50])), [])
    // A capture gap (computer asleep) splits the stretch.
    var gapped = times
    for i in 10..<80 { gapped[i] += 600 }
    XCTAssertEqual(IdleCompactor.staticRuns(sigs, times: gapped), [10...74])  // 5...9 alone is too short
  }

  func testCompactsARealSegment() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-idle-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let url = SegmentFormat.newSegmentURL(in: folder, at: start)
    let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
    func frame(_ shade: CGFloat) -> CGImage {
      let ctx = CGContext(data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
      ctx.setFillColor(CGColor(red: shade, green: 0.4, blue: 1 - shade, alpha: 1))
      ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
      return ctx.makeImage()!
    }
    for i in 0..<100 {
      // Changing frames alternate between clearly different colors; the middle stays put.
      let shade: CGFloat = (10..<80).contains(i) ? 0.5 : (i % 2 == 0 ? 0.0 : 1.0)
      var ok = false
      for _ in 0..<100 where !ok {
        ok = w.append(frame(shade))
        if !ok { try await Task.sleep(nanoseconds: 5_000_000) }
      }
    }
    w.finish()
    let rel = RecordingEditor.relativePath(url, in: folder)
    let t = (0..<100).map { start.timeIntervalSince1970 + Double($0) * 2 }
    for i in 0..<100 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: rel, segmentStart: t[0], index: i, time: t[i], context: nil))
      let line = (10..<80).contains(i) ? "Static document text" : "Changing frame \(i)"
      db.setText(frameID: id, boxes: [.init(text: line, rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    }
    db.addBookmark(segmentPath: rel, time: t[40], region: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), kind: .bookmark)
    XCTAssertEqual(db.nextSegmentToCompact(), rel)

    let removed = try IdleCompactor.compact(segmentPath: rel, folder: folder, db: db)
    XCTAssertEqual(removed, 68)                                   // frames 11...78
    let seg = try XCTUnwrap(RecordingsLibrary.loadSegments(in: folder, db: db).first)
    XCTAssertEqual(seg.frameTimes.count, 32)
    XCTAssertEqual(seg.frameTimes[10], t[10])
    XCTAssertEqual(seg.frameTimes[11], t[79])
    XCTAssertEqual(db.stats().frames, 32)
    XCTAssertEqual(db.idlePeriods(from: 0, to: .greatestFiniteMagnitude), [t[10]...t[79]])
    // The unchanged text still covers the whole stretch; the bookmark moved to its first frame.
    let hit = try XCTUnwrap(db.search("static document").first)
    XCTAssertEqual(hit.start, t[10])
    XCTAssertEqual(hit.time, t[79])
    XCTAssertEqual(db.bookmarks().first?.time, t[10])
    XCTAssertEqual(db.boxes(segmentPath: rel, frameIndex: 11).map(\.text), ["Static document text"])
    XCTAssertNil(db.nextSegmentToCompact())         // done; not checked again
    // The rewritten video still decodes at its last frame.
    let last = await FrameDecoder().image(segment: seg, index: 31)
    XCTAssertNotNil(last)
  }

  /// A search for several words that fill the screen together (a table, a log) stays small: each word's
  /// lines are one stretch of time, not a pair with every line of every other word.
  func testManyWordsOnManyLinesStaySmall() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-words-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    for frame in 0..<3 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: frame, time: 1000 + Double(frame) * 2,
                                            context: AppContext(app: "Terminal", bundleID: "com.apple.Terminal", window: "log", url: nil)))
      db.setText(frameID: id, boxes: (0..<150).map {
        .init(text: "alpha beta gamma delta epsilon zeta row \($0)", rect: CGRect(x: 0.1, y: Double($0) / 160, width: 0.5, height: 0.005))
      })
    }
    let began = Date()
    let found = db.searchAll("alpha beta gamma delta epsilon zeta row")  // (150⁷ pairs, before)
    XCTAssertLessThan(Date().timeIntervalSince(began), 2)
    XCTAssertEqual(found.hits.count, 1)
    XCTAssertTrue(found.hits.first?.snippet.contains("[alpha] [beta]") ?? false, found.hits.first?.snippet ?? "")
    XCTAssertTrue(db.searchAll("alpha beta omega").hits.isEmpty)
  }

  /// A long query is answered from its rarest word: the others are only checked where that one was on
  /// screen, with the same answers as looking every word up; repeated words count once; a search that's
  /// no longer wanted stops.
  func testALongQueryStartsFromItsRarestWord() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-rare-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    func frame(_ index: Int, _ lines: [String]) throws {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: index, time: 1000 + Double(index) * 600,
                                            context: AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Page \(index)", url: nil)))
      db.setText(frameID: id, boxes: lines.enumerated().map {
        .init(text: $0.element, rect: CGRect(x: 0.1, y: 0.1 + Double($0.offset) * 0.05, width: 0.5, height: 0.04))
      })
    }
    try frame(0, ["To be, or not to be, that is the question:", "Whether 'tis nobler in the mind to suffer"])
    try frame(1, ["The nobler course", "a question for the café", "said \u{201C}quoted\u{201D} then\u{2014}dashed, and non\u{00A0}breaking"])
    for i in 2..<40 { try frame(i, ["to be or not, that is the thing in mind \(i)"]) }
    let line = "to be or not to be that is the question whether tis nobler in the mind"
    let limit = TextDatabase.narrowLimit
    defer { TextDatabase.narrowLimit = limit }
    for narrow in [limit, -1] {  // (-1: every word looked up across the history, as before)
      TextDatabase.narrowLimit = narrow
      XCTAssertEqual(db.searchAll(line).hits.map(\.window), ["Page 0"], "\(narrow)")
      XCTAssertEqual(db.searchAll("nobler the question").hits.map(\.window), ["Page 1", "Page 0"], "\(narrow)")
      XCTAssertEqual(db.searchAll("nobler cafe quest").hits.map(\.window), ["Page 1"], "accents and word starts, \(narrow)")
      for word in ["quoted", "dashed", "breaking"] {
        XCTAssertEqual(db.searchAll("nobler \(word)").hits.map(\.window), ["Page 1"], "after punctuation that isn't ASCII, \(narrow)")
      }
      XCTAssertTrue(db.searchAll("nobler suffering").hits.isEmpty, "\(narrow)")
      XCTAssertTrue(db.searchAll("nobler thing").hits.isEmpty, "never on screen together, \(narrow)")
      XCTAssertEqual(db.searchAll("to be to be to be mind").hits.count, 39, "\(narrow)")
    }
    XCTAssertTrue(db.searchAll(line, cancelled: { true }).hits.isEmpty)
    XCTAssertEqual(TextDatabase.wordStarts(in: "Whether 'tis NOBLER, in-the mind2", of: ["tis", "nob", "the", "ind", "mind2", "her"].map { Array($0.utf8) }),
                   [true, true, true, false, true, false])
  }

  /// A search first reports what the most recent recordings turn up (quick, however long the history),
  /// then returns the whole answer; with no older history there's nothing to report early.
  func testASearchReportsRecentResultsEarly() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-early-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    // (A first look at the newest recordings is how the tables answer soon: the packs answer whole in that time.)
    let db = try XCTUnwrap(TextDatabase(folder: folder, mode: .shadow))
    let kept = TextDatabase.recentSegments
    defer { TextDatabase.recentSegments = kept }
    TextDatabase.recentSegments = 2
    func segment(_ n: Int) throws {
      let start = 1000 + Double(n) * 1000
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-06/seg-\(n).mp4", segmentStart: start, index: 0, time: start,
                                            context: AppContext(app: n == 0 ? "Marmalade" : "Safari", bundleID: "x", window: "Page \(n)", url: nil)))
      db.setText(frameID: id, boxes: [.init(text: "quince jam recipe \(n)", rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    }
    try segment(0)
    try segment(1)
    var early: [[String?]] = []
    // Two segments, both recent: one pass.
    XCTAssertEqual(db.searchAll("quince jam", early: { early.append($0.hits.map(\.window)) }).hits.count, 2)
    XCTAssertTrue(early.isEmpty)
    for n in 2..<5 { try segment(n) }
    let all = db.searchAll("quince jam", early: { early.append($0.hits.map(\.window)) })
    XCTAssertEqual(early, [["Page 4", "Page 3"]], "the two newest segments, first")
    XCTAssertEqual(all.hits.map(\.window), ["Page 4", "Page 3", "Page 2", "Page 1", "Page 0"])
    XCTAssertEqual(all.ranges.count, 5)
    // An app's name, only in the oldest segment: nothing early, found in the end.
    early = []
    XCTAssertEqual(db.searchAll("marmalade", early: { early.append($0.hits.map(\.window)) }).hits.map(\.window), ["Page 0"])
    XCTAssertEqual(early, [[]])
    // Without `early` (other callers), one pass over everything.
    XCTAssertEqual(db.searchAll("quince").hits.count, 5)
    // Given up before the whole answer: nothing more is reported.
    var reported = 0
    XCTAssertTrue(db.searchAll("quince", cancelled: { reported > 0 }, early: { _ in reported += 1 }).hits.isEmpty)
    XCTAssertEqual(reported, 1)
  }

  /// The yellow boxes: words that start with a query word (not ones that merely contain it); in a
  /// query of several words, a small one only as that very word, and where many of the query's words
  /// are close together (the phrase, or most of it: not every pair of its words).
  func testOnlyTellingWordsAreMarked() {
    func marked(_ lines: [String], _ query: String) -> [String] {
      let terms = TextDatabase.queryTerms(query), near = MatchWords.near(for: lines, terms: terms)
      return lines.flatMap { text in MatchWords.ranges(in: text, terms: terms, near: near).map { String(text[$0]) } }
    }
    // The start of a word, whole word marked; never the middle of one.
    XCTAssertEqual(marked(["Color for the order of Weber or Tambor"], "or"), ["order", "or"])
    XCTAssertEqual(marked(["Café NOBLER"], "cafe nob"), ["Café", "NOBLER"])
    XCTAssertEqual(marked(["to the top, together"], "to"), ["to", "top", "together"], "one word alone: every match")
    // "to be or not to be": where the phrase is (or most of it, in any order, a word or two between),
    // not the pairs of its words elsewhere, nor words that only start like them.
    let page = ["To be, or perhaps not to be, that is the question:", "he wants to be better and today notes to become", "whether or not it is to be"]
    XCTAssertEqual(marked(page, "to be or not to be"), ["To", "be", "or", "not", "to", "be", "or", "not", "to", "be"])
    // Only pairs anywhere: the pairs.
    XCTAssertEqual(marked(["he wants to be better", "notes or other things, today"], "to be or not to be"), ["to", "be"])
    // The small words never near each other: every one of them (something is always marked), but as words.
    XCTAssertEqual(marked(["the board of directors and the committee of members are", "there is a vote on Tokyo and this"], "is to the"), ["the", "the", "is"])
    // Longer words wherever they are; small ones where the query's words gather.
    let line = "to be or not to be that is the question"
    XCTAssertEqual(marked(["a question for the board", "that is the question to ask"], line), ["question", "that", "is", "the", "question", "to"])
    // A small word is only itself, even the last one typed; a longer one may be half typed.
    XCTAssertEqual(marked(["to be or nothing"], "to be or no"), ["to", "be", "or"])
    XCTAssertEqual(marked(["to be or nothing"], "to be or noth"), ["to", "be", "or", "nothing"])
    XCTAssertEqual(marked(["the API and the apiary"], "the api"), ["the", "API", "the", "apiary"], "a short word that isn't a small one")
    let boxes = [TextDatabase.TextBox(text: "is it so, to vote with all of them on the board", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.05))]
    XCTAssertEqual(PlaybackModel.matchRects(boxes, terms: TextDatabase.queryTerms("is the board")).count, 2, "\"the board\", and not the far-off \"is\"")
  }

  /// A query with small words ("to be or not to be") finds where they gather on a line, not every
  /// screen that has each of them somewhere; its results mark only those words.
  func testSmallWordsMustGather() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-small-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    func frame(_ index: Int, _ lines: [String]) throws {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: index, time: 1000 + Double(index) * 600,
                                            context: AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Page \(index)", url: nil)))
      db.setText(frameID: id, boxes: lines.enumerated().map {
        .init(text: $0.element, rect: CGRect(x: 0.1, y: 0.1 + Double($0.offset) * 0.05, width: 0.5, height: 0.04))
      })
    }
    try frame(0, ["Add a message to the queue", "checks x and y, but not width", "it will be shut", "this or that original"])  // scattered
    try frame(1, ["Close together wins, not before", "notes to become organized, or better"])                          // only starts of words
    try frame(2, ["Hamlet: To be, or not to be, that is the question"])
    try frame(3, ["whether it is to be or perhaps not, he said"])                                                     // most of it, close by
    try frame(4, ["The invoice", "Total due"])
    XCTAssertEqual(db.searchAll("to be or not to be").hits.map(\.window), ["Page 3", "Page 2"])
    XCTAssertEqual(db.searchAll("to be or not to be").hits.last?.snippet, "Hamlet: [To] [be], [or] [not] [to] [be], that is the question")
    XCTAssertEqual(db.searchAll("to be or not to be that is the question").hits.map(\.window), ["Page 2"])
    // One small word among others doesn't count; none, as before.
    XCTAssertEqual(db.searchAll("the invoice total").hits.map(\.window), ["Page 4"])
    XCTAssertEqual(db.searchAll("invoice total").hits.map(\.window), ["Page 4"])
    XCTAssertEqual(db.searchAll("to").hits.count, 5, "one word alone: wherever a word starts with it (\"Total\" too)")
    XCTAssertEqual(TextDatabase.mark("Close together wins, not before the original", terms: ["to", "be", "or", "not"]),
                   "Close together wins, [not] before the original")
    XCTAssertEqual(TextDatabase.ftsQuery("to be quest"), "\"to\" \"be\" \"quest\"*")
    XCTAssertEqual(TextDatabase.plan(["invoice", "total"]).gathered, nil)
    XCTAssertEqual(TextDatabase.plan(["the", "invoice"]).words, ["invoice"])
    XCTAssertEqual(TextDatabase.plan(["to", "be"]).gathered, "NEAR(\"to\" \"be\", 4)")
  }

  /// A page's address is found by any part of it, however it is typed: with "www." or another
  /// scheme the recorded one lacks, from the middle of a word, with a trailing slash.
  func testAddressesAreFoundByAnyPart() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-url-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let id = try XCTUnwrap(db.insertFrame(
      segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 0, time: 1000,
      context: AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Pull request",
                          url: "https://github.com/antimatter15/opticon/pull/42?tab=files#diff-9")))
    db.setText(frameID: id, boxes: [.init(text: "Files changed", rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    for q in ["github.com", "www.github.com", "http://github.com/", "hub.com", "matter15", "com/anti",
              "opticon/pull/42", "https://github.com/antimatter15/opticon/pull/42?tab=files#diff-9"] {
      let hits = db.searchAll(q).hits
      XCTAssertEqual(hits.count, 1, q)
      XCTAssertTrue(hits.first?.matchedContext ?? false, q)
      XCTAssertTrue(hits.first?.snippet.contains("antimatter15") ?? false, "\(q): the address is what's shown")
    }
    XCTAssertTrue(db.searchAll("gitlab.com/antimatter15").hits.isEmpty)
    XCTAssertTrue(db.searchAll("100%_off").hits.isEmpty, "% and _ are not wildcards")
    XCTAssertNil(TextDatabase.urlPart("two words"))
  }

  /// Searching for a site's address lists the times that site was open first, ahead of newer pages that
  /// only mention it or have it inside a longer address.
  func testASiteSearchFavorsThatSite() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-site-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    func page(_ index: Int, _ time: Double, _ url: String, text: String) throws {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: index, time: time,
                                            context: AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Page", url: url)))
      db.setText(frameID: id, boxes: [.init(text: text, rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    }
    try page(0, 1000, "https://www.ups.com/track?loc=en_US", text: "Track a package")
    try page(1, 2000, "https://startups.com/library", text: "Founders")              // "ups.com" inside a longer host
    try page(2, 3000, "https://mail.example.com/inbox", text: "Your parcel: ups.com")  // only mentions it

    let hits = db.searchAll("ups.com").hits
    XCTAssertEqual(hits.count, 3)
    XCTAssertEqual(hits.first?.url, "https://www.ups.com/track?loc=en_US", "the site itself comes first, though it's the oldest")
    XCTAssertEqual(hits.map(\.onSearchedSite), [true, false, false])
    XCTAssertEqual(hits.dropFirst().map(\.time), [3000, 2000], "the rest newest first")

    XCTAssertTrue(TextDatabase.isOnSite("https://tracking.ups.com/x", "ups.com"))
    XCTAssertTrue(TextDatabase.isOnSite("https://www.ups.com/track/now", "ups.com/track"))
    XCTAssertFalse(TextDatabase.isOnSite("https://www.ups.com/ship", "ups.com/track"))
    XCTAssertFalse(TextDatabase.isOnSite("https://groups.com/", "ups.com"))
    // (A plain word isn't an address: nothing is favored.)
    XCTAssertFalse(db.searchAll("package").hits.contains(where: \.onSearchedSite))
  }
}
