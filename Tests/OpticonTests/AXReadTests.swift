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
}
