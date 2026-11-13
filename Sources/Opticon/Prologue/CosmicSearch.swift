import Foundation

// Search in the history before your recordings: chapter titles and articles, each event, and
// everything written in its window (messages, documents, captions, posts), so the search bar finds
// "Chicxulub" or "What hath God wrought" there too and jumps to it.

extension CosmicPrologue {
  /// Matches for `query`, newest first (like the recordings' results), one per event at most.
  static func search(_ query: String) -> [TextDatabase.SearchHit] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
    guard !words.isEmpty else { return [] }
    var hits: [TextDatabase.SearchHit] = []
    for i in chapters.indices.reversed() {
      let c = chapters[i]
      guard !c.events.isEmpty, i <= lastHistoryChapter else { continue }
      var at = starts[i]
      var positions: [Double] = []
      for e in c.events { positions.append(at + e.weight * unit * 0.5); at += e.weight * unit }
      for k in c.events.indices.reversed() {
        var texts = ["\(c.events[k].when): \(c.events[k].text)"]
        if let a = Artifacts.table[i]?[k] { texts += strings(in: a) + a.searchText }
        if let d = EarlyDialog.table[i]?[k] { texts += d.searchText }
        if i == 0 { texts += BIOSBoot.searchText }
        if SetupAssistant.chapters.contains(i) { texts += SetupAssistant.searchText(i, k) }
        if let n = Artifacts.notifications[i]?[k] { texts.append("\(n.0): \(n.2)") }
        if i == 14 {
          texts += XtinctionApp.posts.filter { $0.stage == k }.map { "\($0.name) \($0.handle): \($0.text)" }
        }
        if case .xtinction(let stage) = Artifacts.table[i]?[k] {
          if stage == XtinctionApp.iceAge { texts += XtinctionApp.posts.filter { $0.stage == stage }.map { "\($0.name) \($0.handle): \($0.text)" } }
          texts += (XtinctionApp.culls[stage] ?? []).map { "\($0.name) \($0.handle)" + ($0.note.map { " · \($0)" } ?? "") }
        }
        if k == 0 { texts += [c.title, c.article] }
        guard let text = texts.first(where: { matches($0, words) }) else { continue }
        let p = positions[k]
        hits.append(TextDatabase.SearchHit(
          segmentPath: "prologue", frameIndex: i * 1000 + k, start: 0, time: 0, app: c.title, window: nil, url: nil,
          snippet: snippet(text, words[0]), matchedContext: false, prologue: p,
          when: yearText(at: p, epochDate: Date())))
        if hits.count >= 60 { return hits }
      }
    }
    return hits
  }

  private static func matches(_ text: String, _ words: [String]) -> Bool {
    words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
  }

  /// Every piece of text inside an artifact (its titles, lines, captions…), skipping picture names.
  private static func strings(in value: Any) -> [String] {
    if let s = value as? String {
      let isKey = s.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil
      return isKey ? [] : [s]
    }
    return Mirror(reflecting: value).children.flatMap { strings(in: $0.value) }
  }

  /// A bit of `text` around the first match, with the match in [brackets] (shown bold).
  private static func snippet(_ text: String, _ word: String) -> String {
    let flat = text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
    guard let r = flat.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) else { return flat }
    let before = flat[..<r.lowerBound].suffix(40), after = flat[r.upperBound...].prefix(60)
    return (before.count == 40 ? "…" : "") + before + "[" + flat[r] + "]" + after + (after.count == 60 ? "…" : "")
  }
}
