import Combine
import XCTest
@testable import Opticon
/// Scrolling back through the real library zoomed all the way out (OPTICON_SCROLL_PROBE=1; OPTICON_SCROLL_DELTA: points a
/// scroll event): how far it gets, and how long it's held up at the window's edges waiting for the next days.
final class PlaybackScrollProbe: XCTestCase {
  @MainActor func testScrollingBack() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_SCROLL_PROBE"] == "1" else { throw XCTSkip("") }
    _ = NSApplication.shared
    let folder = Settings.shared.storageFolder
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    let model = PlaybackModel(); model.database = db
    await model.load(folder: folder)
    try await Task.sleep(nanoseconds: 2_000_000_000)
    let delta = CGFloat(Double(ProcessInfo.processInfo.environment["OPTICON_SCROLL_DELTA"] ?? "20") ?? 20)
    for _ in 0..<200 where model.dayActivity.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
    // (OPTICON_SCROLL_FROM: where to start, Unix seconds; OPTICON_SCROLL_SPAN: hours shown, else all the way out.)
    let env = ProcessInfo.processInfo.environment
    if let from = env["OPTICON_SCROLL_FROM"].flatMap(Double.init) {
      model.seek(toTime: from)
      for _ in 0..<500 where !model.windowCovers(from) { try await Task.sleep(nanoseconds: 2_000_000) }
      try await Task.sleep(nanoseconds: 1_000_000_000)
    }
    model.setTimelineSpan(env["OPTICON_SCROLL_SPAN"].flatMap(Double.init).map { $0 * 3600 } ?? model.maxTimelineSpan)
    print("SCROLL span", model.timelineSpan / 3600, "h")
    try await Task.sleep(nanoseconds: 2_000_000_000)
    var stuckSince: Date?, stalls: [Double] = [], worstStep = 0.0
    let start = model.currentTime!
    var reloads = 0
    let watch = model.$dayRuns.dropFirst().sink { _ in reloads += 1 }
    var log: [String] = []
    for i in 0..<(Int(env["OPTICON_SCROLL_EVENTS"] ?? "1500") ?? 1500) {
      if i % 100 == 0 { log.append(String(format: "%.2f", start.timeIntervalSince(model.currentTime!) / 86400)) }
      let before = model.position, beforeTime = model.currentTime
      let t0 = Date()
      model.scroll(delta: delta, precise: true)
      worstStep = max(worstStep, Date().timeIntervalSince(t0))
      let slept = Date()
      try await Task.sleep(nanoseconds: 16_000_000)
      // (The main thread held up: the sleep comes back late.)
      let late = Date().timeIntervalSince(slept) - 0.016
      if late > 0.05 {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        print(String(format: "SCROLL froze %.0f ms near", late * 1000), f.string(from: model.currentTime ?? Date()), "holding", model.frames.count, "frames")
      }
      // (Days skipped: far more frames in the library between the two moments than it went through.)
      if let a = model.currentTime?.timeIntervalSince1970, let b = beforeTime?.timeIntervalSince1970, a < b {
        let inLibrary = db.frameCount(from: a + 0.001, to: b - 0.001), passed = model.index(nearest: b) - model.position - 1
        if inLibrary > passed + 50 {
          let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
          print("SCROLL skipped", inLibrary - max(0, passed), "frames:", f.string(from: beforeTime!), "→", f.string(from: model.currentTime!))
        }
      }
      if model.currentTime == beforeTime, before == model.position {
        if stuckSince == nil {
          stuckSince = Date()
          let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
          let d = { (t: TimeInterval?) in t.map { f.string(from: Date(timeIntervalSince1970: $0)) } ?? "-" }
          print("SCROLL stuck: position", model.position, "of", model.frames.count, "first", d(model.frames.first?.time),
                "last", d(model.frames.last?.time), "window", d(model.windowRange?.lowerBound), d(model.windowRange?.upperBound),
                "atStart", model.position == 0)
        }
      } else if let s = stuckSince {
        stalls.append(Date().timeIntervalSince(s)); stuckSince = nil
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        print(String(format: "SCROLL stall %.0f ms at", stalls.last! * 1000), f.string(from: beforeTime ?? Date()), "→", f.string(from: model.currentTime ?? Date()))
      }
    }
    print("SCROLL days back every 100 events:", log.joined(separator: " "))
    print("SCROLL the timeline's runs were loaded again", reloads, "times")
    watch.cancel()
    print(String(format: "SCROLL went back %.1f days; %d stalls, longest %.0f ms, total %.0f ms; slowest step call %.1f ms",
                 start.timeIntervalSince(model.currentTime!) / 86400, stalls.count, (stalls.max() ?? 0) * 1000,
                 stalls.reduce(0, +) * 1000, worstStep * 1000))
  }
}
