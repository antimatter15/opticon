import CoreGraphics
import Foundation
import Vision

/// Recognizes sensitive text with a few simple patterns: API keys and tokens, and personal
/// information (card numbers, Social Security numbers, IBANs). Numbers are checksum-validated
/// where the format has one, to keep ordinary numbers on screen from being blacked out.
enum SecretPatterns {
  struct Kinds: OptionSet, Sendable {
    let rawValue: Int
    /// API keys, access tokens, passwords in `key = value` assignments.
    static let secrets = Kinds(rawValue: 1)
    /// Personally identifiable information: payment cards, US SSNs, IBANs.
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
    p(#"(?i)(?<=\b(?:api[_\-]?key|apikey|secret(?:[_\-]?key)?|access[_\-]?token|auth[_\-]?token|token|password|passwd)\b["']?\s{0,3}[:=]\s{0,3}["']?)[A-Za-z0-9_\-\/+=.]{16,}"#, .secrets),
    // Payment card: 13–19 digits, optionally grouped by spaces or dashes; Luhn-checked, known network prefix.
    p(#"(?<![\d.])[3-6]\d{3}(?:[ \-]?\d){9,15}(?![\d.])"#, .pii, valid: isCardNumber),
    // US Social Security number, written with dashes or spaces (not a bare 9-digit number).
    p(#"(?<![\d\-])(?!000|666|9\d\d)\d{3}([\- ])(?!00)\d{2}\1(?!0000)\d{4}(?![\d\-])"#, .pii),
    // IBAN, optionally in groups of four; mod-97 checked.
    p(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,3})?\b"#, .pii, valid: isIBAN),
  ].compactMap { $0 }

  /// Character ranges of sensitive text of the given kinds in `text`.
  static func ranges(in text: String, kinds: Kinds = .all) -> [Range<String.Index>] {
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

  static func isIBAN(_ s: String) -> Bool {
    let compact = s.filter { !$0.isWhitespace }
    guard (15...34).contains(compact.count) else { return false }
    let rearranged = compact.dropFirst(4) + compact.prefix(4)
    var remainder = 0
    for ch in rearranged {
      guard let v = ch.wholeNumberValue ?? (ch.isLetter ? Int(ch.asciiValue ?? 0) - 55 : nil) else { return false }
      for digit in String(v) { remainder = (remainder * 10 + digit.wholeNumberValue!) % 97 }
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
