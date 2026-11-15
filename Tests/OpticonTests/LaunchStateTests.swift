import XCTest
@testable import Opticon

final class PauseUntilSleepTests: XCTestCase {
  private let boot = Date(timeIntervalSince1970: 1_000_000)

  func testHoldsWithinOneBootWithoutSleep() {
    XCTAssertTrue(Settings.pauseUntilSleepHolds(since: boot.addingTimeInterval(60), bootTime: boot, wakeTime: nil))
    XCTAssertTrue(Settings.pauseUntilSleepHolds(since: boot.addingTimeInterval(60), bootTime: boot,
                                                wakeTime: boot.addingTimeInterval(30)))
  }

  func testEndsAfterARestartOrASleep() {
    // Chosen before the Mac started up (shut down overnight).
    XCTAssertFalse(Settings.pauseUntilSleepHolds(since: boot.addingTimeInterval(-3600), bootTime: boot, wakeTime: nil))
    // Chosen, then the Mac slept and woke while Opticon wasn't running.
    XCTAssertFalse(Settings.pauseUntilSleepHolds(since: boot.addingTimeInterval(60), bootTime: boot,
                                                 wakeTime: boot.addingTimeInterval(600)))
    // Saved by a version that didn't note when.
    XCTAssertFalse(Settings.pauseUntilSleepHolds(since: nil, bootTime: boot, wakeTime: nil))
  }

  func testTheKernelSaysWhenTheMacStarted() throws {
    let booted = try XCTUnwrap(SystemClock.bootTime)
    XCTAssertLessThan(booted, Date())
  }
}

final class StorageHistoryCalendarTests: XCTestCase {
  func testDayFoldersAreFoundUnderAnyCalendar() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("storage-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let day = folder.appendingPathComponent(SegmentFormat.dayFormatter.string(from: now))
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    try Data(count: 4096).write(to: day.appendingPathComponent("10-00-00.mp4"))
    XCTAssertTrue(day.lastPathComponent.hasPrefix(String(Calendar(identifier: .gregorian).component(.year, from: now))))
    for id in [Calendar.Identifier.gregorian, .buddhist, .japanese, .islamicUmmAlQura, .hebrew] {
      var cal = Calendar(identifier: id)
      cal.timeZone = .current
      let days = StorageDay.measure(folder: folder, now: now, calendar: cal)
      XCTAssertGreaterThan(days.last?.recordings ?? 0, 0, "\(id)")
    }
  }
}

final class TimelineNeighborTests: XCTestCase {
  /// Asleep overnight: the day's first recording is hours after the last one the day before, further
  /// than Playback's margin; it finds both by asking for the nearest frames either side.
  func testNearestFramesAcrossANightsGap() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("neighbors-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let evening: TimeInterval = 1_794_696_000, morning = evening + 12 * 3600
    db.addSegment(path: "a.mp4", start: evening, times: [evening, evening + 2])
    db.addSegment(path: "b.mp4", start: morning, times: [morning, morning + 2])
    let midnight = evening + 6 * 3600
    XCTAssertEqual(db.lastFrameTime(before: midnight), evening + 2)
    XCTAssertEqual(db.firstFrameTime(after: midnight), morning)
    XCTAssertNil(db.lastFrameTime(before: evening))
    XCTAssertNil(db.firstFrameTime(after: morning + 2))
  }
}
