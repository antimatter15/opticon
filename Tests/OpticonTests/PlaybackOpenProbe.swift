import XCTest
@testable import Opticon

/// Opt-in (OPTICON_OPEN_PROBE=1): on the real library, how long after Playback starts opening its frame, the timeline's
/// stretches and its axis are there; twice (the first as after launch, the second as a later open).
final class PlaybackOpenProbe: XCTestCase {
  @MainActor func testOpen() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_OPEN_PROBE"] == "1")
    _ = NSApplication.shared
    let folder = Settings.shared.storageFolder
    for round in 1...2 {
      let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
      let model = PlaybackModel(); model.database = db
      let t = Date()
      var marks: [String: Double] = [:]
      let watch = Task { @MainActor in
        while !Task.isCancelled {
          let ms = Date().timeIntervalSince(t) * 1000
          if model.image != nil, marks["image"] == nil { marks["image"] = ms }
          if !model.dayRuns.isEmpty, marks["runs"] == nil { marks["runs"] = ms }
          if !model.activeTime.isEmpty, marks["axis"] == nil { marks["axis"] = ms }
          if !model.dayActivity.isEmpty, marks["activity"] == nil { marks["activity"] = ms }
          if !model.frames.isEmpty, marks["frames"] == nil { marks["frames"] = ms }
          try? await Task.sleep(nanoseconds: 1_000_000)
        }
      }
      await model.load(folder: folder)
      marks["load returned"] = Date().timeIntervalSince(t) * 1000
      for _ in 0..<3000 where marks["runs"] == nil || marks["image"] == nil || marks["activity"] == nil {
        try await Task.sleep(nanoseconds: 1_000_000)
      }
      watch.cancel()
      print("PROBE state", model.frames.count, model.position, model.currentTime as Any, model.dayRuns.count, model.activeTime.count)
      for (k, v) in marks.sorted(by: { $0.value < $1.value }) { print(String(format: "PROBE open %d %-14@ %7.1f ms", round, k as NSString, v)) }
    }
  }
}
