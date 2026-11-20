import Foundation
import SwiftUI

/// Refine Transcript: an agent task that cleans up a stretch of captions (misheard words, punctuation)
/// and names its speakers, from what was said and what was on screen then. The agent writes its result
/// to `resultFile` in its scratch folder; Opticon reads it when the task ends and stores the refined text
/// (as `captions.text`, the recognized text moving to `original_text`) and names (`captions.speaker_name`, source 'agent'; never over the user's).
enum TranscriptRefiner {
  static let resultFile = "transcript.json"
  /// How the task describes itself to the agent (in place of "the user typed this question…").
  static let purpose = """
    The user pressed Refine Transcript on a transcript in Opticon's Playback (their screen history). Do the task \
    below using their Opticon data, as described in the skill below.
    """

  /// The task's prompt for these caption lines (their database rows). `meetings`: those already set around them.
  static func prompt(_ lines: [Caption], meetings: [Meeting] = [], now: Date = Date(),
                     scratch: String = "the task's scratch folder (named above)") -> String {
    let rows = lines.flatMap(\.rowIDs).sorted()
    let start = lines.map(\.start).min() ?? 0, end = lines.map(\.end).max() ?? 0
    let local = DateFormatter()
    local.dateFormat = "yyyy-MM-dd h:mm:ss a"
    var given: [String: Set<Int>] = [:]
    for c in lines where c.speakerNameSource == .user {
      if let n = c.speakerName { given[n, default: []].formUnion(c.rowIDs.map(Int.init)) }
    }
    let names = given.isEmpty ? "The user hasn't named any speakers here yet." : """
      The user named these speakers in the transcript (ground truth: keep their names exactly as written, and \
      use their voices to recognize the same people elsewhere): \
      \(given.sorted { $0.key < $1.key }.map { "\($0.key) (rows \($0.value.sorted().prefix(8).map(String.init).joined(separator: ", "))\($0.value.count > 8 ? ", …" : ""))" }.joined(separator: "; ")).
      """
    let existing = meetings.isEmpty ? "No meetings are set around these rows yet." : """
      These meetings are already set around these rows (from an earlier refinement): \
      \(meetings.map { "\"\($0.title ?? "untitled")\" from Unix \(Int($0.start)) to \($0.end.map { "\(Int($0.rounded(.up)))" } ?? "(still going on)")" }.joined(separator: "; ")).
      """
    return """
      Refine the transcript of the captions from \(local.string(from: Date(timeIntervalSince1970: start))) to \
      \(local.string(from: Date(timeIntervalSince1970: end))) (Unix \(Int(start))–\(Int(end.rounded(.up)))): \
      \(rows.count) rows of `captions`, ids \(ranges(rows)) (exactly these rows; other captions around them are \
      context only).

      \(names)

      Three jobs, using what was said and what was on screen at the time. Start with what was on screen:

          SELECT datetime(min(f.time), 'unixepoch', 'localtime') AS first, datetime(max(f.time), 'unixepoch', 'localtime') AS last,
                 c.app, c.window, c.url
          FROM frames f JOIN contexts c ON c.id = f.context_id
          WHERE f.time BETWEEN \(Int(start) - 60) AND \(Int(end.rounded(.up)) + 60)
          GROUP BY c.id ORDER BY min(f.time);

      The sound may come from a window that isn't in front (a video in another tab or window): check \
      `contexts.windows_json` for a few frames if the front window doesn't explain it (it's long; never select it \
      for many rows). Then on-screen text (the skill says how it's read) and a few frames where it helps.

      1. **Clean up the text.** Speech recognition mishears names, jargon and words that sound alike; fix \
      those from context (names and terms on screen, the topic), and fix punctuation, capitalization and \
      obviously broken sentences. Don't summarize, paraphrase or reorder, and don't drop real content: it's \
      a transcript, so keep what each person said, minus recognition garbage, stutters ("the, the, the") and \
      fillers ("um", "uh"). \
      Only change a word when the context supports it: if you can't tell what was said, keep the words as \
      recognized rather than guess. Keep each row's text to that row's own words: a sentence may run across \
      rows, and a word or two may move to the neighboring row when they belong to that row's speaker or a \
      word was split at the boundary. A row cut off mid-sentence (by the start or end of this stretch, or by \
      the audio switching to something else) begins or ends with "…". Leave a row unchanged if it's fine.

      2. **Name the speakers.** `speaker` numbers group lines by voice, but they can be wrong, especially in \
      quick exchanges, and all the lines from one recognition chunk share one embedding: decide short \
      interjections and replies by what's said, not by their number. Work out who each voice is from \
      on-screen names (call participant tiles and the highlighted speaker, video titles and channel names, \
      lower-third captions), introductions and people addressed by name, and the user's names above. Several \
      videos, or a call and a video, can be interleaved: tell them apart by what was on screen at the time; the \
      rows right where the audio switches are the likeliest to have the wrong number. A clip quoted inside a \
      video (an interview, a movie scene) is its own speaker. Where no frames were captured, go by what's said, \
      and say so. \
      Name the people in videos too (here that takes the place of labeling a video's speech by its source). \
      `microphone` rows are the user.
      The name is a short label shown before each line: the person's name when it's on screen or said, or \
      when they're clearly the known host or narrator of the show or channel on screen (say so in the \
      evidence); otherwise the channel or show's name for its host or narrator ("Kurzgesagt"), or a short \
      description ("Interviewer"). Use one label per \
      person throughout, with no notes in it (not "Tim Dodd (Everyday Astronaut)"). Without real evidence, \
      leave the row's name null. A row goes to whoever says most of it.

      3. **Divide it into meetings.** A transcript is cut where the speech pauses for 2 minutes, which can \
      run two calls together or cut one in two. Say what these rows really are: one meeting (a call, a video, an \
      interview) or several, each with its start and end (Unix seconds; a meeting may begin before these rows or \
      continue after them when the captions around them belong to it). \(existing) The meetings you return \
      replace every meeting they overlap and every one that starts within this stretch: to keep one, return it \
      (as it was, or adjusted); to merge two, return one meeting over both; to split one, return its parts. \
      If one is still going on (its last lines are within the last few minutes before \
      \(local.string(from: now)) and it hasn't wrapped up), give `end` as null: it then ends where its \
      speech next pauses for 2 minutes. Leave stray speech that's part of no meeting out of all of them.

      Write the result as JSON to `\(scratch)/\(resultFile)` (with a script or a file write; it's read when \
      you finish), one entry per row, every row id above exactly once:

      {"title": "Weekly design review with Priya Shah",
       "meetings": [{"title": "Weekly design review with Priya Shah", "kind": "call", "start": 1762380000, "end": 1762383600,
                     "summary": [{"type": "text", "text": "Priya walked through…"}, {"type": "moment", "time": 1762380412, "caption": "…"}]}],
       "speakers": [{"number": 12, "name": "Priya Shah", "evidence": "Her name tile at 4:02 PM; introduced as…"}],
       "captions": [{"id": 23808, "text": "The refined text of this row.", "speaker": "Priya Shah"}]}

      Each meeting's `title` names it in a few words, as a list of transcripts would show it: the meeting or call \
      (its calendar or window title if there is one), or the video ("Jared Isaacman interview, Everyday \
      Astronaut"); for several interleaved things, the main one and "and N more". A call's title says who it's \
      with: the other people on it (not the user), by name ("Call with Priya Shah", "Design review with Priya \
      Shah and Sam Lee", "Call with Acme (3 people)" when there are many or only their company is known). Look \
      for them in the call window's title, its participant tiles and list, the calendar event's guests, the \
      FaceTime, Messages or phone contact, and names said in the call. Look at screenshots of the call too (a few \
      frames from its start, middle and end, as the skill says to view them, cropped to the call window): the \
      participant tiles, their name labels, the shared screen and the window's header show who's on it even \
      where its text wasn't read or was misread. A generic title ("Zoom Meeting", \
      "FaceTime", "Untitled") is replaced by who it's with. If who it's with can't be told, leave them out \
      rather than guess. The top-level `title` names \
      the whole stretch the same way. Each meeting's `kind` says what it is: "call" (a meeting or call the user \
      took part in, or a conversation in the room: there are `microphone` rows, or the call app was open), "video", \
      "lecture" (a talk, class or presentation), "podcast" (or a radio show or audiobook), or "other". Each \
      meeting's `summary` is blocks as in your answer (below), about that meeting alone, shaped by its kind: for a \
      call, the topics, decisions and action items (who owes what, by name); for a lecture, the main ideas and \
      takeaways in order, and any references or assignments mentioned; for a video or podcast, what it's about \
      and its main points; attributed to the speakers by name, with 1–3 moments that show them. `speaker` is the person's \
      label for that row, or null when you can't tell. `speakers` lists each person once, with the voice number \
      most of their rows have (null if none) and your evidence.

      Then end with your usual JSON answer, which is this task's record (and the summary of any rows that \
      aren't in a meeting):
      - first, a text block summarizing what was said: the topics, main points and any decisions or action \
        items, attributed to the speakers by name (a few short paragraphs or bullets; one section per meeting, \
        video or conversation);
      - then a short text block saying who's who and how sure you are, with the evidence;
      - then 1–4 moments or crops that show the speakers or what they discussed.
      """
  }

  /// Row ids as ranges: "23801–23830, 23840".
  static func ranges(_ ids: [Int64]) -> String {
    var out: [String] = []
    var i = 0
    while i < ids.count {
      var j = i
      while j + 1 < ids.count, ids[j + 1] == ids[j] + 1 { j += 1 }
      out.append(i == j ? "\(ids[i])" : "\(ids[i])–\(ids[j])")
      i = j + 1
    }
    return out.joined(separator: ", ")
  }

  /// What an agent wrote.
  struct Result: Equatable {
    var texts: [Int64: String] = [:]
    var names: [Int64: String] = [:]
    /// The transcript's name (the task takes it as its title).
    var title: String?
    /// The meetings it divided the stretch into (nil if it didn't say: the meetings are left as they were).
    var meetings: [Meeting]?
  }

  /// Reads the result file: refined texts and names for the rows asked about (others are ignored), or
  /// nil if it's missing or unreadable.
  static func parse(_ data: Data, rows: Set<Int64>) -> Result? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let captions = obj["captions"] as? [[String: Any]]
    else { return nil }
    var r = Result()
    r.title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    if r.title?.isEmpty == true { r.title = nil }
    if let list = obj["meetings"] as? [[String: Any]] {
      r.meetings = list.compactMap { m in
        guard let start = AgentAnswer.time(m["start"]) else { return nil }
        let end = AgentAnswer.time(m["end"]).flatMap { $0 > start ? $0 : nil }
        let title = (m["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var summary: String?
        if let blocks = m["summary"] as? [[String: Any]], !blocks.isEmpty {
          summary = (try? JSONSerialization.data(withJSONObject: ["blocks": blocks])).flatMap { String(data: $0, encoding: .utf8) }
        } else if let text = (m["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
          summary = (try? JSONSerialization.data(withJSONObject: ["blocks": [["type": "text", "text": text]]])).flatMap { String(data: $0, encoding: .utf8) }
        }
        return Meeting(start: start, end: end, title: title?.isEmpty == false ? title : nil, summary: summary,
                       kind: (m["kind"] as? String).flatMap { Meeting.Kind(loosely: $0) })
      }
    }
    for c in captions {
      guard let id = (c["id"] as? NSNumber)?.int64Value, rows.contains(id) else { continue }
      if let t = (c["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { r.texts[id] = t }
      if let n = (c["speaker"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { r.names[id] = n }
    }
    return r
  }
}

/// Refine Transcript tasks running, wherever they were asked: they outlive Playback (which is made anew
/// each time it opens), store what the agent returns themselves, and tell any open Playback to reload.
@MainActor
final class TranscriptRefinements: ObservableObject {
  static let shared = TranscriptRefinements()
  /// Caption rows being refined, and why the last refine failed.
  @Published private(set) var refining: Set<Int64> = []
  @Published var error: String?
  /// Bumped when refined text or names were stored.
  @Published private(set) var revision = 0

  /// Starts a task for these lines; false if none could start (no agent, or they're being refined).
  @discardableResult
  func refine(_ lines: [Caption], storage: URL, database: TextDatabase?) -> Bool {
    refineTask(lines, storage: storage, database: database) != nil
  }

  /// Starts a task for the captions from `start` to `end`; with no end, for the whole transcript around
  /// `start` (its meeting, or its stretch of speech). For agents and daemons (`opticon-refine`): the task, or
  /// why none started.
  func refine(from start: TimeInterval, to end: TimeInterval?, storage: URL, database: TextDatabase?) -> Result<AgentTask, RefineError> {
    guard let db = database else { return .failure(.message("Opticon's database isn't open.")) }
    let day: TimeInterval = 86_400
    let captions = db.captions(from: start - (end == nil ? day : 0), to: end ?? start + day)
    let lines: [Caption]
    if let end {
      lines = captions.filter { ($0.start + $0.end) / 2 >= start && ($0.start + $0.end) / 2 <= end }
    } else {
      lines = Transcripts.around(start, lines: captions, meetings: db.meetings(from: start - day, to: start + day))?.lines ?? []
    }
    guard !lines.isEmpty else { return .failure(.message("No captions there.")) }
    let rows = lines.flatMap(\.rowIDs)
    guard refining.isDisjoint(with: rows) else { return .failure(.message("Those captions are being refined already.")) }
    guard let task = refineTask(lines, storage: storage, database: db) else { return .failure(.message(error ?? "No agent is available (Claude Code or Codex).")) }
    return .success(task)
  }

  enum RefineError: Error { case message(String) }

  @discardableResult
  private func refineTask(_ lines: [Caption], storage: URL, database: TextDatabase?) -> AgentTask? {
    let rows = lines.flatMap(\.rowIDs)
    guard !rows.isEmpty, refining.isDisjoint(with: rows), let first = lines.first, let last = lines.last, let db = database
    else { return nil }
    let span = (lines.map(\.start).min() ?? first.start)...(lines.map(\.end).max() ?? last.end)
    let around = db.meetings(from: span.lowerBound, to: span.upperBound)
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    let title = "Refine the transcript from \(f.string(from: Date(timeIntervalSince1970: first.start))) to "
      + "\(f.string(from: Date(timeIntervalSince1970: last.end)))"
    error = nil
    weak var started: AgentTask?
    let task = AgentRunner.shared.submit(
      TranscriptRefiner.prompt(lines, meetings: around), storage: storage, viewing: nil, title: title, purpose: TranscriptRefiner.purpose,
      transcript: first.start, resultFile: TranscriptRefiner.resultFile
    ) { [self] data in
      refining.subtract(rows)
      guard let data, let result = TranscriptRefiner.parse(data, rows: Set(rows)) else {
        if started?.state != .cancelled { error = "The agent didn't return a refined transcript." }
        return
      }
      // The task stays a one-line card named after the transcript; clicking it opens the transcript. Divided into
      // several meetings, each is a card of its own (the task the first of them).
      if let task = started {
        let meetings = result.meetings ?? []
        if meetings.count > 1 {
          AgentRunner.shared.split(task, into: meetings.map { m in
            (m.start, m.title ?? "Transcript from \(f.string(from: Date(timeIntervalSince1970: m.start)))")
          })
        } else if let t = result.title ?? meetings.first?.title {
          task.rename(t)
        }
        task.collapsed = true
      }
      let id = started?.id.string
      Task {
        await Task.detached(priority: .userInitiated) { TranscriptRefiner.store(result, in: db, task: id, refined: span) }.value
        revision += 1
      }
    }
    started = task
    guard let task else {
      error = "No agent is available (Claude Code or Codex)."
      return nil
    }
    refining.formUnion(rows)
    return task
  }
}

extension TranscriptRefiner {
  /// Stores an agent's refined text and names (never over names the user gave).
  /// `refined`: the time the refined rows span (meetings starting in it are replaced by those the agent found).
  nonisolated static func store(_ r: Result, in db: TextDatabase, task: String? = nil, refined: ClosedRange<TimeInterval>? = nil) {
    db.refineCaptions(r.texts.map { (row: $0.key, text: $0.value) }, task: task)
    if let meetings = r.meetings, let refined { db.replaceMeetings(refined: refined, with: meetings, task: task) }
    for (name, rows) in Dictionary(grouping: r.names.keys, by: { r.names[$0]! }) {
      db.setSpeakerName(name, source: .agent, rows: rows)
    }
  }
}
