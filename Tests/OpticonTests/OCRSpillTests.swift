import XCTest
@testable import Opticon

final class OCRSpillTests: XCTestCase {
  private func folder() throws -> URL {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-spill-\(UUID())")
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: f) }
    return f
  }

  func testImageBudgetBlocksInsteadOfDroppingAndCancellationWakesProducer() {
    let budget = PendingImageBudget(limit: 100)
    XCTAssertTrue(budget.acquire(80))
    let entered = DispatchSemaphore(value: 0), acquired = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      entered.signal()
      XCTAssertTrue(budget.acquire(40))
      acquired.signal()
    }
    XCTAssertEqual(entered.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(acquired.wait(timeout: .now() + 0.05), .timedOut)
    XCTAssertEqual(budget.pendingBytes, 80)
    budget.release(80)
    XCTAssertEqual(acquired.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(budget.pendingBytes, 40)
    budget.release(40)
    XCTAssertTrue(budget.acquire(150), "one oversized frame is admitted alone")
    let cancelled = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      XCTAssertFalse(budget.acquire(1))
      cancelled.signal()
    }
    budget.cancel()
    XCTAssertEqual(cancelled.wait(timeout: .now() + 2), .success)
    budget.release(150)
    budget.resume()
    XCTAssertTrue(budget.acquire(100))
    budget.release(100)
    XCTAssertEqual(budget.pendingBytes, 0)
  }

  func testRecoveryScansOnceAndDrainsOldestFirstWithoutResorting() throws {
    let f = try folder()
    for i in (1...5000).reversed() { try Data().write(to: f.appendingPathComponent("\(i)-1000000.heic")) }
    try Data().write(to: f.appendingPathComponent("unfinished.tmp"))
    let files = OCRSpillFiles(folder: f)
    XCTAssertEqual(files.count, 5000)
    let start = Date()
    for i in 1...100 {
      let entry = try XCTUnwrap(files.take())
      XCTAssertEqual(entry.frame?.id, Int64(i))
      files.remove(entry)
    }
    print("draining 100 stale spills from 5000 after recovery scan ms", Date().timeIntervalSince(start) * 1000)
    XCTAssertEqual(files.count, 4900)
    XCTAssertEqual(files.scans, 1)
    let restarted = OCRSpillFiles(folder: f)
    XCTAssertEqual(restarted.count, 4900)
    XCTAssertEqual(restarted.take()?.frame?.id, 101)
  }

  func testOnlyPublishedFilesAreVisibleAndReloadDoesNotRepeatInFlightEntry() throws {
    let f = try folder(), files = OCRSpillFiles(folder: f)
    XCTAssertEqual(files.count, 0)
    let tmp = f.appendingPathComponent("encoding.tmp")
    try Data([1, 2, 3]).write(to: tmp)
    XCTAssertNil(files.take())
    try files.publish(tmp, as: "20-2000000.heic")
    let entry = try XCTUnwrap(files.take())
    XCTAssertEqual(entry.frame?.time, 2000)
    files.reload()
    XCTAssertNil(files.take(), "a recovery scan must not duplicate an in-flight file")
    let sidecar = f.appendingPathComponent(entry.sidecar)
    try Data().write(to: sidecar)
    files.remove(entry)
    XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar.path))
    XCTAssertEqual(files.count, 0)
    // New files are added to the inventory even after it was observed empty.
    try Data().write(to: tmp)
    try files.publish(tmp, as: "21-2000002.heic")
    XCTAssertEqual(files.count, 1)
    XCTAssertEqual(files.take()?.frame?.id, 21)
  }

  func testMissingStorageDoesNotSpinOnCachedSpills() throws {
    let f = try folder(), indexer = try XCTUnwrap(TextIndexer(folder: f))
    try FileManager.default.createDirectory(at: indexer.spillFolder, withIntermediateDirectories: true)
    try Data().write(to: indexer.spillFolder.appendingPathComponent("1-1000000.heic"))
    XCTAssertEqual(indexer.spilledCount, 1)
    try FileManager.default.removeItem(at: f)
    let lock = NSLock()
    var checks = 0
    // Stop a broken implementation too, so this regression test cannot hang the test runner.
    indexer.mode = { lock.withLock { checks += 1; return checks < 20 ? .accurate : .off } }
    indexer.runBackfillSoon()
    indexer.waitUntilStopped()
    XCTAssertLessThan(lock.withLock { checks }, 3)
    indexer.stop()
  }

  func testMalformedFilesAreRetiredAndMissingFolderCanBeCreatedLater() throws {
    let f = try folder().appendingPathComponent("pending"), files = OCRSpillFiles(folder: f)
    XCTAssertEqual(files.count, 0)
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
    let tmp = f.appendingPathComponent("encoding.tmp")
    try Data().write(to: tmp)
    try files.publish(tmp, as: "malformed.heic")
    let entry = try XCTUnwrap(files.take())
    XCTAssertNil(entry.frame)
    files.remove(entry)
    XCTAssertEqual(files.count, 0)
  }
}
