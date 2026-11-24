import Foundation

/// Numbers as the speech recognizer writes them, made readable. It writes what's said as digits, plurals too: "billions
/// of words" came out "1000000000s of words", "thousands" "1000s". Those are written out again ("billions",
/// "hundreds of thousands"); round numbers of a million and more read "3 million"; and other long numbers get their
/// thousands separated ("25,000"). Decades and centuries ("the 90s", "the 1800s", "the 2000s") are left as they are,
/// as are times, decimals and anything joined to letters.
enum SpokenNumbers {
  static func tidy(_ text: String) -> String {
    guard text.contains(where: \.isNumber) else { return text }
    var s = text
    // "1000s" → "thousands": a one and zeros, plural (not "2000s": a decade; not "10s" unless "of" follows).
    s = replace(s, #"(?<![\d.,:$£€])1(0{1,12})s\b(\s+of\b)?"#) { m in
      let zeros = m[1].count, of = m[2]
      guard zeros >= 2 || !of.isEmpty, let name = plural(zeros) else { return nil }
      return name + of
    }
    // "3000000" → "3 million" (round, a million and more).
    s = replace(s, #"(?<![\d.,:])([1-9]\d{0,2})(0{6}|0{9}|0{12})(?![\d.,:]\d|\d|s\b)"#) { m in
      let unit = [6: "million", 9: "billion", 12: "trillion"][m[2].count]!
      return "\(m[1]) \(unit)"
    }
    // "25000" → "25,000" (five digits or more, not a decimal's or a time's).
    s = replace(s, #"(?<![\d.,:])\d{5,}(?![\d]|[.,:]\d)"#) { m in
      let digits = Array(m[0])
      var out = ""
      for (i, d) in digits.enumerated() {
        if i > 0, (digits.count - i) % 3 == 0 { out += "," }
        out.append(d)
      }
      return out
    }
    return s
  }

  /// "hundreds" for two zeros, "thousands" for three, … "tens of billions" for ten.
  private static func plural(_ zeros: Int) -> String? {
    let units = [(12, "trillions"), (9, "billions"), (6, "millions"), (3, "thousands"), (2, "hundreds"), (1, "tens")]
    guard let (n, name) = units.first(where: { zeros >= $0.0 }) else { return nil }
    switch zeros - n {
    case 0: return name
    case 1: return "tens of " + name
    case 2 where n >= 3: return "hundreds of " + name
    default: return nil
    }
  }

  /// Each match of `pattern` replaced by what `with` gives for its groups (nil: left as it was).
  private static func replace(_ s: String, _ pattern: String, with: ([String]) -> String?) -> String {
    guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
    let ns = s as NSString
    var out = "", last = 0
    for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
      let groups = (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
      guard let r = with(groups) else { continue }
      out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + r
      last = m.range.location + m.range.length
    }
    return out + ns.substring(from: last)
  }
}
