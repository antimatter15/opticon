import XCTest
@testable import Opticon

/// Another Opticon library comes in with its videos, each frame's time and what was in front, the text read on it
/// and its bookmarks; again, nothing comes twice; a library isn't imported into itself.
final class OpticonLibraryImportTests: XCTestCase {
  private func folder() throws -> URL {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-libimport-\(UUID())")
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: f) }
    return f
  }

  private func gray(_ v: CGFloat) -> CGImage {
    let ctx = CGContext(data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    ctx.setFillColor(gray: v, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
    return ctx.makeImage()!
  }

  func testImportsAnotherOpticonLibrary() async throws {
    let source = try folder(), target = try folder()
    let src = try XCTUnwrap(TextDatabase(folder: source))
    let start = Date(timeIntervalSince1970: 1_710_000_000)
    let url = SegmentFormat.newSegmentURL(in: source, at: start)
    let w = try XCTUnwrap(SegmentWriter(url: url, width: 320, height: 200))
    for i in 0..<3 {
      var ok = false
      for _ in 0..<50 where !ok {
        ok = w.append(gray(0.2 + 0.2 * CGFloat(i)))
        if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
      }
    }
    w.finish()
    let path = RecordingEditor.relativePath(url, in: source)
    for i in 0..<3 {
      let context = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Page \(i)", url: "https://example.com/\(i)")
      let id = try XCTUnwrap(src.insertFrame(segmentPath: path, segmentStart: start.timeIntervalSince1970, index: i,
                                             time: start.timeIntervalSince1970 + Double(i) * 2, context: context))
      src.setText(frameID: id, boxes: [.init(text: "hello frame \(i)", rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    }
    _ = src.addBookmark(segmentPath: path, time: start.timeIntervalSince1970 + 2, region: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3), kind: .text)

    let db = try XCTUnwrap(TextDatabase(folder: target))
    XCTAssertNotNil(ImportApp.opticon.find(in: source))
    let summary = try ImportApp.opticon.run(from: source, storage: target, database: db)
    XCTAssertEqual(summary.videos, 1)
    XCTAssertEqual(summary.frames, 3)
    XCTAssertEqual(summary.boxes, 3)
    XCTAssertEqual(summary.bookmarks, 1)
    let imported = try XCTUnwrap(db.nearestFrame(to: start.timeIntervalSince1970 + 2))
    XCTAssertEqual(imported.time, start.timeIntervalSince1970 + 2, accuracy: 0.001)
    XCTAssertEqual(db.boxes(segmentPath: imported.path, frameIndex: imported.index).map(\.text), ["hello frame 1"])
    XCTAssertEqual(db.context(segmentPath: imported.path, frameIndex: imported.index)?.url, "https://example.com/1")
    XCTAssertEqual(db.bookmarks().map(\.kind), [.text])
    XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent(imported.path).path))

    // Again: nothing more.
    let again = try ImportApp.opticon.run(from: source, storage: target, database: db)
    XCTAssertEqual(again.videos, 0)
    XCTAssertEqual(again.bookmarks, 0)
    XCTAssertEqual(db.bookmarks().count, 1)
    // Into itself: refused.
    XCTAssertThrowsError(try ImportApp.opticon.run(from: source, storage: source, database: src))
  }
}
