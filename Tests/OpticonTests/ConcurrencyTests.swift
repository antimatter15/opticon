import XCTest
@testable import Opticon

final class ConcurrencyTests: XCTestCase {
  /// Scrubbing fires a highlight request per frame; only the newest should do Vision work.
  func testVisionWorkerRunsOnlyTheLatestOfABurst() async {
    let ran = OSAllocatedCounter()
    async let a = VisionWorker.shared.run(key: "t") { () -> Int in ran.add(); Thread.sleep(forTimeInterval: 0.2); return 1 }
    try? await Task.sleep(nanoseconds: 20_000_000)  // a is running now
    let b = Task { await VisionWorker.shared.run(key: "t") { () -> Int in ran.add(); return 2 } }
    try? await Task.sleep(nanoseconds: 20_000_000)  // b is queued behind a
    let c = Task { await VisionWorker.shared.run(key: "t") { () -> Int in ran.add(); return 3 } }
    let results = await [a, b.value, c.value]
    XCTAssertEqual(results[0], 1)    // already started: finishes
    XCTAssertNil(results[1])         // superseded by c before it started
    XCTAssertEqual(results[2], 3)
    XCTAssertEqual(ran.value, 2)
  }

  /// Something stuck (like a hung Apple Event) must not make the caller wait forever.
  func testTimeoutAbandonsStuckWork() async {
    let start = Date()
    let r = await ChromeQuery.withTimeout(0.3) { () -> Int in Thread.sleep(forTimeInterval: 5); return 1 }
    XCTAssertNil(r)
    XCTAssertLessThan(Date().timeIntervalSince(start), 2)
  }
}

final class OSAllocatedCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var n = 0
  func add() { lock.withLock { n += 1 } }
  var value: Int { lock.withLock { n } }
}

final class ClipboardPromiseTests: XCTestCase {
  /// Pasting right after Copy Text (before recognition finishes) must get the new text, not
  /// whatever was on the clipboard before.
  func testPasteBeforeTextIsReadyWaitsForIt() {
    let pb = NSPasteboard(name: .init("opticon-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    pb.clearContents()
    pb.setString("old clipboard contents", forType: .string)

    let start = Date()
    TextClipboardPromise.copy(to: pb) {
      Thread.sleep(forTimeInterval: 0.3)  // stands in for OCR
      return "Recognized text"
    }
    XCTAssertLessThan(Date().timeIntervalSince(start), 0.1, "copying must return immediately")
    XCTAssertEqual(pb.string(forType: .string), "Recognized text")
    XCTAssertEqual(pb.string(forType: .string), "Recognized text")  // and again
  }
}
