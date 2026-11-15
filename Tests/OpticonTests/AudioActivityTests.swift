import XCTest
@testable import Opticon

final class AudioActivityTests: XCTestCase {
  @MainActor
  func testSlowEnumerationLeavesMainActorResponsiveAndDoesNotQueueMoreWork() async {
    let started = expectation(description: "query started off the main thread")
    let release = DispatchSemaphore(value: 0)
    let reader = AudioActivityReader { _, _ in
      XCTAssertFalse(Thread.isMainThread)
      started.fulfill()
      _ = release.wait(timeout: .now() + 3)
      return AudioActivity.Snapshot(playing: [42])
    }
    let poll = Task { await reader.read(system: true, meeting: true) }
    await fulfillment(of: [started], timeout: 1)
    let blocked = await reader.read(system: true, meeting: true)
    XCTAssertNil(blocked, "a second poll must return without waiting for coreaudiod")
    release.signal()
    let result = await poll.value
    XCTAssertEqual(result?.playing, [42])
  }

  func testSlowEnumerationTimesOut() async {
    let reader = AudioActivityReader { _, _ in
      Thread.sleep(forTimeInterval: 0.2)
      return AudioActivity.Snapshot()
    }
    let result = await reader.read(system: true, meeting: false, timeout: 0.02)
    XCTAssertNil(result)
  }

  func testRealEnumerationCompletesOffMainThread() async {
    let result = await AudioActivityReader().read(system: true, meeting: true)
    XCTAssertNotNil(result)
  }
}
