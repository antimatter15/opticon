import CoreGraphics
import Foundation

/// Finds a page's address among a frame's text (a browser's address bar), for clicking it in Playback.
enum PageLink {
  /// The address as an address bar shows it: no scheme, "www." or trailing slash, lowercase, no spaces.
  static func normalized(_ s: String) -> String {
    // (OCR reads the address bar's site icon as a stray symbol before it: "° google.com/…".)
    var t = String(s.lowercased().filter { !$0.isWhitespace }.drop { !$0.isLetter && !$0.isNumber })
    for prefix in ["https://", "http://", "www."] where t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
    while t.hasSuffix("/") { t.removeLast() }
    return t
  }

  /// The box of the text that is the page's address: within a small edit distance of it (OCR misreads a
  /// few characters), or a start of it address bars shorten to (at least the host). With `rough` (text read
  /// by fast, low-power OCR), a garbled address counts too: anywhere near the top of the frame if it's
  /// mostly right, and with only a minority of its letters right at the address bar's own spot in the front
  /// `window` (normalized, the frame's) — on fast-read frames the address there differed from its own URL by
  /// a median 39% of characters and from other sites' by at least 73%. Text read at full quality has to
  /// match closely (a cleanly read address that differs is another page). Text at the address bar's spot
  /// wins, then the closest match, then the one nearest the top. Nil if nothing matches.
  static func find(in boxes: [TextDatabase.TextBox], url: String, rough: Bool = false, window: CGRect? = nil) -> CGRect? {
    let target = normalized(url)
    guard target.count >= 4 else { return nil }
    let host = normalized(URL(string: url)?.host ?? "")
    var best: (rect: CGRect, key: (Int, Double, Double))?
    for b in boxes {
      let text = normalized(b.text)
      guard text.count >= 4 else { continue }
      // (A front window too small to be the browser's, like a download or find bar, says nothing.)
      let atSpot = window.map { $0.height > 0.3 && inAddressBar(b.rect, window: $0) } ?? false
      let score: Double
      let distance = levenshtein(text, target)
      if text.contains("."), distance <= max(2, target.count / 6) {
        score = Double(distance) / Double(target.count)  // the whole address, near enough
      } else if text.contains("."), text.count >= max(host.count, 6),
        target.hasPrefix(text) || target.hasPrefix(String(text.dropLast(1)))
      {
        score = 0.5  // the address shortened (or cut off with "…")
      } else if text.contains("."), text.count >= max(host.count, 12), text.count < target.count,
        levenshtein(text, String(target.prefix(text.count))) <= max(2, text.count / 8)
      {
        score = 0.55  // the address shortened, with a few characters misread (long searches)
      } else if text.contains("."), target.count >= host.count, !host.isEmpty, text.hasPrefix(target + "/") {
        score = 0.6  // the address bar already further along the site (x.com → x.com/home)
      } else if rough, atSpot, let ratio = roughDistance(text, target), ratio <= 0.6 {
        score = 0.7 + ratio  // garbled, but where the address bar is
      } else if rough, b.rect.minY < 0.2, let ratio = roughMatch(text, target), ratio <= 0.45 {
        // Fast (low-power) OCR garbles it ("ywube.¢¢mlwateh?wkrn09rmSFM" for youtube.com/watch?v=km09rm5FMj4)
        // but keeps its shape: near the top of the frame, about the right length, mostly the same characters.
        score = 0.8 + ratio
      } else {
        continue
      }
      let key = (atSpot ? 0 : 1, score, Double(b.rect.minY))
      if best == nil || key < best!.key { best = (b.rect, key) }
    }
    return best?.rect
  }

  /// Where browsers put the address: the top of the front window (Chrome's text starts ~4.7% of the window's
  /// height down and ~10% across; Safari's is centered), as fractions of the window.
  static func inAddressBar(_ r: CGRect, window w: CGRect) -> Bool {
    guard w.width > 0, w.height > 0 else { return false }
    let y = (r.minY - w.minY) / w.height, x = (r.minX - w.minX) / w.width
    return (0.03...0.07).contains(y) && (0.03...0.6).contains(x)
  }

  /// The share of characters that differ between `text` (fast OCR's usual confusions undone) and `target`.
  static func roughDistance(_ text: String, _ target: String) -> Double? {
    let t = String(text.map { confusions[$0] ?? $0 })
    guard t.count >= 4 else { return nil }
    return Double(levenshtein(t, target)) / Double(max(t.count, target.count))
  }

  /// Characters fast OCR tends to read for others in an address.
  private static let confusions: [Character: Character] = [
    "¢": "c", "©": "c", "$": "s", "§": "s", "|": "l", "!": "l", "è": "e", "é": "e", "ê": "e", "ë": "e",
    "à": "a", "á": "a", "ò": "o", "ó": "o", "ö": "o", "ü": "u", "ù": "u", "ì": "i", "í": "i", "¥": "y", "*": "w",
  ]

  /// The share of `text` that differs from `target` once fast OCR's usual confusions are undone, if their
  /// lengths are close enough to be the same address.
  static func roughMatch(_ text: String, _ target: String) -> Double? {
    let t = String(text.map { confusions[$0] ?? $0 })
    let ratio = Double(t.count) / Double(target.count)
    guard t.count >= 8, ratio > 0.6, ratio < 1.4 else { return nil }
    return Double(levenshtein(t, target)) / Double(max(t.count, target.count))
  }

  /// Edits (insertions, deletions, substitutions) to turn `a` into `b`.
  static func levenshtein(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
    for i in 1...a.count {
      cur[0] = i
      for j in 1...b.count {
        cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
      }
      swap(&prev, &cur)
    }
    return prev[b.count]
  }
}
