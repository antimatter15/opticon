import XCTest
@testable import Opticon

final class DeepLinkTests: XCTestCase {
  func testParsesLinks() throws {
    let a = try XCTUnwrap(OpticonLink.parse(URL(string: "opticon://playback?t=1762366512.42")!))
    XCTAssertEqual(a.time, 1762366512.42, accuracy: 0.001)
    XCTAssertNil(a.region)

    let b = try XCTUnwrap(OpticonLink.parse(URL(string: "opticon://playback?t=1762366512&crop=0.12,0.30,0.40,0.15")!))
    XCTAssertEqual(b.region!.minX, 0.12, accuracy: 1e-9)
    XCTAssertEqual(b.region!.height, 0.15, accuracy: 1e-9)

    // Separate coordinates, a local time, other spellings of the target.
    let c = try XCTUnwrap(OpticonLink.parse(URL(string: "OPTICON:///playback?time=2026-11-05T14:03:00&x=0.1&y=0.1&w=0.2&h=0.2")!))
    XCTAssertNotNil(c.region)
    var parts = DateComponents(year: 2026, month: 11, day: 5, hour: 14, minute: 3)
    parts.calendar = .current
    XCTAssertEqual(c.time, parts.date!.timeIntervalSince1970, accuracy: 1)

    // A crop past the frame's edge is clipped to it; a degenerate one is dropped.
    XCTAssertEqual(OpticonLink.parse(URL(string: "opticon://playback?t=1762366512&crop=0.8,0.8,0.5,0.5")!)?.region?.maxX ?? 0, 1, accuracy: 1e-9)
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://playback?t=1762366512&crop=0.5,0.5,0,0")!)?.region)
  }

  func testRejectsOtherLinks() {
    XCTAssertNil(OpticonLink.parse(URL(string: "https://example.com/?t=1762366512")!))
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://playback")!))           // no time
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://settings?t=1762366512")!))
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://playback?t=yesterday")!))
  }

  func testRoundTrips() {
    let link = OpticonLink(time: 1762366512.5, region: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
    XCTAssertEqual(link.url.absoluteString, "opticon://playback?t=1762366512.500&crop=0.1000,0.2000,0.3000,0.4000")
    let back = OpticonLink.parse(link.url)!
    XCTAssertEqual(back.time, link.time, accuracy: 0.001)
    for (a, b) in [(back.region!.minX, 0.1), (back.region!.minY, 0.2), (back.region!.width, 0.3), (back.region!.height, 0.4)] {
      XCTAssertEqual(a, b, accuracy: 1e-4)
    }
  }

  func testSkillDocumentsLinks() {
    let skill = AgentSkill.contents(storage: URL(fileURLWithPath: "/tmp/Opticon"))
    XCTAssertTrue(skill.contains("opticon://playback?t="))
  }
}
