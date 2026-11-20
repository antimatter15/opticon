import XCTest
@testable import Opticon

/// Opt-in (OPTICON_COARSE_PROBE=1): on the real library, how long the delete card takes to find an app's, site's or
/// words' frames, and to count the whole recordings they're in (for Coarse).
final class CoarseCountProbe: XCTestCase {
  @MainActor func testCount() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_COARSE_PROBE"] == "1")
    let folder = Settings.shared.storageFolder
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    let model = PlaybackModel(); model.database = db
    for t: ExclusionTarget in [.app(bundleID: "com.google.Chrome", name: "Google Chrome"), .app(bundleID: "com.apple.MobileSMS", name: "Messages"), .site("github.com"), .text("budget")] {
      var start = Date()
      let times = await model.frameTimes(showing: t)
      let a = Date().timeIntervalSince(start) * 1000
      start = Date()
      let w = await model.wholeRecordings(showing: t)
      let b = Date().timeIntervalSince(start) * 1000
      print(String(format: "PROBE %@: %d frames in %.0f ms; whole: %d recordings, %d frames, %.1f GB in %.0f ms", "\(t)", times.count, a, w.recordings, w.frames, Double(w.bytes) / 1e9, b))
    }
  }
}
