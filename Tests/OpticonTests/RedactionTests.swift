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

final class RandomTokenRedactionTests: XCTestCase {
  func testRedactsRandomLookingTokens() {
    let tokens = [
      "Zx8f9QpL2mN7vB4cT6yR1wK3",                          // generic base62
      "8Kd93jfQ0aLm2PzX7vB1nC5tY4uR6eWq",                 // 32 chars
      "key-3ax6xnjp29jd6fds4gc373sgvjxteol0",              // lowercase + digits after a prefix
      "AbCdEf123456GhIjKl789012MnOpQr345678StUv",          // 40, base64-ish
      "dGhpcyBpcyBhIHNlY3JldCB0b2tlbiAxMjM0NTY3OA==",      // base64 with padding
      "shpat_9f8Kq2Lm4Nx7Pz1Rv3Ts6Wy8Ab0Cd5Ef",            // unknown vendor prefix
    ]
    for t in tokens {
      XCTAssertEqual(SecretPatterns.scrub("token \(t) here", kinds: .secrets), "token [REDACTED] here", t)
    }
  }

  func testLeavesOrdinaryLongStringsAlone() {
    let ok = [
      "ThisIsAVeryLongCamelCaseIdentifierName",
      "test_user_2024_records_table_v2_backup",
      "IMG_20261105_142233.jpg",
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",   // SHA-256 (hex)
      "commit 3a2ef5d1c0b9a8f7e6d5c4b3a2f1e0d9c8b7a6f5",                  // git SHA
      "550e8400-e29b-41d4-a716-446655440000",                              // UUID
      "/Users/kevin/Movies/Opticon/2026-11-06/09-05-18.mp4",
      "https://github.com/antimatter15/opticon/pull/new/worktree-agent-search",
      "internationalization-and-localization-guide",
      "com.googlecode.iterm2 com.apple.dt.Xcode",
      "Opticon2026ReleaseNotesForNovember",
      "supercalifragilisticexpialidocious12",
      "Screenshot 2026-11-05 at 11.54.12 PM",
    ]
    for s in ok { XCTAssertFalse(SecretPatterns.containsSecret(s, kinds: .secrets), "\(s) → \(SecretPatterns.scrub(s, kinds: .secrets))") }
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

  func testDetectsContactDetailsAndIDs() {
    // (text, the part that must be redacted)
    let cases: [(String, String)] = [
      ("Email jane.doe+news@example.co.uk today", "jane.doe+news@example.co.uk"),
      ("From: kevin@eponymous.dev", "kevin@eponymous.dev"),
      ("Call (415) 555-0132 now", "(415) 555-0132"),
      ("cell 415-555-0132", "415-555-0132"),
      ("tel +1 415.555.0132", "+1 415.555.0132"),
      ("London +44 20 7946 0958", "+44 20 7946 0958"),
      ("Berlin: +49 (30) 1234567", "+49 (30) 1234567"),
      ("NI number AB 12 34 56 C", "AB 12 34 56 C"),
      ("Connected from 8.8.4.4 at noon", "8.8.4.4"),
      ("DOB: 04/12/1987", "04/12/1987"),
      ("Date of birth 1987-04-12", "1987-04-12"),
      ("Born March 4, 1987 in Ohio", "March 4, 1987"),
      ("Passport No.: X1234567", "X1234567"),
      ("Driver's License # D123-4567-8901", "D123-4567-8901"),
      ("Account number: 000123456789", "000123456789"),
      ("Routing #021000021", "021000021"),
      ("Policy number POL-88812345", "POL-88812345"),
      ("Ship to 1600 Amphitheatre Parkway, Mountain View, CA 94043", "1600 Amphitheatre Parkway"),
    ]
    for (text, secret) in cases {
      let out = SecretPatterns.scrub(text, kinds: .pii)
      XCTAssertFalse(out.contains(secret), "\(text) → \(out)")
      XCTAssertTrue(out.contains("[REDACTED]"), text)
    }
  }

  func testLeavesOtherTextAlone() {
    let ok = [
      "Version 1.2.3 and 10.15.7",
      "Server at 192.168.1.20 and 127.0.0.1",   // private / loopback
      "Released 2026-11-04 at 15:30",
      "Order #12345 shipped",
      "Account settings",                        // a label with no number
      "Account: kevin",                           // no digits
      "Born in 1987",                             // a year, not a date of birth
      "Issue 404 at line 1234",
      "Mountain View, CA 94043",                  // a city and ZIP, no street
      "user@localhost",                           // no domain
      "ratio 3:2, size 1920x1080",
      "+1",
      "Phone: 555-0132",                          // too short
    ]
    for s in ok { XCTAssertFalse(SecretPatterns.containsSecret(s, kinds: .pii), "\(s) → \(SecretPatterns.scrub(s, kinds: .pii))") }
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
