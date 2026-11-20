import AVFoundation
import XCTest
@testable import Opticon

/// Times what Playback and search do against a real, large library (say, one imported from Rewind):
/// opening the index, listing every frame, searches as typed (when the first results show, when the
/// whole history is in, how long a cancelled one takes to stop), the day-by-day reads, and decoding
/// frames. Opt in with OPTICON_BENCH_DIR=<folder containing opticon.sqlite> (use a copy: the folder
/// is opened read-write). OPTICON_BENCH_VIDEOS=<storage folder> also times frame decoding there;
/// OPTICON_QUERIES="a,b c" replaces the queries; OPTICON_BENCH_DELETE=1 also deletes a day from the
/// index (the copy's!) and times that and the tidying after it.
final class LibraryScaleProbe: XCTestCase {
  private func ms(_ since: Date) -> Double { Date().timeIntervalSince(since) * 1000 }

  private func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let ok = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return ok == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
  }

  func testLibraryAtScale() async throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let folder = URL(fileURLWithPath: dir)
    let videos = ProcessInfo.processInfo.environment["OPTICON_BENCH_VIDEOS"].map { URL(fileURLWithPath: $0) }

    var t = Date()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    print(String(format: "open index                          %8.0f ms", ms(t)))

    t = Date()
    let stats = db.stats()
    print(String(format: "stats                               %8.0f ms   %d frames, %d waiting for OCR, %d lines", ms(t), stats.frames, stats.pending, stats.lines))
    t = Date()
    let spans = db.spanCount()
    print(String(format: "span count                          %8.0f ms   %d spans", ms(t), spans))

    // What Playback opens with: the window around the newest frame (the days either side), and the per-day activity
    // (every day's, from the frames' times; kept between opens after the first). (File sizes are read where the videos are.)
    let before = residentMB()
    t = Date()
    let last = db.lastFrameTime() ?? 0
    let around = PlaybackModel.windowRange(around: last)
    let window = RecordingsLibrary.window(in: videos ?? folder, db: db, from: around.lowerBound, to: around.upperBound)
    print(String(format: "window around the newest frame      %8.0f ms   %d segments, %d frames, +%.0f MB", ms(t), window.segments.count, window.frames.count, residentMB() - before))
    t = Date()
    let days = PlaybackModel.dayActivity(db: db)
    print(String(format: "per-day activity (first)            %8.0f ms   %d days", ms(t), days.count))
    t = Date()
    _ = PlaybackModel.dayActivity(db: db)
    print(String(format: "per-day activity (again)            %8.0f ms", ms(t)))

    // Searches, as Playback runs them: the recent recordings' results first, then the whole history.
    let custom = ProcessInfo.processInfo.environment["OPTICON_QUERIES"]?.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    let line = "to be or not to be that is the question".split(separator: " ")
    let queries = custom ?? ["th", "the", "a", "error", "github", "python", "arduino", "invoice", "google docs", "import numpy",
                             "youtube.com", "chrome", "zxqvjk", "kubernetes deployment yaml"]
      + [2, 4, 6, 10].map { line.prefix($0).joined(separator: " ") }
    print("\nsearch                              first results      whole history    results  ranges")
    var slowest: (String, Double) = ("", 0)
    for q in queries {
      let start = Date()
      var early: Double?
      let r = db.searchAll(q, early: { _ in early = self.ms(start) })
      let total = ms(start)
      if total > slowest.1 { slowest = (q, total) }
      print(String(format: "  %-32@ %@ %12.0f ms   %6d  %6d", q as NSString,
                   early.map { String(format: "%10.0f ms", $0) } ?? "         —   ", total, r.hits.count, r.ranges.count))
    }
    // The same again: what a second search for the same word costs once its pages are in memory.
    print("\nsearch (repeated)                   whole history")
    for q in queries.prefix(6) {
      let start = Date()
      _ = db.searchAll(q)
      print(String(format: "  %-32@ %10.0f ms", q as NSString, ms(start)))
    }

    // Typing on: the search in flight is cancelled by the next keystroke. How long until it lets go
    // (the next one waits behind it on the same connection)?
    print("\ncancelling the slowest search (\"\(slowest.0)\") after 50 ms:")
    for _ in 0..<3 {
      let flag = Flag()
      let start = Date()
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { flag.set() }
      _ = db.searchAll(slowest.0, cancelled: { flag.isSet })
      print(String(format: "  returned after                    %8.0f ms", ms(start)))
    }

    // Reads Playback and Settings make around a moment in the middle of the library.
    if let firstTime = db.firstFrameTime(), last > firstTime {
      let day = 86400.0, at = (firstTime + last) / 2
      print("\naround \(Date(timeIntervalSince1970: at)):")
      t = Date()
      let samples = db.appSamples(from: at - day / 2, to: at + day / 2)
      print(String(format: "  apps over a day                   %8.0f ms   %d samples", ms(t), samples.count))
      t = Date()
      let near = db.nearestFrame(to: at)
      print(String(format: "  nearest frame                     %8.1f ms", ms(t)))
      if let near {
        t = Date()
        let boxes = db.boxes(segmentPath: near.path, frameIndex: near.index)
        print(String(format: "  text boxes of a frame             %8.1f ms   %d boxes", ms(t), boxes.count))
        t = Date()
        _ = db.context(segmentPath: near.path, frameIndex: near.index)
        print(String(format: "  context of a frame                %8.1f ms", ms(t)))
      }
      t = Date()
      _ = db.bookmarks()
      print(String(format: "  all bookmarks                     %8.0f ms", ms(t)))
      t = Date()
      let weights = db.indexWeightByDay(since: 0)
      print(String(format: "  index weight by day (Storage)     %8.0f ms   %d days", ms(t), weights.count))
      t = Date()
      let shown = db.frameTimes(showing: .site("github.com"))
      print(String(format: "  every frame of one site           %8.0f ms   %d frames", ms(t), shown.count))
    }

    // Decoding frames of the videos themselves, as scrubbing does: spread over the library, then
    // neighbours within one video. (Every recording listed for it, as Playback no longer does.)
    let everySegment = videos.map { RecordingsLibrary.loadSegments(in: $0, db: db) } ?? []
    let listed = RecordingsList(segments: everySegment, frames: RecordingsLibrary.frames(for: everySegment), sizes: [])
    if let videos, !listed.frames.isEmpty {
      let decoder = await FrameDecoder()
      var spread: [Double] = [], width = 0, height = 0
      for k in 0..<24 {
        let f = listed.frames[(listed.frames.count - 1) * k / 23]
        let seg = listed.segments[f.segment]
        guard seg.url.path.hasPrefix(videos.path) else { continue }
        let start = Date()
        if let image = await decoder.image(segment: seg, index: f.index) {
          spread.append(ms(start))
          width = image.width
          height = image.height
        }
      }
      var near: [Double] = []
      let f = listed.frames[listed.frames.count / 2], seg = listed.segments[f.segment]
      for i in 0..<min(40, seg.frameTimes.count) {
        let start = Date()
        if await decoder.image(segment: seg, index: i) != nil { near.append(ms(start)) }
      }
      func summary(_ v: [Double]) -> String {
        let s = v.sorted()
        return s.isEmpty ? "none decoded" : String(format: "median %.0f ms, worst %.0f ms (%d frames)", s[s.count / 2], s[s.count - 1], s.count)
      }
      print("\ndecoding frames (\(width)×\(height)):")
      print("  jumping across the library        \(summary(spread))")
      print("  stepping through one video        \(summary(near))")
    }
  }

  /// What deleting a day costs in a large index, and the tidying that follows every deletion (as
  /// retention does each day it expires one). Only with OPTICON_BENCH_DELETE=1: it changes the index.
  func testDeletingADayAtScale() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"],
      ProcessInfo.processInfo.environment["OPTICON_BENCH_DELETE"] == "1" else { throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_BENCH_DELETE=1") }
    let db = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: dir)))
    let paths = db.segmentPaths().sorted()
    let day = String(try XCTUnwrap(paths.isEmpty ? nil : paths[paths.count / 2]).prefix(11))  // "2024-06-12/"
    let segments = paths.filter { $0.hasPrefix(day) }.count
    let before = db.stats()
    var t = Date()
    db.deleteSegments(pathPrefix: day)
    let took = ms(t)
    let after = db.stats()
    print(String(format: "delete one day (%@ %d recordings) %8.0f ms   %d frames, %d lines gone", day as NSString, segments, took,
                 before.frames - after.frames, before.lines - after.lines))
    t = Date()
    db.purgeDeleted()
    print(String(format: "tidy the search index afterwards    %8.0f ms", ms(t)))
    t = Date()
    _ = db.searchAll("error")
    print(String(format: "a search right after                %8.0f ms", ms(t)))
  }

  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
  }
}
