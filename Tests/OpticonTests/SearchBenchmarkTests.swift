import XCTest
@testable import Opticon

/// Times real searches against a copy of an Opticon index. Opt in with
/// OPTICON_BENCH_DIR=<folder containing opticon.sqlite> (use a copy: the folder is opened read-write).
final class SearchBenchmarkTests: XCTestCase {
  func testSearchTimings() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let db = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: dir)))
    // (A long line typed word by word: common words, then rare ones.)
    let line = "to be or not to be that is the question whether tis nobler in the mind".split(separator: " ")
    let typed = [2, 4, 6, 10, 12, 13, 16].map { line.prefix($0).joined(separator: " ") }
    for q in ["th", "er", "the", "error", "opticon", "google docs", "a"] + typed {
      let t0 = Date()
      let r = db.searchAll(q)
      print(String(format: "search %-30@ %6.0f ms  %4d results  %5d ranges", q as NSString,
                   Date().timeIntervalSince(t0) * 1000, r.hits.count, r.ranges.count))
    }
  }
}
