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

  /// Judged from a window list read for a frame's other checks: the same answer as from its own read.
  func testTrashWindowsFromASharedList() throws {
    let finder = try XCTUnwrap(RunningApps.pid(of: TrashGuard.finderBundleID), "Finder isn't running")
    func w(_ id: CGWindowID, pid: pid_t, _ title: String, layer: Int = 0) -> ScreenWindows.Window {
      ScreenWindows.Window(id: id, pid: pid, layer: layer, frame: CGRect(x: 0, y: 0, width: 600, height: 400), title: title, alpha: 1)
    }
    let list = [w(1, pid: finder, "Trash"), w(2, pid: finder, "Downloads"), w(3, pid: finder + 1, "Trash"), w(4, pid: finder, "Trash", layer: 3)]
    XCTAssertEqual(TrashGuard.windows(in: list), [1])
    XCTAssertEqual(TrashGuard.windows(in: []), [])
    XCTAssertEqual(TrashGuard.windows(in: ScreenWindows.list()), TrashGuard.windows())
  }
}
