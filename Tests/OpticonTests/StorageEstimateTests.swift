import XCTest
@testable import Opticon

final class StorageEstimateTests: XCTestCase {
  private let laptop = CGSize(width: 2880, height: 1864)

  /// Measured: every 2 s at Standard on a 2880×1864 MacBook, ~0.35 GB/day (video + index) over
  /// 12–16 h days, so 0.18–0.23 GB for the 8 hours of use the estimate is for. It should be in that
  /// range, rounded up a little, not 2–4× off.
  func testStandardMatchesMeasuredUse() {
    let gb = estimatedGBPerDay(interval: 2, quality: .standard, screenPixels: laptop)
    XCTAssertGreaterThan(gb, 0.23)
    XCTAssertLessThan(gb, 0.4)
  }

  /// The quality's limit applies to a display's shorter side, so one turned upright keeps its detail.
  func testFrameSizeLimitsTheShorterSide() {
    func size(_ w: Int, _ h: Int, _ limit: Int?) -> [Int] {
      let s = ScreenRecorder.outputSize(pixelWidth: w, pixelHeight: h, maxShortSide: limit)
      return [s.width, s.height]
    }
    XCTAssertEqual(size(2880, 1864, 1080), [1668, 1080])   // as before for landscape
    XCTAssertEqual(size(3840, 2160, 1440), [2560, 1440])
    XCTAssertEqual(size(1440, 2560, 1080), [1080, 1920])   // upright: was 608×1080
    XCTAssertEqual(size(1920, 1080, 1440), [1920, 1080])   // never scaled up
    XCTAssertEqual(size(2881, 1865, nil), [2880, 1864])    // even dimensions
  }

  func testScalesWithQualityAndInterval() {
    let standard = estimatedGBPerDay(interval: 2, quality: .standard, screenPixels: laptop)
    let high = estimatedGBPerDay(interval: 2, quality: .high, screenPixels: laptop)
    let native = estimatedGBPerDay(interval: 2, quality: .native, screenPixels: laptop)
    XCTAssertLessThan(standard, high)
    XCTAssertLessThan(high, native)
    XCTAssertEqual(estimatedGBPerDay(interval: 4, quality: .standard, screenPixels: laptop), standard / 2, accuracy: 0.001)
    // A 1080p display isn't scaled up for High or Native.
    let small = CGSize(width: 1920, height: 1080)
    XCTAssertEqual(estimatedGBPerDay(interval: 2, quality: .native, screenPixels: small),
                   estimatedGBPerDay(interval: 2, quality: .standard, screenPixels: small), accuracy: 0.001)
  }

  /// Setup says whether the disk has room for what the retention setting keeps; for "forever", how long it lasts.
  func testFreeSpaceIsCheckedAgainstRetention() {
    let gb: Int64 = 1_000_000_000
    let enough = StorageFit.note(freeBytes: 200 * gb, gbPerDay: 0.9, retentionDays: 30)
    XCTAssertTrue(enough.enough)
    XCTAssertTrue(enough.text.contains("enough to keep 30 days"), enough.text)
    XCTAssertTrue(enough.text.contains("about 27 GB"), enough.text)

    let short = StorageFit.note(freeBytes: 12 * gb, gbPerDay: 0.9, retentionDays: 30)
    XCTAssertFalse(short.enough)
    XCTAssertTrue(short.text.contains("needs about 27 GB"), short.text)
    XCTAssertTrue(short.text.contains("fill up in about 13 days"), short.text)

    let forever = StorageFit.note(freeBytes: 200 * gb, gbPerDay: 0.9, retentionDays: 0)
    XCTAssertTrue(forever.enough)
    XCTAssertTrue(forever.text.contains("room for about 7 months"), forever.text)
    XCTAssertFalse(StorageFit.note(freeBytes: 12 * gb, gbPerDay: 0.9, retentionDays: 0).enough)

    // Nearly full, and the recordings are a good part of it: the menu offers to delete old ones.
    XCTAssertTrue(StorageFit.isRunningLow(freeBytes: gb / 2, recordingsBytes: 3 * gb))
    XCTAssertFalse(StorageFit.isRunningLow(freeBytes: gb / 2, recordingsBytes: gb))
    XCTAssertFalse(StorageFit.isRunningLow(freeBytes: 5 * gb, recordingsBytes: 30 * gb))

    // Recording stops under 1 GB free and starts again with a little more than that.
    XCTAssertTrue(StorageFit.isFull(freeBytes: gb - 1, wasFull: false))
    XCTAssertFalse(StorageFit.isFull(freeBytes: gb, wasFull: false))
    XCTAssertTrue(StorageFit.isFull(freeBytes: gb + gb / 10, wasFull: true))
    XCTAssertFalse(StorageFit.isFull(freeBytes: gb + gb / 4, wasFull: true))

    XCTAssertEqual(StorageFit.duration(days: 1), "1 day")
    XCTAssertEqual(StorageFit.duration(days: 45), "1 month")
    XCTAssertEqual(StorageFit.duration(days: 800), "2 years")
    XCTAssertNotNil(StorageFit.freeBytes(at: FileManager.default.temporaryDirectory.appendingPathComponent("not/made/yet")))
  }
}
