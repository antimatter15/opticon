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

  /// Notification Center puts a see-through window over the whole display as a notification comes in: a private
  /// window under it is still in sight (frames were taken of it, as if covered).
  func testFullDisplayOverlayDoesNotCover() {
    let windows = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 1920, height: 1080), layer: 23),
                   w(2, pid: 20, CGRect(x: 100, y: 100, width: 800, height: 600))]
    XCTAssertEqual(ScreenWindows.uncovered(windows, displays: display) { $0.pid == 20 }.map(\.id), [2])
    // (An app's full-screen window, at the ordinary level, does.)
    let fullScreen = [w(1, pid: 10, CGRect(x: 0, y: 0, width: 1920, height: 1080)),
                      w(2, pid: 20, CGRect(x: 100, y: 100, width: 800, height: 600))]
    XCTAssertTrue(ScreenWindows.uncovered(fullScreen, displays: display) { $0.pid == 20 }.isEmpty)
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

  /// The mouse over a window left out of the frame isn't kept; over a window in front of one, it is (1Password behind
  /// the browser cut every trail off at its edge).
  @MainActor func testMouseKeptUnlessALeftOutWindowIsInFront() {
    let browser = ScreenWindows.Window(id: 1, pid: 10, layer: 0, frame: CGRect(x: 0, y: 0, width: 1400, height: 1200), title: "", alpha: 1)
    let onePassword = ScreenWindows.Window(id: 2, pid: 20, layer: 0, frame: CGRect(x: 448, y: 241, width: 1024, height: 800), title: "", alpha: 1)
    func move(_ x: CGFloat, _ y: CGFloat, over w: ScreenWindows.Window?) -> InputEvent {
      var e = InputEvent(kind: .move, time: 0, x: x, y: y)
      e.ownerPID = w?.pid
      e.windowID = w?.id
      return e
    }
    let inside = move(600, 500, over: browser), outside = move(300, 500, over: browser)
    // 1Password behind the browser: all of it kept.
    XCTAssertEqual(ScreenRecorder.keptInput([inside, outside], hiddenPIDs: [20], hiddenWindows: [], windows: [browser, onePassword]).count, 2)
    // 1Password in front: what's within it goes.
    XCTAssertEqual(ScreenRecorder.keptInput([inside, outside], hiddenPIDs: [20], hiddenWindows: [], windows: [onePassword, browser]), [outside])
    // Over 1Password itself, or a window left out by its ID: gone.
    XCTAssertEqual(ScreenRecorder.keptInput([move(600, 500, over: onePassword)], hiddenPIDs: [20], hiddenWindows: [], windows: [onePassword, browser]), [])
    XCTAssertEqual(ScreenRecorder.keptInput([inside], hiddenPIDs: [], hiddenWindows: [1], windows: [browser, onePassword]), [])
    // Over a window that's gone since: dropped where a left-out window is.
    let gone = move(600, 500, over: ScreenWindows.Window(id: 9, pid: 30, layer: 0, frame: .zero, title: "", alpha: 1))
    XCTAssertEqual(ScreenRecorder.keptInput([gone], hiddenPIDs: [20], hiddenWindows: [], windows: [browser, onePassword]), [])
    // Nothing left out: everything kept.
    XCTAssertEqual(ScreenRecorder.keptInput([inside, outside], hiddenPIDs: [], hiddenWindows: [], windows: [browser, onePassword]).count, 2)
  }
}
