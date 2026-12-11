import AVFoundation
import AppKit
import Foundation
import Speech
import os

/// A line of transcribed speech and when it was said.
struct Caption: Sendable, Equatable, Identifiable {
  /// Where the speech came from: what the Mac played, or the microphone during a meeting.
  enum Source: String, Sendable { case system, microphone }
  /// What transcribed it: Apple's newer SpeechAnalyzer model (macOS 26+) or the older recognizer.
  enum Engine: String, Sendable { case speechTranscriber = "SpeechTranscriber", sfSpeechRecognizer = "SFSpeechRecognizer" }

  var start: TimeInterval   // Unix seconds
  var end: TimeInterval
  var text: String
  var source: Source = .system
  /// Nil when unknown (read back from a row that didn't say).
  var engine: Engine? = nil
  /// Who was speaking, as a unit-length voice embedding: 128 numbers (PLDA space, from
  /// `SpeakerDiarizer`) or, read back from lines older than it, 256 (raw WeSpeaker). Only embeddings of the
  /// same length can be compared. Nil if unknown.
  var embedding: [Float]? = nil
  /// The speaker's number (`SpeakerTracker`): lines with the same number were matched to the same voice.
  /// Nil when unknown (too little speech, or speaker changes off).
  var speaker: Int? = nil
  /// Who was speaking, by name: given in the transcript by the user (ground truth), or by an agent
  /// (Refine Transcript). Nil if nobody named this line (a name may still be suggested: `SpeakerNames`).
  var speakerName: String? = nil
  var speakerNameSource: NameSource? = nil
  /// What speech recognition heard, when an agent has since refined `text` (Refine Transcript).
  var originalText: String? = nil
  /// The agent task that refined it (`agent_tasks.id`): its answer is the transcript's summary.
  var refineTask: String? = nil
  /// The apps the sound came from (bundle IDs): for what the Mac played, the apps playing then; for the
  /// microphone, the apps recording from it then (other than Opticon; Opticon alone when it was recording by itself,
  /// from Start Microphone). Nil when unknown (lines from before this was kept).
  var apps: [String]? = nil
  /// For the microphone, the name of the one it was recorded from ("MacBook Air Microphone"). Nil for what the Mac
  /// played, and when unknown (lines from before this was kept).
  var microphone: String? = nil
  /// The database rows this line is (several when lines are shown merged); empty before it's stored.
  var rowIDs: [Int64] = []
  /// Still being said: what's been heard of it so far, shown in an open transcript and never stored
  /// (the finished line replaces it; `LiveCaptions`).
  var isLive = false
  /// Sung, not said: music was playing through most of it (`sounds`; `markingMusic`). Shown, never stored.
  var isMusic = false
  var id: String { "\(start)-\(source.rawValue)" }

  enum NameSource: String, Sendable { case user, agent }

  /// An agent refined this line (Refine Transcript).
  var isRefined: Bool { originalText != nil || refineTask != nil }

  /// `lines` with `isMusic` set from what the sound classifier heard then (from the same source): music or
  /// singing through at least half of a line, unless it was speech through half of it too and nobody was
  /// singing (talk over music: a podcast's music bed, a video's soundtrack).
  static func markingMusic(_ lines: [Caption], sounds: [SoundSpan]) -> [Caption] {
    guard !sounds.isEmpty else { return lines }
    // Each kind's stretches from each source, joined where they overlap (different labels can), in order: a line's
    // share of them is then found by a binary search, not by looking through every stretch for every line.
    var unions: [(source: Caption.Source, labels: Set<String>, spans: [(start: Double, end: Double)])] = []
    func union(_ source: Caption.Source, _ labels: Set<String>) -> [(start: Double, end: Double)] {
      if let u = unions.first(where: { $0.source == source && $0.labels == labels }) { return u.spans }
      var out: [(start: Double, end: Double)] = []
      for s in sounds.filter({ $0.source == source && labels.contains($0.label) }).sorted(by: { $0.start < $1.start }) {
        if let last = out.last, s.start <= last.end { out[out.count - 1].end = max(last.end, s.end) } else { out.append((s.start, s.end)) }
      }
      unions.append((source, labels, out))
      return out
    }
    func covered(_ c: Caption, by labels: Set<String>) -> Double {
      let spans = union(c.source, labels)
      var lo = 0, hi = spans.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if spans[mid].end > c.start { hi = mid } else { lo = mid + 1 }
      }
      var total = 0.0
      while lo < spans.count, spans[lo].start < c.end {
        total += max(0, min(spans[lo].end, c.end) - max(spans[lo].start, c.start))
        lo += 1
      }
      return total / max(c.end - c.start, 0.01)
    }
    return lines.map { c in
      var c = c
      let music = covered(c, by: ["music", "singing"]), singing = covered(c, by: ["singing"])
      c.isMusic = music >= 0.5 && (covered(c, by: ["speech"]) < 0.5 || singing >= 0.5)
      return c
    }
  }
}

/// What's being said right now, before it's finished and stored: each source's lines so far (`Caption.isLive`),
/// for transcripts that are open. With no transcript open nothing is worked out (it costs a
/// recognition pass every second or two) and nothing is kept.
final class LiveCaptions: ObservableObject {
  static let shared = LiveCaptions()

  /// Every source's provisional lines, in order. Main thread.
  @Published private(set) var lines: [Caption] = []
  private var bySource: [Caption.Source: [Caption]] = [:]
  private let lock = NSLock()
  private var viewers = 0

  /// Whether a transcript is open (any thread).
  var hasViewers: Bool { lock.withLock { viewers > 0 } }

  func viewerAppeared() { lock.withLock { viewers += 1 } }

  func viewerGone() {
    let none = lock.withLock { () -> Bool in
      viewers = max(0, viewers - 1)
      return viewers == 0
    }
    if none {
      bySource = [:]
      lines = []
    }
  }

  func set(_ new: [Caption], for source: Caption.Source) {
    guard hasViewers || new.isEmpty else { return }
    bySource[source] = new
    lines = bySource.values.flatMap { $0 }.sorted { $0.start < $1.start }
  }
}

extension Caption {
  /// Joins consecutive lines into one when they're the same speaker: same source, a short pause
  /// apart, and (when both have a voice embedding) a voice like the group's so far. Lines too short
  /// for an embedding join on timing alone. Each merged line is at most `maxLength` seconds long.
  ///
  /// `gestures`: what the pointer circled meanwhile (`PointedSplit`). Someone talking into the microphone about
  /// what's on the screen says a minute of lines a breath apart, which joined are one line, with one screenshot
  /// and every circle on it. So a microphone line said while something was circled is joined only with the lines
  /// said over that same thing: each thing pointed at keeps its own line (and its own screen, where the screen
  /// is shown), and what's said before and after it stays out of it.
  static func mergedBySpeaker(_ lines: [Caption], gestures: [PointedSplit.Gesture] = []) -> [Caption] {
    func pointed(_ c: Caption) -> [PointedSplit.Gesture] {
      guard c.source == .microphone, !gestures.isEmpty else { return [] }
      return gestures.filter { g in
        let shared = min(g.end, c.end) - max(g.start, c.start)
        return shared >= 0.4 || shared >= (g.end - g.start) / 2
      }
    }
    var groupPointed: [PointedSplit.Gesture] = []
    let maxLength: TimeInterval = 60
    let minSimilarity: Float = 0.55
    let maxGap: TimeInterval = 1.5
    var out: [Caption] = []
    var voice: [Float]?  // sum of the group's embeddings
    for c in lines {
      let here = pointed(c)
      // (Nothing pointed at in either, or the same thing in both.)
      let samePlace = here.isEmpty && groupPointed.isEmpty
        || !here.isEmpty && !groupPointed.isEmpty && !here.contains { h in groupPointed.contains { PointedSplit.distinct($0, h) } }
      if var last = out.last, last.source == c.source, c.start - last.end <= maxGap,
        c.end - last.start <= maxLength, samePlace,
        // (Sung lines and said ones stay apart: the note is on the whole line.)
        last.isMusic == c.isMusic,
        // Lines named differently are different people, whatever their voices.
        last.speakerName == nil || c.speakerName == nil || last.speakerName == c.speakerName,
        last.speaker != nil && c.speaker != nil ? last.speaker == c.speaker : sameVoice(voice, c.embedding, minSimilarity)
      {
        last.end = max(last.end, c.end)
        if last.originalText != nil || c.originalText != nil {
          last.originalText = (last.originalText ?? last.text) + " " + (c.originalText ?? c.text)
        }
        last.text += " " + c.text
        last.rowIDs += c.rowIDs
        if let more = c.apps { last.apps = (last.apps ?? []) + more.filter { !(last.apps ?? []).contains($0) } }
        last.microphone = last.microphone ?? c.microphone
        last.refineTask = last.refineTask ?? c.refineTask
        if last.speakerName == nil || (last.speakerNameSource == .agent && c.speakerNameSource == .user) {
          last.speakerName = c.speakerName ?? last.speakerName
          last.speakerNameSource = c.speakerNameSource ?? last.speakerNameSource
        }
        if let e = c.embedding, voice == nil || voice?.count == e.count { voice = voice.map { zip($0, e).map { $0 + $1 } } ?? e }
        last.embedding = voice.map(SpeakerDiarizer.normalized)
        last.speaker = last.speaker ?? c.speaker
        out[out.count - 1] = last
        groupPointed += here
      } else {
        out.append(c)
        voice = c.embedding
        groupPointed = here
      }
    }
    return out
  }

  /// Lines as text to copy (refined text where there is some): one line is just its words; several get
  /// a line each with the time and who spoke ("2:03:15 PM  Priya: …", "Speaker 1: …", "Me" for the
  /// microphone). Names come from `names` (given or suggested); unnamed speakers are numbered in the
  /// order they first speak in `context` (the whole transcript), so a part copied matches the whole.
  static func transcriptText(_ lines: [Caption], numberingFrom context: [Caption]? = nil, names: SpeakerNames? = nil) -> String {
    if lines.count == 1 { return lines[0].text }
    return transcriptLines(lines, numberingFrom: context, names: names).joined(separator: "\n")
  }

  /// Each line as `transcriptText` puts it (when, who, what), one string each, even for one line.
  static func transcriptLines(_ lines: [Caption], numberingFrom context: [Caption]? = nil, names: SpeakerNames? = nil) -> [String] {
    var order: [Int: Int] = [:]
    for c in context ?? lines where c.source == .system {
      if let s = c.speaker, order[s] == nil { order[s] = order.count + 1 }
    }
    let f = DateFormatter()
    f.dateFormat = "h:mm:ss a"
    return lines.map { c in
      let who = names?.name(for: c).map { "\($0.name): " }
        ?? (c.source == .microphone ? "Me: " : c.speaker.flatMap { order[$0] }.map { "Speaker \($0): " } ?? "")
      return f.string(from: Date(timeIntervalSince1970: c.start)) + "  " + who + c.text
    }
  }

  /// A color slot (0..<`slots`) for each speaker number in `lines`, from their voice, so a voice tends
  /// to keep its color even under another number (another meeting, or after a relaunch):
  /// - each speaker's voice is the average of their lines' embeddings, less the average voice of all the
  ///   speakers here (voices in one kind of audio share a lot; what's left tells them apart);
  /// - the slots are ranked by how close the voice is to a fixed direction for each;
  /// - speakers in the same conversation (lines no more than `maxGap` apart) never share a slot while
  ///   there are enough; those who talk most choose first.
  ///
  /// `keeping`: the slots speakers were given before, for the same lines and some more (a transcript
  /// that's still coming in). They keep them: a little more of someone's voice, or a new voice joining,
  /// shifts every measure above a little, and would otherwise recolor people as they talk.
  static func speakerSlots(_ lines: [Caption], slots: Int, keeping: [Int: Int] = [:]) -> [Int: Int] {
    let maxGap: TimeInterval = 120
    guard slots > 0 else { return [:] }
    let dims = SpeakerDiarizer.dimensions
    var sums: [Int: [Float]] = [:], talk: [Int: Double] = [:]
    for c in lines {
      guard let s = c.speaker, let e = c.embedding, e.count == dims else { continue }
      // (Added up in place: a new array for every line was most of the time.)
      if sums[s] == nil { sums[s] = e } else { sums[s]!.withUnsafeMutableBufferPointer { p in for i in 0..<dims { p[i] += e[i] } } }
      talk[s, default: 0] += c.end - c.start
    }
    guard !sums.isEmpty else { return [:] }
    let voices = sums.mapValues(SpeakerDiarizer.normalized)
    var center = [Float](repeating: 0, count: dims)
    if voices.count > 1 {
      for v in voices.values { for i in 0..<dims { center[i] += v[i] / Float(voices.count) } }
    }
    // Fixed directions, one per slot (the same on every Mac and launch).
    var seed: UInt64 = 0x0971_C0DE_5EED_0001
    func next() -> Float {
      seed &+= 0x9E37_79B9_7F4A_7C15
      var z = seed
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return Float(Double(z ^ (z >> 31)) / Double(UInt64.max)) * 2 - 1
    }
    let anchors = (0..<slots).map { _ in SpeakerDiarizer.normalized((0..<dims).map { _ in next() }) }
    let preference: [Int: [Int]] = voices.mapValues { v in
      let d = zip(v, center).map(-)
      let x = d.reduce(0) { $0 + $1 * $1 } > 1e-8 ? SpeakerDiarizer.normalized(d) : v
      let score = anchors.map { SpeakerDiarizer.cosine($0, x) }
      return (0..<slots).sorted { score[$0] > score[$1] }
    }
    // Who's in a conversation with whom.
    var together: [Int: Set<Int>] = [:]
    var stretch = Set<Int>(), last: TimeInterval?
    func close() { for s in stretch { together[s, default: []].formUnion(stretch.subtracting([s])) } }
    for c in lines.sorted(by: { $0.start < $1.start }) {
      if let l = last, c.start - l > maxGap { close(); stretch = [] }
      if let s = c.speaker, voices[s] != nil { stretch.insert(s) }
      last = max(last ?? c.end, c.end)
    }
    close()
    var out: [Int: Int] = keeping.filter { voices[$0.key] != nil && $0.value < slots }
    for s in voices.keys.sorted(by: { (talk[$0] ?? 0, $1) > (talk[$1] ?? 0, $0) }) where out[s] == nil {
      let taken = Set((together[s] ?? []).compactMap { out[$0] })
      out[s] = preference[s]!.first { !taken.contains($0) } ?? preference[s]![0]
    }
    return out
  }

  private static func sameVoice(_ group: [Float]?, _ e: [Float]?, _ threshold: Float) -> Bool {
    guard let group, let e, group.count == e.count else { return true }
    return SpeakerDiarizer.cosine(SpeakerDiarizer.normalized(group), e) >= threshold
  }
}

/// The names to show for speakers, from the lines someone named: a line named by the user (ground
/// truth) or an agent shows that name; other lines of the same voice get it as a suggestion. The same
/// voice means the same speaker number or, failing that, a voice embedding at least
/// `SpeakerDiarizer.sameSpeaker` alike to a named voice's. The user's names win over an agent's.
struct SpeakerNames: Sendable, Equatable {
  enum Kind: Sendable, Equatable { case user, agent, suggested }
  private var byNumber: [Int: String] = [:]
  private var profiles = VoiceProfiles()
  /// The profiles that may suggest their name, and for each the ones under another name (their index
  /// and how alike the two voices are).
  private var suggesting: [VoiceProfiles.Profile] = []
  private var rivals: [[(Int, Float)]] = []
  /// Every name given, most used first (for picking one).
  private(set) var all: [String] = []

  static func == (a: SpeakerNames, b: SpeakerNames) -> Bool { a.byNumber == b.byNumber && a.all == b.all }

  /// From these lines' names, plus voices named on other days (`history`, already condensed).
  init(_ captions: [Caption] = [], history: VoiceProfiles = VoiceProfiles()) {
    var p = VoiceProfiles(captions)
    p.merge(history)
    profiles = p
    suggesting = p.profiles.filter(\.suggests)
    rivals = suggesting.map { a in
      suggesting.indices.compactMap { j in
        let b = suggesting[j]
        guard b.name != a.name else { return nil }
        return (j, SpeakerDiarizer.cosine(a.voice, b.voice))
      }
    }
    byNumber = p.numberVotes.mapValues { $0.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key }
    all = p.uses.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
  }

  /// Every name, the likeliest for this line's voice first (its closest profile's similarity); names with no
  /// voice to compare, or for a line without one, follow in order of use.
  func ranked(for c: Caption) -> [String] {
    guard let e = c.embedding, e.count == SpeakerDiarizer.dimensions else { return all }
    var best: [String: Float] = [:]
    for p in profiles.profiles { best[p.name] = max(best[p.name] ?? -2, SpeakerDiarizer.cosine(p.voice, e)) }
    let order = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1, $0) })
    return all.sorted { a, b in
      let sa = best[a] ?? -2, sb = best[b] ?? -2
      return sa != sb ? sa > sb : (order[a] ?? 0) < (order[b] ?? 0)
    }
  }

  /// The name for a line, and whether it was given to this line (by whom) or is suggested.
  func name(for c: Caption) -> (name: String, kind: Kind)? {
    if let n = c.speakerName { return (n, c.speakerNameSource == .agent ? .agent : .user) }
    if let s = c.speaker, let n = byNumber[s] { return (n, .suggested) }
    guard let e = c.embedding, e.count == SpeakerDiarizer.dimensions else { return nil }
    let scores = suggesting.map { SpeakerDiarizer.cosine($0.voice, e) }
    guard let i = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[i] >= SpeakerDiarizer.sameSpeaker else { return nil }
    // Being alike enough isn't enough when a voice under another name is alike too: the line must be
    // clearly on this voice's side, by a share of what separates the two voices. So the bar adapts:
    // the more alike two named voices are, the closer to one of them a line has to be.
    for (j, alike) in rivals[i] where scores[i] - scores[j] < (1 - alike) * Self.rivalMargin { return nil }
    return (suggesting[i].name, .suggested)
  }

  /// The share of the separation between two differently named voices by which a line must be nearer
  /// its own. Leaving each of a month's named lines out in turn (213 of them, against 1,700 others):
  /// none: 198 right, 2 wrong, 13 unnamed; a third: 197, 1, 15; a half: 189, 0, 24.
  static let rivalMargin: Float = 1 / 3
}

/// Named voices, condensed: lines with the same name whose voices are alike (`SpeakerDiarizer.sameSpeaker`)
/// become one profile with their average voice, so two weeks of named lines are a handful of entries (a
/// person heard through two different microphones keeps two). Also which numbers had which names, and how
/// often each name was used (the user's names count far more than an agent's).
struct VoiceProfiles: Sendable {
  struct Profile: Sendable {
    let name: String
    var sum: [Float]
    var voice: [Float]
    var lines: Int
    /// The user named one of its lines (ground truth).
    var byUser: Bool

    /// Whether it may suggest its name for other lines. A profile of one line only an agent named is
    /// often a mixed or mislabeled voice: on a day of named lines (each named from the others), leaving
    /// those out cut wrong suggestions by a quarter (41 → 30 of 478).
    var suggests: Bool { byUser || lines >= 2 }
  }
  private(set) var profiles: [Profile] = []
  private(set) var numberVotes: [Int: [String: Int]] = [:]
  private(set) var uses: [String: Int] = [:]

  init(_ captions: [Caption] = []) { captions.forEach { add($0) } }

  mutating func add(_ c: Caption) {
    guard let name = c.speakerName, let source = c.speakerNameSource else { return }
    let weight = source == .user ? 1000 : 1  // one line the user named outweighs any number of guesses
    uses[name, default: 0] += weight
    if let s = c.speaker { numberVotes[s, default: [:]][name, default: 0] += weight }
    if let e = c.embedding, e.count == SpeakerDiarizer.dimensions { absorb(name: name, sum: e, lines: 1, byUser: source == .user) }
  }

  mutating func merge(_ other: VoiceProfiles) {
    for p in other.profiles { absorb(name: p.name, sum: p.sum, lines: p.lines, byUser: p.byUser) }
    for (n, votes) in other.numberVotes { numberVotes[n, default: [:]].merge(votes, uniquingKeysWith: +) }
    uses.merge(other.uses, uniquingKeysWith: +)
  }

  /// Adds voice to the profile of `name` it's most like (if alike enough), else starts one. Merging at
  /// `sameSpeaker` (0.8) holds one person's lines together (they match their name's average at a median
  /// 0.96); tighter only splits off single lines (0.9: 95 profiles instead of 44, no more right).
  private mutating func absorb(name: String, sum: [Float], lines: Int, byUser: Bool) {
    let voice = SpeakerDiarizer.normalized(sum)
    let match = profiles.indices.filter { profiles[$0].name == name }
      .map { (i: $0, s: SpeakerDiarizer.cosine(profiles[$0].voice, voice)) }
      .filter { $0.s >= SpeakerDiarizer.sameSpeaker }.max { $0.s < $1.s }
    if let i = match?.i {
      profiles[i].sum = zip(profiles[i].sum, sum).map(+)
      profiles[i].voice = SpeakerDiarizer.normalized(profiles[i].sum)
      profiles[i].lines += lines
      profiles[i].byUser = profiles[i].byUser || byUser
    } else {
      profiles.append(Profile(name: name, sum: sum, voice: voice, lines: lines, byUser: byUser))
    }
  }
}

/// The language captions are in: Settings › Captions' choice, else the system language. Read for each
/// chunk (from any thread), so a change applies from the next one.
enum CaptionLanguage {
  static let key = "captionLanguage"
  static var locale: Locale {
    let id = UserDefaults.standard.string(forKey: key) ?? ""
    return id.isEmpty ? .current : Locale(identifier: id)
  }
}

/// Turns streamed audio into caption lines with Apple's speech recognition, on this Mac: the newer
/// SpeechAnalyzer model on macOS 26 and later (see `ModernSpeech`), else `SFSpeechRecognizer`.
/// Audio is fed to one recognition request at a time; a request is finished after a pause in speech
/// (or after `maxRequest` seconds), which gives final, punctuated results, and the next buffer starts a
/// new one. Thread-safe: `append` may be called from any one thread at a time.
final class CaptionTranscriber: @unchecked Sendable {
  /// Called with finished caption lines (on an arbitrary thread).
  var onCaptions: (([Caption]) -> Void)?

  /// A fixed language (tests); nil = `CaptionLanguage.locale` at each chunk.
  private let fixedLocale: Locale?
  private let recognitionOverride: (([AVAudioPCMBuffer], Locale, Caption.Engine?) -> ([Word], Caption.Engine))?
  /// Only this engine (benchmarks); nil = the best one available.
  var onlyEngine: Caption.Engine?
  /// Find who spoke when (`SpeakerDiarizer`; off only to measure transcription alone).
  var embedSpeakers = true
  /// The voices this source has heard lately (used on the `recognitions` queue only).
  private let speakers = SpeakerTracker()
  /// This source's captions from the last `SpeakerTracker.forgetAfter` (the database's), or nil while
  /// they can't be read: read once, before the first chunk's speakers are matched, so voices heard
  /// before a relaunch keep their numbers.
  var recentCaptions: ((_ from: TimeInterval, _ to: TimeInterval) -> [Caption]?)?
  /// Where the pointer was in a stretch of time (the microphone's transcriber: someone talking about what they
  /// point at, `PointedSplit`). Called off the main thread.
  var pointerPath: (@Sendable (_ from: TimeInterval, _ to: TimeInterval) -> [PointedSplit.Sample])?
  private var seeded = false
  private let queue = DispatchQueue(label: "opticon.captions")
  /// The chunk of audio being collected: from the first sound to the next pause.
  private var chunk: [AVAudioPCMBuffer] = []
  private var chunkStart: Date?
  private var chunkAudio: TimeInterval = 0
  private var heardSpeech: TimeInterval = 0
  private var silence: TimeInterval = 0
  /// Background level (room noise for a microphone, ~0 for system audio): falls quickly when it
  /// gets quieter, rises only slowly, so speech doesn't drag it up.
  private var noiseFloor: Float = 0.002

  /// A chunk ends at a pause this long…
  static let endAfterSilence: TimeInterval = 1.2
  /// …or, once it's this long, at a shorter pause (between sentences in continuous speech)…
  static let longChunk: TimeInterval = 8
  static let endAfterShortSilence: TimeInterval = 0.5
  /// …or after this much audio at the next tiny gap (between words, at least)…
  static let maxRequest: TimeInterval = 20
  /// …or at this length regardless. Short chunks keep captions coming during non-stop talking.
  static let hardMaxRequest: TimeInterval = 30
  /// RMS below this always counts as silence (float samples, −1…1): for what the Mac plays…
  static let silenceLevel: Float = 0.004
  /// …and for the microphone, much lower: speaking softly or whispering into a quiet microphone (a DJI Mic 3 over
  /// Bluetooth) stays around 0.001 over a room's 0.0004, and at 0.004 was all taken for silence, never transcribed.
  /// Measured on 21 hours of kept microphone audio: 29% more chunks recognized, the new ones mostly noise, which
  /// gave about 2 lines an hour of made-up text ("So.", "uh", "."), and about 3 lines an hour of real speech.
  static let microphoneSilenceLevel: Float = 0.0006

  /// The level that counts as sound, given the background noise level.
  static func speechThreshold(noiseFloor: Float, source: Caption.Source = .system) -> Float {
    max(source == .microphone ? microphoneSilenceLevel : silenceLevel, noiseFloor * 2.5)
  }

  /// The background level after hearing `seconds` of audio at `level`: it falls to a quieter level
  /// quickly (half the way every 0.1 s) and rises to a louder one slowly (0.5% of the way every 0.1 s).
  /// By time, not by buffer: the microphone's buffers are ~85 ms and the system tap's ~10 ms, and a rise
  /// counted per buffer took steady sound (music) for silence within a second or two.
  static func noiseFloor(_ floor: Float, level: Float, seconds: Double) -> Float {
    let keep = Float(pow(level < floor ? 0.5 : 0.995, max(0, seconds) / 0.1))
    return floor * keep + level * (1 - keep)
  }

  /// Recorded on each caption line.
  let source: Caption.Source

  /// For diagnostics: buffers received, loudest level since the last read, chunks sent to
  /// recognition, and chunks that came back with text.
  struct Stats { var buffers = 0, loudest: Float = 0, chunks = 0, recognized = 0 }
  private let statsLock = NSLock()
  private var _stats = Stats()
  /// Returns the counters and resets the loudest level.
  func readStats() -> Stats {
    statsLock.withLock {
      let s = _stats
      _stats.loudest = 0
      return s
    }
  }

  init(source: Caption.Source = .system, locale: Locale? = nil,
       recognition: (([AVAudioPCMBuffer], Locale, Caption.Engine?) -> ([Word], Caption.Engine))? = nil) {
    self.source = source
    fixedLocale = locale
    recognitionOverride = recognition
  }

  /// One older recognizer per language, made when first needed.
  private static let recognizerLock = NSLock()
  nonisolated(unsafe) private static var recognizers: [String: SFSpeechRecognizer] = [:]
  private static func recognizer(for locale: Locale) -> SFSpeechRecognizer? {
    recognizerLock.withLock {
      if let r = recognizers[locale.identifier] { return r }
      guard let r = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer() else { return nil }
      // Results on a queue of their own: nothing here depends on the main thread.
      r.queue = callbacks
      recognizers[locale.identifier] = r
      return r
    }
  }

  static var isAuthorized: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

  /// Asks for Speech Recognition access if it hasn't been decided.
  static func requestAuthorization(_ done: @escaping @Sendable (Bool) -> Void) {
    SFSpeechRecognizer.requestAuthorization { status in done(status == .authorized) }
  }

  /// Collects audio into chunks (from the first sound to the next pause). A finished chunk is
  /// transcribed afterwards, one at a time across all transcribers: the on-device recognizer only
  /// handles one recognition at a time per app (a second one running alongside gets nothing), and
  /// it's much faster than real time, so captions still arrive moments after each pause.
  func append(_ buffer: AVAudioPCMBuffer, at time: Date) {
    queue.async { [self] in
      let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
      let level = Self.rms(buffer)
      noiseFloor = Self.noiseFloor(noiseFloor, level: level, seconds: seconds)
      // Sound means clearly above the background, not just above digital silence: a room's hum would
      // otherwise never count as a pause, and a chunk would never end.
      let loud = level >= Self.speechThreshold(noiseFloor: noiseFloor, source: source)
      statsLock.withLock {
        _stats.buffers += 1
        _stats.loudest = max(_stats.loudest, level)
      }
      if chunkStart == nil {
        guard loud else { return }  // don't start a chunk on silence
        chunkStart = time
      }
      chunk.append(buffer)
      chunkAudio += seconds
      if loud {
        heardSpeech += seconds
        silence = 0
      } else {
        silence += seconds
      }
      if (silence >= Self.endAfterSilence && heardSpeech > 0.3)
        || (chunkAudio >= Self.longChunk && silence >= Self.endAfterShortSilence)
        || (chunkAudio >= Self.maxRequest && silence >= 0.15)
        || chunkAudio >= Self.hardMaxRequest
      {
        finish()
        return  // The final recognition supersedes a preview at the same boundary.
      }
      // Someone's watching a transcript: what's been said of this chunk so far, every so often.
      if heardSpeech > 0.3, !liveBusy, chunkAudio - liveAt >= Self.liveEvery, wantsLive?() == true { preview() }
    }
  }

  /// Ends the current chunk and transcribes what it heard.
  func flush() { queue.async { [self] in finish() } }

  /// Waits until everything appended so far has been transcribed (tests, benchmarks).
  func waitUntilDone() {
    waitUntilCollected()
    Self.recognitions.sync {}
  }

  /// Drains collection without waiting for a potentially occupied speech engine (tests).
  func waitUntilCollected() { queue.sync {} }

  /// Ends the current chunk and throws away what it heard (e.g. a private window just opened),
  /// including what was shown of it so far.
  func discard() {
    invalidation.withLock { $0 += 1 }
    queue.async { [self] in
      // Also invalidate a flush already queued before discard but not executed yet.
      invalidation.withLock { $0 += 1 }
      reset()
      onLive?([])
    }
  }

  /// While a transcript is open (`wantsLive`), the chunk being collected is transcribed as it grows,
  /// every `liveEvery` seconds of audio, and the lines so far go to `onLive`: provisional (no speakers,
  /// not stored), replaced by the real ones when the chunk ends. Nothing extra runs otherwise.
  var wantsLive: (() -> Bool)?
  var onLive: (([Caption]) -> Void)?
  static let liveEvery: TimeInterval = 1.5
  /// How much of the chunk the last preview covered, whether one is running, and which chunk this is
  /// (a preview that comes back after its chunk ended is dropped).
  private var liveAt: TimeInterval = 0
  private var liveBusy = false
  private var generation = 0
  private let previewGeneration = OSAllocatedUnfairLock(initialState: 0)

  private func preview() {
    guard let start = chunkStart else { return }
    liveBusy = true
    liveAt = chunkAudio
    let buffers = chunk, source = source, locale = fixedLocale ?? CaptionLanguage.locale, only = onlyEngine, chunkID = generation
    let recognize = recognitionOverride ?? Self.recognize
    let currentGeneration = previewGeneration
    Self.recognitions.async { [weak self] in
      guard currentGeneration.withLock({ $0 == chunkID }), self?.wantsLive?() == true else {
        self?.queue.async { [weak self] in self?.liveBusy = false }
        return
      }
      let (words, _) = recognize(buffers, locale, only)
      let origin = start.timeIntervalSince1970
      let pointer = self?.pointerPath?(origin - 2, origin + (words.last.map { $0.start + $0.duration } ?? 0) + 1) ?? []
      let lines = Self.lines(from: words, startingAt: origin, pointer: pointer).map { c -> Caption in
        var c = c
        c.source = source
        c.isLive = true
        return c
      }
      self?.queue.async {
        guard let self else { return }
        self.liveBusy = false
        if chunkID == self.generation, !lines.isEmpty { self.onLive?(lines) }
      }
    }
  }

  private let invalidation = OSAllocatedUnfairLock(initialState: 0)

  private func finish() {
    let epoch = invalidation.withLock { $0 }
    defer { reset() }
    guard let start = chunkStart, heardSpeech > 0.3 else { return }
    let buffers = chunk, source = source, locale = fixedLocale ?? CaptionLanguage.locale, only = onlyEngine, embed = embedSpeakers
    statsLock.withLock { _stats.chunks += 1 }
    Self.recognitions.async { [weak self] in
      guard let self else { return }
      let origin = start.timeIntervalSince1970
      let (words, engine) = (self.recognitionOverride ?? Self.recognize)(buffers, locale, only)
      var lines: [Caption] = []
      let pointer = self.pointerPath?(origin - 2, origin + (words.last.map { $0.start + $0.duration } ?? 0) + 1) ?? []
      let analysis = !words.isEmpty && embed ? SpeakerDiarizer.shared.analyze(SpeakerDiarizer.mono16k(buffers)) : nil
      if let analysis {
        let result = SpeakerDiarizer.combine(analysis)
        // Who spoke each word, from the chunk's speakers; a line ends where the speaker changes.
        if !seeded, let read = recentCaptions {
          if let recent = read(start.timeIntervalSince1970 - SpeakerTracker.forgetAfter, start.timeIntervalSince1970) {
            speakers.seed(from: recent.filter { $0.source == source }, now: start)
            seeded = true
          }
        }
        let ids = speakers.identify(result.voices, evidence: result.evidence, at: start)
        // (A voice without a number, too little of it to tell, counts as unknown: its words go with the
        // speaker before them.)
        let who = words.map { w in result.speaker(from: w.start, to: w.start + w.duration).flatMap { ids[$0] == nil ? nil : $0 } }
        // (A line too short to tell the voice of, "Yeah." or "No.", stays nobody's: shown gray.)
        lines = Self.lines(from: words, startingAt: origin, speakers: who, pointer: pointer).map { c in
          var c = c
          if let s = c.speaker {
            c.embedding = result.voices[s]
            c.speaker = ids[s]!
          }
          return c
        }
      } else {
        lines = Self.lines(from: words, startingAt: origin, pointer: pointer)
      }
      lines = lines.map { c in
        var c = c
        c.source = source
        c.engine = engine
        return c
      }
      guard invalidation.withLock({ $0 == epoch }) else { return }
      if !lines.isEmpty {
        statsLock.withLock { self._stats.recognized += 1 }
        onCaptions?(lines)
      } else {
        // Nothing came of it after all: take down what was shown of it so far.
        onLive?([])
      }
    }
  }

  private func reset() {
    generation += 1
    previewGeneration.withLock { $0 = generation }
    liveAt = 0
    chunk.removeAll()
    chunkStart = nil
    chunkAudio = 0
    heardSpeech = 0
    silence = 0
  }

  /// One recognition at a time, for every transcriber in the app.
  private static let recognitions = DispatchQueue(label: "opticon.captions.recognize", qos: .utility, autoreleaseFrequency: .workItem)
  private static let callbacks: OperationQueue = {
    let q = OperationQueue()
    q.name = "opticon.captions.results"
    return q
  }()

  /// Transcribes a chunk on device and waits for the words (times from the chunk's start), on the
  /// `recognitions` queue: with the newer model if it's ready for this language, else with `SFSpeechRecognizer`.
  private static func recognize(_ buffers: [AVAudioPCMBuffer], locale: Locale, only: Caption.Engine?) -> (words: [Word], engine: Caption.Engine) {
    guard !buffers.isEmpty else { return ([], .sfSpeechRecognizer) }
    if only != .sfSpeechRecognizer, #available(macOS 26, *), let words = ModernSpeech.shared.words(buffers, locale: locale) {
      return (words, .speechTranscriber)
    }
    guard let recognizer = recognizer(for: locale), recognizer.isAvailable else { return ([], .sfSpeechRecognizer) }
    let request = SFSpeechAudioBufferRecognitionRequest()
    // Never send audio off the Mac: on-device only (if this Mac can't, nothing is transcribed).
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    request.addsPunctuation = true
    request.taskHint = .dictation
    let done = DispatchSemaphore(value: 0)
    let lock = NSLock()
    var words: [Word] = []
    var finished = false
    let task = recognizer.recognitionTask(with: request) { result, error in
      if let error, (error as NSError).code != 1110 {  // 1110: no speech detected
        NSLog("Opticon: speech recognition failed: \(error)")
      }
      if let result, result.isFinal {
        lock.withLock {
          words = result.bestTranscription.segments.map { (text: $0.substring, start: $0.timestamp, duration: $0.duration) }
        }
      }
      if result?.isFinal == true || error != nil {
        let first = lock.withLock { () -> Bool in
          defer { finished = true }
          return !finished
        }
        if first { done.signal() }
      }
    }
    for b in buffers { request.append(b) }
    request.endAudio()
    if done.wait(timeout: .now() + 120) == .timedOut {
      task.cancel()
      NSLog("Opticon: speech recognition timed out")
    }
    return (lock.withLock { words }, .sfSpeechRecognizer)
  }

  typealias Word = (text: String, start: TimeInterval, duration: TimeInterval)

  /// Groups recognized words into caption lines, at natural places:
  /// - a pause in speech (over `maxPause`) always ends a line;
  /// - the end of a sentence ends a line once it has some length;
  /// - a line that gets too long (`maxDuration` / `maxCharacters`) is split at the best place inside
  ///   it: a sentence end, else a comma/semicolon/colon, else the longest pause between words, never
  ///   leaving a tiny fragment. The words after the split carry on into the next line.
  /// - with `speakers` (each word's, where known), a change of speaker ends a line; each line's
  ///   `speaker` is then its words' (a word whose speaker isn't known goes with the one before it).
  /// - with `pointer` (where the pointer was while this was said), a line also ends between two things pointed at
  ///   (`PointedSplit`).
  /// Times are offsets into the request, added to `origin`.
  static func lines(from words: [Word], startingAt origin: TimeInterval, speakers: [Int?]? = nil,
                    pointer: [PointedSplit.Sample] = []) -> [Caption] {
    let gestures = PointedSplit.gestures(in: pointer)
    let minPart: Int = 15
    let sentenceLength: Int = 25
    let maxCharacters: Int = 120
    let maxPause: TimeInterval = 0.8
    let maxDuration: TimeInterval = 10
    var out: [Caption] = []
    var current: [Word] = []
    // Each word's speaker: unknown ones go with the word before (or, at the start, the first known).
    var who: [Int?] = []
    if let speakers, speakers.count == words.count {
      var last = speakers.first { $0 != nil } ?? nil
      who = speakers.map { s in
        if let s { last = s }
        return last
      }
    }
    var speakerOf: [Int?] = []   // `current`'s words' speakers
    var lineSpeaker: Int? { speakerOf.first ?? nil }
    func text(_ ws: ArraySlice<Word>) -> String { ws.map(\.text).joined(separator: " ") }
    func emit(_ all: ArraySlice<Word>) {
      // (What the pointer circled, one thing and then another, while this was said: a line for each.)
      if !gestures.isEmpty {
        let cuts = PointedSplit.cuts(all.map { (text: $0.text, start: origin + $0.start, duration: $0.duration) }, gestures: gestures)
        var from = all.startIndex
        for k in cuts {
          emitOne(all[from...(all.startIndex + k)])
          from = all.startIndex + k + 1
        }
        emitOne(all[from...])
      } else {
        emitOne(all)
      }
    }
    func emitOne(_ ws: ArraySlice<Word>) {
      let t = text(ws).trimmingCharacters(in: .whitespaces)
      guard !t.isEmpty, let first = ws.first, let last = ws.last else { return }
      out.append(Caption(start: origin + first.start, end: origin + last.start + last.duration, text: SpokenNumbers.tidy(t),
                         speaker: lineSpeaker))
    }
    func endsSentence(_ w: String) -> Bool { w.hasSuffix(".") || w.hasSuffix("?") || w.hasSuffix("!") }
    func endsClause(_ w: String) -> Bool { w.hasSuffix(",") || w.hasSuffix(";") || w.hasSuffix(":") || w.hasSuffix("—") }

    /// Where to split an overlong line: the index of the last word to keep in the first part.
    func bestSplit(_ ws: [Word]) -> Int {
      var best = ws.count - 2, bestScore = -1.0
      for k in 0..<(ws.count - 1) {
        let left = text(ws[...k]).count, right = text(ws[(k + 1)...]).count
        guard left >= minPart, right >= minPart || k == ws.count - 2 else { continue }
        let gap = ws[k + 1].start - (ws[k].start + ws[k].duration)
        // Punctuation beats pauses; later splits win ties (fuller first line).
        let score = (endsSentence(ws[k].text) ? 3 : endsClause(ws[k].text) ? 2 : 0) + min(gap, 0.8) + Double(k) * 0.001
        if score > bestScore { bestScore = score; best = k }
      }
      return max(0, best)
    }

    for (i, w) in words.enumerated() where !w.text.isEmpty {
      let speaker = who.isEmpty ? nil : who[i]
      if let last = current.last,
        w.start - (last.start + last.duration) > maxPause || speaker != lineSpeaker
      {
        emit(current[...])
        current.removeAll()
        speakerOf.removeAll()
      }
      current.append(w)
      speakerOf.append(speaker)
      let length = text(current[...]).count
      let duration = w.start + w.duration - current[0].start
      if endsSentence(w.text) && length >= sentenceLength {
        emit(current[...])
        current.removeAll()
        speakerOf.removeAll()
      } else if (duration > maxDuration || length > maxCharacters) && current.count > 1 {
        let k = bestSplit(current)
        emit(current[...k])
        current = Array(current[(k + 1)...])
        speakerOf = Array(speakerOf[(k + 1)...])
      }
    }
    emit(current[...])
    return out
  }

  static func rms(_ b: AVAudioPCMBuffer) -> Float {
    guard let data = b.floatChannelData, b.frameLength > 0 else { return 0 }
    let n = Int(b.frameLength), channels = max(1, Int(b.format.channelCount))
    var sum: Float = 0
    if b.format.isInterleaved {
      let p = data[0], total = n * channels
      for i in 0..<total { sum += p[i] * p[i] }
    } else {
      for ch in 0..<channels {
        let p = data[ch]
        for i in 0..<n { sum += p[i] * p[i] }
      }
    }
    return (sum / Float(n * channels)).squareRoot()
  }
}

/// Runs system audio capture + captions while recording is on, something (not excluded) is
/// playing, and the setting is on. Stops a few seconds after playback goes quiet, so the macOS
/// audio-recording indicator isn't up all day.
@MainActor
final class AudioCaptions {
  private let settings = Settings.shared
  /// Whether captions may run right now (recording rules, minus Playback being open). Set by the app.
  var isAllowed: () -> Bool = { false }
  /// Not allowed only while a check is under way (`RecordingController.audioCheckPending`).
  var checkPending: () -> Bool = { false }
  /// Since when audio has been waiting on a check: nothing is decided meanwhile, up to `pendingLimit`.
  private var pendingSince: Date?
  /// Longer than this, a check still under way counts as not allowed: one tick's grace (they're 2 s apart), so what's
  /// heard meanwhile is decided before the raw audio's hold-back (4 s) would write it.
  static let pendingLimit: TimeInterval = 2
  /// Fresh app, website and Photos check, independent of the screenshot timer.
  var checkPrivacy: () async -> Bool = { false }
  private var timer: Timer?
  private let activityReader = AudioActivityReader()
  private var activityTask: Task<Void, Never>?
  private var activityGeneration = 0
  private var capture: AnyObject?   // SystemAudioCapture (macOS 14.2+)
  private let transcriber = CaptionTranscriber(source: .system)
  /// Removes the speakers from the microphone during meetings, using the system audio as reference.
  private let echo = EchoCanceller()
  /// Read on the capture threads: whether system audio is being captioned, and whether it's also
  /// the echo canceller's reference (a meeting is on).
  private let systemCaptionsOn = OSAllocatedUnfairLock(initialState: false)
  private let echoOn = OSAllocatedUnfairLock(initialState: false)
  private var quietSince: Date?
  /// Meeting audio: the microphone, only while another app is recording from it.
  private var mic: MicrophoneSource?
  private var micMode = MicrophoneMode.plain
  /// The voice-processing helper didn't work during the current call (reset when the call ends).
  private var meetingVoiceProcessingFailed = false
  private var micStartFailureNoted = false
  /// Times the microphone was started again during the current call because no audio was arriving.
  private var micRestarts = 0
  /// When the system capture was last started again for having gone quiet.
  private var stallRestartedAt = Date.distantPast
  /// When the microphone started from the menu was last started again for want of audio.
  private var menuMicRestartedAt = Date.distantPast
  /// Each microphone's usual number of channels (by device ID), noted while nothing is recording.
  private var usualInputChannels: [String: Int] = [:]
  private let micTranscriber = CaptionTranscriber(source: .microphone)
  private var meetingEndedSince: Date?
  /// Where captions go (the current index), set by the app.
  var store: (([Caption]) -> Void)?
  /// Captions already stored in a time range (nil while the index isn't open), set by the app: speakers
  /// heard before a relaunch keep their numbers.
  var storedCaptions: ((_ from: TimeInterval, _ to: TimeInterval) -> [Caption]?)? {
    didSet {
      transcriber.recentCaptions = storedCaptions
      micTranscriber.recentCaptions = storedCaptions
    }
  }
  /// Where the pointer was lately (set by the app): what's said into the microphone is split into lines at what
  /// was pointed at.
  var pointerPath: (@Sendable (_ from: TimeInterval, _ to: TimeInterval) -> [PointedSplit.Sample])? {
    didSet { micTranscriber.pointerPath = pointerPath }
  }
  /// Last problem, for Settings.
  private(set) var lastError: String?
  /// When captions were last being made (what the Mac plays, or the microphone in a meeting): the menu offers
  /// Open Live Transcript for a minute after.
  private(set) var lastCaptioning: Date?
  /// The microphone was started from the menu (Start Microphone): it's captioned whether or not another app is
  /// recording from it, and whether or not captions are on in Settings, until Stop Microphone. Kept across launches
  /// (left on, it's on again when Opticon starts). Still stopped while recording isn't allowed (a private window, a pause).
  private(set) var micByUser = UserDefaults.standard.bool(forKey: AudioCaptions.micByUserKey)
  static let micByUserKey = "microphoneOnFromMenu"

  func setMicByUser(_ on: Bool) {
    guard on != micByUser else { return }
    micByUser = on
    UserDefaults.standard.set(on, forKey: Self.micByUserKey)
    note(on ? "mic: started from the menu" : "mic: stopped from the menu")
    NotificationCenter.default.post(name: .opticonMicrophoneChanged, object: nil)
    // (Turned off: stopped at the next tick if no other app is recording, not 3 seconds later.)
    if !on { meetingEndedSince = .distantPast }
    tick()
  }
  var captionedRecently: Bool { captioned(within: 60) }
  /// Something was being captioned in the last `seconds` (since Opticon started).
  func captioned(within seconds: TimeInterval) -> Bool { lastCaptioning.map { Date().timeIntervalSince($0) < seconds } ?? false }
  /// Raw audio kept for testing (Settings › Keep raw audio); the folder is nil while that's off.
  private let archiveFolder = OSAllocatedUnfairLock<URL?>(initialState: nil)
  private lazy var systemArchive = AudioArchive(source: .system) { [archiveFolder] in archiveFolder.withLock { $0 } }
  private lazy var micArchive = AudioArchive(source: .microphone) { [archiveFolder] in archiveFolder.withLock { $0 } }
  /// What each source is hearing (music, speech, laughter…), worked out whenever its audio is captured;
  /// stored like captions, through `storeSounds`.
  private let systemSounds = SoundClassifier(source: .system)
  private let micSounds = SoundClassifier(source: .microphone)
  /// Where stretches of sound go (the current index), set by the app.
  var storeSounds: (([SoundSpan]) -> Void)?

  static let stopAfterQuiet: TimeInterval = 8

  init() {
    transcriber.onCaptions = { [weak self] lines in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.hold(lines) } }
    }
    micTranscriber.onCaptions = { [weak self] lines in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.hold(lines) } }
    }
    // What's being said right now, for open transcripts (only worked out while one is open).
    for (t, source) in [(transcriber, Caption.Source.system), (micTranscriber, .microphone)] {
      t.wantsLive = { LiveCaptions.shared.hasViewers }
      t.onLive = { lines in DispatchQueue.main.async { LiveCaptions.shared.set(lines, for: source) } }
    }
    for classifier in [systemSounds, micSounds] {
      classifier.onSpans = { [weak self] spans in
        DispatchQueue.main.async { MainActor.assumeIsolated { self?.hold(spans) } }
      }
    }
  }

  /// Lines transcribed since the last check, stored at the next one if captions are still allowed
  /// then. A private window is only noticed at a check (every 2 s): what was said after it opened can
  /// be transcribed before that, and is dropped instead. (The raw audio is held back the same way.)
  private var held: [Caption] = []
  private var acceptingCaptions = false
  private var acceptAfter = Date.distantPast.timeIntervalSince1970

  private func hold(_ lines: [Caption]) {
    guard acceptingCaptions else { return }
    let current = lines.filter { $0.start >= acceptAfter }
    if timer == nil { store?(withApps(current)) } else { held += current }
  }

  /// The apps playing, and the apps recording from the microphone, at each check (bundle IDs), the last ten minutes:
  /// what each line is noted as coming from when it's stored.
  private var appHistory: [(time: TimeInterval, playing: [String], recording: [String])] = []

  /// Who had a Bluetooth microphone running at the last check (nil: none running), noted when it changes: it puts
  /// AirPods in their call mode, and each switch in or out breaks their sound for a moment.
  private var bluetoothMicUsers: [String]?

  private func noteBluetoothMic(_ a: AudioActivity.Snapshot) {
    guard a.bluetoothMicUsers != bluetoothMicUsers else { return }
    bluetoothMicUsers = a.bluetoothMicUsers
    if let users = a.bluetoothMicUsers {
      note("Bluetooth microphone running (call mode); recording from it: \(users.isEmpty ? "unknown" : users.joined(separator: ", "))")
    } else {
      note("Bluetooth microphone stopped")
    }
  }

  private func noteApps(_ a: AudioActivity.Snapshot) {
    let now = Date().timeIntervalSince1970
    let ownPID = ProcessInfo.processInfo.processIdentifier
    let own = Bundle.main.bundleIdentifier ?? "com.eponymous.opticon"
    func unique(_ ids: [String]) -> [String] { Array(Set(ids)).sorted() }
    // (Excluded apps aren't captured, nor is Opticon: what it plays is left out.)
    let excluded = excludedPIDs()
    let playing = unique(a.playing.subtracting(excluded).subtracting([ownPID]).compactMap { a.playingApps[$0] }).filter { $0 != own }
    // The microphone: the other apps recording it; Opticon only when it's the one recording (Start Microphone).
    // (Its voice processing helper counts as Opticon.)
    let all = unique(a.recording.map { a.recordingApps[$0.pid] ?? ($0.pid == ownPID ? own : nil) }.compactMap { $0 })
    let others = all.filter { $0 != own }
    appHistory.append((now, playing, others.isEmpty && all.contains(own) ? [own] : others))
    appHistory.removeAll { now - $0.time > 600 }
  }

  /// `lines` with the apps they came from: those noted at the checks during each (or, for a short one between
  /// checks, at the nearest one), playing for what the Mac played, recording for the microphone.
  /// Also, for the microphone, the name of the one recorded then.
  private func withApps(_ lines: [Caption]) -> [Caption] {
    lines.map { line in
      var c = line
      if c.source == .microphone, c.microphone == nil {
        c.microphone = micDevices.last { $0.time <= c.start + 0.5 }?.name ?? micDevices.first?.name
      }
      guard c.apps == nil else { return c }
      let mid = (c.start + c.end) / 2
      var during = appHistory.filter { $0.time >= c.start - 1 && $0.time <= c.end + 1 }
      if during.isEmpty, let nearest = appHistory.min(by: { abs($0.time - mid) < abs($1.time - mid) }),
        abs(nearest.time - mid) <= 4
      { during = [nearest] }
      guard !during.isEmpty else { return c }
      var apps: [String] = []
      for sample in during {
        for id in c.source == .system ? sample.playing : sample.recording where !apps.contains(id) { apps.append(id) }
      }
      c.apps = apps
      return c
    }
  }

  /// The microphones recorded (their names) and when each started, for the last ten minutes.
  private var micDevices: [(time: TimeInterval, name: String?)] = []

  /// Stretches of sound, held and checked the same way as captions.
  private var heldSounds: [SoundSpan] = []

  private func hold(_ spans: [SoundSpan]) {
    guard acceptingCaptions else { return }
    let current = spans.filter { $0.start >= acceptAfter }
    guard !current.isEmpty else { return }
    if timer == nil { storeSounds?(current) } else { heldSounds += current }
  }

  func start() {
    guard timer == nil else { return }
    acceptAfter = Date().timeIntervalSince1970
    acceptingCaptions = true
    let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    RunLoop.main.add(t, forMode: .common)
    timer = t
    tick()
  }

  func stop(keep: Bool = true) {
    acceptingCaptions = keep
    if !keep { acceptAfter = Date().timeIntervalSince1970 }
    activityGeneration += 1
    activityTask?.cancel()
    activityTask = nil
    timer?.invalidate()
    timer = nil
    // (Allowed as of the last check.)
    if keep, !held.isEmpty { store?(withApps(held)) }
    held.removeAll()
    if keep, !heldSounds.isEmpty { storeSounds?(heldSounds) }
    heldSounds.removeAll()
    stopCapture(keep: keep)
    stopMic(keep: keep)
    if !keep { transcriber.discard(); micTranscriber.discard(); systemSounds.discard(); micSounds.discard() }
  }

  /// Stops and waits until kept audio files are finished (quitting).
  func stopAndFinish() {
    stop()
    systemArchive.waitUntilWritten()
    micArchive.waitUntilWritten()
  }

  /// How long after the call's app stops recording Opticon does.
  static let micReleaseGrace: TimeInterval = 1
  /// The apps recording from the microphone during a call, watched for stopping.
  private let recorderWatch = RecordingWatch()
  /// A look wanted while one is under way: taken when it's done.
  private var tickWanted = false

  /// A look now (or in a moment), between the ticks: something changed, or is about to be due. Never while one
  /// is under way (a tick then would count as a check that's stuck, and stop everything): after it instead.
  private func tickSoon(after delay: TimeInterval = 0) {
    guard delay <= 0 else {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in MainActor.assumeIsolated { self?.tickSoon() } }
      return
    }
    guard timer != nil else { return }
    if activityTask == nil { tick() } else { tickWanted = true }
  }

  private func tick() {
    // Privacy pauses stop capture immediately, even while a previous query is slow.
    guard (settings.captureAudio || settings.captureMeetingAudio || micByUser), isAllowed() else {
      tick(activity: AudioActivity.Snapshot(), privacyAllowed: false)
      return
    }
    guard activityTask == nil else {
      // A slow check must not outlive the raw audio holdback or release unverified captions.
      tick(activity: AudioActivity.Snapshot(), privacyAllowed: false)
      return
    }
    activityGeneration += 1
    let generation = activityGeneration
    // (With the microphone on from the menu, what's playing is still needed: it's the echo canceller's reference.)
    let system = settings.captureAudio || settings.captureMeetingAudio || micByUser
    let meeting = settings.captureMeetingAudio || micByUser
    activityTask = Task { [weak self] in
      guard let self else { return }
      let activity = await activityReader.read(system: system, meeting: meeting)
      // The full privacy check (every browser's page, Photos, the Trash, what's covered) is for deciding
      // whether to capture. With nothing playing, nobody else recording and nothing captured or held,
      // there's nothing to decide (nothing starts on this answer: the tick after something starts
      // playing checks in full first), so it's skipped: most of the time, at no cost to battery.
      let own = ProcessInfo.processInfo.processIdentifier
      let idle = activity.map { a in
        a.playing.subtracting([own]).isEmpty && a.recording.allSatisfy { $0.pid == own }
      } ?? false
      let privacyAllowed = idle && capture == nil && mic == nil && held.isEmpty && heldSounds.isEmpty
        ? isAllowed() : await checkPrivacy()
      guard !Task.isCancelled, generation == activityGeneration, timer != nil else { return }
      activityTask = nil
      guard let activity else {
        // Unknown activity must not keep capture running indefinitely after a failed poll.
        held.removeAll()
        heldSounds.removeAll()
        stopCapture(keep: false)
        stopMic(keep: false)
        return
      }
      noteApps(activity)
      noteBluetoothMic(activity)
      tick(activity: activity, privacyAllowed: privacyAllowed)
      if tickWanted {
        tickWanted = false
        tick()
      }
    }
  }

  private func tick(activity: AudioActivity.Snapshot, privacyAllowed: Bool) {
    let keep = settings.keepRawAudio ? AudioArchive.folder(in: settings.storageFolder) : nil
    archiveFolder.withLock { $0 = keep }
    // Nothing to do with both kinds of captions off (and nothing running from when they were on).
    guard settings.captureAudio || settings.captureMeetingAudio || micByUser || capture != nil || mic != nil || !held.isEmpty || !heldSounds.isEmpty else { return }
    // (Asked once for both kinds: it looks at every browser and Finder window.)
    let permitted = privacyAllowed && isAllowed()
    // Not allowed only because a check is under way (a browser window opened and hasn't been checked for a private one):
    // nothing is decided, both captures go on and what they've heard waits for the answer (kept if it's yes, dropped
    // if no; one still under way at the next tick is a no). Each check stopped the microphone and started it again, the
    // last seconds thrown away, as often as every few seconds while browsing.
    if permitted {
      pendingSince = nil
    } else if checkPending() {
      let since = pendingSince ?? Date()
      pendingSince = since
      if Date().timeIntervalSince(since) < Self.pendingLimit { return }
    } else {
      pendingSince = nil
    }
    acceptingCaptions = permitted
    if !permitted { acceptAfter = Date().timeIntervalSince1970 }
    if !held.isEmpty {
      if permitted { store?(withApps(held)) }
      held.removeAll()
    }
    if !heldSounds.isEmpty {
      if permitted { storeSounds?(heldSounds) }
      heldSounds.removeAll()
    }
    tickMeeting(permitted: permitted, activity: activity)
    if mic != nil || (capture != nil && systemCaptionsOn.withLock({ $0 })) { lastCaptioning = Date() }
    writeStatus()
    guard #available(macOS 14.2, *) else { return }
    // System audio runs for its own captions, and during a meeting as the echo canceller's reference.
    let captions = settings.captureAudio && CaptionTranscriber.isAuthorized
    let reference = mic != nil && echoOn.withLock { $0 }
    if !captions, systemCaptionsOn.withLock({ $0 }) { transcriber.flush() }
    systemCaptionsOn.withLock { $0 = captions }
    let allowed = (captions || reference) && permitted
    guard allowed else {
      // A private window or a pause: drop whatever was being transcribed.
      stopCapture(keep: false)
      return
    }
    let excluded = excludedPIDs()
    let playing = activity.playing.subtracting(excluded)
      .subtracting([ProcessInfo.processInfo.processIdentifier])
    if !playing.isEmpty {
      quietSince = nil
      if let c = capture as? SystemAudioCapture {
        // An excluded app started (or first made a sound) since the capture did: it isn't left out of
        // a capture already running, so start again without it, dropping what was being transcribed.
        if !SystemAudioCapture.audioObjects(forPIDs: excluded).isSubset(of: c.excludedObjects) {
          stopCapture(keep: false, reason: "an excluded app started")
        } else if c.outputChanged {
          // (Headphones connected or gone.)
          systemRate = nil
          stopCapture(keep: true, reason: "output device changed")
        } else if let rate = c.rateChanged {
          // The audio arrives at another rate than the tap said (Bluetooth headphones whose microphone is in use):
          // start again, taking it at the rate it really comes at.
          systemRate = rate
          stopCapture(keep: true, reason: "audio at \(Int(rate)) Hz, not \(Int(c.sampleRate ?? 0))")
        } else if c.needsRestart, Date().timeIntervalSince(stallRestartedAt) > 60 {
          // Nothing is arriving. (At most once a minute: if a capture is simply given nothing while
          // what's playing is silent, starting another every few seconds wouldn't help.)
          stallRestartedAt = Date()
          stopCapture(keep: true, reason: "no audio arriving")
        }
      }
      if capture == nil { startCapture(excluding: excluded) }
    } else if capture != nil {
      if quietSince == nil { quietSince = Date() }
      if let q = quietSince, Date().timeIntervalSince(q) >= Self.stopAfterQuiet { stopCapture(keep: true) }
    }
  }

  /// The rate the Mac's audio was last measured at, when the tap said another (until the output device changes).
  private var systemRate: Double?

  @available(macOS 14.2, *)
  private func startCapture(excluding excluded: Set<pid_t>) {
    let c = SystemAudioCapture()
    let transcriber = transcriber, archive = systemArchive, echo = echo, sounds = systemSounds
    let captionsOn = systemCaptionsOn, echoOn = echoOn
    c.onBuffer = { buffer, time in
      if captionsOn.withLock({ $0 }) { transcriber.append(buffer, at: time) }
      if echoOn.withLock({ $0 }) { echo?.addReference(buffer, at: time) }
      sounds.append(buffer, at: time)
      archive.append(buffer, at: time)
    }
    do {
      try c.start(excludingPIDs: excluded, rate: systemRate)
      capture = c
      note("system started")
      lastError = nil
    } catch {
      lastError = "Couldn't capture system audio (\(error))"
      NSLog("Opticon: \(lastError!)")
    }
  }

  private func stopCapture(keep: Bool, reason: String? = nil) {
    guard let c = capture else { return }
    note("system stopped (\(reason ?? (keep ? "quiet" : "not allowed")))")
    if #available(macOS 14.2, *) { (c as? SystemAudioCapture)?.stop() }
    capture = nil
    quietSince = nil
    keep ? transcriber.flush() : transcriber.discard()
    keep ? systemSounds.flush() : systemSounds.discard()
    keep ? systemArchive.close() : systemArchive.discard()
  }

  /// Recent capture starts and stops, for diagnostics (`defaults read com.eponymous.opticon captionEvents`).
  private func note(_ event: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    var events = UserDefaults.standard.stringArray(forKey: "captionEvents") ?? []
    events.append("\(f.string(from: Date())) \(event)")
    UserDefaults.standard.set(Array(events.suffix(40)), forKey: "captionEvents")
  }

  private static func processName(_ pid: pid_t) -> String {
    NSRunningApplication(processIdentifier: pid)?.localizedName ?? AudioActivity.executableName(pid) ?? "pid \(pid)"
  }

  /// A one-line status for diagnostics (`defaults read com.eponymous.opticon captionStatus`).
  private func writeStatus() {
    let s = transcriber.readStats(), m = micTranscriber.readStats()
    let status = String(format: "system: %@ buffers %d loudest %.4f chunks %d recognized %d | mic: %@ buffers %d loudest %.4f chunks %d recognized %d",
                        capture == nil ? "off" : "on", s.buffers, s.loudest, s.chunks, s.recognized,
                        mic == nil ? "off" : micMode == .voiceProcessed ? "on (voice processing)" : "on", m.buffers, m.loudest, m.chunks, m.recognized)
    let echoState = echo == nil ? "unavailable"
      : echoOn.withLock { $0 } ? "running" : "enabled (waiting for a meeting)"
    let line = status + " | echo cancel: \(echoState)" + (lastError.map { " | error: \($0)" } ?? "")
    // Written only when something changed (with the time it did), not every tick all day.
    guard line != lastStatus else { return }
    lastStatus = line
    UserDefaults.standard.set(Self.statusTime.string(from: Date()) + " " + line, forKey: "captionStatus")
  }

  private var lastStatus = ""
  private static let statusTime = ISO8601DateFormatter()

  /// Which microphone to record, from those each other recording app records from: the default one if any of them
  /// uses it, else the one most of them use (the first seen, between equals). nil: none known.
  static func followedMicrophone(_ perApp: [[String]], default defaultUID: String?) -> String? {
    let all = perApp.flatMap { $0 }
    if let d = defaultUID, all.contains(d) { return d }
    var counts: [String: Int] = [:]
    for uid in all { counts[uid, default: 0] += 1 }
    return all.max { counts[$0]! < counts[$1]! || (counts[$0]! == counts[$1]! && all.firstIndex(of: $0)! > all.firstIndex(of: $1)!) }
  }

  /// System services that hold the microphone without there being a call (Siri listening for its name).
  static let ignoredRecorders: Set<String> = ["corespeechd"]

  /// Meeting audio: the microphone is captured only while some other app is recording from it (a
  /// call), and stops a few seconds after that app does. How it's captured follows the calling app:
  /// see `MicrophoneMode`.
  private func tickMeeting(permitted: Bool, activity: AudioActivity.Snapshot) {
    let allowed = (settings.captureMeetingAudio || micByUser) && permitted
      && CaptionTranscriber.isAuthorized && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    guard allowed else {
      stopMic(keep: false)
      return
    }
    // The default microphone chosen in Settings, while it's connected (else as if none was): recorded when there's no
    // other app's microphone to follow. A calling app's microphone is always followed.
    let chosen = settings.microphone.isEmpty || AudioActivity.device(uid: settings.microphone) == nil ? nil : settings.microphone
    let own = ProcessInfo.processInfo.processIdentifier
    let helper = (mic as? VoiceProcessedMicrophone)?.pid
    let everyone = activity.recording
    let others = everyone.filter {
      $0.pid != own && $0.pid != helper && !Self.ignoredRecorders.contains(AudioActivity.executableName($0.pid) ?? "")
    }
    // What the microphone normally looks like, noted while nobody is using it.
    let input = activity.input
    // (The fewest seen: an app setting up voice processing changes the microphone a moment before it
    // shows up as recording.)
    if mic == nil, everyone.allSatisfy({ $0.pid == own }), let input {
      usualInputChannels[input.uid] = min(input.channels, usualInputChannels[input.uid] ?? .max)
    }

    // Started from the menu with no one else recording: the microphone, the ordinary way (no call app to
    // follow into voice processing).
    if others.isEmpty, micByUser {
      meetingEndedSince = nil
      if mic != nil, micMode == .voiceProcessed { stopMic(keep: true, reason: "the call ended; on from the menu") }
      // No audio arriving (the microphone changed: AirPods connected, and starting it again on the new one failed):
      // started again, at most every few seconds. It was left as it was: on in the menu, deaf until something else
      // restarted it (19:17 to 19:35, once).
      if let m = mic, !m.isHealthy, Date().timeIntervalSince(menuMicRestartedAt) > 5 {
        menuMicRestartedAt = Date()
        stopMic(keep: true, reason: "no audio arriving, starting again")
      }
      // The built-in microphone, not AirPods' (that would drop them into their call mode), unless they're not
      // connected (then the default): followed as they come and go.
      // (Or the default microphone chosen in Settings.)
      let preferred = chosen ?? activity.preferredMicrophone
      if let m = mic as? MicrophoneCapture, m.deviceUID != preferred {
        stopMic(keep: true, reason: "switching to \(chosen != nil ? "the default microphone chosen in Settings" : preferred == nil ? "the default microphone" : "the built-in microphone")")
      }
      if mic == nil { startMic(.plain, recorders: ["started from the menu"], device: preferred) }
      return
    }
    guard !others.isEmpty else {
      meetingVoiceProcessingFailed = false
      micStartFailureNoted = false
      micRestarts = 0
      guard mic != nil else { return }
      // With voice processing on, Opticon would be the one keeping the microphone in that mode: stop at once.
      if micMode == .voiceProcessed { return stopMic(keep: true) }
      // (A moment's grace, for an app that closes its stream and opens another: a second, looked at again when
      // it's up, not at the next tick or the one after. It was 3 seconds counted in ticks 2 seconds apart, found out
      // at a tick: the microphone was let go 4 to 6 seconds after the call's app let go of it, its light on meanwhile.)
      if meetingEndedSince == nil {
        meetingEndedSince = Date()
        tickSoon(after: Self.micReleaseGrace + 0.05)
      }
      if let e = meetingEndedSince, Date().timeIntervalSince(e) >= Self.micReleaseGrace { stopMic(keep: true) }
      return
    }
    meetingEndedSince = nil
    // (Told when one of them stops recording, so it's noticed then and not at the next tick.)
    recorderWatch.watch(others.map(\.object)) { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.tickSoon() } }
    }

    // No audio is arriving (the microphone changed mid-call: headphones connected or gone): start it
    // again the same way, a few times at most. The helper still silent after that: the ordinary way
    // for the rest of this call.
    var restart = false
    if let m = mic, !m.isHealthy {
      if micMode == .voiceProcessed, micRestarts >= 1 {
        meetingVoiceProcessingFailed = true
        note("mic: voice processing delivered no audio, back to plain")
      } else if micRestarts < 3 {
        micRestarts += 1
        restart = true
      }
    }
    let raised = input.map { $0.channels > (usualInputChannels[$0.uid] ?? ($0.isBuiltIn ? 1 : .max)) } ?? false
    let signature = others.contains { activity.voiceProcessed.contains($0.pid) }
    let mode = MicrophoneMode.choose(current: mic == nil ? nil : micMode, callUsesVoiceProcessing: signature,
                                     inputChannelsRaised: raised, failed: meetingVoiceProcessingFailed)
    // What was seen, for the log: the apps, and the two signs of voice processing.
    let names = others.map(\.pid).sorted().map(Self.processName)
      + ["voice processing: \(signature ? "yes" : "no")",
         "channels: \(input?.channels ?? 0), usually \(input.flatMap { usualInputChannels[$0.uid] }.map(String.init) ?? "?")"]
    // The microphone the other app records from: not always the default one (a dictation app set to the built-in
    // microphone while headphones are the default). Recording the default instead would miss what it hears, and
    // switch Bluetooth headphones into their call mode. (Voice processing goes with the default, as the call does.)
    // (Not known: as with nothing to follow, the built-in microphone rather than AirPods'.)
    // (Not known: the default microphone chosen in Settings, if any.)
    let followed = Self.followedMicrophone(others.map { activity.microphones[$0.pid] ?? [] }, default: input?.uid)
      ?? chosen ?? activity.preferredMicrophone
    // (Given even when it's the default: with none given, a Bluetooth default isn't recorded.)
    let device = mode == .plain ? followed : nil
    if mic != nil, mode != micMode {
      // The calling app turned voice processing on or off (or the helper failed): follow it.
      stopMic(keep: true, reason: "switching to \(mode.rawValue)")
    } else if let m = mic as? MicrophoneCapture, m.deviceUID != device {
      stopMic(keep: true, reason: "the app recording moved to another microphone")
    } else if restart {
      stopMic(keep: true, reason: "no audio arriving, starting again")
    }
    if mic == nil { startMic(mode, recorders: names, device: device) }
  }

  private func startMic(_ mode: MicrophoneMode, recorders: [String], device: String? = nil) {
    let m: MicrophoneSource = mode == .voiceProcessed ? VoiceProcessedMicrophone() : MicrophoneCapture(deviceUID: device)
    let t = micTranscriber, archive = micArchive, echo = echo, sounds = micSounds
    let cancel = echo != nil  // always on when the library loaded
    echo?.reset()
    echoOn.withLock { $0 = cancel }
    // (Sounds are classified from what the transcriber hears: with the speakers' sound taken out, so music
    // playing on the Mac is the system's, not the microphone's.)
    m.onBuffer = { buffer, time in
      archive.append(buffer, at: time)  // kept raw (testing): the echo canceller's input
      if cancel {
        if let (clean, start) = echo?.process(buffer, at: time) {
          t.append(clean, at: start)
          sounds.append(clean, at: start)
        }
      } else {
        t.append(buffer, at: time)
        sounds.append(buffer, at: time)
      }
    }
    do {
      try m.start()
      mic = m
      micMode = mode
      micStartFailureNoted = false
      // (Voice processing records the Mac's input; the ordinary way, the one given, or with none, the one it picks.)
      let uid = mode == .voiceProcessed ? AudioActivity.defaultInput()?.uid : device ?? AudioActivity.automaticMicrophone()
      micDevices.append((Date().timeIntervalSince1970, uid.flatMap(AudioActivity.name(uid:))))
      // (Ten minutes back: the one in use then is kept, for a line that began before the ones after it.)
      while micDevices.count > 1, Date().timeIntervalSince1970 - micDevices[1].time > 600 { micDevices.removeFirst() }
      note("mic started (\(mode == .voiceProcessed ? "voice processing" : "plain")\(device.map { ", \($0)" } ?? ""); recording: \(recorders))")
    } catch {
      echoOn.withLock { $0 = false }
      lastError = "Couldn't capture the microphone (\(error.localizedDescription))"
      NSLog("Opticon: \(lastError!)")
      // Once per call, not every tick it's retried.
      if !micStartFailureNoted { note("mic failed to start (\(mode.rawValue)): \(error.localizedDescription)") }
      micStartFailureNoted = true
      // Without the helper, the ordinary way is better than nothing.
      if mode == .voiceProcessed { meetingVoiceProcessingFailed = true }
    }
  }

  private func stopMic(keep: Bool, reason: String? = nil) {
    guard let m = mic else { return }
    note("mic stopped (\(reason ?? (keep ? "meeting ended" : "not allowed")))")
    m.stop()
    mic = nil
    meetingEndedSince = nil
    recorderWatch.watch([]) {}
    if echoOn.withLock({ $0 }) {
      if keep, let (clean, start) = echo?.drain() { micTranscriber.append(clean, at: start) }
      echoOn.withLock { $0 = false }
    }
    keep ? micTranscriber.flush() : micTranscriber.discard()
    keep ? micSounds.flush() : micSounds.discard()
    keep ? micArchive.close() : micArchive.discard()
  }

  /// Starts and stops a capture for about a second, which makes macOS show its audio-recording
  /// permission prompt now. Nothing is transcribed or kept.
  nonisolated static func askForAudioAccess() {
    guard #available(macOS 14.2, *) else { return }
    DispatchQueue.global(qos: .userInitiated).async {
      let probe = SystemAudioCapture()
      guard (try? probe.start(excludingPIDs: [])) != nil else { return }
      Thread.sleep(forTimeInterval: 1)
      probe.stop()
    }
  }

  /// Apps on the exclusion list and password managers: their audio isn't captured either.
  private func excludedPIDs() -> Set<pid_t> {
    Set(RunningApps.all().filter {
      Settings.isExcluded($0.bundleID, name: $0.name, in: settings.excludedApps,
                          passwordManagers: settings.excludePasswordManagers)
    }.map(\.pid))
  }
}

/// The microphone, as audio buffers (for meeting captions). Needs Microphone access.
///
/// Recorded straight from one device (an IO proc on it), never through the default one: an AVAudioEngine opens the
/// default input as soon as its input node is touched, before it can be pointed at another, and with AirPods the
/// default that drops them into their call mode (low-quality sound, and a break in it each time they go in or out),
/// for as long as the engine had it, even after it was pointed elsewhere.
final class MicrophoneCapture: @unchecked Sendable {
  var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)?
  /// The microphone recorded (its unique ID): the one the app being followed records from, or the built-in one in
  /// place of a Bluetooth default. nil: the default one (as it is at start, and followed when it changes), unless
  /// that's a Bluetooth one: then the built-in one.
  let deviceUID: String?

  init(deviceUID: String? = nil) { self.deviceUID = deviceUID }

  /// Guards the formats and `lastBuffer`, and is held while a buffer is handed over: once `stop()` has returned, no more
  /// arrive. (Never held while the device is started or stopped: stopping waits for the IO proc, which takes it.)
  private let lock = NSLock()
  /// The device's format (as its IO proc delivers it) and the format handed on (the same rate and channels, as
  /// separate float channels, as AVAudioEngine gave). nil: stopped.
  private var deviceFormat: AudioStreamBasicDescription?
  private var format: AVAudioFormat?
  private var lastBuffer = Date()
  /// Guards the device and its IO proc, started and stopped from the main thread and on a change.
  private let control = NSLock()
  private var device = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private var running = false
  private let queue = DispatchQueue(label: "opticon.microphone", qos: .userInitiated)
  private let changes = DispatchQueue(label: "opticon.microphone.changes")
  /// Listeners on the device's format and (with no device given) on which device is the default.
  private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

  enum CaptureError: LocalizedError {
    case noInput, format, start(OSStatus)
    var errorDescription: String? {
      switch self {
      case .noInput: "the microphone isn't ready"
      case .format: "the microphone's audio format isn't one Opticon can read"
      case .start(let status): "the microphone couldn't be started (\(status))"
      }
    }
  }

  /// Whether audio is arriving: false once nothing has for a few seconds.
  var isHealthy: Bool { Date().timeIntervalSince(lock.withLock { lastBuffer }) < 5 }

  func start() throws {
    try control.withLock {
      try startDevice()
      running = true
      listen()
    }
  }

  func stop() {
    control.withLock {
      for (object, address, block) in listeners {
        var a = address
        AudioObjectRemovePropertyListenerBlock(object, &a, changes, block)
      }
      listeners.removeAll()
      running = false
      stopDevice()
    }
  }

  deinit { stop() }

  /// The device's format changed (another sample rate), or the default microphone changed (with none given): start
  /// again on it. (If it can't be yet, `isHealthy` goes false and it's started again from outside.)
  private func restart() {
    control.withLock {
      guard running else { return }
      stopDevice()
      try? startDevice()
    }
  }

  private func startDevice() throws {
    // (With none given, the default, except a Bluetooth one: then the built-in microphone. AirPods connecting become
    // the default, and would be followed into their call mode.)
    let given = deviceUID ?? AudioActivity.preferredMicrophone()
    guard let dev = given.flatMap(AudioActivity.device(uid:)) ?? Self.defaultInputDevice() else { throw CaptureError.noInput }
    guard let asbd = Self.inputFormat(of: dev), asbd.mFormatID == kAudioFormatLinearPCM,
      asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32, asbd.mChannelsPerFrame > 0,
      let out = AVAudioFormat(standardFormatWithSampleRate: asbd.mSampleRate, channels: asbd.mChannelsPerFrame)
    else { throw CaptureError.format }
    lock.withLock {
      deviceFormat = asbd
      format = out
      lastBuffer = Date()
    }
    var proc: AudioDeviceIOProcID?
    var err = AudioDeviceCreateIOProcIDWithBlock(&proc, dev, queue) { [weak self] _, input, inputTime, _, _ in
      guard let self else { return }
      self.lock.withLock {
        guard let asbd = self.deviceFormat, let format = self.format,  // (nil: stopped)
          let buffer = Self.deinterleaved(input, from: asbd, to: format)
        else { return }
        self.lastBuffer = Date()
        let host = inputTime.pointee.mHostTime
        let age = host > 0 ? AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: host) : 0
        self.onBuffer?(buffer, Date().addingTimeInterval(-max(0, age)))
      }
    }
    guard err == noErr, let proc else {
      lock.withLock { deviceFormat = nil; format = nil }
      throw CaptureError.start(err)
    }
    device = dev
    procID = proc
    err = AudioDeviceStart(dev, proc)
    guard err == noErr else {
      stopDevice()
      throw CaptureError.start(err)
    }
  }

  private func stopDevice() {
    if let procID, device != kAudioObjectUnknown {
      AudioDeviceStop(device, procID)
      AudioDeviceDestroyIOProcID(device, procID)
    }
    procID = nil
    device = AudioObjectID(kAudioObjectUnknown)
    lock.withLock { deviceFormat = nil; format = nil }
  }

  private func listen() {
    var watch: [(AudioObjectID, AudioObjectPropertySelector, AudioObjectPropertyScope)] = [
      (device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal),
      (device, kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput),
    ]
    if deviceUID == nil {
      watch.append((AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal))
    }
    for (object, selector, scope) in watch {
      var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
      let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.restart() }
      if AudioObjectAddPropertyListenerBlock(object, &address, changes, block) == noErr { listeners.append((object, address, block)) }
    }
  }

  /// The default input device, if there is one.
  static func defaultInputDevice() -> AudioObjectID? {
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
      dev != kAudioObjectUnknown
    else { return nil }
    return dev
  }

  /// The format a device's IO proc delivers its (first) input stream in.
  static func inputFormat(of device: AudioObjectID) -> AudioStreamBasicDescription? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput,
                                          mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return nil }
    var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &streams) == noErr, let stream = streams.first else { return nil }
    var asbd = AudioStreamBasicDescription()
    size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    addr = AudioObjectPropertyAddress(mSelector: kAudioStreamPropertyVirtualFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                      mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(stream, &addr, 0, nil, &size, &asbd) == noErr, asbd.mSampleRate > 0 else { return nil }
    return asbd
  }

  /// The first input stream's audio (32-bit float, interleaved or not) as separate float channels.
  static func deinterleaved(_ input: UnsafePointer<AudioBufferList>, from asbd: AudioStreamBasicDescription,
                            to format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let channels = Int(asbd.mChannelsPerFrame)
    guard channels > 0, Int(format.channelCount) >= channels else { return nil }
    let interleaved = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
    guard let first = list.first, let data = first.mData, first.mDataByteSize > 0 else { return nil }
    let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * (interleaved ? channels : 1))
    guard frames > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
      let dst = out.floatChannelData
    else { return nil }
    out.frameLength = AVAudioFrameCount(frames)
    if interleaved {
      guard first.mNumberChannels == UInt32(channels),
        Int(first.mDataByteSize) >= frames * channels * MemoryLayout<Float>.size
      else { return nil }
      let src = data.assumingMemoryBound(to: Float.self)
      for c in 0..<channels {
        let d = dst[c]
        for f in 0..<frames { d[f] = src[f * channels + c] }
      }
    } else {
      let needed = UInt32(frames * MemoryLayout<Float>.size)
      guard list.count >= channels else { return nil }
      for c in 0..<channels {
        guard let from = list[c].mData, list[c].mDataByteSize >= needed else { return nil }
        memcpy(dst[c], from, frames * MemoryLayout<Float>.size)
      }
    }
    return out
  }

  /// Asks for Microphone access if it hasn't been decided.
  static func requestAccess(_ done: @escaping @Sendable (Bool) -> Void) {
    AVCaptureDevice.requestAccess(for: .audio, completionHandler: done)
  }
}

/// Tells when a process stops (or starts) recording from the microphone: Core Audio's own word on each of the
/// processes watched (`kAudioProcessPropertyIsRunningInput`), so a call ending is known when it ends.
final class RecordingWatch: @unchecked Sendable {
  private let lock = NSLock()
  private var watched: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
  private let queue = DispatchQueue(label: "opticon.audio.recording-watch", qos: .utility)
  private static var address: AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput, mScope: kAudioObjectPropertyScopeGlobal,
                               mElement: kAudioObjectPropertyElementMain)
  }

  /// Watches these processes (Core Audio's objects for them) and no others; `changed` is called, off the main
  /// thread, when one of them starts or stops recording. The same ones as before: nothing is done.
  func watch(_ objects: [AudioObjectID], changed: @escaping @Sendable () -> Void) {
    lock.withLock {
      let wanted = Set(objects)
      guard wanted != Set(watched.keys) else { return }
      var address = Self.address
      for (object, block) in watched where !wanted.contains(object) {
        AudioObjectRemovePropertyListenerBlock(object, &address, queue, block)
        watched[object] = nil
      }
      for object in wanted where watched[object] == nil {
        let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
        if AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr { watched[object] = block }
      }
    }
  }

  var count: Int { lock.withLock { watched.count } }

  deinit { watch([]) {} }
}
