import XCTest
@testable import Opticon

/// Settings › Storage › Import against the Rewind library that's really on this Mac (only read)
/// and a copy of a real index (OPTICON_BENCH_DIR: a scratch folder with a copy of
/// `opticon.sqlite`, written to; the videos brought in are clones made there too, so it's to be
/// deleted afterwards): what's found, the guess at what Opticon has nothing of, and the import
/// itself as the app runs it (into an index that's open, a video at a time), with how long it takes.
///
///   OPTICON_BENCH_DIR=<scratch> OPTICON_LAB_FORGET=2024-06-1 swift test -c release -Xswiftc -enable-testing --filter RewindImportProbe
///
/// OPTICON_LAB_FORGET: recordings whose paths begin so (several, with commas) are taken out of
/// the copy first, so that there's something Opticon hasn't got.
final class RewindImportProbe: XCTestCase {
  func testImportingWhatIsNotHere() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let folder = URL(fileURLWithPath: dir, isDirectory: true)
    var t = Date()
    guard let found = RewindImporter.find() else { throw XCTSkip("no Rewind library on this Mac") }
    let day = DateFormatter()
    day.dateFormat = "yyyy-MM-dd"
    print(String(format: "found in %.2f s: %d videos, %.1f GB, %@ to %@; its files' dates %@", Date().timeIntervalSince(t), found.videos, Double(found.bytes) / 1e9,
                 found.oldest.map(day.string) ?? "?", found.newest.map(day.string) ?? "?", found.spans == nil ? "aren't to be believed" : "say when each video was made"))
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let before = db.stats().frames
    for prefix in (env["OPTICON_LAB_FORGET"] ?? "").split(separator: ",") { db.deleteSegments(pathPrefix: String(prefix)) }
    let forgotten = before - db.stats().frames
    t = Date()
    let recorded = RewindImporter.Stretches(db.recordedStretches(joining: RewindImporter.joining))
    let guess = found.notRecorded(recorded)
    print(String(format: "%d frames in the copy, %d of them taken out; %d stretches of time recorded (asked in %.2f s); the guess: %@", before, forgotten, recorded.ranges.count,
                 Date().timeIntervalSince(t), guess.map { "\($0.videos) videos (\(String(format: "%.1f", Double($0.bytes) / 1e9)) GB) from times there are no recordings of" } ?? "none to be had"))

    // The guess by other rules: a video counts as here if there's a recording from any time
    // between so long before its file was begun and when it was last written.
    if let spans = found.spans {
      for before in [0.0, 60, 300, 600, 1800] {
        var videos = 0
        for span in spans {
          // (The stretches that begin by the span's end: the last of them, if it reaches the span's start.)
          var low = 0, high = recorded.ranges.count
          while low < high {
            let mid = (low + high) / 2
            if recorded.ranges[mid].lowerBound <= span.end { low = mid + 1 } else { high = mid }
          }
          if !(low > 0 && recorded.ranges[low - 1].upperBound >= span.start - before) { videos += 1 }
        }
        print(String(format: "  by any recording from %.0f s before its file was begun to its last writing: %d videos not here", before, videos))
      }
    }
    for round in (env["OPTICON_LAB_ROUNDS"] == "0" ? [] : ["the import", "again"]) {
      t = Date()
      var read: TimeInterval = 0, reports = 0
      let summary = try RewindImporter(.init(storage: folder, database: db)).run(progress: { p in
        reports += 1
        if p.reading == nil, read == 0 { read = Date().timeIntervalSince(t) }
      })
      let took = Date().timeIntervalSince(t)
      print(String(format: "%@: Rewind's database read in %.0f s, then %.0f s for %d videos looked at (%d times told how far)", round, read, took - read,
                   summary.videos + summary.alreadyImported + summary.overlapping + summary.failed.count + summary.missingFiles, reports))
      print(String(format: "  imported %d videos, %d frames (%.0f frames a second), %d pieces of text; %d here already, %d from times recorded, %d in part (%d frames left out); %d failed, %d files gone",
                   summary.videos, summary.frames, Double(summary.frames) / max(0.001, took - read), summary.boxes, summary.alreadyImported, summary.overlapping,
                   summary.trimmed, summary.framesOverlapping, summary.failed.count, summary.missingFiles))
      print("  " + ImportCenter.describe(summary))
      // (Why, not which: a video's name says nothing, and where it is isn't to be printed.)
      for failure in summary.failed.prefix(3) { print("  failed: \(failure.reason.replacingOccurrences(of: NSHomeDirectory(), with: "~").prefix(160))") }
      print("  frames in the copy now: \(db.stats().frames) (\(before) before anything was taken out)")
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".rewind-import").path))
  }
}
