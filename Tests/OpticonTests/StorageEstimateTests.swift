import XCTest
@testable import Opticon

final class StorageEstimateTests: XCTestCase {
  private let laptop = CGSize(width: 2880, height: 1864)

  /// Measured: every 2 s at Standard on a 2880×1864 MacBook, ~0.35 GB/day (video + index) over
  /// 12–16 h days. The estimate should be in that range, rounded up a little, not 2–4× off.
  func testStandardMatchesMeasuredUse() {
    let gb = estimatedGBPerDay(interval: 2, quality: .standard, screenPixels: laptop)
    XCTAssertGreaterThan(gb, 0.35)
    XCTAssertLessThan(gb, 0.6)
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
}
