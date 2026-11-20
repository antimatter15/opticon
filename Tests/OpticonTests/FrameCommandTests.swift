import XCTest
@testable import Opticon

/// `opticon-frame`: its request, what it prints, and the trail drawn on the frame.
final class FrameCommandTests: XCTestCase {
  func testParsesRequests() throws {
    guard case .ok(let r) = FrameCommand.parse(["1762300712.4", "/tmp/a/x.jpg", "0", "0.1,0.2,0.5,0.4", "0", ""]) else { return XCTFail() }
    XCTAssertEqual(r.time, 1762300712.4)
    XCTAssertEqual(r.out?.path, "/tmp/a/x.jpg")
    XCTAssertFalse(r.trail)
    let crop = try XCTUnwrap(r.crop)
    for (got, want) in zip([crop.minX, crop.minY, crop.width, crop.height], [0.1, 0.2, 0.5, 0.4]) { XCTAssertEqual(got, want, accuracy: 1e-9) }
    XCTAssertEqual(r.maxSize, 0)
    guard case .ok(let d) = FrameCommand.parse(["1762300712", "", "1", "", "1568", ""]) else { return XCTFail() }
    XCTAssertNil(d.out)
    XCTAssertTrue(d.trail)
    XCTAssertNil(d.crop)
    XCTAssertEqual(d.maxSize, 1568)
    for bad in [["soon", "", "1", "", "1568"], ["1762300712", "", "1", "0.1,0.2", "1568"], ["1762300712", "/tmp/x.gif", "1", "", "1568"],
                ["1762300712", "", "1", "", "-3"], ["1762300712", "", "1", "2,2,1,1", "1568"]] {
      guard case .failed = FrameCommand.parse(bad + [""]) else { return XCTFail("\(bad) should fail") }
    }
  }

  func testDescribesClicksAndScrolls() {
    let events = InputRecorder.stored("""
      [[0,-3000,10,10],[2,-2400,100,200,0,2,"AXButton Send"],[3,-2350,100,200,0],[2,-900,300,40,1,1],[3,-850,300,40,1],[4,-300,500,500,0,-12,1]]
      """)
    let lines = FrameCommand.describe(time: 1_762_300_712.4, asked: 1_762_300_700, context: nil, events: events)
    XCTAssertTrue(lines[0].contains("time 1762300712.400"))
    XCTAssertTrue(lines[0].contains("12 s away"))
    XCTAssertEqual(Array(lines.dropFirst(2)), [
      "  2.4 s before: double click at 100, 200 on AXButton Send",
      "  0.9 s before: single right click at 300, 40",
      "  0.3 s before: scrolled down at 500, 500",
    ])
    XCTAssertEqual(FrameCommand.describe(time: 1, asked: 1, context: nil, events: []).last, "Mouse: no movement in the 6 s before.")
    XCTAssertEqual(FrameCommand.describe(time: 1, asked: 1, context: nil, events: nil).count, 1)
  }

  /// The trail drawn on a frame keeps its size, and changes pixels where the pointer went (and not elsewhere).
  @MainActor
  func testDrawsTheTrailOnTheFrame() throws {
    _ = NSApplication.shared
    let w = 2880, h = 1800
    let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(gray: 0.2, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let frame = try XCTUnwrap(ctx.makeImage())
    let events = (0...40).map { i in InputRecorder.StoredEvent(kind: .move, ms: -2000 + i * 50, x: 400 + Double(i) * 50, y: 900) }
    let drawn = try XCTUnwrap(FrameCommand.withTrail(frame, events: events))
    XCTAssertEqual(drawn.width, w)
    XCTAssertEqual(drawn.height, h)
    func pixel(_ x: Int, _ y: Int) -> [UInt8] {
      let c = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.draw(drawn, in: CGRect(x: -x, y: -(h - 1 - y), width: w, height: h))
      let p = c.data!.assumingMemoryBound(to: UInt8.self)
      return [p[0], p[1], p[2]]
    }
    let on = pixel(2000, 900), off = pixel(2000, 300)
    XCTAssertEqual(off, [51, 51, 51], "untouched away from the trail")
    XCTAssertGreaterThan(Int(on[2]), Int(on[0]) + 40, "blue where the pointer moved")
    if ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1",
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../build/shots/frame-command.png") as CFURL, "public.png" as CFString, 1, nil) {
      CGImageDestinationAddImage(dest, drawn, nil)
      CGImageDestinationFinalize(dest)
    }
  }

  /// An SVG overlay lands in the frame's pixels; `opticon:frame` is the frame; outside references are refused.
  @MainActor
  func testDrawsAnSVGOverlay() throws {
    _ = NSApplication.shared
    let w = 800, h = 500
    let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // (Left half white, right half black: a blur of the frame shows as grey across the middle.)
    ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
    ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h))
    let frame = try XCTUnwrap(ctx.makeImage())
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 500" width="800" height="500">
        <defs><filter id="b"><feGaussianBlur stdDeviation="30"/></filter><clipPath id="c"><rect x="300" y="300" width="200" height="150"/></clipPath></defs>
        <rect x="40" y="40" width="200" height="100" fill="#ff0000"/>
        <image href="opticon:frame" width="800" height="500" filter="url(#b)" clip-path="url(#c)"/>
      </svg>
      """
    guard case .ok(let drawn) = FrameCommand.withOverlay(frame, svg: Data(svg.utf8), frame: frame) else { return XCTFail("not drawn") }
    func pixel(_ x: Int, _ y: Int) -> [Int] {
      let c = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.draw(drawn, in: CGRect(x: -x, y: -(h - 1 - y), width: w, height: h))
      let p = c.data!.assumingMemoryBound(to: UInt8.self)
      return [Int(p[0]), Int(p[1]), Int(p[2])]
    }
    XCTAssertEqual(pixel(100, 60), [255, 0, 0], "the rectangle where the SVG put it (from the top left)")
    XCTAssertEqual(pixel(100, 400), [255, 255, 255], "the frame elsewhere")
    let mid = pixel(405, 375)
    XCTAssertTrue((40...215).contains(mid[0]), "the frame blurred inside the clip: \(mid)")
    XCTAssertEqual(pixel(405, 100), [0, 0, 0], "not blurred outside it")
    for bad in [#"<svg xmlns="http://www.w3.org/2000/svg"><image href="file:///etc/hosts"/></svg>"#,
                #"<svg xmlns="http://www.w3.org/2000/svg"><image xlink:href="https://example.com/x.png"/></svg>"#,
                #"<svg xmlns="http://www.w3.org/2000/svg"><rect fill="url(/tmp/x.svg#p)"/></svg>"#, "not svg"] {
      guard case .failed = FrameCommand.withOverlay(frame, svg: Data(bad.utf8), frame: frame) else { return XCTFail("accepted: \(bad)") }
    }
  }
}
