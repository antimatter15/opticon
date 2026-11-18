import XCTest
@testable import Opticon

/// Makes again the videos of an imported library whose files are gone (`RewindImporter.restoreVideos`):
///
///   OPTICON_RESTORE_INDEX=<an index file: read, never written> OPTICON_RESTORE_INTO=<folder for the videos> \
///     swift test -c release -Xswiftc -enable-testing --filter RewindRestoreProbe
///
/// Rewind's files are only read. Nothing but the folder given is written to.
final class RewindRestoreProbe: XCTestCase {
  func testMakingTheVideosAgain() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let index = environment["OPTICON_RESTORE_INDEX"], let into = environment["OPTICON_RESTORE_INTO"] else {
      throw XCTSkip("set OPTICON_RESTORE_INDEX and OPTICON_RESTORE_INTO")
    }
    let folder = URL(fileURLWithPath: into, isDirectory: true)
    let importer = RewindImporter(.init(storage: folder))
    let r = try importer.restoreVideos(index: URL(fileURLWithPath: index), into: folder) { done, of in
      print("\(done) of \(of) of Rewind's videos looked at")
    }
    print(String(format: "made %d videos again in %.0f s; %d were there already; %d of Rewind's videos aren't in the index; %d chunks are gone; %d failed; %d have fewer frames than the index says",
                 r.made, r.seconds, r.present, r.notInIndex, r.missingChunks, r.failed.count, r.short))
    for f in r.failed.prefix(20) { print("  failed: \(f.path): \(f.reason)") }
    XCTAssertTrue(r.failed.isEmpty)
  }
}
