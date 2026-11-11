import AVFoundation
import SQLite3
import XCTest
@testable import Opticon

final class SpeakerDiarizerTests: XCTestCase {
  /// Speech from macOS's `say`, as 16 kHz mono samples.
  private func speech(_ text: String, voice: String) throws -> [Float] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    p.arguments = ["-v", voice, "-o", url.path, text]
    try p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw XCTSkip("voice \(voice) not installed") }
    let file = try AVAudioFile(forReading: url)
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    return SpeakerDiarizer.mono16k([buf])
  }

  static let conversation: [(String, String)] = [
    ("A", "So did you get a chance to look at the quarterly numbers I sent over this morning?"),
    ("B", "Yeah."), ("B", "I did, they look a lot better than last time."),
    ("A", "Right, the churn finally came down."), ("B", "Mm-hmm."),
    ("A", "But I'm still worried about the enterprise pipeline for next quarter."), ("B", "Why is that?"),
    ("A", "Two of the big deals slipped."), ("B", "Okay."), ("B", "Which ones?"),
    ("A", "The logistics company and the bank."), ("B", "Oh no. The bank was supposed to close last week."),
    ("A", "Exactly."), ("B", "Should we move the launch then?"),
    ("A", "No, I think we keep the date but cut the scope a little."), ("B", "That works for me. I'll tell the team this afternoon."),
  ]

  /// A two-voice conversation with quick turns (some under a second, a quarter-second apart): the
  /// diarizer finds two speakers and gives nearly every turn, short ones included, the right one.
  func testQuickTurnsInAConversation() throws {
    let d = SpeakerDiarizer.shared
    guard d.isAvailable else { throw XCTSkip("diarization models not found") }
    let voices = ["A": "Samantha", "B": "Daniel"]
    var audio: [Float] = []
    var turns: [(speaker: String, start: Double, end: Double)] = []
    for (who, text) in Self.conversation {
      let s = try speech(text, voice: voices[who]!)
      let start = Double(audio.count) / 16000
      audio += s
      turns.append((who, start, Double(audio.count) / 16000))
      audio += [Float](repeating: 0, count: 4000)  // 0.25 s of digital silence
    }
    // As captions do: chunks of up to 30 s, the voices matched across chunks.
    let tracker = SpeakerTracker()
    var assigned: [Int?] = Array(repeating: nil, count: turns.count)
    var chunkStart = 0
    while chunkStart < audio.count {
      let end = min(audio.count, chunkStart + 30 * 16000)
      let result = try XCTUnwrap(d.diarize(Array(audio[chunkStart..<end])))
      let ids = tracker.identify(result.voices, evidence: result.evidence, at: Date())
      let offset = Double(chunkStart) / 16000
      for (i, t) in turns.enumerated() where t.start >= offset && t.end <= Double(end) / 16000 {
        assigned[i] = result.speaker(from: t.start - offset, to: t.end - offset).flatMap { ids[$0] }
      }
      chunkStart = end
    }
    // Map each number to the speaker it's mostly given to, then count turns that agree.
    var votes: [Int: [String: Int]] = [:]
    for (i, t) in turns.enumerated() { if let a = assigned[i] { votes[a, default: [:]][t.speaker, default: 0] += 1 } }
    let name = votes.mapValues { $0.max { $0.value < $1.value }!.key }
    let right = turns.indices.filter { assigned[$0].flatMap { name[$0] } == turns[$0].speaker }.count
    print("speakers: \(Set(assigned.compactMap { $0 }).count), turns right: \(right)/\(turns.count)")
    for (i, t) in turns.enumerated() where assigned[i].flatMap({ name[$0] }) != t.speaker {
      print(String(format: "  missed: %@ %.1f–%.1f s (%@) → %@", t.speaker, t.start, t.end, Self.conversation[i].1, assigned[i].map(String.init) ?? "none"))
    }
    XCTAssertEqual(Set(name.values), ["A", "B"])
    XCTAssertGreaterThanOrEqual(right, turns.count - 1)
  }

  /// A speaker change ends a line; unknown words go with the speaker before them.
  func testLinesSplitWhereTheSpeakerChanges() {
    let words: [CaptionTranscriber.Word] = [
      ("Did", 0, 0.2), ("you", 0.2, 0.2), ("see", 0.4, 0.2), ("it?", 0.6, 0.3),
      ("Yeah.", 1.0, 0.3), ("I", 1.4, 0.1), ("did", 1.5, 0.2), ("too.", 1.7, 0.3), ("Great.", 2.1, 0.4),
    ]
    let who: [Int?] = [0, 0, nil, 0, 1, 1, nil, 1, 0]
    let lines = CaptionTranscriber.lines(from: words, startingAt: 100, speakers: who)
    XCTAssertEqual(lines.map(\.text), ["Did you see it?", "Yeah. I did too.", "Great."])
    XCTAssertEqual(lines.map(\.speaker), [0, 1, 0])
    XCTAssertEqual(lines[1].start, 101, accuracy: 0.001)
    // Without speakers: lines carry none.
    XCTAssertTrue(CaptionTranscriber.lines(from: words, startingAt: 0).allSatisfy { $0.speaker == nil })
  }

  /// Lines with speaker numbers merge only with the same number; others still go by embeddings.
  func testMergeUsesSpeakerNumbers() {
    let lines = [
      Caption(start: 0, end: 2, text: "Did you see it?", speaker: 7),
      Caption(start: 2.2, end: 2.6, text: "Yeah.", speaker: 8),
      Caption(start: 2.8, end: 4, text: "It was great.", speaker: 8),
      Caption(start: 4.2, end: 5, text: "Agreed.", speaker: 7),
    ]
    let merged = Caption.mergedBySpeaker(lines)
    XCTAssertEqual(merged.map(\.text), ["Did you see it?", "Yeah. It was great.", "Agreed."])
    XCTAssertEqual(merged.map(\.speaker), [7, 8, 7])
  }

  /// Copied transcript text: one line is just its words; several get times and speakers, numbered in
  /// the order they first speak in the whole transcript.
  func testTranscriptText() {
    let t0 = Date(timeIntervalSince1970: 0).timeIntervalSince1970 + 3600 * 12
    let all = [
      Caption(start: t0, end: t0 + 2, text: "Did you see it?", speaker: 41),
      Caption(start: t0 + 3, end: t0 + 4, text: "Yeah.", speaker: 57),
      Caption(start: t0 + 5, end: t0 + 6, text: "Me too.", source: .microphone),
      Caption(start: t0 + 7, end: t0 + 8, text: "Older line."),
    ]
    XCTAssertEqual(Caption.transcriptText([all[1]], numberingFrom: all), "Yeah.")
    let f = DateFormatter()
    f.dateFormat = "h:mm:ss a"
    func at(_ t: Double) -> String { f.string(from: Date(timeIntervalSince1970: t)) }
    XCTAssertEqual(Caption.transcriptText(Array(all[1...]), numberingFrom: all),
                   "\(at(t0 + 3))  Speaker 2: Yeah.\n\(at(t0 + 5))  Me: Me too.\n\(at(t0 + 7))  Older line.")
  }

  /// The tracker keeps a voice's number from chunk to chunk, never gives two voices of one chunk the
  /// same number, and forgets voices after a long silence.
  func testTrackerKeepsNumbers() {
    func v(_ k: Int) -> [Float] { (0..<128).map { $0 == k ? 1 : 0 } }
    let t = SpeakerTracker(), now = Date()
    let first = t.identify([v(0), v(1)], at: now)
    XCTAssertNotEqual(first[0], first[1])
    XCTAssertEqual(t.identify([v(1)], at: now.addingTimeInterval(10)), [first[1]])
    let mixed = t.identify([v(0), v(2)], at: now.addingTimeInterval(20))
    XCTAssertEqual(mixed[0], first[0])
    XCTAssertFalse(first.contains(mixed[1]))
    let later = t.identify([v(0)], at: now.addingTimeInterval(20 + SpeakerTracker.forgetAfter + 1))
    XCTAssertFalse(first.contains(later[0]))
  }

  /// In a one-to-one call the other side is one voice: a turn that's only fairly like it (short, over the
  /// call's audio) is still that person, not a new speaker. With two voices about, the usual bar holds.
  func testTheOnlyVoiceInAConversationKeepsItsNumber() {
    // A unit vector `like` alike to axis `k` (the rest along another axis).
    func near(_ k: Int, _ like: Float, other: Int = 100) -> [Float] {
      (0..<128).map { $0 == k ? like : $0 == other ? (1 - like * like).squareRoot() : 0 }
    }
    let t = SpeakerTracker(), now = Date()
    let caller = t.identify([near(0, 1)], at: now)[0]
    XCTAssertEqual(t.soleVoice(at: now.addingTimeInterval(5)), caller)
    XCTAssertEqual(t.identify([near(0, 0.75)], at: now.addingTimeInterval(10)), [caller], "0.75 alike, and nobody else is talking")
    XCTAssertNotEqual(t.identify([near(0, 0.6, other: 101)], at: now.addingTimeInterval(20)), [caller], "0.6 alike is someone else")
    // Now there are two voices in the conversation: a 0.75 match isn't enough any more.
    XCTAssertNil(t.soleVoice(at: now.addingTimeInterval(25)))
    XCTAssertNotEqual(t.identify([near(0, 0.75, other: 102)], at: now.addingTimeInterval(30)), [caller])
    // A short stretch that sounds different, in a one-voice conversation: nobody's, not a new speaker
    // (4 s of it would be), and not an older voice's either.
    let call = SpeakerTracker()
    let them = call.identify([near(0, 1)], evidence: [400], at: now)[0]
    XCTAssertEqual(call.identify([near(0, 0.5, other: 103)], evidence: [150], at: now.addingTimeInterval(10)), [nil])
    XCTAssertEqual(call.identify([near(0, 0.75, other: 104)], evidence: [60], at: now.addingTimeInterval(15)), [them])
    let newcomer = call.identify([near(0, 0.5, other: 105)], evidence: [300], at: now.addingTimeInterval(20))[0]
    XCTAssertNotNil(newcomer)
    XCTAssertNotEqual(newcomer, them)
    // Nor after a long silence, when the caller is no longer the conversation.
    let quiet = SpeakerTracker()
    let first = quiet.identify([near(0, 1)], at: now)[0]
    XCTAssertNotEqual(quiet.identify([near(0, 0.75)], at: now.addingTimeInterval(SpeakerTracker.conversation + 30)), [first])
  }

  /// After a relaunch, voices from recent captions keep their numbers; old or unnumbered ones don't come back.
  func testSeedKeepsNumbersAcrossRelaunch() {
    func v(_ k: Int) -> [Float] { (0..<128).map { $0 == k ? 1 : 0 } }
    let now = Date()
    let recent = [
      Caption(start: now.timeIntervalSince1970 - 60, end: now.timeIntervalSince1970 - 55, text: "a", embedding: v(0), speaker: 41),
      Caption(start: now.timeIntervalSince1970 - 50, end: now.timeIntervalSince1970 - 45, text: "b", embedding: v(1), speaker: 42),
      Caption(start: now.timeIntervalSince1970 - 7200, end: now.timeIntervalSince1970 - 7195, text: "c", embedding: v(2), speaker: 43),
      Caption(start: now.timeIntervalSince1970 - 90000, end: now.timeIntervalSince1970 - 89995, text: "e", embedding: v(3), speaker: 44),
      Caption(start: now.timeIntervalSince1970 - 40, end: now.timeIntervalSince1970 - 35, text: "d"),
    ]
    let t = SpeakerTracker()
    t.seed(from: recent, now: now)
    XCTAssertEqual(Set(t.voices.map(\.id)), [41, 42, 43], "voices from the last day come back; older ones don't")
    XCTAssertEqual(t.identify([v(1), v(0)], at: now), [42, 41])
    // Two hours ago: back only on a close match (0.85), where a recent voice needs 0.8.
    func near(_ k: Int, _ cos: Float) -> [Float] { (0..<128).map { $0 == k ? cos : $0 == 100 ? (1 - cos * cos).squareRoot() : 0 } }
    func fresh() -> SpeakerTracker { let t = SpeakerTracker(); t.seed(from: recent, now: now); return t }
    XCTAssertNotEqual(fresh().identify([near(2, 0.82)], at: now), [43])
    XCTAssertEqual(fresh().identify([near(2, 0.9)], at: now), [43])
    XCTAssertEqual(fresh().identify([near(0, 0.82)], at: now), [41], "a recent voice at 0.82 keeps its number")
  }

  /// A name given to one line is suggested for the rest of that voice (same number, or a voice alike);
  /// the user's names beat an agent's.
  func testSpeakerNamesAreSuggestedForTheSameVoice() {
    func v(_ k: Int) -> [Float] { (0..<128).map { $0 == k ? 1 : 0 } }
    var lines = [
      Caption(start: 0, end: 1, text: "a", embedding: v(0), speaker: 1, speakerName: "Priya", speakerNameSource: .user),
      Caption(start: 2, end: 3, text: "b", embedding: v(0), speaker: 1),
      Caption(start: 4, end: 5, text: "c", embedding: v(0), speaker: 9),          // another number, same voice
      Caption(start: 6, end: 7, text: "d", embedding: v(1), speaker: 2),
      Caption(start: 8, end: 9, text: "e", embedding: v(1), speaker: 2, speakerName: "Sam", speakerNameSource: .agent),
      Caption(start: 10, end: 11, text: "f", embedding: v(2), speaker: 3),
    ]
    var names = SpeakerNames(lines)
    XCTAssertEqual(names.name(for: lines[0])?.kind, .user)
    XCTAssertEqual(names.name(for: lines[1])?.name, "Priya")
    XCTAssertEqual(names.name(for: lines[1])?.kind, .suggested)
    XCTAssertEqual(names.name(for: lines[2])?.name, "Priya", "a voice alike suggests the name too")
    XCTAssertEqual(names.name(for: lines[3])?.name, "Sam")
    XCTAssertEqual(names.name(for: lines[4])?.kind, .agent)
    XCTAssertNil(names.name(for: lines[5]))
    // The user names voice 2 differently: that wins over the agent's guess for the others.
    lines[3].speakerName = "Samir"
    lines[3].speakerNameSource = .user
    names = SpeakerNames(lines)
    XCTAssertEqual(names.name(for: Caption(start: 12, end: 13, text: "g", speaker: 2))?.name, "Samir")
    XCTAssertEqual(names.all.first, "Priya")
  }

  /// Two people who sound alike: a line between their voices gets neither name, though it's alike enough
  /// to either; one clearly nearer its own does. Without the other person around, the same line is named.
  func testSimilarVoicesNeedAClearerMatch() {
    func v(_ a: Float, _ b: Float) -> [Float] { SpeakerDiarizer.normalized((0..<128).map { $0 == 0 ? a : $0 == 1 ? b : 0 }) }
    let ana = Caption(start: 0, end: 1, text: "", embedding: v(1, 0), speakerName: "Ana", speakerNameSource: .user)
    let bea = Caption(start: 2, end: 3, text: "", embedding: v(0.9, 0.44), speakerName: "Bea", speakerNameSource: .user)  // 0.9 alike
    let between = Caption(start: 4, end: 5, text: "", embedding: v(0.97, 0.2))  // 0.98 to Ana, 0.97 to Bea
    let nearAna = Caption(start: 6, end: 7, text: "", embedding: v(1, 0.03))
    let both = SpeakerNames([ana, bea])
    XCTAssertNil(both.name(for: between))
    XCTAssertEqual(both.name(for: nearAna)?.name, "Ana")
    XCTAssertEqual(SpeakerNames([ana]).name(for: between)?.name, "Ana")
    XCTAssertEqual(both.ranked(for: between).first, "Ana", "the picker still lists the nearest first")
  }

  /// A voice named on an earlier day (another speaker number by now) suggests its name today.
  func testNamedVoicesCarryAcrossDays() {
    func v(_ k: Int, _ noise: Float = 0) -> [Float] { SpeakerDiarizer.normalized((0..<128).map { $0 == k ? 1 : ($0 == k + 1 ? noise : 0) }) }
    let lastWeek = Caption(start: 0, end: 4, text: "", embedding: v(3), speaker: 17, speakerName: "Guillermo", speakerNameSource: .user)
    let today = [Caption(start: 7 * 86_400, end: 7 * 86_400 + 4, text: "hola", embedding: v(3, 0.2), speaker: 412),
                 Caption(start: 7 * 86_400 + 5, end: 7 * 86_400 + 9, text: "hi", embedding: v(9), speaker: 413)]
    let names = SpeakerNames(today, history: VoiceProfiles([lastWeek]))
    XCTAssertEqual(names.name(for: today[0])?.name, "Guillermo")
    XCTAssertEqual(names.name(for: today[0])?.kind, .suggested)
    XCTAssertNil(names.name(for: today[1]))
    XCTAssertEqual(names.all, ["Guillermo"])
  }

  /// Names to pick from are ranked by how alike their voices are to the line's.
  func testNamesRankedByVoice() {
    func v(_ k: Int) -> [Float] { (0..<128).map { $0 == k ? 1 : 0 } }
    let named = [
      Caption(start: 0, end: 1, text: "", embedding: v(1), speakerName: "Ana", speakerNameSource: .user),
      Caption(start: 1, end: 2, text: "", embedding: v(1), speakerName: "Ana", speakerNameSource: .user),
      Caption(start: 2, end: 3, text: "", embedding: v(2), speakerName: "Ben", speakerNameSource: .user),
      Caption(start: 3, end: 4, text: "", speakerName: "Cy", speakerNameSource: .user),
    ]
    let names = SpeakerNames(named)
    let nearBen = SpeakerDiarizer.normalized((0..<128).map { $0 == 2 ? 1 : $0 == 1 ? 0.3 : 0 })
    XCTAssertEqual(names.ranked(for: Caption(start: 9, end: 10, text: "x", embedding: nearBen)), ["Ben", "Ana", "Cy"])
    XCTAssertEqual(names.ranked(for: Caption(start: 9, end: 10, text: "x")), names.all, "no voice: by use")
  }

  /// Many lines of a name collapse into a profile per distinct voice (the average); different names never mix.
  func testVoiceProfilesCondense() {
    func v(_ k: Int, _ noise: Float) -> [Float] { SpeakerDiarizer.normalized((0..<128).map { $0 == k ? 1 : ($0 == 100 ? noise : 0) }) }
    var lines: [Caption] = []
    for i in 0..<200 {  // one voice, lightly varied
      lines.append(Caption(start: Double(i), end: Double(i) + 1, text: "", embedding: v(3, Float(i % 5) * 0.05), speaker: 7,
                           speakerName: "Priya", speakerNameSource: .user))
    }
    // The same name through another microphone (a different-sounding voice), and someone else.
    lines.append(Caption(start: 300, end: 301, text: "", embedding: v(40, 0), speakerName: "Priya", speakerNameSource: .agent))
    lines.append(Caption(start: 302, end: 303, text: "", embedding: v(3, 0), speakerName: "Sam", speakerNameSource: .agent))
    let p = VoiceProfiles(lines)
    XCTAssertEqual(p.profiles.map(\.name).sorted(), ["Priya", "Priya", "Sam"])
    XCTAssertEqual(p.profiles.first { $0.name == "Priya" && $0.lines > 1 }?.lines, 200)
    XCTAssertEqual(p.numberVotes[7], ["Priya": 200_000])
    // The one-line agent guess doesn't suggest its name; the user's named voice does.
    XCTAssertEqual(p.profiles.filter(\.suggests).map(\.name).sorted(), ["Priya"])
  }

  /// Names and refined text survive the database; an agent never replaces a name the user gave.
  func testNamesAndRefinedTextAreStored() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    db.addCaptions([Caption(start: 10, end: 12, text: "hello their", speaker: 1), Caption(start: 13, end: 14, text: "hi", speaker: 2)])
    let rows = db.captions(from: 0, to: 100).flatMap(\.rowIDs)
    XCTAssertEqual(rows.count, 2)
    db.setSpeakerName("Priya", source: .user, rows: [rows[0]])
    db.setSpeakerName("Pat", source: .agent, rows: rows)
    db.refineCaptions([(rows[0], "Hello there."), (rows[1], "Hi!")])
    var back = db.captions(from: 0, to: 100)
    XCTAssertEqual(back.map(\.speakerName), ["Priya", "Pat"])
    XCTAssertEqual(back.map(\.speakerNameSource), [.user, .agent])
    XCTAssertEqual(back.map(\.text), ["Hello there.", "Hi!"])
    XCTAssertEqual(back[0].originalText, "hello their", "the original is kept")
    // Search finds the refined words, not the replaced ones; refining again keeps the first original.
    func matches(_ word: String) -> Int {
      var handle: OpaquePointer?
      sqlite3_open_v2(dir.appendingPathComponent("opticon.sqlite").path, &handle, SQLITE_OPEN_READONLY, nil)
      defer { sqlite3_close(handle) }
      var stmt: OpaquePointer?
      sqlite3_prepare_v2(handle, "SELECT count(*) FROM captions_fts WHERE captions_fts MATCH '\(word)'", -1, &stmt, nil)
      defer { sqlite3_finalize(stmt) }
      return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : -1
    }
    XCTAssertEqual(matches("there"), 1)
    XCTAssertEqual(matches("their"), 0, "the replaced words aren't found any more")
    db.refineCaptions([(rows[0], "Hello, there.")])
    XCTAssertEqual(db.captions(from: 0, to: 100)[0].originalText, "hello their")
    db.setSpeakerName(nil, source: .user, rows: [rows[0]])
    back = db.captions(from: 0, to: 100)
    XCTAssertNil(back[0].speakerName)
    XCTAssertNil(back[0].speakerNameSource)
  }

  /// Embeddings of either length survive the database; the speaker number does too.
  func testStoresSpeakerNumbers() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    let e = SpeakerDiarizer.normalized((0..<128).map { Float($0) })
    let old = SpeakerDiarizer.normalized((0..<256).map { Float($0 % 7) })  // as stored before 0.4.4
    db.addCaptions([Caption(start: 10, end: 12, text: "hello", embedding: e, speaker: 42),
                    Caption(start: 13, end: 14, text: "hi"),
                    Caption(start: 15, end: 17, text: "older", embedding: old)])
    let back = db.captions(from: 0, to: 100)
    XCTAssertEqual(back.map(\.speaker), [42, nil, nil])
    XCTAssertEqual(back[0].embedding, e)
    XCTAssertNil(back[1].embedding)
    XCTAssertEqual(back[2].embedding, old)
  }
}

/// How often a named line's name would be suggested right from the other named lines, on the real
/// captions (counts only). Opt in: OPTICON_NAMES_EVAL=1.
final class SpeakerNameEvaluation: XCTestCase {
  @MainActor
  func testSuggestionsOnRealNames() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_NAMES_EVAL"] == "1" else { throw XCTSkip("set OPTICON_NAMES_EVAL=1") }
    let folder = Settings.shared.storageFolder
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    let now = Date().timeIntervalSince1970
    let everything: [Caption] = db.namedCaptions(from: now - 30 * 86_400, to: now).filter { $0.embedding?.count == SpeakerDiarizer.dimensions }
    try XCTSkipIf(everything.count < 20, "too few named lines")
    print("all named lines with a voice: \(everything.count)")
    let all = everything
    let lines = stride(from: 0, to: all.count, by: max(1, all.count / 1500)).map { all[$0] }  // keeps it to minutes
    print("named lines with a voice: \(lines.count), names: \(Set(lines.compactMap(\.speakerName)).count)")
    var right = 0, wrong = 0, none = 0
    for i in stride(from: 0, to: lines.count, by: max(1, lines.count / 200)) {
      var others = lines
      others.remove(at: i)
      var probe = lines[i]
      probe.speakerName = nil
      probe.speakerNameSource = nil
      probe.speaker = nil
      switch SpeakerNames([], history: VoiceProfiles(others)).name(for: probe)?.name {
      case nil: none += 1
      case lines[i].speakerName: right += 1
      default: wrong += 1
      }
    }
    print("right \(right), wrong \(wrong), none \(none)")
  }
}
