import XCTest
@testable import Opticon

/// Opt-in (OPTICON_NEAREST_PROBE=1): on the real library, how long the nearest frame to a few times takes.
final class NearestFrameProbe: XCTestCase {
  @MainActor func testNearest() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_NEAREST_PROBE"] == "1")
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: Settings.shared.storageFolder))
    let now = Date().timeIntervalSince1970
    for t in [now - 7200, now - 86400 * 30, now - 86400 * 300, now + 100] {
      for before in [false, true] {
        let s = Date()
        let f = db.nearestFrame(to: t, beforeOnly: before)
        print(String(format: "PROBE nearest %@ %@ %.1f ms", f.map { "\($0.path) #\($0.index) \(Int(t - $0.time))s" } ?? "none",
                     before ? "before" : "either", Date().timeIntervalSince(s) * 1000))
      }
    }
  }
}
