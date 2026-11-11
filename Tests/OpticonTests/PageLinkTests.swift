import XCTest
@testable import Opticon

final class PageLinkTests: XCTestCase {
  private func box(_ text: String, y: Double) -> TextDatabase.TextBox {
    TextDatabase.TextBox(text: text, rect: CGRect(x: 0.2, y: y, width: 0.3, height: 0.02))
  }

  func testFindsTheAddressBar() {
    let url = "https://www.youtube.com/watch?v=8rsvex1pWnc"
    let boxes = [box("Some video title", y: 0.2), box("youtube.com/watch?v=8rsvex1pWnc", y: 0.076), box("youtube.com", y: 0.9)]
    XCTAssertEqual(PageLink.find(in: boxes, url: url)?.minY, 0.076)
  }

  func testToleratesOCRSlipsAndShortenedAddresses() {
    let url = "https://github.com/antimatter15/opticon/pulls"
    XCTAssertNotNil(PageLink.find(in: [box("github.corn/antimatter15/opticon/pulls", y: 0.07)], url: url), "a misread letter")
    XCTAssertNotNil(PageLink.find(in: [box("github.com", y: 0.07)], url: url), "Safari shows just the host")
    XCTAssertNotNil(PageLink.find(in: [box("github.com/antimatter15/opti…", y: 0.07)], url: url), "cut off")
    XCTAssertNotNil(PageLink.find(in: [box("x.com/home", y: 0.07)], url: "https://x.com/"))
  }

  /// Low-power (fast) OCR garbles addresses but keeps their shape: found near the top of the frame.
  func testFindsFastOCRAddresses() {
    let boxes = [box("C> Omthl.", y: 0.05), box("ywube.¢¢mlwateh?wkrn09rmSFM", y: 0.075), box("Some comments below", y: 0.6)]
    XCTAssertEqual(PageLink.find(in: boxes, url: "https://www.youtube.com/watch?v=km09rm5FMj4", rough: true)?.minY, 0.075)
    XCTAssertNil(PageLink.find(in: boxes, url: "https://www.youtube.com/watch?v=km09rm5FMj4"), "only for fast-read text")
    XCTAssertNotNil(PageLink.find(in: [box("° google.com/search?q=jefferson", y: 0.07)], url: "https://www.google.com/search?q=jefferson"))
    // The same garbled text lower on the page isn't taken for the address bar.
    XCTAssertNil(PageLink.find(in: [box("ywube.¢¢mlwateh?wkrn09rmSFM", y: 0.5)], url: "https://www.youtube.com/watch?v=km09rm5FMj4", rough: true))
  }

  /// At the address bar's spot in the front window, a fast-read address counts with few letters right.
  func testAddressBarSpot() {
    let window = CGRect(x: 0, y: 0.03, width: 0.99, height: 0.9)
    let spot = box("en.wklpod&.orgfvikllHynK4LGJilckowr", y: 0.03 + 0.047 * 0.9)
    let url = "https://en.wikipedia.org/wiki/Hyman_G._Rickover"
    XCTAssertEqual(PageLink.find(in: [spot, box("Rickover", y: 0.3)], url: url, rough: true, window: window), spot.rect)
    XCTAssertNil(PageLink.find(in: [spot], url: url, rough: true), "without the window, too garbled")
    XCTAssertNil(PageLink.find(in: [spot], url: url, window: window), "full-quality text has to match closely")
    XCTAssertNil(PageLink.find(in: [spot], url: "https://www.youtube.com/watch?v=km09rm5FMj4", rough: true, window: window),
                 "not another site's address")
    // A long search, cut off and with a misread character.
    XCTAssertNotNil(PageLink.find(in: [box("google.com/search?q=call+openai+phone+numbet&oq=call", y: 0.07)],
                                  url: "https://www.google.com/search?q=call+openai+phone+number&oq=call+openai&gs_lcrp=EgZjaHJvbWU"))
  }

  func testIgnoresOtherText() {
    let url = "https://en.wikipedia.org/wiki/Hyman_G._Rickover"
    XCTAssertNil(PageLink.find(in: [box("en.wklpod&.orgfvikllHynK4LGJilckowr", y: 0.07), box("The Navy", y: 0.3)], url: url))
    XCTAssertNil(PageLink.find(in: [box("turns.dev/s/antimatter15/codex-native-4ad81c", y: 0.07)],
                               url: "https://turns.dev/s/antimatter15/claude-native-b44c32e4b681486a"))
    XCTAssertNil(PageLink.find(in: [box("x.com", y: 0.07)], url: "ftp"))
  }

  func testLevenshtein() {
    XCTAssertEqual(PageLink.levenshtein("kitten", "sitting"), 3)
    XCTAssertEqual(PageLink.levenshtein("", "abc"), 3)
  }
}
