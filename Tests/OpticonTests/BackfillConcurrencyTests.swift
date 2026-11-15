import CoreGraphics
import XCTest
@testable import Opticon

final class BackfillConcurrencyTests: XCTestCase {
  private func fixture() throws -> (TextIndexer, Int64, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-backfill-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let indexer = try XCTUnwrap(TextIndexer(folder: folder))
    let url = folder.appendingPathComponent("pending.mp4")
    let ctx = try XCTUnwrap(CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
    let image = try XCTUnwrap(ctx.makeImage())
    let writer = try XCTUnwrap(SegmentWriter(url: url, width: 640, height: 360))
    var appended = false
    for _ in 0..<100 where !appended { appended = writer.append(image); if !appended { Thread.sleep(forTimeInterval: 0.01) } }
    XCTAssertTrue(appended)
    XCTAssertTrue(writer.finish())
    let id = try XCTUnwrap(indexer.db.insertFrame(segmentPath: "pending.mp4", segmentStart: 1000, index: 0, time: 1000, context: nil))
    return (indexer, id, folder)
  }
  private let oldText = [TextDatabase.TextBox(text: "oldsecret", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.1))]

  func testDeletionCompletesWhileRecognitionWaitsAndDeletedTextCannotReturn() throws {
    let (indexer, id, folder) = try fixture()
    let entered = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { [oldText] in
      indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { _, _ in
        entered.signal()
        XCTAssertEqual(resume.wait(timeout: .now() + 5), .success)
        return oldText
      }
      finished.signal()
    }
    XCTAssertEqual(entered.wait(timeout: .now() + 5), .success)
    let deleted = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      do { try RecordingEditor.apply(.init(segment: "pending.mp4", replacement: nil, change: .removeSegment), folder: folder, db: indexer.db) }
      catch { XCTFail("Deletion failed: \(error)") }
      deleted.signal()
    }
    // OCR cannot finish until signalled; deletion must complete independently.
    XCTAssertEqual(deleted.wait(timeout: .now() + 1), .success)
    let fresh = try XCTUnwrap(indexer.db.insertFrame(segmentPath: "new.mp4", segmentStart: 1001, index: 0, time: 1001, context: nil))
    XCTAssertNotEqual(id, fresh)
    resume.signal()
    XCTAssertEqual(finished.wait(timeout: .now() + 5), .success)
    XCTAssertTrue(indexer.db.searchAll("oldsecret").hits.isEmpty)
    XCTAssertNotNil(indexer.db.pendingFrame(id: fresh))
  }

  func testUnrelatedRewriteDiscardsResultAndNextAttemptIndexesSuccessfully() throws {
    let (indexer, id, folder) = try fixture()
    let unrelated = folder.appendingPathComponent("unrelated.mp4")
    try Data([0]).write(to: unrelated)
    indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { [oldText] _, _ in
      try RecordingEditor.apply(.init(segment: "unrelated.mp4", replacement: nil, change: .removeSegment), folder: folder, db: indexer.db)
      return oldText
    }
    XCTAssertNotNil(indexer.db.pendingFrame(id: id))
    XCTAssertTrue(indexer.db.searchAll("oldsecret").hits.isEmpty)
    indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { [oldText] _, _ in oldText }
    XCTAssertNil(indexer.db.pendingFrame(id: id))
    XCTAssertEqual(indexer.db.boxes(segmentPath: "pending.mp4", frameIndex: 0), oldText)
  }

  func testOnDemandCompletionWinsOverLateBackfillSuccessOrFailure() throws {
    for fail in [false, true] {
      let (indexer, id, _) = try fixture()
      let wanted = [TextDatabase.TextBox(text: "newreading", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.1))]
      indexer.indexPendingFrame(id: id, decoder: BackfillFrameDecoder()) { [oldText] _, _ in
        XCTAssertTrue(indexer.db.setFullText(segmentPath: "pending.mp4", frameIndex: 0, boxes: wanted))
        if fail { throw NSError(domain: "fixture", code: 1) }
        return oldText
      }
      XCTAssertEqual(indexer.db.boxes(segmentPath: "pending.mp4", frameIndex: 0), wanted)
      XCTAssertNil(indexer.db.pendingFrame(id: id))
      indexer.db.retryFailed()
      XCTAssertNil(indexer.db.pendingFrame(id: id), "a late recognition error must not mark a completed frame failed")
    }
  }

  func testRenumberedFrameAndStopRejectLateResults() throws {
    let (indexer, id, _) = try fixture()
    let expected = try XCTUnwrap(indexer.db.pendingFrame(id: id))
    let next = try XCTUnwrap(indexer.db.insertFrame(segmentPath: "pending.mp4", segmentStart: 1000, index: 1, time: 1002, context: nil))
    let nextExpected = try XCTUnwrap(indexer.db.pendingFrame(id: next))
    indexer.db.deleteFrames(segmentPath: "pending.mp4", from: 1000, to: 1000)
    indexer.db.setText(frameID: next, boxes: oldText, ifPending: nextExpected)
    indexer.db.markFailed(frameID: next, ifPending: nextExpected)
    XCTAssertNotNil(indexer.db.pendingFrame(id: next), "old frame number must not be accepted")
    XCTAssertTrue(indexer.db.searchAll("oldsecret").hits.isEmpty)
    indexer.db.setText(frameID: next, boxes: oldText, ifPending: expected)
    XCTAssertNotNil(indexer.db.pendingFrame(id: next), "receipt must belong to the frame being written")
    indexer.indexPendingFrame(id: next, decoder: BackfillFrameDecoder()) { [oldText] _, _ in
      indexer.stop()
      return oldText
    }
    XCTAssertNotNil(indexer.db.pendingFrame(id: next))
    XCTAssertTrue(indexer.db.searchAll("oldsecret").hits.isEmpty)
  }
}
