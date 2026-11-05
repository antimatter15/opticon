import XCTest
@testable import Opticon

final class TrashGuardTests: XCTestCase {
  func testTrashTitles() {
    XCTAssertTrue(TrashGuard.isTrash(title: "Trash"))
    XCTAssertFalse(TrashGuard.isTrash(title: "Downloads"))
    XCTAssertFalse(TrashGuard.isTrash(title: ""))
  }

  func testFindsOpenTrashWindow() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_LIVE"] == "1")
    let script = NSAppleScript(source: "tell application \"Finder\" to open trash")
    _ = script?.executeAndReturnError(nil)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(TrashGuard.windows().isEmpty)
    _ = NSAppleScript(source: "tell application \"Finder\" to close (every window whose name is \"Trash\")")?.executeAndReturnError(nil)
  }
}
