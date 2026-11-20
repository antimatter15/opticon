import CoreGraphics
import XCTest
@testable import Opticon

/// The text Accessibility gave at capture is kept for a frame that isn't read in full then, merged in when it is
/// (from the video, by the backlog), and gone once it has been, or once the frame is.
final class KeptAXTextTests: XCTestCase {
  private let ax = [AXTextItem(text: "Zanzibar quokka itinerary", rect: CGRect(x: 0.1, y: 0.6, width: 0.4, height: 0.04))]
  private let ocr = [TextDatabase.TextBox(text: "Unrelated heading", rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.04))]

  /// An indexer with one recording of one blank frame on disk (what the backlog decodes).
  private func fixture() throws -> (TextIndexer, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-keptax-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let indexer = try XCTUnwrap(TextIndexer(folder: folder))
    let ctx = try XCTUnwrap(CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
    let image = try XCTUnwrap(ctx.makeImage())
    let writer = try XCTUnwrap(SegmentWriter(url: folder.appendingPathComponent("rec.mp4"), width: 640, height: 360))
    var appended = false
    for _ in 0..<100 where !appended { appended = writer.append(image); if !appended { Thread.sleep(forTimeInterval: 0.01) } }
    XCTAssertTrue(appended)
    XCTAssertTrue(writer.finish())
    return (indexer, folder)
  }

  private func capture(_ indexer: TextIndexer, _ folder: URL) throws {
    let ctx = try XCTUnwrap(CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
    indexer.frameCaptured(try XCTUnwrap(ctx.makeImage()), segment: folder.appendingPathComponent("rec.mp4"),
                          segmentStart: Date(timeIntervalSince1970: 5000), index: 0, time: Date(timeIntervalSince1970: 5000),
                          context: nil, axText: ax)
  }

  func testKeptUntilReadInFullThenMergedAndDropped() throws {
    let (indexer, folder) = try fixture()
    indexer.mode = { .waiting }   // on battery, left for when there's power
    try capture(indexer, folder)
    let db = indexer.db
    XCTAssertEqual(db.keptAXTextCount(), 1, "kept for the full read")
    let id = try XCTUnwrap(db.pendingFrames(limit: 5).first?.id)
    XCTAssertEqual(db.keptAXText(frameID: id), ax)
    XCTAssertTrue(db.search("zanzibar").isEmpty, "not read yet")

    indexer.mode = { .accurate }  // power: the backlog reads it from the video, which has only the pixels
    indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { [ocr] _, _ in ocr }
    XCTAssertNil(db.pendingFrame(id: id))
    XCTAssertFalse(db.search("zanzibar").isEmpty, "what Accessibility gave is in the full read")
    XCTAssertFalse(db.search("unrelated").isEmpty)
    XCTAssertEqual(db.keptAXTextCount(), 0, "dropped once read in full")
  }

  func testFastReadKeepsItAndTheRedoUsesIt() throws {
    let (indexer, folder) = try fixture()
    indexer.mode = { .fast }      // on battery, read the quick way now and again later
    try capture(indexer, folder)
    let db = indexer.db
    for _ in 0..<50 where db.stats().fast == 0 { Thread.sleep(forTimeInterval: 0.1) }
    XCTAssertEqual(db.stats().fast, 1)
    XCTAssertEqual(db.keptAXTextCount(), 1, "a quick read isn't the full one")
    XCTAssertTrue(db.requeueFastSegment(), "back on power: read again in full")
    let id = try XCTUnwrap(db.pendingFrames(limit: 5).first?.id)
    indexer.mode = { .accurate }
    indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { [ocr] _, _ in ocr }
    XCTAssertFalse(db.search("zanzibar").isEmpty, "the full read still has it")
    XCTAssertEqual(db.keptAXTextCount(), 0)
  }

  func testReadInFullAtCaptureKeepsNothing() throws {
    let (indexer, folder) = try fixture()
    indexer.mode = { .accurate }
    try capture(indexer, folder)
    let db = indexer.db
    for _ in 0..<50 where db.stats().pending > 0 { Thread.sleep(forTimeInterval: 0.1) }
    XCTAssertEqual(db.keptAXTextCount(), 0)
  }

  func testGoesWithTheFrame() throws {
    let (indexer, folder) = try fixture()
    indexer.mode = { .waiting }
    try capture(indexer, folder)
    XCTAssertEqual(indexer.db.keptAXTextCount(), 1)
    try RecordingEditor.apply(.init(segment: "rec.mp4", replacement: nil, change: .removeSegment), folder: folder, db: indexer.db)
    XCTAssertEqual(indexer.db.keptAXTextCount(), 0, "deleting the recording deletes what was kept for it")
  }

  func testNotKeptWhileReadingIsOff() throws {
    let (indexer, folder) = try fixture()
    indexer.mode = { .off }
    try capture(indexer, folder)
    XCTAssertEqual(indexer.db.keptAXTextCount(), 0)
  }
}
