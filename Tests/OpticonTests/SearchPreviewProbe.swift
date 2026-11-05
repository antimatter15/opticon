import XCTest
@testable import Opticon

/// Prints the results and previews for a query against a copy of an index.
/// OPTICON_BENCH_DIR=<folder with opticon.sqlite> OPTICON_QUERY="bill ackman" swift test --filter SearchPreviewProbe
final class SearchPreviewProbe: XCTestCase {
  func testPrintPreviews() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"],
      let q = ProcessInfo.processInfo.environment["OPTICON_QUERY"] else { throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_QUERY") }
    let db = try XCTUnwrap(TextDatabase(folder: URL(fileURLWithPath: dir)))
    let f = DateFormatter()
    f.dateFormat = "MMM d h:mm:ss a"
    for h in db.search(q).prefix(25) {
      print("HIT \(f.string(from: Date(timeIntervalSince1970: h.time))) [\(h.app ?? "-")] ctx=\(h.matchedContext) :: \(h.snippet)")
    }
  }
}
