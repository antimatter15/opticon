import AppKit
import XCTest
@testable import Opticon

final class PermissionGuideTests: XCTestCase {
  /// Dragging can start anywhere on the row, including on the app's name.
  @MainActor
  func testWholeRowIsTheDragHandle() throws {
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
    let row = DraggableAppIconView(bundleURL: Bundle.main.bundleURL, appName: "Opticon")
    row.frame = NSRect(x: 20, y: 18, width: 320, height: 44)
    container.addSubview(row)
    row.layoutSubtreeIfNeeded()

    for x: CGFloat in [35, 120, 250, 335] {  // icon, name, empty area, right edge
      XCTAssertTrue(container.hitTest(NSPoint(x: x, y: 40)) === row, "x = \(x)")
    }
    XCTAssertFalse(container.hitTest(NSPoint(x: 380, y: 40)) === row, "outside the row")
  }

  /// What putting the setup window under System Settings' rests on (the flow does it once its
  /// card has flown out: `bringSystemSettingsForward`), with Settings really open
  /// (OPTICON_WINDOW_ORDER=1: it opens Settings on this Mac for a few seconds, and a blank
  /// window): a window of this process put in front of Settings' regardless, as the flow does
  /// for the flight, stays in front of it when Settings is only asked to come forward; ordered
  /// below Settings' window by its number, it's right behind it. OPTICON_LAB_REPORT=<file>:
  /// what it found, there too.
  @MainActor
  func testAWindowInFrontOfSettingsIsPutBehindIt() async throws {
    let env = ProcessInfo.processInfo.environment
    guard env["OPTICON_WINDOW_ORDER"] == "1" else { throw XCTSkip("set OPTICON_WINDOW_ORDER=1 (it opens System Settings)") }
    _ = NSApplication.shared
    var said: [String] = []
    func say(_ line: String) {
      print(line)
      said.append(line)
      if let out = env["OPTICON_LAB_REPORT"] { try? (said.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8) }
    }
    let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").isEmpty
    try await SystemSettingsOpener.open(.screenRecording)
    let tracker = SystemSettingsWindowTracker()
    _ = try await tracker.waitForWindow(timeout: .seconds(8))
    let settings = try XCTUnwrap(tracker.currentWindow())
    XCTAssertNotEqual(settings.number, 0)

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Opticon test"
    window.center()
    defer {
      window.close()
      if !wasRunning { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.terminate() }
    }
    /// The windows on screen, front to back: each one's number, and whether it's an ordinary window.
    func onScreen() -> [(number: Int, ordinary: Bool)] {
      let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
      return list.compactMap { info in
        guard let number = info[kCGWindowNumber] as? Int, let layer = info[kCGWindowLayer] as? Int else { return nil }
        return (number, layer == 0)
      }
    }
    func place() -> (test: Int?, settings: Int?) {
      let all = onScreen()
      return (all.firstIndex { $0.number == window.windowNumber }, all.firstIndex { $0.number == settings.number })
    }

    // As the flow does for its flight: in front of everything, whichever app is active.
    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(400))
    var p = place()
    say("put in front regardless: the test window is \(p.test ?? -1) from the front, Settings' \(p.settings ?? -1)")
    XCTAssertLessThan(try XCTUnwrap(p.test), try XCTUnwrap(p.settings), "in front of Settings'")

    // What the original did next, and all it did: ask Settings to come forward.
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.activate(from: .current, options: [])
    try await Task.sleep(for: .milliseconds(600))
    p = place()
    let covered = (p.test ?? 0) < (p.settings ?? 0)
    say("Settings asked to come forward: the test window is \(p.test ?? -1) from the front, Settings' \(p.settings ?? -1)\(covered ? ": Settings' is still behind it" : ": Settings' is in front now")")

    // What the flow does now: right under Settings' window itself.
    window.order(.below, relativeTo: settings.number)
    try await Task.sleep(for: .milliseconds(400))
    p = place()
    say("ordered below Settings' window: the test window is \(p.test ?? -1) from the front, Settings' \(p.settings ?? -1)")
    let test = try XCTUnwrap(p.test), front = try XCTUnwrap(p.settings)
    XCTAssertGreaterThan(test, front, "Settings' window is in front of it")
    XCTAssertEqual(onScreen()[(front + 1)..<test].filter(\.ordinary).count, 0, "and right behind it: no ordinary window in between")
    XCTAssertTrue(window.isVisible)
  }
}
