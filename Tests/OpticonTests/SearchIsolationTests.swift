import XCTest
@testable import Opticon

final class SearchIsolationTests: XCTestCase {
  func testInteractiveReadsDoNotWaitForSearch() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    _ = db.insertFrame(segmentPath: "a.mp4", segmentStart: 100, index: 0, time: 100, context: AppContext(app: "Example"))
    let entered = expectation(description: "search owns its queue")
    let done = expectation(description: "search finishes")
    let read = expectation(description: "context read finishes while search is blocked")
    let release = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      _ = db.searchAll("example", cancelled: {
        entered.fulfill()
        _ = release.wait(timeout: .now() + 3)
        return true
      })
      done.fulfill()
    }
    await fulfillment(of: [entered], timeout: 1)
    DispatchQueue.global().async {
      XCTAssertEqual(db.context(segmentPath: "a.mp4", frameIndex: 0)?.app, "Example")
      read.fulfill()
    }
    await fulfillment(of: [read], timeout: 0.5)
    release.signal()
    await fulfillment(of: [done], timeout: 1)
  }
}
