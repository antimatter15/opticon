import Foundation

/// A named transcript (`meetings`): a span of captions with a title and a summary, set by Refine
/// Transcript. Where there's none, a transcript is a stretch of speech with no long gap in it.
struct Meeting: Sendable, Equatable, Identifiable {
  var id: Int64 = 0
  var start: TimeInterval
  /// nil: still going on. It ends where its speech next pauses for long (`Transcripts.maxGap`).
  var end: TimeInterval?
  var title: String?
  /// JSON `{"blocks": […]}`, like an agent's answer.
  var summary: String?
  /// The agent task that set it (`agent_tasks.id`).
  var task: String?
  /// What it is: people talking with the user, or something they listened to.
  var kind: Kind?

  enum Kind: String, Sendable, CaseIterable {
    /// A meeting or call the user was in (or a conversation in the room).
    case call
    case video
    /// A lecture, talk, class or presentation.
    case lecture
    /// A podcast, radio show or audiobook.
    case podcast
    case other

    /// From what an agent wrote ("Meeting", "talk", "YouTube video"…); nil if it's none of these.
    init?(loosely raw: String) {
      let s = raw.lowercased()
      if let k = Kind(rawValue: s) { self = k; return }
      if ["meeting", "conversation", "interview call", "standup", "1:1"].contains(where: s.contains) { self = .call }
      else if ["lecture", "talk", "class", "presentation", "seminar", "keynote"].contains(where: s.contains) { self = .lecture }
      else if ["podcast", "radio", "audiobook"].contains(where: s.contains) { self = .podcast }
      else if ["video", "movie", "film", "stream", "show"].contains(where: s.contains) { self = .video }
      else { return nil }
    }

    /// Its symbol in the transcript's header.
    var symbol: String {
      switch self {
      case .call: return "person.2.wave.2"
      case .video: return "play.rectangle"
      case .lecture: return "graduationcap"
      case .podcast: return "mic"
      case .other: return "captions.bubble"
      }
    }
  }
}

/// A day's captions as transcripts: each meeting's lines, and between them stretches of speech with no
/// gap over `maxGap`.
enum Transcripts {
  /// A pause this long ends a transcript that isn't a meeting (and a meeting still going on).
  static let maxGap: TimeInterval = 120

  struct Transcript: Equatable {
    var lines: [Caption]
    var meeting: Meeting?
  }

  /// Where each meeting ends: its end, or for one still going on, where its speech pauses for `maxGap`
  /// (and at the latest where the next meeting starts).
  static func ends(_ lines: [Caption], meetings: [Meeting], maxGap: TimeInterval = maxGap) -> [TimeInterval] {
    let sorted = meetings.sorted { $0.start < $1.start }
    return sorted.indices.map { k in
      let m = sorted[k]
      let next = k + 1 < sorted.count ? sorted[k + 1].start : .infinity
      if let end = m.end { return end }
      guard var i = lines.firstIndex(where: { mid($0) >= m.start }) else { return m.start }
      // (It hasn't started talking yet when the first line after its start is long after it.)
      if lines[i].start - m.start > maxGap { return m.start }
      while i + 1 < lines.count, lines[i + 1].start - lines[i].end <= maxGap, mid(lines[i + 1]) < next { i += 1 }
      return min(next, lines[i].end)
    }
  }

  /// `lines` (sorted by start) split into transcripts, in order. A line goes to the meeting its middle is in.
  static func split(_ lines: [Caption], meetings: [Meeting], maxGap: TimeInterval = maxGap) -> [Transcript] {
    let sorted = meetings.sorted { $0.start < $1.start }
    let ends = ends(lines, meetings: sorted, maxGap: maxGap)
    func meeting(of c: Caption) -> Int? {
      let t = mid(c)
      // (The latest one that has started: meetings shouldn't overlap, but if they do, the newer one wins.)
      return sorted.indices.last { sorted[$0].start <= t && t <= ends[$0] }
    }
    var out: [Transcript] = []
    var current: (lines: [Caption], meeting: Int?)?
    func close() {
      if let c = current, !c.lines.isEmpty { out.append(Transcript(lines: c.lines, meeting: c.meeting.map { sorted[$0] })) }
      current = nil
    }
    for c in lines {
      let m = meeting(of: c)
      if let cur = current, cur.meeting == m,
        m != nil || (cur.lines.last.map { c.start - $0.end <= maxGap } ?? true)
      {
        current!.lines.append(c)
      } else {
        close()
        current = ([c], m)
      }
    }
    close()
    return out
  }

  /// The transcript around `time`: the one with the first line that hasn't ended by then (or the last one).
  static func around(_ time: TimeInterval, lines: [Caption], meetings: [Meeting], maxGap: TimeInterval = maxGap) -> Transcript? {
    guard let i = lines.firstIndex(where: { $0.end >= time - 0.5 }) ?? lines.indices.last else { return nil }
    let all = split(lines, meetings: meetings, maxGap: maxGap)
    var seen = 0
    for t in all {
      seen += t.lines.count
      if i < seen { return t }
    }
    return all.last
  }

  private static func mid(_ c: Caption) -> TimeInterval { (c.start + c.end) / 2 }
}
