import XCTest
@testable import Opticon

final class ScreenWindowsTests: XCTestCase {
  let display = [CGRect(x: 0, y: 0, width: 1920, height: 1080)]

  func w(_ id: CGWindowID, pid: pid_t, _ frame: CGRect, layer: Int = 0, alpha: Double = 1) -> ScreenWindows.Window {
    ScreenWindows.Window(id: id, pid: pid, layer: layer, frame: frame, title: "w\(id)", alpha: alpha)
  }

  func testFullyCoveredWindowIsNotVisible() {
    // Front to back: a big window (Chrome) entirely covering a password manager's window.
    let windows = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 1500, height: 1000)),
                   w(2, pid: 20, CGRect(x: 100, y: 100, width: 800, height: 600))]
    XCTAssertTrue(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.isEmpty)
  }

  func testPartlyVisibleWindowCounts() {
    let windows = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 600, height: 1000)),
                   w(2, pid: 20, CGRect(x: 100, y: 100, width: 800, height: 600))]
    XCTAssertEqual(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.map(\.id), [2])
  }

  func testThinUncoveredStripAlongAnEdgeCounts() {
    // Covered except a 5 pt strip on the right, narrower than the sampling step.
    let windows = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 895, height: 1000)),
                   w(2, pid: 20, CGRect(x: 100, y: 100, width: 800, height: 600))]
    XCTAssertEqual(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.map(\.id), [2])
  }

  func testPartOffEveryDisplayDoesNotCount() {
    // Only the part hanging off the display's right edge is uncovered.
    let windows = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 1920, height: 1080)),
                   w(2, pid: 20, CGRect(x: 1500, y: 100, width: 800, height: 600))]
    XCTAssertTrue(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.isEmpty)
  }

  func testMenuBarIconsAndTinyWindowsDontCount() {
    let status = Int(CGWindowLevelForKey(.statusWindow))
    let windows = [w(1, pid: 20, CGRect(x: 1700, y: 0, width: 60, height: 60), layer: status),
                   w(2, pid: 20, CGRect(x: 300, y: 300, width: 30, height: 30)),
                   w(3, pid: 20, CGRect(x: 300, y: 300, width: 400, height: 400), alpha: 0)]
    XCTAssertTrue(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.isEmpty)
  }

  func testWindowBehindAnotherOfTheSameKindCounts() {
    // Both excluded; the front one is visible, so the result isn't empty either way.
    let windows = [w(1, pid: 20, CGRect(x: 0, y: 0, width: 400, height: 400)),
                   w(2, pid: 20, CGRect(x: 0, y: 0, width: 400, height: 400))]
    XCTAssertEqual(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.map(\.id), [1])
  }

  /// Mission Control and App Exposé, as the window list showed them (macOS 27): the window manager's full-screen shield
  /// and the bar of Spaces; not the Dock on its own (it's there whenever the Dock is in sight) nor the wallpaper.
  func testOverviewShowing() {
    func w(_ owner: String, _ title: String, layer: Int, _ frame: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1243)) -> ScreenWindows.Window {
      ScreenWindows.Window(id: 1, pid: 1, layer: layer, frame: frame, title: title, alpha: 1, owner: owner)
    }
    let desktop = [w("Window Server", "Menubar", layer: 24), w("WindowManager", "Wallpaper", layer: -2147483624)]
    XCTAssertFalse(ScreenWindows.overviewShowing(desktop))
    XCTAssertFalse(ScreenWindows.overviewShowing(desktop + [w("Dock", "Dock", layer: 20)]))
    XCTAssertTrue(ScreenWindows.overviewShowing(desktop + [w("Dock", "Dock", layer: 20), w("WindowManager", "ExposeShieldWindow", layer: 19)]))
    XCTAssertTrue(ScreenWindows.overviewShowing(desktop + [w("WindowManager", "Spaces Bar", layer: 14, CGRect(x: 0, y: 0, width: 1920, height: 134))]))
    // On one display, not another (to its right).
    let shield = desktop + [w("WindowManager", "ExposeShieldWindow", layer: 19)]
    XCTAssertTrue(ScreenWindows.overviewShowing(shield, on: CGRect(x: 0, y: 0, width: 1920, height: 1243)))
    XCTAssertFalse(ScreenWindows.overviewShowing(shield, on: CGRect(x: 1920, y: 0, width: 2560, height: 1440)))
    XCTAssertFalse(ScreenWindows.overviewShowing(desktop + [w("Dock", "Dock", layer: 20)], on: CGRect(x: 0, y: 0, width: 1920, height: 1243)))
  }

  /// Where the mouse isn't recorded (over windows left out of the frame), from the list read for the frame's checks.
  @MainActor func testLeftOutWindowRectsFromASharedList() {
    let a = CGRect(x: 0, y: 0, width: 400, height: 300), b = CGRect(x: 500, y: 0, width: 400, height: 300)
    let list = [ScreenWindows.Window(id: 1, pid: 10, layer: 0, frame: a, title: "", alpha: 1),
                ScreenWindows.Window(id: 2, pid: 20, layer: 0, frame: b, title: "", alpha: 1),
                ScreenWindows.Window(id: 3, pid: 30, layer: 0, frame: b, title: "", alpha: 1)]
    XCTAssertEqual(ScreenRecorder.windowRects(pids: [10], ids: [], in: list), [a])
    XCTAssertEqual(ScreenRecorder.windowRects(pids: [], ids: [2], in: list), [b])
    XCTAssertEqual(ScreenRecorder.windowRects(pids: [10], ids: [3], in: list), [a, b])
    XCTAssertEqual(ScreenRecorder.windowRects(pids: [], ids: [], in: list), [])
  }
}
