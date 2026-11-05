import AppKit
import XCTest
@testable import Opticon

final class RedactionTests: XCTestCase {
  func testDetectsCommonKeyFormats() {
    let secrets = [
      "sk-proj-AbCdEfGhIjKlMnOpQrStUvWx1234",
      "sk-ant-api03-AbCdEfGhIjKlMnOpQrStUvWx",
      "AKIAIOSFODNN7EXAMPLE",
      "ghp_aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789",
      "github_pat_11ABCDEFG0123456789_abcdefghij",
      "xoxb-1234567890-abcdefghij",
      "sk_live_51HabcdefghijklmnOP",
      "AIzaSyA-1234567890abcdefghijklmnopqrstu",
      "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U",
    ]
    for s in secrets {
      XCTAssertTrue(SecretPatterns.containsSecret("key: \(s) end"), s)
      XCTAssertEqual(SecretPatterns.scrub("x \(s) y"), "x [REDACTED] y", s)
    }
  }

  func testGenericAssignmentsRedactOnlyTheValue() {
    XCTAssertEqual(SecretPatterns.scrub("API_KEY=9f8e7d6c5b4a39281706f5e4d3c2b1a0"), "API_KEY=[REDACTED]")
    XCTAssertEqual(SecretPatterns.scrub("password: \"hunter2hunter2hunter2\""), "password: \"[REDACTED]\"")
  }

  func testLeavesOrdinaryTextAlone() {
    for s in ["The quick brown fox", "commit 3f2a9c1e8b7d6f5a4b3c2d1e0f9a8b7c6d5e4f3a",
              "550e8400-e29b-41d4-a716-446655440000", "token expired, please sign in", "Ask the task-runner"] {
      XCTAssertFalse(SecretPatterns.containsSecret(s), s)
    }
  }

  /// A screen with a key and a normal line: after redaction the key can't be read back, the rest can.
  func testPaintsOverKeysInTheImage() throws {
    let w = 1600, h = 500
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 30, weight: .regular), .foregroundColor: NSColor.black]
    ("export OPENAI_API_KEY=sk-proj-AbCdEfGhIjKlMnOpQrStUvWx1234" as NSString).draw(at: NSPoint(x: 60, y: 330), withAttributes: attrs)
    ("Meeting notes for Thursday" as NSString).draw(at: NSPoint(x: 60, y: 200), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    let image = try XCTUnwrap(rep.cgImage)

    let lines = try TileOCREngine().recognize(image, context: nil)
    XCTAssertTrue(lines.contains { $0.text.contains("sk-proj") }, "OCR should see the key before redaction")
    let rects = Redactor.secretRects(in: image, lines: lines, ax: [])
    XCTAssertFalse(rects.isEmpty)
    let redacted = Redactor.paint(image, rects: rects)

    let after = try TileOCREngine().recognize(redacted, context: nil).map(\.text).joined(separator: " ")
    XCTAssertFalse(after.contains("AbCdEfGh"), after)
    XCTAssertFalse(after.contains("sk-proj"), after)
    XCTAssertTrue(after.contains("Meeting notes"), after)      // the rest is untouched
    XCTAssertTrue(after.contains("OPENAI_API_KEY"), after)     // so is the variable name before the key
  }
}

final class PIIRedactionTests: XCTestCase {
  func testDetectsPII() {
    let pii = [
      "4242 4242 4242 4242", "4111-1111-1111-1111", "5555555555554444", "378282246310005",
      "123-45-6789", "123 45 6789",
      "GB82 WEST 1234 5698 7654 32", "DE89370400440532013000",
    ]
    for s in pii {
      XCTAssertTrue(SecretPatterns.containsSecret("card: \(s) ok", kinds: .pii), s)
      XCTAssertEqual(SecretPatterns.scrub("x \(s) y", kinds: .pii), "x [REDACTED] y", s)
    }
  }

  func testLeavesOrdinaryNumbersAlone() {
    let ok = [
      "4242 4242 4242 4241",            // fails Luhn
      "Order 1234567890123",            // not a card prefix / fails Luhn
      "Call 555-123-4567",              // phone, not SSN
      "000-12-3456", "666-12-3456",     // invalid SSN areas
      "123456789",                      // bare 9 digits
      "Version 10.15.7, build 19H2",
      "2026-11-04 15:30:00",
      "GB82 WEST 1234 5698 7654 33",    // IBAN checksum wrong
      "ISBN 978-3-16-148410-0",
      "1.5555555555554444",             // a decimal, not a card
    ]
    for s in ok { XCTAssertFalse(SecretPatterns.containsSecret(s, kinds: .pii), s) }
  }

  func testKindsAreIndependent() {
    XCTAssertFalse(SecretPatterns.containsSecret("4242 4242 4242 4242", kinds: .secrets))
    XCTAssertFalse(SecretPatterns.containsSecret("AKIAIOSFODNN7EXAMPLE", kinds: .pii))
    XCTAssertEqual(SecretPatterns.scrub("AKIAIOSFODNN7EXAMPLE 123-45-6789", kinds: .pii), "AKIAIOSFODNN7EXAMPLE [REDACTED]")
  }

  func testPaintsOverCardNumber() throws {
    let w = 1600, h = 400
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black]
    ("Card number 4242 4242 4242 4242" as NSString).draw(at: NSPoint(x: 60, y: 250), withAttributes: attrs)
    ("Billing address on file" as NSString).draw(at: NSPoint(x: 60, y: 120), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    let image = try XCTUnwrap(rep.cgImage)
    let lines = try TileOCREngine().recognize(image, context: nil)
    let rects = Redactor.secretRects(in: image, lines: lines, ax: [], kinds: .pii)
    XCTAssertFalse(rects.isEmpty)
    let after = try TileOCREngine().recognize(Redactor.paint(image, rects: rects), context: nil).map(\.text).joined(separator: " ")
    XCTAssertFalse(after.contains("4242"), after)
    XCTAssertTrue(after.contains("Card number"), after)
    XCTAssertTrue(after.contains("Billing address"), after)
  }
}
