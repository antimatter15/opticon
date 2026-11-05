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
}
