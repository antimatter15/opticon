import AVFoundation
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

  @MainActor
  func testHighResolutionBackAndForthReusesFrames() async throws {
    let folder = tempFolder()
    let url = folder.appendingPathComponent("high-resolution.mp4")
    let writer = try XCTUnwrap(SegmentWriter(url: url, width: 5120, height: 2880))
    for i in 0..<3 {
      let image = solidImage(5120, 2880, gray: CGFloat(i + 1) / 4)
      var appended = false
      for _ in 0..<100 where !appended {
        appended = writer.append(image)
        if !appended { try await Task.sleep(nanoseconds: 10_000_000) }
      }
      XCTAssertTrue(appended)
    }
    XCTAssertTrue(writer.finish())
    let decoder = FrameDecoder(keepsFrames: true)
    let firstImage = await decoder.image(url: url, index: 0)
    let secondImage = await decoder.image(url: url, index: 1)
    let first = try XCTUnwrap(firstImage), second = try XCTUnwrap(secondImage)
    let start = Date()
    for _ in 0..<5 {
      let a = await decoder.image(url: url, index: 0)
      let b = await decoder.image(url: url, index: 1)
      XCTAssertTrue(a === first, "recent 5K frames should survive a neighboring decode")
      XCTAssertTrue(b === second)
    }
    print("5K back-and-forth ten requests ms", Date().timeIntervalSince(start) * 1000)
    decoder.forget(url)
    let fresh = await decoder.image(url: url, index: 0)
    XCTAssertFalse(fresh === first, "file replacement must invalidate frames")
    XCTAssertEqual(fresh?.width, 5120, "copy/export retains full resolution")
  }

  /// A window of recordings is the recordings with a frame in its range, whole, as a fresh read has them; one whose
  /// file is gone is left out; frame numbers are the index's after frames are removed.
  func testWindowIsTheWholeRecordingsAroundIt() throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let t0: TimeInterval = 1_800_000_000
    func file(_ name: String) -> String {
      FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data([0]))
      return name
    }
    let a = file("a.mp4"), b = file("b.mp4"), c = file("c.mp4")
    for i in 0..<5 { _ = db.insertFrame(segmentPath: a, segmentStart: t0, index: i, time: t0 + Double(i) * 2, context: nil) }
    for i in 0..<4 { _ = db.insertFrame(segmentPath: b, segmentStart: t0 + 100, index: i, time: t0 + 100 + Double(i) * 2, context: nil) }
    for i in 0..<3 { _ = db.insertFrame(segmentPath: c, segmentStart: t0 + 10_000, index: i, time: t0 + 10_000 + Double(i) * 2, context: nil) }
    _ = db.insertFrame(segmentPath: "gone.mp4", segmentStart: t0 + 101, index: 0, time: t0 + 101, context: nil)

    // A range touching a's last frame and b's first: both, whole; not c (outside), not the one whose file is gone.
    let w = RecordingsLibrary.window(in: folder, db: db, from: t0 + 8, to: t0 + 100)
    XCTAssertEqual(w.segments.map(\.url.lastPathComponent), ["a.mp4", "b.mp4"])
    XCTAssertEqual(w.frames.count, 9)
    XCTAssertEqual(w.frames.map(\.time), w.frames.map(\.time).sorted())
    XCTAssertEqual(w.sizes, [1, 1])
    let fresh = RecordingsLibrary.loadSegments(in: folder, db: db).filter { ["a.mp4", "b.mp4"].contains($0.url.lastPathComponent) }
    XCTAssertEqual(w.segments.map(\.frameTimes), fresh.map(\.frameTimes))

    // a's first two frames removed (its video is cut too, so the rest are numbered again): the window's numbers are
    // the index's.
    db.deleteFrames(segmentPath: a, from: t0, to: t0 + 2)
    let after = RecordingsLibrary.window(in: folder, db: db, from: t0, to: t0 + 10)
    XCTAssertEqual(after.frames.map(\.time), [t0 + 4, t0 + 6, t0 + 8])
    XCTAssertEqual(after.frames.map(\.index), [0, 1, 2])
    XCTAssertEqual(RecordingsLibrary.window(in: folder, db: db, from: t0 + 20_000, to: t0 + 30_000).frames.count, 0)
  }

  func testDailyActivitySplitsAtMidnight() {
    let cal = Calendar.current
    let midnight = cal.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).timeIntervalSince1970
    // Three frames before midnight, two after, 4 s apart; then a long gap (capped) and a last frame.
    let times = [-10.0, -6, -2, 2, 6, 5000].map { midnight + $0 }
    let frames = times.enumerated().map { FrameRef(time: $1, segment: 0, index: $0) }
    var expected: [Date: TimeInterval] = [:]
    for (i, f) in frames.enumerated() {
      let gap = i + 1 < frames.count ? min(10, max(0, frames[i + 1].time - f.time)) : 2
      expected[cal.startOfDay(for: Date(timeIntervalSince1970: f.time)), default: 0] += gap
    }
    XCTAssertEqual(PlaybackModel.dailyActivity(frames), expected)
    XCTAssertEqual(expected.count, 2)
    XCTAssertEqual(MemoryLayout<FrameRef>.size, 16)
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
    RecordingsLibrary.applyRetention(folder: folder, days: 7)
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
    // Swiping back while Playback is still opening counts from the newest frame once the recordings
    // are listed; it doesn't go "past the first frame" into the history before them.
    let eager = PlaybackModel()
    eager.database = db
    eager.scroll(delta: 14, precise: true)
    eager.scroll(delta: 14, precise: true)  // 28 points: 7 frames back
    XCTAssertNil(eager.prologue)
    await eager.load(folder: folder)
    XCTAssertNil(eager.prologue)
    XCTAssertEqual(eager.position, 2)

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

  /// Playback holds only the recordings around where it is: ten days of one short recording each, it opens on the
  /// newest days only; going far off moves its window; stepping back a frame at a time crosses the window's edges
  /// without skipping or repeating a frame, to the very first (then into the history); the calendar, the ends, the
  /// delete card and a clip still see every day.
  @MainActor
  func testPlaybackHoldsOnlyTheDaysAroundIt() async throws {
    // (By days alone: the window's floor of frames, for fast scrolling, would hold all of these few.)
    PlaybackModel.scrollAhead = 0
    defer { PlaybackModel.scrollAhead = 2000 }
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let first = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).addingTimeInterval(10 * 3600)
    var all: [TimeInterval] = []
    for d in 0..<10 {
      let start = first.addingTimeInterval(Double(d) * 86_400)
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
      let times = (0..<3).map { start.timeIntervalSince1970 + Double($0) * 2 }
      all += times
      db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: start.timeIntervalSince1970, times: times)
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    func settle() async throws { try await Task.sleep(nanoseconds: 60_000_000) }

    // Opens on the newest frame, holding only the last few days; the ends are all of it.
    XCTAssertEqual(model.currentTime?.timeIntervalSince1970, all.last)
    XCTAssertLessThan(model.frames.count, 30)
    XCTAssertEqual(model.libraryFirst, all.first)
    XCTAssertEqual(model.libraryLast, all.last)
    XCTAssertEqual(model.withinRecordings(0), all.first)

    // Far off: the window moves there, and the frame asked for is shown.
    model.seek(toTime: all[4])
    try await settle()
    XCTAssertEqual(model.currentTime?.timeIntervalSince1970, all[4])
    XCTAssertFalse(model.windowCovers(all.last! + 1) && model.windowCovers(all.first! - 1))

    // A day outside the window, from the calendar.
    for _ in 0..<200 where model.dayActivity.count < 10 { try await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertEqual(model.dayActivity.count, 10)
    model.jump(toDay: Date(timeIntervalSince1970: all[27]))
    try await settle()
    XCTAssertEqual(Calendar.current.startOfDay(for: model.currentTime!), Calendar.current.startOfDay(for: Date(timeIntervalSince1970: all[27])))

    // From the newest, back a frame at a time to the very first: every frame, in order.
    model.seek(toTime: all.last!)
    try await settle()
    var seen = [model.currentTime!.timeIntervalSince1970]
    for _ in 0..<40 {
      model.step(-1)
      try await settle()
      let t = model.currentTime!.timeIntervalSince1970
      if t != seen.last { seen.append(t) }
    }
    XCTAssertEqual(seen, all.reversed())
    // Back past the first frame of all: into the history before the recordings.
    model.scroll(delta: 10, precise: false)
    XCTAssertNotNil(model.prologue)
    model.setPrologue(CosmicPrologue.end + 1)
    try await settle()
    XCTAssertEqual(model.currentTime?.timeIntervalSince1970, all.first)

    // The delete card and a clip, over every day (most of them outside the window).
    let everything = Date(timeIntervalSince1970: all.first! - 1)...Date(timeIntervalSince1970: all.last! + 1)
    await model.estimate(everything)
    XCTAssertEqual(model.deleteFigures(everything)?.frames, 30)
    let sizes = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.fileSizeKey])) ?? [] }
      .reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    XCTAssertEqual(Double(model.deleteFigures(everything)?.bytes ?? 0), Double(sizes), accuracy: 2)
    model.clipRange = all.first!...all.last!
    for _ in 0..<100 where model.clipFrameCount != 30 { try await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertEqual(model.clipFrameCount, 30)
  }

  /// Days and days with nothing recorded (a holiday, or between this Mac's recordings and an imported library's):
  /// stepping a frame at a time crosses them both ways, as the window always reaches the recording beyond its end.
  @MainActor
  func testSteppingCrossesLongGaps() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let first = Date(timeIntervalSince1970: 1_800_000_000)
    var all: [TimeInterval] = []
    for days in [0.0, 10, 40] {
      let start = first.addingTimeInterval(days * 86_400)
      let url = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
      for _ in 0..<2 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(320, 200, gray: 0.5))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
      let times = (0..<2).map { start.timeIntervalSince1970 + Double($0) * 2 }
      all += times
      db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: start.timeIntervalSince1970, times: times)
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    var seen = [model.currentTime!.timeIntervalSince1970]
    for _ in 0..<12 {
      model.step(-1)
      try await Task.sleep(nanoseconds: 60_000_000)
      if let t = model.currentTime?.timeIntervalSince1970, t != seen.last { seen.append(t) }
    }
    XCTAssertEqual(seen, all.reversed())
    for _ in 0..<12 {
      model.step(1)
      try await Task.sleep(nanoseconds: 60_000_000)
      if let t = model.currentTime?.timeIntervalSince1970, t != seen.last { seen.append(t) }
    }
    XCTAssertEqual(Array(seen.suffix(5)), Array(all.dropFirst()))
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

    // The calendar knows both days (worked out in the background, after opening), and picking yesterday goes there.
    for _ in 0..<200 where model.dayActivity.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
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

  /// Return picks the first result when none is picked, and then does nothing.
  @MainActor
  func testReturnPicksFirstResultOnlyOnce() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    for k in 0..<2 {
      let start = base.addingTimeInterval(Double(k) * 1000)
      let url = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
      for _ in 0..<2 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(320, 200, gray: 0.5))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
      let rel = RecordingEditor.relativePath(url, in: folder)
      for i in 0..<2 {
        let id = try XCTUnwrap(db.insertFrame(segmentPath: rel, segmentStart: start.timeIntervalSince1970, index: i,
                                              time: start.timeIntervalSince1970 + Double(i) * 2, context: nil))
        db.setText(frameID: id, boxes: [.init(text: "Budget review \(k)", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.03))])
      }
    }
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    model.query = "budget"
    for _ in 0..<100 where model.hits.count < 2 { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertNil(model.selectedHit)
    model.submitSearch()
    XCTAssertEqual(model.selectedHit, 0)
    model.submitSearch()
    XCTAssertEqual(model.selectedHit, 0, "Return again doesn't move on")
    model.nextHit()
    XCTAssertEqual(model.selectedHit, 1, "↑ still does")
    model.nextHit(backwards: true)
    XCTAssertEqual(model.selectedHit, 0, "↓ comes back")
    model.nextHit(backwards: true)
    XCTAssertNil(model.selectedHit, "↓ from the first result un-highlights it")
    model.nextHit()
    XCTAssertEqual(model.selectedHit, 0, "↑ from nothing highlights the first")
    // Return on a highlighted result puts the list away, keeping the query.
    model.submitSearchOrAsk()
    XCTAssertTrue(model.resultsDismissed)
    XCTAssertEqual(model.query, "budget")
    model.query = "budget r"
    XCTAssertFalse(model.resultsDismissed, "typing brings the results back")
  }

  /// A clip across two segments has exactly the frames in the range, in order; cropping gives the
  /// region's size.
  func testClipExportSpansSegmentsAndCrops() async throws {
    let folder = tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    for seg in 0..<2 {
      let start = base.addingTimeInterval(Double(seg) * 100)
      let url = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: url, width: 640, height: 360))
      for i in 0..<10 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(640, 360, gray: CGFloat(seg * 10 + i) / 20))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
      db.addSegment(path: RecordingEditor.relativePath(url, in: folder), start: start.timeIntervalSince1970,
                    times: (0..<10).map { start.timeIntervalSince1970 + Double($0) * 2 })
    }
    let segs = RecordingsLibrary.loadSegments(in: folder, db: db)
    let frames = RecordingsLibrary.frames(for: segs)
    // Frames 5–9 of the first segment and 0–2 of the second.
    let range = (base.timeIntervalSince1970 + 9)...(base.timeIntervalSince1970 + 104.5)
    XCTAssertEqual(ClipExporter.frameCount(frames, in: range), 8)

    let out = folder.appendingPathComponent("clip.mp4")
    try await ClipExporter.export(segments: segs, frames: frames, range: range, crop: nil, to: out)
    let asset = AVURLAsset(url: out)
    let fps = Double(SegmentFormat.playbackFPS)
    let duration = try await asset.load(.duration).seconds
    XCTAssertEqual(duration, 8 / fps, accuracy: 0.5 / fps)
    let gen = AVAssetImageGenerator(asset: asset)
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = .zero
    for (k, expected) in [(0, 5), (4, 9), (5, 10), (7, 12)] {
      let img = try await gen.image(at: CMTime(value: CMTimeValue(k), timescale: SegmentFormat.playbackFPS)).image
      XCTAssertEqual(centerGray(img), CGFloat(expected) / 20, accuracy: 0.06, "clip frame \(k)")
    }

    let cropped = folder.appendingPathComponent("crop.mp4")
    try await ClipExporter.export(segments: segs, frames: frames, range: range,
                                  crop: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), to: cropped)
    let tracks = try await AVURLAsset(url: cropped).loadTracks(withMediaType: .video)
    let track = try XCTUnwrap(tracks.first)
    let size = try await track.load(.naturalSize)
    XCTAssertEqual(size, CGSize(width: 320, height: 180))
    XCTAssertTrue(ClipExporter.name(for: range).hasPrefix("Opticon "))
  }

  private func centerGray(_ img: CGImage) -> CGFloat {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -CGFloat(img.width / 2), y: -CGFloat(img.height / 2), width: CGFloat(img.width), height: CGFloat(img.height)))
    return CGFloat(px[1]) / 255
  }

  /// With two displays captured in turn, each keeps one video: going back and forth continues it
  /// instead of starting a new file every time (as a frame of another size used to).
  func testEachDisplayKeepsItsOwnSegment() throws {
    let folder = tempFolder()
    let sink = SegmentSink()
    let lock = NSLock()
    var written: [(url: URL, index: Int, display: String?)] = []
    sink.onFrame = { _, url, _, index, _, info in
      lock.withLock { written.append((url, index, info.display?.uuid)) }
    }
    let laptop = DisplayInfo(uuid: "A", cgID: 1, name: "Laptop"), monitor = DisplayInfo(uuid: "B", cgID: 2, name: "Monitor")
    let start = Date()
    for i in 0..<8 {
      let onLaptop = i % 2 == 0
      sink.append(solidImage(onLaptop ? 320 : 480, onLaptop ? 200 : 270, gray: CGFloat(i) / 8),
                  capturedAt: start.addingTimeInterval(Double(i) * 2), folder: folder, display: onLaptop ? laptop : monitor)
      // (The sink drops frames when more than a few are waiting; these are handed over one at a time.)
      _ = sink.activeSegmentURLs
    }
    XCTAssertEqual(sink.activeSegmentURLs.count, 2)
    sink.finishSync()
    XCTAssertEqual(sink.activeSegmentURLs.count, 0)
    let frames = lock.withLock { written }
    XCTAssertEqual(frames.count, 8)
    XCTAssertEqual(Set(frames.map(\.url)).count, 2)
    for uuid in ["A", "B"] {
      let own = frames.filter { $0.display == uuid }
      XCTAssertEqual(Set(own.map(\.url)).count, 1, uuid)
      XCTAssertEqual(own.map(\.index), [0, 1, 2, 3], uuid)
    }
    // A display not captured for a while has its video closed when another display's frame comes in.
    let later = SegmentSink()
    later.append(solidImage(320, 200, gray: 0.2), capturedAt: start, folder: folder, display: laptop)
    _ = later.activeSegmentURLs
    later.append(solidImage(480, 270, gray: 0.4), capturedAt: start.addingTimeInterval(SegmentSink.closeUnusedAfter + 5),
                 folder: folder, display: monitor)
    XCTAssertEqual(later.activeSegmentURLs.count, 1)
    later.finishSync()
  }
}
