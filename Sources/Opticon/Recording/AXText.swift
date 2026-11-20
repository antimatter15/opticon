import AppKit
import ApplicationServices
import Foundation

/// A piece of on-screen text read through the Accessibility API.
struct AXTextItem: Sendable, Codable, Equatable {
  let text: String
  /// Normalized to the captured display, top-left origin.
  let rect: CGRect
  /// A control's label (button, tab…) rather than text drawn on screen: icon-only buttons have
  /// labels like "Back" that aren't visible, so labels only ever correct OCR, never add lines.
  var isLabel: Bool = false
}

// MARK: - Reading

/// Reads the visible text of the frontmost app's windows through Accessibility, with positions.
/// Bounded in time and element count; never reads secure (password) fields.
enum AXTextReader {
  /// Injectable transport for traversal/privacy tests; the live transport uses one IPC per batch.
  struct Access {
    var value: (AXUIElement, String) -> AnyObject? = AX.value
    var values: (AXUIElement, [String]) -> [String: AnyObject] = AX.values
    var textInRange: (AXUIElement, AnyObject) -> String? = { element, range in
      var result: AnyObject?
      guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                       range, &result) == .success else { return nil }
      return result as? String
    }
    /// The windows on screen, front to back (`CGWindowListCopyWindowInfo`): which are, and what's over each.
    var onScreen: () -> [(id: CGWindowID, rect: CGRect)] = AXTextReader.onScreenWindows
    /// Whether an overview the Dock draws covers a display (Mission Control, App Exposé, Launchpad): windows are
    /// shown shrunk and moved then, where their Accessibility text says they are at full size.
    var overview: (CGRect) -> Bool = AXTextReader.overviewShowing
    /// A window element's number (as in the window list), nil if it can't be read.
    var windowID: (AXUIElement) -> CGWindowID? = WebsiteGuard.windowID(of:)
    func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
      (value(element, name) as? [AXUIElement]) ?? []
    }
  }

  static let maxElements = 1500
  static let maxTextLength = 4000

  private static let labelRoles: Set<String> = [
    "AXButton", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCheckBox", "AXLink", "AXTab",
    "AXMenuBarItem", "AXMenuItem", "AXDisclosureTriangle",
  ]

  /// `display` is the captured display's bounds in global (top-left origin) coordinates.
  /// `skipWindows`: windows left out of the screenshot (e.g. an excluded website); their text isn't read.
  static func read(pid: pid_t, display: CGRect, skipWindows: Set<CGWindowID> = [], access: Access = Access()) -> [AXTextItem] {
    let budget: TimeInterval = 0.2
    let deadline = Date().addingTimeInterval(budget)
    // (In an overview nothing is where Accessibility puts it: OCR alone.)
    if access.overview(display) { return [] }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.05)
    var out: [AXTextItem] = []
    var windows = access.elements(app, kAXWindowsAttribute)
    if !skipWindows.isEmpty {
      // A window whose ID can't be read might be a hidden one: skip it too.
      windows = windows.filter { w in access.windowID(w).map { !skipWindows.contains($0) } ?? false }
    }
    // Only what's on screen: a window an app lists that isn't (on another Space, ordered out) or is under others
    // (iTerm2's updater, behind its terminal), and the parts of a window that others cover, aren't what was seen.
    // Each window keeps the windows over it; one whose number can't be read is taken as it is.
    let shown = access.onScreen()
    var over: [[CGRect]] = []
    windows = windows.filter { w in
      guard let id = access.windowID(w) else { over.append([]); return true }
      guard let at = shown.firstIndex(where: { $0.id == id }) else { return false }
      over.append(shown[..<at].map(\.rect))
      return true
    }
    var queue: [(AXUIElement, Int, CGRect?, Int)] = windows.enumerated().map { ($1, 0, nil, $0) }
    var visited = 0
    while !queue.isEmpty, visited < maxElements, Date() < deadline {
      let (el, depth, clip, window) = queue.removeFirst()
      visited += 1
      // Values and children are deliberately absent until the secure-field check has passed.
      let metadata = access.values(el, [kAXRoleAttribute, kAXSubroleAttribute, "AXFrame"])
      let role = metadata[kAXRoleAttribute] as? String ?? ""
      let subrole = metadata[kAXSubroleAttribute] as? String
      if subrole == "AXSecureTextField" || role == "AXSecureTextField" { continue }  // never read passwords
      guard let frame = frame(of: el, metadata: metadata, access: access) else {
        if depth < 60 { queue += access.elements(el, kAXChildrenAttribute).map { ($0, depth + 1, clip, window) } }
        continue
      }
      // Clip to the enclosing window / scroll area so scrolled-away content isn't taken as visible.
      var visible = frame
      if let clip { visible = visible.intersection(clip) }
      guard !visible.isNull, visible.width > 1, visible.height > 1, visible.intersects(display) else { continue }
      let nextClip: CGRect? = (role == "AXWindow" || role == "AXScrollArea") ? visible : clip

      var text: String?
      var descend = true
      var isLabel = false
      switch role {
      case "AXStaticText", "AXHeading":
        let content = access.values(el, [kAXValueAttribute, kAXTitleAttribute])
        text = content[kAXValueAttribute] as? String ?? content[kAXTitleAttribute] as? String
        descend = role == "AXHeading"
      case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField":
        text = visibleText(el, access: access) ?? (access.value(el, kAXValueAttribute) as? String)
        descend = false
      case let r where labelRoles.contains(r):
        text = access.value(el, kAXTitleAttribute) as? String
        if text?.isEmpty ?? true { text = nil }
        isLabel = true
      default:
        break
      }
      // (Under another window: not seen.)
      let covered = text != nil && over[window].contains { $0.contains(CGPoint(x: visible.midX, y: visible.midY)) }
      if !covered, let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count <= maxTextLength {
        out.append(AXTextItem(text: t, rect: normalize(visible, in: display), isLabel: isLabel))
      }
      if descend, depth < 60 { queue += access.elements(el, kAXChildrenAttribute).map { ($0, depth + 1, nextClip, window) } }
    }
    return out
  }

  /// A window of the Dock's covering most of `display` (global top-left): Mission Control, App Exposé or Launchpad.
  static func overviewShowing(_ display: CGRect) -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
    else { return false }
    return list.contains { w in
      guard (w[kCGWindowOwnerName] as? String) == "Dock", let b = w[kCGWindowBounds] as? [String: Any],
            let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
      let shared = rect.intersection(display)
      return !shared.isNull && shared.width * shared.height >= display.width * display.height * 0.9
    }
  }

  /// Windows on screen, front to back, in global top-left coordinates: ordinary ones, floating panels and modal
  /// sheets (levels 0 to 8). Higher ones are left out: utilities' overlays often cover the whole screen while
  /// drawing next to nothing there. Transparent ones (alpha near 0) don't hide anything either.
  static func onScreenWindows() -> [(id: CGWindowID, rect: CGRect)] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
    else { return [] }
    return list.compactMap { w in
      guard let id = w[kCGWindowNumber] as? Int, (0...8).contains(w[kCGWindowLayer] as? Int ?? 0), (w[kCGWindowAlpha] as? Double ?? 1) > 0.05,
            let b = w[kCGWindowBounds] as? [String: Any], let rect = CGRect(dictionaryRepresentation: b as CFDictionary)
      else { return nil }
      return (CGWindowID(id), rect)
    }
  }

  /// The visible part of a text field/area (falls back to nil if the app doesn't expose it).
  private static func visibleText(_ el: AXUIElement, access: Access) -> String? {
    guard let range = access.value(el, kAXVisibleCharacterRangeAttribute) else { return nil }
    return access.textInRange(el, range)
  }

  private static func frame(of el: AXUIElement, metadata: [String: AnyObject], access: Access) -> CGRect? {
    if let v = metadata["AXFrame"], CFGetTypeID(v) == AXValueGetTypeID() {
      var r = CGRect.zero
      if AXValueGetValue(v as! AXValue, .cgRect, &r) { return r }
    }
    let geometry = access.values(el, [kAXPositionAttribute, kAXSizeAttribute])
    guard let p = geometry[kAXPositionAttribute], let s = geometry[kAXSizeAttribute],
      CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
    else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: point, size: size)
  }

  /// `r` (global) as a fraction of `display`'s width and height, from its top-left corner.
  static func normalize(_ r: CGRect, in display: CGRect) -> CGRect {
    CGRect(x: (r.minX - display.minX) / display.width, y: (r.minY - display.minY) / display.height,
           width: r.width / display.width, height: r.height / display.height)
  }
}

/// Accessibility attributes of an element.
enum AX {
  /// Sets how long any Accessibility call waits for an app to answer, once. A timeout set on an app's
  /// element covers only calls on that element; calls on its windows and what's in them go by this one
  /// (by default several seconds, so one stuck app held up every read).
  static func limitWaiting() { _ = limited }
  private static let limited: Void = {
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
  }()

  static func value(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
  }

  static func values(_ el: AXUIElement, _ names: [String]) -> [String: AnyObject] {
    var result: CFArray?
    // No stop-on-error: unsupported AXFrame/subrole must not hide the other attributes.
    guard AXUIElementCopyMultipleAttributeValues(el, names as CFArray, [], &result) == .success,
      let values = result as? [AnyObject], values.count == names.count
    else {
      return Dictionary(uniqueKeysWithValues: names.compactMap { name in value(el, name).map { (name, $0) } })
    }
    return Dictionary(uniqueKeysWithValues: zip(names, values).compactMap { name, value in
      if value is NSNull { return nil }
      if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { return nil }
      return (name, value)
    })
  }

  static func elements(_ el: AXUIElement, _ name: String) -> [AXUIElement] {
    (value(el, name) as? [AXUIElement]) ?? []
  }
}

// MARK: - Merging with OCR

/// Owned by one OCR queue. Compare both text and geometry; identical pixels alone do not imply
/// identical Accessibility text. Cache before scrubbing so privacy-setting changes apply immediately.
final class TextMergeCache {
  private var lastOCR: [TextDatabase.TextBox] = []
  private var lastAX: [AXTextItem] = []
  private var result: [TextDatabase.TextBox]?
  private(set) var merges = 0
  private let alignments = ParagraphAlignmentCache()
  var alignmentComputations: Int { alignments.computations }

  func merge(_ ocr: [TextDatabase.TextBox], _ ax: [AXTextItem]) -> [TextDatabase.TextBox] {
    if let result, ocr == lastOCR, ax == lastAX { return result }
    let boxes = TextMerger.merge(ocr: ocr, ax: ax, alignments: alignments).boxes
    lastOCR = ocr
    lastAX = ax
    result = boxes
    merges += 1
    return boxes
  }
}

/// Alignment depends only on the two strings. Geometry, candidate ordering, live-number handling
/// and adding uncovered AX items are still evaluated for every changed snapshot. Keep matches and
/// misses from the previous/current pass only, with a bound even on unusually text-heavy screens.
final class ParagraphAlignmentCache {
  private struct Key: Hashable { let line: String; let paragraph: String }
  private struct Match { let text: String? }
  private var previous: [Key: Match] = [:]
  private var current: [Key: Match] = [:]
  private var bytes = 0
  private(set) var computations = 0
  private let maxEntries = 256
  private let maxBytes = 2 * 1024 * 1024

  func beginPass() { current.removeAll(keepingCapacity: true); bytes = 0 }
  func endPass() { previous = current }

  func match(line: String, paragraph: String) -> String? {
    let key = Key(line: line, paragraph: paragraph)
    if let match = current[key] { return match.text }
    let match: Match
    if let kept = previous[key] { match = kept }
    else {
      computations += 1
      match = Match(text: TextMerger.alignedSubstring(of: line, in: paragraph))
    }
    let cost = line.utf8.count + paragraph.utf8.count + (match.text?.utf8.count ?? 0)
    if current.count < maxEntries, cost <= maxBytes - bytes {
      current[key] = match
      bytes += cost
    }
    return match.text
  }
}

/// Prefers Accessibility text where it covers the same thing OCR read, keeping OCR's line
/// geometry; adds Accessibility text OCR missed; drops what's redundant.
enum TextMerger {
  struct Result {
    var boxes: [TextDatabase.TextBox]
    var replaced = 0
    var added = 0
  }

  static func merge(ocr: [TextDatabase.TextBox], ax: [AXTextItem], alignments: ParagraphAlignmentCache? = nil) -> Result {
    alignments?.beginPass()
    defer { alignments?.endPass() }
    guard !ax.isEmpty else { return Result(boxes: ocr) }
    var result = Result(boxes: [])
    var usedAX = Set<Int>()
    let margin: CGFloat = 0.004

    for line in ocr {
      let center = CGPoint(x: line.rect.midX, y: line.rect.midY)
      // Accessibility elements containing this line, smallest first.
      let candidates = ax.indices
        .filter { ax[$0].rect.insetBy(dx: -margin, dy: -margin).contains(center) }
        .sorted { ax[$0].rect.width * ax[$0].rect.height < ax[$1].rect.width * ax[$1].rect.height }
      var replacement: String?
      var fromLabel = false
      /// The element taken from: words OCR saw beside it, not in it, are kept (below).
      var source: AXTextItem?
      for i in candidates {
        let item = ax[i]
        // A control's label (a button, a tab) only cleans up what OCR saw of it: a tab's label is its whole title
        // while the tab shows the start of it, and an icon beside a label is read as a stray letter or mark.
        if item.isLabel {
          if let fixed = labelCorrection(ocr: line.text, label: item.text) {
            replacement = fixed
            fromLabel = true
            source = item
            usedAX.insert(i)
            break
          }
          continue
        }
        let singleLine = item.rect.height < line.rect.height * 1.8
        if singleLine, let full = untruncated(line.text, item.text) {
          // On screen "Quarterly revenue mo…", in Accessibility the whole string.
          replacement = full
          usedAX.insert(i)
        } else if singleLine {
          // Text an element holds is what it draws: where the line is the whole element (about as long, and across
          // most of its width), it's taken, however differently OCR read it ("AII" for "All", a Cyrillic "Мас" for
          // "Mac", an ID's l for I). Not something else altogether, nor one that loses digits OCR saw (a counter
          // beside a button whose element holds a description: "Watch 1", "Watch: Participating").
          let ratio = Double(line.text.count) / Double(max(1, item.text.count))
          let across = line.rect.width >= item.rect.width * 0.6
          // (An element longer than the line that has the line in it closely, a wrapped heading say: just that part.)
          let part = ratio < 1 ? alignedSubstring(of: line.text, in: item.text) : nil
          if let part, part.count < item.text.count, similarity(folded(line.text), folded(part)) >= 0.85 {
            replacement = part
            usedAX.insert(i)
          } else if ratio >= 0.6, ratio <= 1.6, across, likely(line.text, isReadAs: item.text) {
            replacement = item.text.replacingOccurrences(of: "\n", with: " ")
            usedAX.insert(i)
          } else if ratio < 0.8 || !across, let match = alignedSubstring(of: line.text, in: item.text), likely(line.text, isReadAs: match) {
            // The element holds more than the line shows (wrapped, scrolled, cut off): only the part OCR saw.
            replacement = match
            usedAX.insert(i)
          }
        } else {
          let match: String?
          if let alignments { match = alignments.match(line: line.text, paragraph: item.text) }
          else { match = alignedSubstring(of: line.text, in: item.text) }
          if let match {
            replacement = match
            usedAX.insert(i)
          }
        }
        if replacement != nil { source = item }
        if replacement != nil { break }
      }
      // Accessibility is read a moment apart from the screenshot: a live number (timer, clock,
      // progress) may have moved on. If only digits differ, keep what was actually on screen.
      if let r = replacement, onlyDigitsDiffer(line.text, r) { replacement = nil }
      // Keep real words OCR saw around the matched text that the element doesn't include
      // (e.g. an "@sol" mention drawn as a separate element); drop lone glyphs like "•" or "~".
      // (Not after a label's correction, which is already all of what OCR saw of the control; nor where the line is
      // inside the element, where what OCR read around the match is the element's own text, read wrong.)
      let beside = source.map { line.rect.minX < $0.rect.minX - 0.01 || line.rect.maxX > $0.rect.maxX + 0.01 } ?? false
      if let r = replacement, !fromLabel, beside { replacement = keepingSurroundingWords(ocr: line.text, replacement: r) }
      if let r = replacement, r != line.text {
        result.replaced += 1
      }
      result.boxes.append(TextDatabase.TextBox(text: replacement ?? line.text, rect: line.rect))
    }

    // Accessibility text OCR didn't produce: add short single-line items that aren't already
    // contained in an overlapping OCR line (e.g. "Edit" inside OCR's "File Edit View").
    var boxTexts: [String]?  // each box's text as compared, made once (when first needed)
    for (i, item) in ax.enumerated() where !usedAX.contains(i) && !item.isLabel {
      guard item.text.count >= 2, item.rect.height >= 0.004, item.text.count <= 200, !item.text.contains("\n"),
        item.rect.minX >= 0, item.rect.minY >= 0, item.rect.maxX <= 1, item.rect.maxY <= 1
      else { continue }
      let lower = normalized(item.text)
      // Only fill places where OCR found nothing: anything overlapping an OCR line is either the
      // same text (redundant) or text the app holds but doesn't show (truncated, scrolled).
      let covered = result.boxes.contains { b in
        b.rect.insetBy(dx: -margin, dy: -margin).intersects(item.rect)
      }
      if covered { continue }
      if boxTexts == nil { boxTexts = result.boxes.map { normalized($0.text) } }
      if boxTexts?.contains(where: { $0.contains(lower) }) == true { continue }
      result.boxes.append(TextDatabase.TextBox(text: item.text, rect: item.rect))
      boxTexts?.append(lower)
      result.added += 1
    }
    return result
  }

  /// Whether OCR's `seen` is likely a reading of `text`: alike once the characters OCR mixes up are made the same
  /// (I, l, 1 and |; O and 0; Cyrillic and Greek letters that look Latin) and what isn't a letter or digit is left
  /// out, and no digit OCR saw is missing from it.
  static func likely(_ seen: String, isReadAs text: String) -> Bool {
    let a = folded(seen), b = folded(text)
    guard !a.isEmpty, !b.isEmpty else { return false }
    let digits = { (s: String) in Set(s.filter(\.isNumber)) }
    guard digits(seen).subtracting(digits(text)).isEmpty || a == b else { return false }
    return similarity(a, b) >= 0.6
  }

  private static let lookAlikes: [Character: Character] = [
    "l": "i", "1": "i", "|": "i", "!": "i", "0": "o",
    // Cyrillic
    "а": "a", "в": "b", "е": "e", "к": "k", "м": "m", "н": "h", "о": "o", "р": "p", "с": "c", "т": "t", "у": "y", "х": "x", "і": "i",
    // Greek
    "α": "a", "β": "b", "ε": "e", "ι": "i", "κ": "k", "ν": "v", "ο": "o", "ρ": "p", "τ": "t", "υ": "u", "χ": "x",
  ]

  static func folded(_ s: String) -> String {
    String(s.lowercased().compactMap { c -> Character? in
      let f = lookAlikes[c] ?? c
      return f.isLetter || f.isNumber ? f : nil
    })
  }

  /// What OCR read of a control (a button, a tab) with its label's help: marks an icon was read as ("•", "-", ":")
  /// gone, a letter an icon was read as gone where the rest is how the label starts, and the characters seen
  /// corrected to the label's (as many as OCR saw: a cut-off tab title stays cut off). Nil if it isn't that label.
  static func labelCorrection(ocr: String, label: String) -> String? {
    func alnum(_ s: Substring) -> Int { s.filter { $0.isLetter || $0.isNumber }.count }
    var tokens = ocr.split(separator: " ")
    while let first = tokens.first, alnum(first) == 0 { tokens.removeFirst() }
    while let last = tokens.last, alnum(last) == 0 { tokens.removeLast() }
    guard !tokens.isEmpty else { return nil }
    var tries = [tokens.joined(separator: " ")]
    if tokens.count > 1, tokens[0].count == 1 { tries.append(tokens.dropFirst().joined(separator: " ")) }
    let marks = CharacterSet(charactersIn: "•·*-–—:;…|")
    var best: (text: String, score: Double)?
    for t in tries {
      if normalized(t) == normalized(label) { return label }
      let seen = t.trimmingCharacters(in: marks.union(.whitespaces))
      guard seen.count >= 2 else { continue }
      // (The label's start about as long as what was seen: its spacing can differ from what OCR read.)
      // (Nearest to OCR's length first, so a tie keeps as many characters as were seen.)
      for n in [seen.count, seen.count - 1, seen.count + 1, seen.count - 2, seen.count + 2] where n >= 1 && n <= label.count {
        let start = String(label.prefix(n)).trimmingCharacters(in: .whitespaces)
        let score = similarity(seen, start)
        if score >= 0.75, score > (best?.score ?? 0) { best = (start, score) }
      }
    }
    return best?.text
  }

  static func keepingSurroundingWords(ocr: String, replacement: String) -> String {
    let o = ocr.split(separator: " ").map(String.init)
    func core(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    let rNorm = Set(normalized(replacement).split(separator: " ").map { core(String($0)) }.filter { !$0.isEmpty })
    guard o.count > 1, !rNorm.isEmpty else { return replacement }
    func isWord(_ s: String) -> Bool { core(s).count >= 2 }
    func matches(_ s: String) -> Bool {
      let w = core(s)
      guard !w.isEmpty else { return false }
      return rNorm.contains(w) || rNorm.contains { similarity($0, w) >= 0.6 || (w.count >= 2 && $0.hasPrefix(w)) }
    }
    var lead: [String] = [], trail: [String] = []
    for w in o { if matches(w) { break }; lead.append(w) }
    for w in o.reversed() { if matches(w) { break }; trail.insert(w, at: 0) }
    guard lead.count + trail.count < o.count else { return replacement }  // nothing matched: leave as is
    let keptLead = lead.filter(isWord), keptTrail = trail.filter(isWord)
    return (keptLead + [replacement] + keptTrail).joined(separator: " ")
  }

  /// If OCR read a truncated string ("Quarterly revenue mo…") and `full` starts the same way,
  /// returns `full`.
  static func untruncated(_ ocr: String, _ full: String) -> String? {
    var t = ocr.trimmingCharacters(in: .whitespaces)
    guard t.hasSuffix("…") || t.hasSuffix("...") || t.hasSuffix("..") else { return nil }
    while let last = t.last, last == "." || last == "…" { t.removeLast() }
    let prefix = normalized(t)
    guard prefix.count >= 4 else { return nil }
    let head = String(normalized(full).prefix(prefix.count))
    return similarity(prefix, head) >= 0.85 ? full.replacingOccurrences(of: "\n", with: " ") : nil
  }

  /// True when the two strings are the same apart from their digits (e.g. "6m 41.6s" / "6m 43.7s").
  static func onlyDigitsDiffer(_ a: String, _ b: String) -> Bool {
    func skeleton(_ s: String) -> String { normalized(s).map { $0.isNumber ? "#" : $0 }.reduce("") { $0 + String($1) } }
    return a != b && a.contains(where: \.isNumber) && skeleton(a) == skeleton(b)
  }

  static func normalized(_ s: String) -> String {
    s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }

  /// 1 - edit distance / longer length, on normalized strings.
  static func similarity(_ a: String, _ b: String) -> Double {
    let x = Array(normalized(a)), y = Array(normalized(b))
    guard !x.isEmpty || !y.isEmpty else { return 1 }
    guard abs(x.count - y.count) <= max(x.count, y.count) / 2 else { return 0 }
    return 1 - Double(levenshtein(x, y)) / Double(max(x.count, y.count))
  }

  static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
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

  /// The part of `text` (a paragraph or editor's contents) that best matches the OCR `line`, by
  /// semi-global alignment, widened to word boundaries. Nil if nothing is close enough.
  static func alignedSubstring(of line: String, in text: String) -> String? {
    let p = Array(line.lowercased()), t = Array(text)
    let tl = Array(text.lowercased())
    guard p.count >= 3, tl.count == t.count, !t.isEmpty else { return nil }
    let n = p.count, m = t.count
    // cost[j] / start[j]: best alignment of p[0..<i] ending at t[j-1]; free start anywhere in t.
    var prevCost = [Int](repeating: 0, count: m + 1), prevStart = Array(0...m)
    var curCost = [Int](repeating: 0, count: m + 1), curStart = [Int](repeating: 0, count: m + 1)
    for i in 1...n {
      curCost[0] = i
      curStart[0] = 0
      for j in 1...m {
        let sub = prevCost[j - 1] + (p[i - 1] == tl[j - 1] ? 0 : 1)
        let del = prevCost[j] + 1      // skip a pattern char
        let ins = curCost[j - 1] + 1   // skip a text char
        if sub <= del && sub <= ins {
          curCost[j] = sub
          curStart[j] = prevStart[j - 1]
        } else if del <= ins {
          curCost[j] = del
          curStart[j] = prevStart[j]
        } else {
          curCost[j] = ins
          curStart[j] = curStart[j - 1]
        }
      }
      swap(&prevCost, &curCost)
      swap(&prevStart, &curStart)
    }
    var bestEnd = 1
    for j in 1...m where prevCost[j] < prevCost[bestEnd] { bestEnd = j }
    let cost = prevCost[bestEnd]
    guard Double(cost) / Double(n) <= 0.3 else { return nil }
    var lo = prevStart[bestEnd], hi = bestEnd
    // Widen to whole words.
    while lo > 0, !t[lo - 1].isWhitespace, !t[lo].isWhitespace { lo -= 1 }
    while hi < m, !t[hi].isWhitespace, hi > 0, !t[hi - 1].isWhitespace { hi += 1 }
    let s = String(t[lo..<hi]).trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? nil : s.replacingOccurrences(of: "\n", with: " ")
  }
}
