import XCTest
@testable import Opticon

/// Coast's, Dayflow's and Screenpipe's libraries that are really on this Mac (only read), imported
/// into an empty storage folder (OPTICON_BENCH_DIR: a scratch folder, written to; to be deleted
/// afterwards): what's found, the import, a second run that adds nothing, and a look at what went in.
///
///   OPTICON_BENCH_DIR=<scratch> swift test --filter OtherLibrariesProbe
final class OtherLibrariesProbe: XCTestCase {
  func testImportingEach() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let day = DateFormatter()
    day.dateFormat = "yyyy-MM-dd HH:mm"
    for app in [ImportApp.coast, .dayflow, .screenpipe] {
      guard let found = app.find(in: app.defaultFolder) else {
        print("\(app.name): nothing found")
        continue
      }
      print("\(app.name): \(found.videos) videos, \(found.bytes / 1_000_000) MB, \(found.oldest.map(day.string) ?? "?") to \(found.newest.map(day.string) ?? "?")")
      let folder = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent(app.rawValue, isDirectory: true)
      try? FileManager.default.removeItem(at: folder)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let db = try XCTUnwrap(TextDatabase(folder: folder))
      XCTAssertEqual(found.notRecorded(LibraryImport.Stretches([]))?.videos, found.videos)
      let t = Date()
      let s = try app.run(from: app.defaultFolder, storage: folder, database: db)
      print(String(format: "  imported in %.1f s: %d videos, %d frames, %d pieces of text, %d unread; %d trimmed (%d frames), %d missing, %d beyond video, failed %d",
                   Date().timeIntervalSince(t), s.videos, s.frames, s.boxes, s.unreadFrames, s.trimmed, s.framesOverlapping, s.missingFiles, s.framesBeyondVideo, s.failed.count))
      for f in s.failed.prefix(3) { print("  failed: \(f.path): \(f.reason)") }
      XCTAssertGreaterThan(s.videos, 0)
      // (Counted up to a minute ago: one that's recording now has more since.)
      XCTAssertLessThanOrEqual(db.stats().frames, s.frames)
      // Everything brought in is a time there are recordings of now.
      XCTAssertEqual(found.notRecorded(LibraryImport.Stretches(db.recordedStretches(joining: LibraryImport.joining)))?.videos, 0)
      let again = try app.run(from: app.defaultFolder, storage: folder, database: db)
      print("  again: " + ImportCenter.describe(again))
      XCTAssertLessThanOrEqual(again.videos, 1, "one recorded since, at most")
    }
  }
}
