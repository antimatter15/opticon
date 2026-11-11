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

  /// The task's prompt for these caption lines (their database rows).
  static func prompt(_ lines: [Caption], scratch: String = "the task's scratch folder (named above)") -> String {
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
    return """
      Refine the transcript of the captions from \(local.string(from: Date(timeIntervalSince1970: start))) to \
      \(local.string(from: Date(timeIntervalSince1970: end))) (Unix \(Int(start))–\(Int(end.rounded(.up)))): \
      \(rows.count) rows of `captions`, ids \(ranges(rows)) (exactly these rows; other captions around them are \
      context only).

      \(names)

      Two jobs, using what was said and what was on screen at the time. Start with what was on screen:

          SELECT datetime(min(f.time), 'unixepoch', 'localtime') AS first, datetime(max(f.time), 'unixepoch', 'localtime') AS last,
                 c.app, c.window, c.url
          FROM frames f JOIN contexts c ON c.id = f.context_id
          WHERE f.time BETWEEN \(Int(start) - 60) AND \(Int(end.rounded(.up)) + 60)
          GROUP BY c.id ORDER BY min(f.time);

      The sound may come from a window that isn't in front (a video in another tab or window): check \
      `contexts.windows_json` for a few frames if the front window doesn't explain it (it's long; never select it \
      for many rows). Then on-screen text (`line_spans`) and a few frames where it helps.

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

      Write the result as JSON to `\(scratch)/\(resultFile)` (with a script or a file write; it's read when \
      you finish), one entry per row, every row id above exactly once:

      {"title": "Weekly design review",
       "speakers": [{"number": 12, "name": "Priya Shah", "evidence": "Her name tile at 4:02 PM; introduced as…"}],
       "captions": [{"id": 23808, "text": "The refined text of this row.", "speaker": "Priya Shah"}]}

      `title` names this transcript in a few words, as a list of transcripts would show it: the meeting or call \
      (its calendar or window title if there is one), or the video ("Jared Isaacman interview, Everyday \
      Astronaut"); for several interleaved things, the main one and "and N more". `speaker` is the person's \
      label for that row, or null when you can't tell. `speakers` lists each person once, with the voice number \
      most of their rows have (null if none) and your evidence.

      Then end with your usual JSON answer, which is shown as this transcript's summary:
      - first, a text block summarizing what was said: the topics, main points and any decisions or action \
        items, attributed to the speakers by name (a few short paragraphs or bullets; one section per video or \
        conversation if several are interleaved);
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
    let rows = lines.flatMap(\.rowIDs)
    guard !rows.isEmpty, refining.isDisjoint(with: rows), let first = lines.first, let last = lines.last, let db = database
    else { return false }
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    let title = "Refine the transcript from \(f.string(from: Date(timeIntervalSince1970: first.start))) to "
      + "\(f.string(from: Date(timeIntervalSince1970: last.end)))"
    error = nil
    weak var started: AgentTask?
    let task = AgentRunner.shared.submit(
      TranscriptRefiner.prompt(lines), storage: storage, viewing: nil, title: title, purpose: TranscriptRefiner.purpose,
      transcript: first.start, resultFile: TranscriptRefiner.resultFile
    ) { [self] data in
      refining.subtract(rows)
      guard let data, let result = TranscriptRefiner.parse(data, rows: Set(rows)) else {
        if started?.state != .cancelled { error = "The agent didn't return a refined transcript." }
        return
      }
      // The task stays a one-line card named after the transcript; clicking it opens the transcript.
      if let task = started {
        if let t = result.title { task.rename(t) }
        task.collapsed = true
      }
      let id = started?.id.uuidString
      Task {
        await Task.detached(priority: .userInitiated) { TranscriptRefiner.store(result, in: db, task: id) }.value
        revision += 1
      }
    }
    started = task
    guard task != nil else {
      error = "No agent is available (Claude Code or Codex)."
      return false
    }
    refining.formUnion(rows)
    return true
  }
}

extension TranscriptRefiner {
  /// Stores an agent's refined text and names (never over names the user gave).
  nonisolated static func store(_ r: Result, in db: TextDatabase, task: String? = nil) {
    db.refineCaptions(r.texts.map { (row: $0.key, text: $0.value) }, task: task)
    for (name, rows) in Dictionary(grouping: r.names.keys, by: { r.names[$0]! }) {
      db.setSpeakerName(name, source: .agent, rows: rows)
    }
  }
}
