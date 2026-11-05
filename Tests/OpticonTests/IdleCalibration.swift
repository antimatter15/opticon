import XCTest
@testable import Opticon

/// Calibration on real recordings: OPTICON_BENCH=1 swift test -c release --filter IdleCalibration
final class IdleCalibration: XCTestCase {
  func testCalibrate() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_BENCH"] == "1" else { throw XCTSkip("set OPTICON_BENCH=1") }
    let folder = URL(fileURLWithPath: NSHomeDirectory() + "/Movies/Opticon")
    let segs = RecordingsLibrary.loadSegments(in: folder, db: TextDatabase(folder: folder))
    var totalFrames = 0, removable = 0, totalTime = 0.0, idleTime = 0.0
    var hist = [Int](repeating: 0, count: 8)  // consecutive-frame changed fraction buckets
    let t0 = Date()
    for seg in segs {
      guard let sigs = IdleCompactor.signatures(of: seg.url) else { continue }
      totalFrames += sigs.count
      totalTime += seg.end.timeIntervalSince(seg.start)
      for i in 1..<max(1, sigs.count) {
        let f = IdleCompactor.changedFraction(sigs[i - 1], sigs[i], threshold: 10)
        let b = f == 0 ? 0 : f <= 0.001 ? 1 : f <= 0.003 ? 2 : f <= 0.01 ? 3 : f <= 0.03 ? 4 : f <= 0.1 ? 5 : f <= 0.3 ? 6 : 7
        hist[b] += 1
      }
      for r in IdleCompactor.staticRuns(sigs, times: seg.frameTimes) {
        removable += r.count - 2
        idleTime += seg.frameTimes[r.upperBound] - seg.frameTimes[r.lowerBound]
      }
    }
    print("CAL segments=\(segs.count) frames=\(totalFrames) decode+analyze \(Int(Date().timeIntervalSince(t0)))s")
    print("CAL consecutive changed-fraction: 0:\(hist[0]) ≤0.1%:\(hist[1]) ≤0.3%:\(hist[2]) ≤1%:\(hist[3]) ≤3%:\(hist[4]) ≤10%:\(hist[5]) ≤30%:\(hist[6]) >30%:\(hist[7])")
    print(String(format: "CAL removable frames %d (%.0f%%), inactive time %.1f h of %.1f h", removable,
                 100 * Double(removable) / Double(max(1, totalFrames)), idleTime / 3600, totalTime / 3600))
  }
}
