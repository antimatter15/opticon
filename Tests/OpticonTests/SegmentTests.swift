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
        ok = writer.append(solidImage(640, 360, gray: CGFloat(i) / 25), capturedAt: base.addingTimeInterval(Double(i) * 2))
        if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
      }
      XCTAssertTrue(ok, "frame \(i) not appended")
    }
    writer.finish()

    let segs = RecordingsLibrary.loadSegments(in: folder)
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
    XCTAssertTrue(RecordingsLibrary.loadSegments(in: folder).isEmpty)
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
    for s in 0..<2 {
      let start = base.addingTimeInterval(Double(s) * 1000)
      let w = try XCTUnwrap(SegmentWriter(url: SegmentFormat.newSegmentURL(in: folder, at: start), width: 320, height: 200))
      for i in 0..<5 {
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(solidImage(320, 200, gray: 0.5), capturedAt: start.addingTimeInterval(Double(i) * 10))
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
    }
    let model = PlaybackModel()
    await model.load(folder: folder)
    XCTAssertEqual(model.frames.count, 10)
    XCTAssertEqual(model.position, 9)  // opens at the newest frame
    model.seek(toTime: base.timeIntervalSince1970 + 1012)
    XCTAssertEqual(model.frames[model.position].segment, 1)
    XCTAssertEqual(model.frames[model.position].index, 1)
    model.scroll(delta: 40, precise: true)  // back in time
    XCTAssertLessThan(model.position, 6)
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
