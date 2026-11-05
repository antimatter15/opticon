import CoreGraphics
import XCTest
@testable import Opticon

final class SegmentTests: XCTestCase {
  private func solidImage(_ w: Int, _ h: Int, gray: CGFloat) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    ctx.setFillColor(CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [gray, gray, gray, 1])!)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
  }

  private func tempFolder() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-test-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: u) }
    return u
  }

  func testWriteLoadAndDecodeRoundTrip() async throws {
    let folder = tempFolder()
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let url = SegmentFormat.newSegmentURL(in: folder, at: base)
    let writer = try XCTUnwrap(SegmentWriter(url: url, width: 640, height: 360))
    for i in 0..<25 {
      // Encoder may report not-ready briefly; retry a few times like a real capture would.
      var ok = false
      for _ in 0..<50 where !ok {
        ok = writer.append(solidImage(640, 360, gray: CGFloat(i) / 25))
        if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
      }
      XCTAssertTrue(ok, "frame \(i) not appended")
    }
    writer.finish()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: base.timeIntervalSince1970,
                  times: (0..<25).map { base.timeIntervalSince1970 + Double($0) * 2 })

    let segs = RecordingsLibrary.loadSegments(in: folder, db: db)
    // Capture times live only in the index: the day folder holds just the video.
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), [url.lastPathComponent])
    XCTAssertEqual(segs.count, 1)
    XCTAssertEqual(segs[0].frameTimes.count, 25)
    XCTAssertEqual(segs[0].start, base)
    XCTAssertEqual(segs[0].end, base.addingTimeInterval(48))

    let frames = RecordingsLibrary.frames(for: segs)
    XCTAssertEqual(frames.count, 25)

    let decoder = await FrameDecoder()
    for idx in [0, 9, 10, 24] {
      let img = await decoder.image(segment: segs[0], index: idx)
      let cg = try XCTUnwrap(img, "frame \(idx) did not decode")
      XCTAssertEqual(cg.width, 640)
      // Check the brightness tracks the index, i.e. we got the right frame back.
      let expected = CGFloat(idx) / 25
      let actual = centerGray(cg)
      XCTAssertEqual(actual, expected, accuracy: 0.06, "frame \(idx)")
    }
  }

  func testEmptySegmentIsDeleted() throws {
    let folder = tempFolder()
    let url = SegmentFormat.newSegmentURL(in: folder, at: Date())
    let writer = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
    writer.finish()
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    XCTAssertTrue(RecordingsLibrary.loadSegments(in: folder, db: TextDatabase(folder: folder)).isEmpty)
  }

  func testRetentionDeletesOldDays() throws {
    let folder = tempFolder()
    let fm = FileManager.default
    let old = Calendar.current.date(byAdding: .day, value: -10, to: Date())!
    let oldDir = folder.appendingPathComponent(SegmentFormat.dayFormatter.string(from: old))
    let todayDir = folder.appendingPathComponent(SegmentFormat.dayFormatter.string(from: Date()))
    try fm.createDirectory(at: oldDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: todayDir, withIntermediateDirectories: true)
    RecordingsLibrary.applyRetention(folder: folder, days: 7, active: nil)
    XCTAssertFalse(fm.fileExists(atPath: oldDir.path))
    XCTAssertTrue(fm.fileExists(atPath: todayDir.path))
  }

  @MainActor
  func testPlaybackSeekByTime() async throws {
    let folder = tempFolder()
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    for s in 0..<2 {
      let start = base.addingTimeInterval(Double(s) * 1000)
      let url = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
      for i in 0..<5 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(320, 200, gray: 0.5))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
      db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: start.timeIntervalSince1970,
                    times: (0..<5).map { start.timeIntervalSince1970 + Double($0) * 10 })
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    XCTAssertEqual(model.frames.count, 10)
    XCTAssertEqual(model.position, 9)  // opens at the newest frame
    model.seek(toTime: base.timeIntervalSince1970 + 1012)
    XCTAssertEqual(model.frames[model.position].segment, 1)
    XCTAssertEqual(model.frames[model.position].index, 1)
    model.scroll(delta: 40, precise: true)  // back in time
    XCTAssertLessThan(model.position, 6)
  }

  /// Clicking an empty part of today's timeline stays on today instead of jumping to yesterday's
  /// nearest frame; ⌘F brings back a collapsed search bar; an old delete error doesn't reappear.
  @MainActor
  func testTimelineSeekStaysOnTheShownDay() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
    for start in [yesterday.addingTimeInterval(23 * 3600), today.addingTimeInterval(9 * 3600)] {
      let url = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
      for _ in 0..<3 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(320, 200, gray: 0.5))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
      db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: start.timeIntervalSince1970,
                    times: (0..<3).map { start.timeIntervalSince1970 + Double($0) * 2 })
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    let day = today.timeIntervalSince1970...Calendar.current.date(byAdding: .day, value: 1, to: today)!.timeIntervalSince1970
    // 2 AM today: yesterday's 11 PM frame is nearer in time, but today's 9 AM frame is the one shown.
    model.seek(toTime: today.timeIntervalSince1970 + 2 * 3600, within: day)
    XCTAssertEqual(model.frames[model.position].segment, 1)
    XCTAssertEqual(model.frames[model.position].index, 0)

    // Delete estimate: the whole range is both files; one of today's 3 frames is a third of its file.
    let fm = FileManager.default
    let sizes = model.segments.map { Int64((try? fm.attributesOfItem(atPath: $0.url.path)[.size] as? Int) ?? 0) }
    XCTAssertEqual(model.bytesIn(Date.distantPast...Date.distantFuture), sizes.reduce(0, +), accuracy: 2)
    let firstToday = Date(timeIntervalSince1970: model.segments[1].frameTimes[0])
    XCTAssertEqual(model.bytesIn(firstToday...firstToday), sizes[1] / 3, accuracy: 2)

    // The calendar knows both days, and picking yesterday goes there.
    XCTAssertEqual(Set(model.dayActivity.keys), [yesterday, today])
    XCTAssertEqual(model.dayActivity[today] ?? 0, 6, accuracy: 0.001)  // 3 frames, 2 s apart (last counts 2 s)
    model.jump(toDay: yesterday)
    XCTAssertEqual(model.frames[model.position].segment, 0)
    model.jump(toDay: Calendar.current.date(byAdding: .day, value: -5, to: today)!)  // nothing recorded: stays
    XCTAssertEqual(model.frames[model.position].segment, 0)

    model.selection = CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.15)
    model.setChromeCollapsed(true)
    model.focusSearch()
    XCTAssertFalse(model.chromeCollapsed)

    model.deleting = true
    await model.delete(Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 1))  // no performDelete: no-op
    model.deleting = false
    model.deleting = true
    XCTAssertNil(model.deleteMessage)
  }

  /// A match low on the screen hides the timeline (the search bar stays put); clearing the search
  /// brings it back.
  @MainActor
  func testSearchMatchUnderTimelineHidesIt() {
    let model = PlaybackModel()
    let screen = CGSize(width: 1600, height: 1000)
    model.makeRoom(forMatches: [CGRect(x: 700, y: 300, width: 100, height: 20)], in: screen)
    XCTAssertFalse(model.timelineHidden)
    let low = [CGRect(x: 100, y: 900, width: 100, height: 20)]
    model.makeRoom(forMatches: low, in: screen)
    XCTAssertTrue(model.timelineHidden)
    // The nub brings it back, and it stays up for that match (a resize re-checks the same matches)…
    model.showTimelineAnyway()
    XCTAssertFalse(model.timelineHidden)
    model.makeRoom(forMatches: low, in: screen)
    XCTAssertFalse(model.timelineHidden)
    // …until a different match is behind it.
    model.makeRoom(forMatches: [CGRect(x: 400, y: 880, width: 100, height: 20)], in: screen)
    XCTAssertTrue(model.timelineHidden)
    model.query = "invoice"
    model.query = ""
    XCTAssertFalse(model.timelineHidden)
  }

  private func centerGray(_ img: CGImage) -> CGFloat {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -CGFloat(img.width / 2), y: -CGFloat(img.height / 2), width: CGFloat(img.width), height: CGFloat(img.height)))
    return CGFloat(px[1]) / 255
  }
}
