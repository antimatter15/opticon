import CoreGraphics
import Foundation
import os
import Vision

/// Recognizes sensitive text with a few simple patterns: API keys and tokens, and personal
/// information (emails, phone numbers, street addresses, card numbers, Social Security and other
/// national ID numbers, bank details, dates of birth, passport and license numbers, IP addresses).
/// Numbers are checksum-validated where the format has one, and ID numbers without a fixed format
/// only count after a label ("Passport No.:"), to keep ordinary numbers on screen from being blacked out.
enum SecretPatterns {
  struct Kinds: OptionSet, Sendable {
    let rawValue: Int
    /// API keys, access tokens, passwords in `key = value` assignments.
    static let secrets = Kinds(rawValue: 1)
    /// Personally identifiable information: contact details, government and financial ID numbers, …
    static let pii = Kinds(rawValue: 2)
    static let all: Kinds = [.secrets, .pii]
  }

  static let placeholder = "[REDACTED]"

  private struct Pattern {
    let regex: NSRegularExpression
    let kind: Kinds
    var isValid: (String) -> Bool = { _ in true }
  }

  private static func p(_ pattern: String, _ kind: Kinds, valid: @escaping (String) -> Bool = { _ in true }) -> Pattern? {
    (try? NSRegularExpression(pattern: pattern)).map { Pattern(regex: $0, kind: kind, isValid: valid) }
  }

  /// Well-known key formats, generic `api_key = …` style assignments (only the value is matched), and PII.
  private static let patterns: [Pattern] = [
    p(#"\bsk-(?:ant-|proj-)?[A-Za-z0-9_\-]{20,}"#, .secrets),                 // OpenAI / Anthropic
    p(#"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#, .secrets),                            // AWS access key ID
    p(#"\bgh[pousr]_[A-Za-z0-9]{30,}\b"#, .secrets),                           // GitHub tokens
    p(#"\bgithub_pat_[A-Za-z0-9_]{22,}\b"#, .secrets),                         // GitHub fine-grained PAT
    p(#"\bxox[abprs]-[A-Za-z0-9\-]{10,}"#, .secrets),                          // Slack
    p(#"\b(?:sk|rk|pk)_(?:live|test)_[A-Za-z0-9]{16,}\b"#, .secrets),          // Stripe
    p(#"\bAIza[0-9A-Za-z_\-]{35}\b"#, .secrets),                               // Google API key
    p(#"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}"#, .secrets),  // JWT
    // Anything else that looks like a random token (long, mixed letters and digits, high entropy).
    p(#"(?<![A-Za-z0-9_\-+/=])[A-Za-z0-9_\-+/]{24,}={0,2}(?![A-Za-z0-9_\-+/=])"#, .secrets, valid: isRandomToken),
    p(#"(?i)(?<=\b(?:api[_\-]?key|apikey|secret(?:[_\-]?key)?|access[_\-]?token|auth[_\-]?token|token|password|passwd)\b["']?\s{0,3}[:=]\s{0,3}["']?)[A-Za-z0-9_\-\/+=.]{16,}"#, .secrets),
    // Payment card: 13–19 digits, optionally grouped by spaces or dashes; Luhn-checked, known network prefix.
    p(#"(?<![\d.])[3-6]\d{3}(?:[ \-]?\d){9,15}(?![\d.])"#, .pii, valid: isCardNumber),
    // US Social Security number, written with dashes or spaces (not a bare 9-digit number).
    p(#"(?<![\d\-])(?!000|666|9\d\d)\d{3}([\- ])(?!00)\d{2}\1(?!0000)\d{4}(?![\d\-])"#, .pii),
    // IBAN, optionally in groups of four; mod-97 checked.
    p(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,3})?\b"#, .pii, valid: isIBAN),
    // Email address.
    p(#"(?<![\w.%+\-])[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,24}\b"#, .pii),
    // North American phone number, with separators: (415) 555-0132, 415-555-0132, +1 415.555.0132.
    p(#"(?<![\w.+\-/])(?:\+?1[ .\-]?)?(?:\([2-9]\d{2}\)[ .\-]?|[2-9]\d{2}[ .\-])[2-9]\d{2}[ .\-]\d{4}(?![\w\-/]|\.\d)"#, .pii),
    // International phone number written with a +: +44 20 7946 0958, +49 (30) 1234567; 8–15 digits.
    p(#"(?<![\w+])\+[1-9]\d{0,2}(?:[ .\-]?\(?\d{1,5}\)?){2,6}(?![\w\-/])"#, .pii, valid: isInternationalPhone),
    // UK National Insurance number: AB 12 34 56 C.
    p(#"\b[A-CEGHJ-PR-TW-Z][A-CEGHJ-NPR-TW-Z] ?\d{2} ?\d{2} ?\d{2} ?[A-D]\b"#, .pii),
    // Public IPv4 address (not private, loopback or link-local ranges).
    p(#"(?<![\w.])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![\w.])"#, .pii, valid: isPublicIPv4),
    // Date of birth, after a label: "DOB: 04/12/1987", "Date of birth 1987-04-12", "Born March 4, 1987".
    p(#"(?i)(?<=\b(?:dob|d\.o\.b\.?|date of birth|birth ?date|birthday|born(?: on)?)[:\s]{1,3})(?:\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}|\d{4}-\d{2}-\d{2}|[A-Za-z]{3,9}\.? \d{1,2},? \d{4}|\d{1,2} [A-Za-z]{3,9}\.? \d{4})"#, .pii),
    // ID numbers with no fixed format, only after a label: passport, driver's license, bank account and
    // routing numbers, tax IDs, national IDs, medical record and insurance policy numbers.
    p(#"(?i)(?<=\b(?:passport|driver'?s? ?licen[cs]e|licen[cs]e|dl|account|acct|routing|aba|sort code|policy|member|patient|medical record|mrn|nhs|ein|tax ?id|tin|itin|national ?id|id card|social insurance|sin|personal ?id)(?: ?(?:no\.?|number|num|#|id))?[:#\s]{1,3})(?=[A-Z0-9\-]*\d)[A-Z0-9][A-Z0-9\-]{4,19}\b"#, .pii, valid: isLabeledID),
  ].compactMap { $0 }

  /// Street addresses ("1600 Amphitheatre Parkway, Mountain View, CA 94043"), found by the system's
  /// address detector, which knows street, city and postal code layouts.
  private static let addressDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue)
  /// `NSDataDetector` wraps a non-thread-safe `DDScanner`; serialize matches across encode, OCR, and main threads.
  private static let addressLock = NSLock()

  /// Character ranges of sensitive text of the given kinds in `text`.
  static func ranges(in text: String, kinds: Kinds = .all) -> [Range<String.Index>] {
    let key = Seen(text: text, kinds: kinds.rawValue)
    if let known = seen.withLock({ $0.found[key] }) { return known.compactMap { Range($0, in: text) } }
    let found = search(text, kinds: kinds)
    seen.withLock {
      // (Emptied when full: what's on screen now is found again in a frame.)
      if $0.size > 2_000_000 { $0 = ([:], 0) }
      $0.found[key] = found.map { NSRange($0, in: text) }
      $0.size += text.utf16.count + 64
    }
    return found
  }

  /// What was found in text looked at lately. Every line on screen is checked on every frame (and more
  /// than once: to paint it out, then to scrub the text), and nearly all of them were there the frame before.
  private struct Seen: Hashable {
    let text: String
    let kinds: Int
  }
  private static let seen = OSAllocatedUnfairLock<(found: [Seen: [NSRange]], size: Int)>(initialState: ([:], 0))

  private static func search(_ text: String, kinds: Kinds) -> [Range<String.Index>] {
    let ns = NSRange(text.startIndex..., in: text)
    var out: [Range<String.Index>] = []
    for pat in patterns where kinds.contains(pat.kind) {
      for m in pat.regex.matches(in: text, range: ns) {
        guard let r = Range(m.range, in: text), pat.isValid(String(text[r])),
          !out.contains(where: { $0.overlaps(r) })
        else { continue }
        out.append(r)
      }
    }
    if kinds.contains(.pii), let detector = addressDetector {
      let matches = addressLock.withLock { detector.matches(in: text, range: ns) }
      for m in matches {
        guard let r = Range(m.range, in: text), isStreetAddress(m), !out.contains(where: { $0.overlaps(r) }) else { continue }
        out.append(r)
      }
    }
    return out.sorted { $0.lowerBound < $1.lowerBound }
  }

  static func containsSecret(_ text: String, kinds: Kinds = .all) -> Bool { !ranges(in: text, kinds: kinds).isEmpty }

  /// `text` with every match replaced by the placeholder.
  static func scrub(_ text: String, kinds: Kinds = .all) -> String {
    let rs = ranges(in: text, kinds: kinds)
    guard !rs.isEmpty else { return text }
    var out = text
    for r in rs.reversed() { out.replaceSubrange(r, with: placeholder) }
    return out
  }

  static func isCardNumber(_ s: String) -> Bool {
    let digits = s.compactMap(\.wholeNumberValue)
    guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }
    var sum = 0
    for (i, d) in digits.reversed().enumerated() {
      let v = i % 2 == 1 ? d * 2 : d
      sum += v > 9 ? v - 9 : v
    }
    return sum % 10 == 0
  }

  /// A detected address with a street (a house number and street name), not just a city or a ZIP code.
  private static func isStreetAddress(_ m: NSTextCheckingResult) -> Bool {
    guard let street = m.addressComponents?[.street] else { return false }
    return street.contains(where: \.isNumber) && street.contains(where: \.isLetter)
  }

  /// Looks machine-generated rather than written: its longest piece between `_` / `-` separators is
  /// 20+ characters of letters mixed with digits (switching back and forth), with high Shannon entropy.
  /// Pure hex (commit hashes, checksums, UUIDs) is left alone: those are everywhere and aren't secret.
  static func isRandomToken(_ s: String) -> Bool {
    let body = s.trimmingCharacters(in: CharacterSet(charactersIn: "="))
    guard body.count >= 24 else { return false }
    if body.allSatisfy({ $0.isHexDigit || $0 == "-" }) { return false }
    let pieces: [String] = body.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { String($0) }
    guard let piece = pieces.max(by: { $0.count < $1.count }), piece.count >= 20
    else { return false }
    let digits = piece.filter(\.isNumber).count
    let upper = piece.filter(\.isUppercase).count, lower = piece.filter(\.isLowercase).count
    guard digits >= 2, upper + lower >= 8, (upper > 0 && lower > 0) || digits >= 5 else { return false }
    // Letters and digits interleaved, not a word followed by a number ("Opticon2026", a path with a date).
    var switches = 0
    var lastIsDigit: Bool?
    for ch in piece where ch.isLetter || ch.isNumber {
      if let last = lastIsDigit, last != ch.isNumber { switches += 1 }
      lastIsDigit = ch.isNumber
    }
    guard switches >= 4 else { return false }
    // Paths: mostly lowercase words between slashes.
    if piece.hasPrefix("/") || piece.contains("//") { return false }
    return entropy(piece) >= 3.6
  }

  /// Shannon entropy in bits per character.
  static func entropy<S: Sequence>(_ s: S) -> Double where S.Element == Character {
    var counts: [Character: Int] = [:]
    var n = 0
    for ch in s { counts[ch, default: 0] += 1; n += 1 }
    guard n > 0 else { return 0 }
    return counts.values.reduce(0) { acc, c in
      let p = Double(c) / Double(n)
      return acc - p * log2(p)
    }
  }

  static func isInternationalPhone(_ s: String) -> Bool {
    (8...15).contains(s.filter(\.isNumber).count)
  }

  /// Not private (10/8, 172.16/12, 192.168/16), loopback, link-local, unspecified or broadcast.
  static func isPublicIPv4(_ s: String) -> Bool {
    let o = s.split(separator: ".").compactMap { Int($0) }
    guard o.count == 4 else { return false }
    switch (o[0], o[1]) {
    case (0, _), (10, _), (127, _), (169, 254), (192, 168), (255, _): return false
    case (172, 16...31): return false
    default: return o[0] < 224  // not multicast / reserved
    }
  }

  /// A labeled ID value: has a digit, and isn't a plain year or a short count.
  static func isLabeledID(_ s: String) -> Bool {
    let digits = s.filter(\.isNumber).count
    return digits >= 4 && !(s.count == 4 && digits == 4)
  }

  static func isIBAN(_ s: String) -> Bool {
    let compact = s.filter { !$0.isWhitespace }
    guard (15...34).contains(compact.count) else { return false }
    let rearranged = compact.dropFirst(4) + compact.prefix(4)
    var remainder = 0
    for ch in rearranged {
      let v: Int
      if let d = ch.wholeNumberValue, ch.isASCII {
        v = d
      } else if let a = ch.asciiValue, (65...90).contains(a) {
        v = Int(a) - 55
      } else {
        return false
      }
      if v >= 10 {
        remainder = (remainder * 100 + v) % 97
      } else {
        remainder = (remainder * 10 + v) % 97
      }
    }
    return remainder == 1
  }
}

/// Finds secrets on a captured frame and paints them out before the frame is saved.
enum Redactor {
  /// Boxes (normalized, top-left) to black out, given the frame's OCR lines and Accessibility text.
  static func secretRects(in image: CGImage, lines: [TextDatabase.TextBox], ax: [AXTextItem],
                          kinds: SecretPatterns.Kinds = .all) -> [CGRect] {
    var regions: [(rect: CGRect, text: String)] = lines.filter { SecretPatterns.containsSecret($0.text, kinds: kinds) }.map { ($0.rect, $0.text) }
    // Accessibility can hold a key OCR misread; look for it inside that element's area too.
    for item in ax where SecretPatterns.containsSecret(item.text, kinds: kinds) && !regions.contains(where: { $0.rect.intersects(item.rect) }) {
      regions.append((item.rect, item.text))
    }
    var out: [CGRect] = []
    for region in regions {
      let exact = exactRects(in: image, region: region.rect, kinds: kinds)
      if exact.isEmpty {
        // Couldn't pin it down: estimate from character positions, generously.
        out += estimatedRects(line: region.text, rect: region.rect, kinds: kinds)
      } else {
        out += exact
      }
    }
    return out
  }

  /// Re-reads one region and returns the exact boxes of secrets in it.
  private static func exactRects(in image: CGImage, region: CGRect, kinds: SecretPatterns.Kinds) -> [CGRect] {
    let r = TileOCREngine.clampToUnit(region.insetBy(dx: -0.01, dy: -region.height * 0.3))
    guard r.width > 0, r.height > 0 else { return [] }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    let roi = CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    request.regionOfInterest = roi
    guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return [] }
    var out: [CGRect] = []
    for obs in request.results ?? [] {
      guard let c = obs.topCandidates(1).first else { continue }
      let str = c.string
      for range in SecretPatterns.ranges(in: str, kinds: kinds) {
        guard var box = try? c.boundingBox(for: range)?.boundingBox else { continue }
        // Vision boxes whole words. If the key is only part of a word ("API_KEY=sk-…"), take the
        // key's share of the word's box by character position, with about a character of slack.
        var lo = range.lowerBound, hi = range.upperBound
        while lo > str.startIndex, !str[str.index(before: lo)].isWhitespace { lo = str.index(before: lo) }
        while hi < str.endIndex, !str[hi].isWhitespace { hi = str.index(after: hi) }
        let wordLen = str.distance(from: lo, to: hi)
        let wordBox = (try? c.boundingBox(for: lo..<hi)?.boundingBox) ?? box
        // Only slice if Vision gave back the whole word's box (not already the key's own box).
        if wordLen > str.distance(from: range.lowerBound, to: range.upperBound),
          abs(box.width - wordBox.width) < wordBox.width * 0.1
        {
          let start = CGFloat(str.distance(from: lo, to: range.lowerBound)), len = CGFloat(str.distance(from: range.lowerBound, to: range.upperBound))
          let unit = box.width / CGFloat(wordLen)
          let x0 = max(box.minX, box.minX + (start - 1) * unit)
          box = CGRect(x: x0, y: box.minY, width: min(box.maxX - x0, (len + 2) * unit), height: box.height)
        }
        let full = CGRect(x: roi.minX + box.minX * roi.width, y: roi.minY + box.minY * roi.height,
                          width: box.width * roi.width, height: box.height * roi.height)
        out.append(CGRect(x: full.minX, y: 1 - full.maxY, width: full.width, height: full.height))
      }
    }
    return out
  }

  private static func estimatedRects(line: String, rect: CGRect, kinds: SecretPatterns.Kinds) -> [CGRect] {
    let n = CGFloat(max(1, line.count))
    return SecretPatterns.ranges(in: line, kinds: kinds).map { r in
      let start = CGFloat(line.distance(from: line.startIndex, to: r.lowerBound))
      let len = CGFloat(line.distance(from: r.lowerBound, to: r.upperBound))
      // Pad by a few characters each side: proportional estimates are rough.
      let pad = 3 * rect.width / n
      return CGRect(x: rect.minX + rect.width * start / n - pad, y: rect.minY,
                    width: rect.width * len / n + 2 * pad, height: rect.height)
    }
  }

  /// `image` with black boxes over `rects` (normalized, top-left), slightly padded.
  static func paint(_ image: CGImage, rects: [CGRect]) -> CGImage {
    guard !rects.isEmpty else { return image }
    let w = image.width, h = image.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
    else { return image }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    for r in rects {
      let px = CGRect(x: r.minX * CGFloat(w), y: (1 - r.maxY) * CGFloat(h), width: r.width * CGFloat(w), height: r.height * CGFloat(h))
        .insetBy(dx: -3, dy: -2)
      ctx.fill(px)
    }
    return ctx.makeImage() ?? image
  }
}
