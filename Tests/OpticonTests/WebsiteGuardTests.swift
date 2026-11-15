import CoreGraphics
import XCTest
@testable import Opticon

final class WebsiteGuardTests: XCTestCase {
  func testNoExclusionsAllowUnknownAndKnownURLs() async {
    let blocked = WebsiteGuard.blockedWindows(visible: [1, 2, 3],
                                             urls: [2: "", 3: "https://chase.com"], sites: [])
    XCTAssertTrue(blocked.isEmpty)
    // The actual capture entry point must bypass browser/Accessibility checks altogether.
    let result = await WebsiteGuard().blockedWindows(sites: [])
    XCTAssertEqual(result, [])
  }

  func testExclusionsBlockUnreadableAndUnidentifiedWindows() {
    // Window 1 was omitted by Accessibility (or its ID couldn't be read); 2 and 3 had empty URLs.
    let blocked = WebsiteGuard.blockedWindows(visible: [1, 2, 3, 4],
                                             urls: [2: "", 3: " \n", 4: "https://example.com"],
                                             sites: ["chase.com"])
    XCTAssertEqual(blocked, [1, 2, 3])
  }

  func testExclusionsStillMatchDomainsAndSubdomains() {
    let blocked = WebsiteGuard.blockedWindows(visible: [1, 2, 3, 4], urls: [
      1: "https://chase.com/accounts", 2: "https://secure.chase.com/accounts",
      3: "https://notchase.com", 4: "https://chase.com.example.com",
    ], sites: ["chase.com"])
    XCTAssertEqual(blocked, [1, 2])
  }

  func testKnownBrowserInternalPagesAreAllowed() {
    let blocked = WebsiteGuard.blockedWindows(visible: [1, 2],
                                             urls: [1: "about:blank", 2: "chrome://newtab/"], sites: ["chase.com"])
    XCTAssertTrue(blocked.isEmpty)
  }

  func testUnknownWindowCanRecoverAndExclusionsCanBeRemoved() {
    let visible: Set<CGWindowID> = [1]
    XCTAssertEqual(WebsiteGuard.blockedWindows(visible: visible, urls: [:], sites: ["chase.com"]), [1])
    XCTAssertTrue(WebsiteGuard.blockedWindows(visible: visible, urls: [1: "https://example.com"], sites: ["chase.com"]).isEmpty)
    XCTAssertTrue(WebsiteGuard.blockedWindows(visible: visible, urls: [:], sites: []).isEmpty)
  }
}
