import ApplicationServices
import XCTest
@testable import Opticon

final class AXReadTests: XCTestCase {
  func testStaticTextUsesTwoElementRequestsAndSecureFieldsNeverRequestContent() {
    let element = AXUIElementCreateApplication(98765)
    var frame = CGRect(x: 10, y: 10, width: 100, height: 20)
    let geometry = AXValueCreate(.cgRect, &frame)!
    for secure in [false, true] {
      var requests: [[String]] = []
      var access = AXTextReader.Access()
      access.value = { _, name in
        if name == kAXWindowsAttribute { return [element] as NSArray }
        requests.append([name]); return nil
      }
      access.values = { _, names in
        requests.append(names)
        let data: [String: AnyObject] = [kAXRoleAttribute: "AXStaticText" as NSString,
          kAXSubroleAttribute: (secure ? "AXSecureTextField" : "") as NSString,
          "AXFrame": geometry, kAXValueAttribute: "Visible words" as NSString]
        return data.filter { names.contains($0.key) }
      }
      let items = AXTextReader.read(pid: 98764, display: CGRect(x: 0, y: 0, width: 1000, height: 1000), access: access)
      XCTAssertEqual(items.map(\.text), secure ? [] : ["Visible words"])
      XCTAssertEqual(requests.count, secure ? 1 : 2)
      if secure {
        XCTAssertFalse(requests.flatMap { $0 }.contains(kAXValueAttribute))
        XCTAssertFalse(requests.flatMap { $0 }.contains(kAXChildrenAttribute))
      }
    }
  }

  func testUnsupportedFrameFallsBackAndOffscreenTextIsNotRequested() {
    let element = AXUIElementCreateApplication(98765)
    var position = CGPoint(x: 5000, y: 5000), size = CGSize(width: 100, height: 20)
    let p = AXValueCreate(.cgPoint, &position)!, s = AXValueCreate(.cgSize, &size)!
    var namesRead: [String] = []
    var access = AXTextReader.Access()
    access.value = { _, name in name == kAXWindowsAttribute ? [element] as NSArray : nil }
    access.values = { _, names in
      namesRead += names
      let data: [String: AnyObject] = [kAXRoleAttribute: "AXStaticText" as NSString,
        kAXPositionAttribute: p, kAXSizeAttribute: s]
      return data.filter { names.contains($0.key) }
    }
    XCTAssertTrue(AXTextReader.read(pid: 98764, display: CGRect(x: 0, y: 0, width: 1000, height: 1000), access: access).isEmpty)
    XCTAssertTrue(namesRead.contains(kAXPositionAttribute))
    XCTAssertFalse(namesRead.contains(kAXValueAttribute))
  }

  /// Only what was on screen: a window the app lists that isn't in the window list (on another Space, ordered
  /// out), or text under another window (iTerm2's updater behind its terminal), isn't read.
  func testWindowsOffScreenOrCoveredAreNotRead() {
    let element = AXUIElementCreateApplication(98765)
    var frame = CGRect(x: 10, y: 10, width: 100, height: 20)
    let geometry = AXValueCreate(.cgRect, &frame)!
    func read(_ onScreen: [(id: CGWindowID, rect: CGRect)]) -> [String] {
      var access = AXTextReader.Access()
      access.value = { _, name in name == kAXWindowsAttribute ? [element] as NSArray : nil }
      access.values = { _, names in
        let data: [String: AnyObject] = [kAXRoleAttribute: "AXStaticText" as NSString, "AXFrame": geometry,
                                         kAXValueAttribute: "Ready to Install" as NSString]
        return data.filter { names.contains($0.key) }
      }
      access.windowID = { _ in 7 }
      access.onScreen = { onScreen }
      access.overview = { _ in false }
      return AXTextReader.read(pid: 98764, display: CGRect(x: 0, y: 0, width: 1000, height: 1000), access: access).map(\.text)
    }
    let own = (id: CGWindowID(7), rect: CGRect(x: 0, y: 0, width: 400, height: 200))
    // (Mission Control: windows shrunk into an overview, their text not where Accessibility says.)
    var overview = AXTextReader.Access()
    overview.value = { _, name in name == kAXWindowsAttribute ? [element] as NSArray : nil }
    overview.overview = { _ in true }
    XCTAssertTrue(AXTextReader.read(pid: 98764, display: CGRect(x: 0, y: 0, width: 1000, height: 1000), access: overview).isEmpty)
    XCTAssertEqual(read([own]), ["Ready to Install"], "on screen, nothing over it")
    XCTAssertEqual(read([]), [], "not on screen")
    XCTAssertEqual(read([(id: CGWindowID(3), rect: CGRect(x: 0, y: 0, width: 1000, height: 800)), own]), [], "under another window")
    XCTAssertEqual(read([own, (id: CGWindowID(3), rect: CGRect(x: 0, y: 0, width: 1000, height: 800))]), ["Ready to Install"],
                   "a window behind it doesn't hide it")
  }
}
