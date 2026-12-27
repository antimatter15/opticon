import AppKit
import SwiftUI
import PDFKit
import XCTest
@testable import Opticon

final class AgentRunnerTests: XCTestCase {
  func testParsesBlocks() {
    let a = AgentAnswer.parse("""
      Here you go:
      ```json
      {"blocks": [
        {"type": "text", "text": "Hi"},
        {"type": "moment", "time": 1762366512.5, "caption": "A"},
        {"type": "crop", "time": "2026-11-04 15:30:00", "x": 0.1, "y": 0.2, "w": 0.3, "h": 0.4},
        {"type": "bar_chart", "title": "T", "unit": "h", "bars": [{"label": "X", "value": 2}, {"label": "Y", "value": "1.5"}]},
        {"type": "pie_chart", "slices": {"a": 1, "b": 3}},
        {"type": "unknown"}
      ]}
      ```
      """)
    XCTAssertEqual(a.blocks.count, 5)
    XCTAssertEqual(a.blocks[0], .text("Hi"))
    XCTAssertEqual(a.blocks[1], .moment(time: 1762366512.5, region: nil, caption: "A"))
    guard case let .moment(t, r, _) = a.blocks[2] else { return XCTFail() }
    XCTAssertGreaterThan(t, 1_700_000_000)
    XCTAssertEqual(r!.minX, 0.1, accuracy: 1e-9)
    XCTAssertEqual(r!.height, 0.4, accuracy: 1e-9)
    XCTAssertEqual(a.blocks[3], .bars(title: "T", unit: "h", data: [.init(label: "X", value: 2), .init(label: "Y", value: 1.5)]))
    XCTAssertEqual(a.blocks[4], .pie(title: nil, unit: nil, data: [.init(label: "b", value: 3), .init(label: "a", value: 1)]))
  }

  /// A list closed with `}` (as Muse once answered): the brackets are put right and the blocks still read.
  func testRepairsMismatchedBrackets() {
    let raw = #"{"blocks": [{"type": "text", "text": "Top apps [today]."}, {"type": "bar_chart", "title": "Apps", "unit": "h", "bars": [{"label": "Chrome", "value": 6.49}, {"label": "Messages", "value": 1.33}}}, {"type": "moment", "time": 1795036774.7, "caption": "Chrome"}]}"#
    let a = AgentAnswer.parse(raw)
    XCTAssertEqual(a.blocks.count, 3)
    XCTAssertEqual(a.blocks.first, .text("Top apps [today]."))
    if case .bars(_, _, let data)? = a.blocks.dropFirst().first { XCTAssertEqual(data.map(\.label), ["Chrome", "Messages"]) } else { XCTFail("no chart") }
    XCTAssertNil(AgentAnswer.repairingBrackets(#"{"a": [1, {"b": "}]"}]}"#))  // (already right; brackets in strings don't count)
  }

  func testPlainTextForClipboard() {
    // (A moment from another year, 2025: copied with its year.)
    let t = Date(timeIntervalSince1970: 1_762_366_512)
    let f = DateFormatter()
    f.dateFormat = "MMM d, yyyy, h:mm:ss a"
    let a = AgentAnswer(blocks: [
      .text("Mostly **iTerm2**."),
      .moment(time: t.timeIntervalSince1970, region: nil, caption: "The terminal"),
      .bars(title: "Hours", unit: "h", data: [.init(label: "iTerm2", value: 3.5), .init(label: "Chrome", value: 1)]),
    ])
    XCTAssertEqual(a.plainText, """
      Mostly **iTerm2**.

      - \(f.string(from: t)): The terminal

      Hours (h):
      - iTerm2: 3.50h
      - Chrome: 1h
      """)
  }

  static func friday(hour: Int) -> Date {
    var c = DateComponents(year: 2026, month: 11, day: 6, hour: hour)  // a Friday
    c.calendar = .current
    return c.date!
  }

  func testTimedSuggestions() {
    let cal = Calendar.current
    let fri = Self.friday(hour: 15), thu = cal.date(byAdding: .day, value: -1, to: fri)!
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: fri, recordedToday: true).map(\.title), ["Weekly time report"])
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: Self.friday(hour: 11), recordedToday: true), [], "Friday morning")
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: Self.friday(hour: 19), recordedToday: true).map(\.title),
                   ["Weekly time report"], "Friday evening: the weekly report, not the day")
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: cal.date(byAdding: .hour, value: 3, to: thu)!, recordedToday: true)
                     .map(\.title), ["Summarize my day"], "Thursday 6 PM")
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: thu, recordedToday: true), [], "Thursday 3 PM")
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: cal.date(byAdding: .hour, value: 3, to: thu)!, recordedToday: false), [],
                   "nothing recorded today")
    // One per day / week.
    let thuEvening = cal.date(byAdding: .hour, value: 3, to: thu)!
    XCTAssertEqual(PlaybackModel.timedSuggestions(now: thuEvening, recordedToday: true).first?.id,
                   PlaybackModel.timedSuggestions(now: cal.date(byAdding: .hour, value: 2, to: thuEvening)!, recordedToday: true).first?.id)
  }

  func testFallsBackToText() {
    XCTAssertEqual(AgentAnswer.parse("Just words.").blocks, [.text("Just words.")])
    XCTAssertEqual(AgentAnswer.parse("{not json}").blocks, [.text("{not json}")])
    // Milliseconds are taken as such.
    XCTAssertEqual(AgentAnswer.parse(#"{"blocks":[{"type":"moment","time":1762366512500}]}"#).blocks,
                   [.moment(time: 1762366512.5, region: nil, caption: nil)])
  }

  @MainActor
  func testSavesAndRestoresTasks() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agent-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let raw = #"{"blocks":[{"type":"text","text":"Hi"},{"type":"moment","time":1762366512.5}]}"#
    let done = AgentTask(preview: "q1", agent: .codex, answer: AgentAnswer.parse(raw), steps: ["$ sqlite3 x"])
    // A finished task saves the raw answer only when it came from a run; give the record one directly.
    var rec = done.record
    rec.answer = raw
    rec.collapsed = true
    db.saveAgentTask(rec)
    let running = AgentTask(preview: "q2", agent: .claudeCode, answer: nil, steps: [], running: true,
                            asked: Date(timeIntervalSince1970: 1_762_000_000))
    db.saveAgentTask(running.record)

    let loaded = db.agentTasks()
    XCTAssertEqual(loaded.map(\.prompt), ["q2", "q1"])  // oldest first
    let restored = loaded.compactMap(AgentTask.init(restoring:))
    XCTAssertEqual(restored.count, 2)
    XCTAssertEqual(restored[1].id, done.id)
    XCTAssertEqual(restored[1].state, .done)
    XCTAssertTrue(restored[1].collapsed)
    XCTAssertEqual(restored[1].answer, AgentAnswer.parse(raw))
    XCTAssertEqual(restored[1].steps.map(\.text), ["$ sqlite3 x"])
    XCTAssertEqual(restored[1].steps.first?.kind, .tool)
    XCTAssertEqual(restored[0].state, .failed("Stopped when Opticon quit."))
    XCTAssertEqual(restored[0].asked.timeIntervalSince1970, 1_762_000_000)
    // Saving again keeps its answer; deleting removes it.
    db.saveAgentTask(restored[1].record)
    XCTAssertEqual(db.agentTasks().first { $0.id == done.id.string }?.answer, raw)
    db.deleteAgentTask(id: done.id.string)
    XCTAssertEqual(db.agentTasks().map(\.prompt), ["q2"])
  }

  /// A refinement that divided its transcript into meetings: a card for each, in order, the task the first.
  @MainActor
  func testSplitTranscriptIsACardPerMeeting() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agent-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let runner = AgentRunner.shared
    runner.attachForTesting(db)
    defer { runner.attachForTesting(nil) }
    let asked = Date(timeIntervalSince1970: 1_762_000_000)
    let task = AgentTask(preview: "Refine the transcript from 2:00 PM to 3:30 PM", agent: .claudeCode, answer: nil, steps: [], asked: asked)
    let other = AgentTask(preview: "later question", agent: .claudeCode, answer: nil, steps: [], asked: asked)
    runner.addForPreview(task)
    runner.addForPreview(other)
    defer { for t in runner.tasks where t.asked == asked { runner.remove(t) } }

    runner.split(task, into: [(1_762_003_000, "Design review"), (1_762_000_100, "Standup"), (1_762_005_000, "YouTube: SwiftUI talk")])
    let mine = runner.tasks.filter { $0.asked == asked }
    XCTAssertEqual(mine.map(\.prompt), ["Standup", "Design review", "YouTube: SwiftUI talk", "later question"])
    XCTAssertEqual(mine.map(\.transcript), [1_762_000_100, 1_762_003_000, 1_762_005_000, nil])
    XCTAssertTrue(mine[0] === task)
    XCTAssertTrue(mine[1...2].allSatisfy { $0.state == .done && $0.collapsed })
    // The new cards are saved, and come back opening their meetings.
    let restored = db.agentTasks().compactMap(AgentTask.init(restoring:))
    XCTAssertEqual(Set(restored.map(\.prompt)), ["Design review", "YouTube: SwiftUI talk"])
    XCTAssertTrue(restored.allSatisfy { $0.state == .done && $0.collapsed && $0.transcript != nil })
  }

  func testDescribesSteps() {
    XCTAssertEqual(AgentTask.unwrapShell("/bin/zsh -lc 'sqlite3 -readonly x.sqlite'"), "sqlite3 -readonly x.sqlite")
    XCTAssertEqual(AgentTask.describeTool("Read", ["file_path": "/tmp/a/frame.png"]), "Read frame.png")
  }

  func testInstructionsIncludeSkillAndFormat() {
    let s = AgentPrompt.instructions(storage: URL(fileURLWithPath: "/x/Opticon"), workDir: URL(fileURLWithPath: "/tmp/w"),
                                     viewing: Date(timeIntervalSince1970: 1_762_366_512))
    XCTAssertTrue(s.contains("sqlite3 -readonly \"/x/Opticon/opticon.sqlite\""))
    XCTAssertTrue(s.contains("\"bar_chart\""))
    XCTAssertTrue(s.contains("Unix 1762366512.000"))
  }

  func testInstructionsIncludeSelection() {
    let plain = AgentPrompt.instructions(storage: URL(fileURLWithPath: "/x"), workDir: URL(fileURLWithPath: "/tmp/w"),
                                         viewing: Date(timeIntervalSince1970: 1_762_366_512))
    XCTAssertFalse(plain.contains("drawn a box"))
    XCTAssertFalse(plain.contains("stretch of time on the timeline"))
    let s = AgentPrompt.instructions(storage: URL(fileURLWithPath: "/x"), workDir: URL(fileURLWithPath: "/tmp/w"),
                                     viewing: Date(timeIntervalSince1970: 1_762_366_512),
                                     selected: .init(region: CGRect(x: 0.1, y: 0.25, width: 0.5, height: 0.125),
                                                     range: 1_762_366_000...1_762_367_000))
    XCTAssertTrue(s.contains("x 0.1000, y 0.2500, w 0.5000, h 0.1250"))
    XCTAssertTrue(s.contains("Unix 1762366000.000–1762367000.000"))
  }

  func testInstructionsMentionUnreadFrames() {
    let w = URL(fileURLWithPath: "/tmp/w"), x = URL(fileURLWithPath: "/x")
    let none = AgentPrompt.instructions(storage: x, workDir: w, viewing: nil, unread: .init())
    XCTAssertFalse(none.contains("OCR hasn't caught up"))
    let s = AgentPrompt.instructions(storage: x, workDir: w, viewing: nil,
                                     unread: .init(pending: .init(count: 120, from: 1_762_366_000, to: 1_762_366_400.5),
                                                   fast: .init(count: 1, from: 1_762_360_000, to: 1_762_360_000)))
    XCTAssertTrue(s.contains("120 frames captured between"))
    XCTAssertTrue(s.contains("(Unix 1762366000–1762366401)"))
    XCTAssertTrue(s.contains("`ocr_state = 0`"))
    XCTAssertTrue(s.contains("1 frame captured between"))
    XCTAssertTrue(s.contains("`ocr_state = 3`"))
    XCTAssertTrue(s.contains("puts off reading text to save battery"))
    XCTAssertTrue(s.contains("so the backlog is going down"))
    var waiting = AgentPrompt.Unread(pending: .init(count: 5, from: 1_762_366_000, to: 1_762_366_010))
    waiting.reading = .waitingForPower(lowPowerMode: false)
    let w2 = AgentPrompt.instructions(storage: x, workDir: w, viewing: nil, unread: waiting)
    XCTAssertTrue(w2.contains("the Mac is on battery and set to wait for power: nothing is being read"))
  }

  /// Renders Playback over the real recordings with sample agent tasks to build/shots/playback-agent-real.png.
  /// Opt in: OPTICON_RENDER_REAL=1 (the image shows the user's own screen; it stays on this Mac).
  @MainActor
  func testRenderAgentTasksOverRealRecordings() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER_REAL"] == "1" else { throw XCTSkip("set OPTICON_RENDER_REAL=1") }
    _ = NSApplication.shared
    let folder = Settings.shared.storageFolder
    let model = PlaybackModel()
    model.database = TextDatabase(folder: folder)
    await model.load(folder: folder)
    try XCTSkipIf(model.frames.count < 100, "no recordings")
    let n = model.frames.count
    let t0 = model.frames[n - 40].time, t1 = model.frames[n - 80].time
    let runner = AgentRunner.shared
    // Save into a scratch database, never the real one: Playback attaches the runner to its database
    // (the first attach wins), and removing these sample tasks afterwards would delete saved ones.
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agent-render-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    runner.attachForTesting(TextDatabase(folder: scratch))
    XCTAssertFalse(runner.database === model.database)
    runner.detect()
    runner.addForPreview(AgentTask(preview: "how did I spend this afternoon?", agent: .claudeCode, answer: AgentAnswer.parse("""
      {"blocks": [
        {"type": "text", "text": "Mostly in **iTerm2** (about 3 h), then Chrome.\\n\\n- Claude Code sessions\\n- GitHub reviews"},
        {"type": "moment", "time": \(t0), "caption": "The terminal session"},
        {"type": "crop", "time": \(t1), "x": 0.05, "y": 0.1, "w": 0.45, "h": 0.35, "caption": "Top-left of the screen"},
        {"type": "bar_chart", "title": "Time per app", "unit": "h", "bars": [{"label": "iTerm2", "value": 3.1}, {"label": "Google Chrome", "value": 1.25}, {"label": "Messages", "value": 0.5}]},
        {"type": "pie_chart", "title": "Sites", "unit": "min", "slices": [{"label": "github.com", "value": 45}, {"label": "docs.google.com", "value": 30}, {"label": "Other", "value": 12}]}
      ]}
      """), steps: ["$ sqlite3 -readonly opticon.sqlite …"]))
    let collapsed = AgentTask(preview: "which PRs did I review yesterday?", agent: .claudeCode,
                              answer: AgentAnswer.parse("Three."), steps: [])
    collapsed.collapsed = true
    runner.addForPreview(collapsed)
    // Collapsed and asked on another day: not shown on today's frames.
    let older = AgentTask(preview: "an old question from three days ago", agent: .codex, answer: AgentAnswer.parse("Old."),
                          steps: [], asked: Date().addingTimeInterval(-3 * 86400))
    older.collapsed = true
    runner.addForPreview(older)
    runner.addForPreview(AgentTask(preview: "what was the error in the terminal this morning?", agent: .codex, answer: nil,
                                   steps: ["$ sqlite3 -readonly opticon.sqlite \"SELECT … FROM lines_fts WHERE lines_fts MATCH 'error'\""],
                                   running: true))
    for _ in 0..<200 where runner.available.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    model.query = ProcessInfo.processInfo.environment["OPTICON_RENDER_QUERY"] ?? "terminal error"
    if ProcessInfo.processInfo.environment["OPTICON_RENDER_MEETING"] == "1" {
      model.showSuggestionsForPreview([PlaybackModel.meetingSuggestion(.init(app: "Zoom", start: t1 - 3000, end: t1))]
        + PlaybackModel.timedSuggestions(now: Self.friday(hour: 15), recordedToday: true))
    }
    // The timeline zoomed to this many hours (e.g. 1000 for all the way out).
    if let hours = ProcessInfo.processInfo.environment["OPTICON_RENDER_SPAN"].flatMap(Double.init) {
      model.setTimelineSpan(hours * 3600)
    }
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let host = NSHostingView(rootView: PlaybackView(model: model, close: {}))
    let size = NSSize(width: 1512, height: 982)
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds: 4_000_000_000)  // thumbnails
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent("playback-agent-real.png"))
    runner.tasks.forEach(runner.remove)
  }

  /// Asks a real agent a question about the real recordings. Opt in: OPTICON_AGENT_E2E=claudeCode|codex|grok|muse|opencode|antigravity
  /// (and optionally OPTICON_AGENT_PROMPT, and OPTICON_AGENT_SANDBOX=full|ask|none).
  @MainActor
  func testEndToEnd() async throws {
    guard let name = ProcessInfo.processInfo.environment["OPTICON_AGENT_E2E"], let agent = AgentSkill.Agent(rawValue: name)
    else { throw XCTSkip("set OPTICON_AGENT_E2E=claudeCode, codex, grok, muse, opencode or antigravity") }
    let sandboxBefore = Settings.shared.agentSandbox
    defer { Settings.shared.agentSandbox = sandboxBefore }
    if let level = ProcessInfo.processInfo.environment["OPTICON_AGENT_SANDBOX"].flatMap(Settings.AgentSandbox.init(rawValue:)) {
      Settings.shared.agentSandbox = level
    }
    print("sandbox:", Settings.shared.agentSandbox)
    let runner = AgentRunner.shared
    // Saved to a scratch database (checked below), never the real one.
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agent-e2e-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let db = try XCTUnwrap(TextDatabase(folder: scratch))
    runner.attachForTesting(db)
    runner.detect()
    for _ in 0..<300 where runner.available[agent] == nil { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertNotNil(runner.available[agent], "\(agent.name) not found")
    runner.submit(ProcessInfo.processInfo.environment["OPTICON_AGENT_PROMPT"]
                    ?? "Which 3 apps did I use most in the last 24 hours? Give a bar chart and one moment from the top app.",
                  agent: agent, storage: Settings.shared.storageFolder, viewing: Date())
    let task = try XCTUnwrap(runner.tasks.last)
    var printed = 0
    for _ in 0..<(10 * 60 * 5) where !task.state.isFinished {
      try await Task.sleep(nanoseconds: 200_000_000)
      while printed < task.steps.count {
        print("step:", task.steps[printed].text.prefix(200))
        printed += 1
      }
    }
    print("state:", task.state, "elapsed:", Int(task.elapsed))
    print("answer:", task.answer.map { String(describing: $0.blocks) } ?? "nil")
    XCTAssertEqual(task.state, .done)
    // Saved with its answer, and it comes back the same after a restart.
    let saved = try XCTUnwrap(db.agentTasks().first { $0.id == task.id.string })
    XCTAssertEqual(saved.state, "done")
    XCTAssertEqual(AgentTask(restoring: saved)?.answer, task.answer)
    XCTAssertTrue(task.answer?.blocks.contains { if case .text = $0 { return true } else { return false } } ?? false)
  }
}

@MainActor
final class ChartColorTests: XCTestCase {
  func testParsesColorsAndApps() {
    let a = AgentAnswer.parse(##"{"blocks":[{"type":"bar_chart","bars":[{"label":"Coding","value":2,"app":"Xcode"},{"label":"Mail","value":1,"color":"#FF9500"}]}]}"##)
    guard case let .bars(_, _, data) = a.blocks.first else { return XCTFail() }
    XCTAssertEqual(data[0].app, "Xcode")
    XCTAssertEqual(data[1].color, "#FF9500")
  }

  func testResolvesColors() {
    let day = Dictionary(uniqueKeysWithValues: ["iTerm2", "github.com", "Messages"].map { ($0, AppPalette.preferred($0)) })
    func c(_ d: AgentAnswer.Datum) -> Color? { ChartColors.color(for: d, dayColors: day) }
    // Explicit colors win.
    XCTAssertEqual(c(.init(label: "iTerm2", value: 1, color: "#ff9500")), Color(red: 1, green: 149.0 / 255, blue: 0))
    XCTAssertEqual(c(.init(label: "x", value: 1, color: "teal")), .teal)
    XCTAssertEqual(c(.init(label: "x", value: 1, color: "f90")), Color(red: 1, green: 153.0 / 255, blue: 0))
    // Labels matching the timeline (any case; hosts as the timeline writes them) get its colors.
    XCTAssertEqual(c(.init(label: "iterm2", value: 1)), AppPalette.color(for: "iTerm2", in: day))
    XCTAssertEqual(c(.init(label: "www.GitHub.com", value: 1)), AppPalette.color(for: "github.com", in: day))
    // Another label borrowing an app's color.
    XCTAssertEqual(c(.init(label: "Chatting", value: 1, app: "Messages")), AppPalette.color(for: "Messages", in: day))
    // Not an app or site: the chart's default.
    XCTAssertNil(c(.init(label: "Monday", value: 1)))
    XCTAssertNil(c(.init(label: "x", value: 1, color: "not a color")))
  }
}

@MainActor
final class DaemonRecordTests: XCTestCase {
  /// A daemon with a long history opens quickly: its record is the latest 500 events (how many came before said
  /// first), made in well under a second, and made again it's equal to itself, so the view has nothing to lay out anew.
  func testALongRecordIsShortAndQuickToMake() {
    let t0: TimeInterval = 1_795_000_000
    // A check a minute for four days, one in seven with something to say (the rest fold into runs of quiet ones).
    let checks = (0..<5_760).map { i in
      MonitorLog.Entry(time: t0 + Double(i) * 60, status: 0, report: i % 7 == 0 ? "x.com: \(i % 50) minutes this hour" : nil)
    }
    let steps = (0..<300).map { i in
      AgentTask.Step(kind: i % 3 == 0 ? .tool : .text, text: String(repeating: "sqlite3 opticon.sqlite \"select app, count(*) from frames\" ", count: 6),
                     time: Date(timeIntervalSince1970: t0 + Double(i) * 1_100 + 5))
    }
    let started = Date()
    let record = MonitorRecordCard.recordText(steps: steps, checks: checks, prompt: "Yell at me when I doomscroll", asked: Date(timeIntervalSince1970: t0 - 60))
    let took = Date().timeIntervalSince(started)
    let lines = record.string.components(separatedBy: "\n")
    XCTAssertLessThanOrEqual(lines.count, 502)
    XCTAssertTrue(lines[0].contains("Yell at me when I doomscroll"), "the request, first")
    XCTAssertTrue(lines[1].contains("earlier events not shown"), lines[1])
    XCTAssertTrue(lines.last?.contains("nothing to report") == true || lines.last?.contains("x.com") == true || lines.last?.contains("sqlite3") == true)
    XCTAssertLessThan(took, 1, "made in \(took) s")
    let again = MonitorRecordCard.recordText(steps: steps, checks: checks, prompt: "Yell at me when I doomscroll", asked: Date(timeIntervalSince1970: t0 - 60))
    XCTAssertTrue(record.isEqual(to: again), "the same record made twice is equal: its symbols are the same pictures")
    print(String(format: "record of %d checks and %d steps: %d lines in %.3f s", checks.count, steps.count, lines.count, took))
  }
}

@MainActor
final class DaemonRecordCommandTests: XCTestCase {
  /// A command in a daemon's record is the summary of it until it's clicked: then the command too.
  func testACommandIsItsSummaryUntilClicked() {
    let command = AgentTask.Step(kind: .tool, text: "Recent lines per conversation\n$ cd day-2026-11-29; grep -E \"Me:\" captions.txt | head -5", time: Date(timeIntervalSince1970: 1_795_000_100))
    let read = AgentTask.Step(kind: .tool, text: "Read zDNA.png", time: Date(timeIntervalSince1970: 1_795_000_200))
    let asked = Date(timeIntervalSince1970: 1_795_000_000)
    let shut = MonitorRecordCard.recordText(steps: [command, read], checks: [], prompt: "Follow-ups", asked: asked)
    XCTAssertTrue(shut.string.contains("Recent lines per conversation"))
    XCTAssertFalse(shut.string.contains("grep"), shut.string)
    XCTAssertTrue(shut.string.contains("Read zDNA.png"))
    // The command's row is what's clicked (its step's ID); a step with nothing more to show isn't.
    var rows: [String] = []
    shut.enumerateAttribute(.link, in: NSRange(location: 0, length: shut.length)) { value, _, _ in
      if let url = value as? URL { rows.append(url.absoluteString) }
    }
    XCTAssertEqual(rows, [SelectableText.rowScheme + ":" + command.id.uuidString])
    let open = MonitorRecordCard.recordText(steps: [command, read], checks: [], prompt: "Follow-ups", asked: asked, expanded: [command.id.uuidString])
    XCTAssertTrue(open.string.contains("Recent lines per conversation") && open.string.contains("grep -E"), open.string)
    // With nothing said about it, a command is its first line.
    XCTAssertEqual(MonitorRecordCard.summary(ofCommand: "$ python3 - <<'EOF'\nimport re\nEOF"), "$ python3 - <<'EOF'")
    XCTAssertNil(MonitorRecordCard.summary(ofCommand: "Read zDNA.png"))
  }
}

@MainActor
final class RefinedTranscriptPlaceTests: XCTestCase {
  /// A refined transcript's card belongs with its transcript, whenever it was refined: transcripts of the 28th
  /// refined on the 30th were listed under the 30th. Deleting the transcript's time takes the card too.
  func testARefinedTranscriptsCardIsOnItsTranscriptsDay() throws {
    let day: TimeInterval = 86_400, said: TimeInterval = 1_795_000_000, refined = said + 2 * day + 9_000
    let record = TextDatabase.AgentTaskRecord(id: UUID().uuidString, prompt: "Call with Anna", agent: AgentSkill.Agent.claudeCode.rawValue,
                                              asked: refined, state: "done", collapsed: true, transcript: said)
    let card = try XCTUnwrap(AgentTask(restoring: record))
    XCTAssertEqual(card.placed.timeIntervalSince1970, said)
    XCTAssertFalse(Calendar.current.isDate(card.placed, inSameDayAs: card.asked))
    XCTAssertTrue(card.touches(from: said - 60, to: said + 60), "deleting the transcript's time")
    XCTAssertTrue(card.touches(from: refined - 60, to: refined + 60))
    XCTAssertFalse(card.touches(from: said + 3_600, to: said + 7_200))
    // An ordinary question stays where it was asked.
    var question = record
    question.transcript = nil
    XCTAssertEqual(try XCTUnwrap(AgentTask(restoring: question)).placed.timeIntervalSince1970, refined)
  }
}

@MainActor
final class CodexModelFallbackTests: XCTestCase {
  func testRecognizesUnavailableModelErrors() {
    let friend = #"{"type":"error","status":400,"error":{"type":"invalid_request_error","message":"The 'gpt-6.1-sol' model is not supported when using Codex with a ChatGPT account.","code":"model_not_found"}}"#
    XCTAssertEqual(CodexModels.unavailableModel(in: friend), "gpt-6.1-sol")
    XCTAssertEqual(CodexModels.unavailableModel(in: "error: model_not_found"), "")
    XCTAssertNil(CodexModels.unavailableModel(in: "stream disconnected before completion"))
  }

  func testReadsTheCatalogInPriorityOrder() {
    let json = #"{"models":[{"slug":"b","priority":2,"visibility":"list"},{"slug":"hidden","priority":0,"visibility":"hide"},{"slug":"a","priority":1,"visibility":"list"}]}"#
    XCTAssertEqual(CodexModels.parse(Data(json.utf8)), ["a", "b"])
  }

  /// A fake `codex` that rejects its default model like a ChatGPT account does, and answers with gpt-6-astra.
  func testRetriesWithTheNextModelAndRemembersIt() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-codex-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      if [ "$1" = debug ]; then
        echo '{"models":[{"slug":"gpt-6.1-sol","priority":1,"visibility":"list"},{"slug":"gpt-6-astra","priority":2,"visibility":"list"}]}'
        exit 0
      fi
      cat > /dev/null
      case " $* " in
        *" -m gpt-6-astra "*)
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"hi\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"turn.failed","error":{"message":"{\"error\":{\"message\":\"The '"'"'gpt-6.1-sol'"'"' model is not supported when using Codex with a ChatGPT account.\",\"code\":\"model_not_found\"}}"}}'
          exit 1 ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let saved = CodexModels.saved
    CodexModels.saved = nil
    defer { CodexModels.saved = saved }

    func run() async throws -> AgentTask {
      let task = AgentTask(prompt: "q", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
      task.start()
      for _ in 0..<200 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
      return task
    }
    let first = try await run()
    XCTAssertEqual(first.state, .done, "\(first.state)")
    XCTAssertEqual(first.answer?.blocks, [.text("hi")])
    XCTAssertTrue(first.steps.contains { $0.text.contains("gpt-6.1-sol isn't available") })
    XCTAssertTrue(first.steps.contains { $0.text == "Trying gpt-6-astra" })
    XCTAssertEqual(CodexModels.saved, "gpt-6-astra")
    // Next time it goes straight to the model that works.
    let second = try await run()
    XCTAssertEqual(second.state, .done)
    XCTAssertFalse(second.steps.contains { $0.text.contains("isn't available") })
  }

  /// A report's page in a task's folder (a monitor's, for the reports it posts) says whose folder it's in.
  func testAReportsPageNamesItsTaskFolder() {
    let storage = URL(fileURLWithPath: "/tmp/opticon-storage")
    let id = UUID().uuidString
    let agents = AgentPrompt.agentsFolder(storage: storage)
    XCTAssertEqual(AgentRunner.agentFolderName(of: agents.appendingPathComponent("\(id)/reports/today.html"), storage: storage), id)
    XCTAssertNil(AgentRunner.agentFolderName(of: agents.appendingPathComponent("bin/opticon-pdf"), storage: storage))
    XCTAssertNil(AgentRunner.agentFolderName(of: URL(string: "https://example.com/\(id)/x.html"), storage: storage))
    XCTAssertNil(AgentRunner.agentFolderName(of: nil, storage: storage))
  }

  /// A monitor's check script runs in its folder, in a sandbox: quiet means nothing to report; output or a
  /// failure is a report; it can write in its own folder but nowhere else, and has no network.
  /// OpenCode's commands can't put its own configuration in the task's folder (read outside the sandbox when it starts:
  /// a plugin, tool or MCP server there would run outside it), in any case of letters; other files they can write.
  func testOpenCodeCommandsCantPlantItsConfiguration() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opencode-plant-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let profile = AgentTask.openCodeSandbox(folder: folder, storage: folder, network: false)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
    p.arguments = ["-p", profile, "/bin/zsh", "-c", """
      mkdir -p .opencode/plugin; mkdir -p .OpenCode/plugin; echo '{}' > opencode.json; echo '{}' > OpenCode.JSONC
      mkdir -p sub/.opencode && echo ok > sub/.opencode/fine.txt; echo ok > fine.txt; echo ok > opencode.json.txt
      """]
    p.currentDirectoryURL = folder
    p.standardError = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    let made = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    XCTAssertEqual(made, ["fine.txt", "opencode.json.txt", "sub"])
  }

  func testMonitorScriptsRunSandboxed() throws {
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-monitor-\(UUID())").resolvingSymlinksInPath()
    let folder = storage.appendingPathComponent("Agents/task")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: storage) }
    func run(_ body: String, timeout: TimeInterval = 20) throws -> MonitorScript.Result {
      let script = folder.appendingPathComponent("check.sh")
      try body.write(to: script, atomically: true, encoding: .utf8)
      return MonitorScript.run(script: script, folder: folder, storage: storage, path: "/usr/bin:/bin", timeout: timeout)
    }
    XCTAssertNil(try run("exit 0").report, "quiet: nothing to report")
    // Something it leaves running (still holding its output) isn't waited for; what it said itself is kept.
    let began = Date()
    XCTAssertEqual(try run("echo 'left one behind'; sleep 30 & exit 0").report, "left one behind")
    XCTAssertLessThan(Date().timeIntervalSince(began), 10)
    XCTAssertEqual(try run("echo 'x.com: 3 minutes this hour'").report, "x.com: 3 minutes this hour")
    let failed = try run("echo oops >&2; exit 3")
    XCTAssertEqual(failed.status, 3)
    XCTAssertTrue(failed.report?.contains("exit status 3") == true && failed.report?.contains("oops") == true, "\(failed)")
    // Its own folder is writable (state between runs); the rest of the storage folder and the home folder aren't.
    XCTAssertNil(try run("echo 1 > state.txt && test -n \"$OPTICON_DB\"").report)
    XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("state.txt").path))
    let outside = storage.appendingPathComponent("outside.txt")
    XCTAssertNotNil(try run("echo 1 > '\(outside.path)'").report, "writing outside its folder fails")
    XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path))
    // No network.
    XCTAssertNotNil(try run("/usr/bin/curl -s -m 3 https://example.com > /dev/null").report)
    // A NOTIFY line is a notification for the user, sent as it is: nothing for the agent, unless it prints more.
    let direct = try run("echo 'NOTIFY: Stop scrolling | 6 minutes on x.com this hour'")
    XCTAssertEqual(direct.notifications.map(\.title), ["Stop scrolling"])
    XCTAssertEqual(direct.notifications.map(\.text), ["6 minutes on x.com this hour"])
    XCTAssertNil(direct.report, "only a notification: the agent isn't woken")
    let both = try run("echo 'NOTIFY: Back to work'; echo 'a new site keeps showing up: example.org'")
    XCTAssertEqual(both.notifications.map(\.text), ["Back to work"])
    XCTAssertNil(both.notifications.first?.title)
    XCTAssertEqual(both.report, "a new site keeps showing up: example.org")
    // A notification can say what a click opens; a report is something to open (a file the script wrote in its
    // folder, a page, a moment), and nothing for the agent either.
    let linked = try run("echo 'NOTIFY: Look | You were here a while | opticon://playback?t=1794440000'")
    XCTAssertEqual(linked.notifications, [MonitorScript.Message(title: "Look", text: "You were here a while", url: URL(string: "opticon://playback?t=1794440000"))])
    let report = try run("echo '<h1>Today</h1>' > today.html; echo 'REPORT: Daily report | 3 h in Xcode | today.html'; echo 'REPORT: {\"title\": \"Page\", \"url\": \"https://example.com/x\"}'")
    XCTAssertEqual(report.reports.map(\.title), ["Daily report", "Page"])
    XCTAssertEqual(report.reports.first?.text, "3 h in Xcode")
    XCTAssertEqual(report.reports.first?.url, folder.appendingPathComponent("today.html"))
    XCTAssertEqual(report.reports.last?.url, URL(string: "https://example.com/x"))
    XCTAssertTrue(report.notifications.isEmpty)
    XCTAssertNil(report.report)
    XCTAssertTrue(try run("echo 'REPORT: No such file | missing.html'; echo 'REPORT: Bad | javascript:alert(1)'").reports.isEmpty, "nothing to open: not a report")
    XCTAssertNil(MonitorScript.url("ssh://example.com", folder: folder))
    // The agent's answer can carry them too.
    XCTAssertEqual(AgentAnswer.parse(#"{"blocks":[{"type":"notify","text":"Hi","url":"https://example.com"},{"type":"report","title":"Week","url":"file:///tmp/week.html"}]}"#).blocks,
                   [.notify(title: nil, text: "Hi", url: URL(string: "https://example.com")), .report(title: "Week", text: nil, url: URL(string: "file:///tmp/week.html")!)])
    // A report is kept like a task (on its day, until dismissed), and comes back after a relaunch.
    let posted = AgentTask(report: "Daily report", text: "3 h in Xcode", url: folder.appendingPathComponent("today.html"), agent: .claudeCode, time: Date(timeIntervalSince1970: 1_794_440_000))
    let restored = try XCTUnwrap(AgentTask(restoring: posted.record))
    XCTAssertEqual(restored.report, posted.report)
    XCTAssertEqual(restored.prompt, "Daily report")
    XCTAssertEqual(restored.answer?.blocks, [.text("3 h in Xcode")])
    XCTAssertTrue(restored.collapsed && restored.state == .done)
    // A report says which daemon posted it (its gear in Playback opens that daemon), kept across a restart.
    let named = AgentTask(report: "Daily report", text: "", url: URL(string: "https://example.com/x")!, agent: .claudeCode, time: Date(), source: "2026-11-10-abcd")
    XCTAssertEqual(AgentTask(restoring: named.record)?.source, "2026-11-10-abcd")
    XCTAssertNil(restored.source, "one from before they were named")
    // Every check is kept for the monitor's record, quiet ones too.
    MonitorLog.append(.init(time: 100, status: 0, report: nil), folder: folder)
    MonitorLog.append(.init(time: 160, status: 0, report: "x.com: 6 minutes"), folder: folder)
    MonitorLog.append(.init(time: 220, status: 3, report: "The check script failed (exit status 3)."), folder: folder)
    XCTAssertEqual(MonitorLog.read(folder: folder).map(\.report), [nil, "x.com: 6 minutes", "The check script failed (exit status 3)."])
    XCTAssertEqual(MonitorLog.read(folder: folder).map(\.time), [100, 160, 220])
    // A script that hangs is stopped.
    let slow = try run("sleep 30", timeout: 1)
    XCTAssertTrue(slow.timedOut)
    XCTAssertNotNil(slow.report)
  }

  /// A task that leaves a check script becomes a monitor: its folder and session stay, a report resumes
  /// the session with it, the agent's notify block comes back, and deleting monitor.json ends it.
  func testATaskBecomesAMonitorAndIsWoken() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-monitor-task-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    // A fake `codex`: the first run sets up the monitor in its own working directory;
    // resumed, it asks for a notification the first time and stops watching the second.
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      input=$(cat)
      scratch="$PWD"
      case " $* " in
        *" resume thread-42 "*)
          echo "$input" > "$scratch/woken.txt"
          if [ -f "$scratch/second" ]; then
            rm "$scratch/monitor.json"
            echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[]}"}}'
          else
            touch "$scratch/second"
            echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"notify\",\"title\":\"Enough\",\"text\":\"Stop scrolling\"}]}"}}'
          fi
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"thread.started","thread_id":"thread-42"}'
          printf 'test -f fire && cat fire\nexit 0\n' > "$scratch/check.sh"
          echo '{"title":"x.com limit","script":"check.sh","interval":5}' > "$scratch/monitor.json"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Watching\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    func settle(_ task: AgentTask) async throws {
      for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    }
    let task = AgentTask(prompt: "tell me when I'm on x.com too long", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done, "\(task.state)")
    let monitor = try XCTUnwrap(task.monitor)
    XCTAssertEqual(monitor.title, "x.com limit")
    XCTAssertEqual(monitor.session, "thread-42")
    XCTAssertEqual(monitor.interval, AgentTask.Monitor.minimumInterval, "never more often than once a minute")
    XCTAssertTrue(FileManager.default.fileExists(atPath: task.folder.appendingPathComponent("check.sh").path), "its folder stays")
    // Saved and restored, it's still a monitor.
    let restored = try XCTUnwrap(AgentTask(restoring: task.record))
    XCTAssertEqual(restored.monitor, monitor)

    // The check is quiet, then reports.
    let script = task.folder.appendingPathComponent(monitor.script)
    XCTAssertNil(MonitorScript.run(script: script, folder: task.folder, storage: dir, path: "/usr/bin:/bin").report)
    try "3 minutes on x.com in the last hour".write(to: task.folder.appendingPathComponent("fire"), atomically: true, encoding: .utf8)
    let report = try XCTUnwrap(MonitorScript.run(script: script, folder: task.folder, storage: dir, path: "/usr/bin:/bin").report)
    task.wake(with: report, at: Date())
    XCTAssertEqual(task.state, .queued)
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done, "\(task.state)")
    XCTAssertTrue(task.isWake)
    XCTAssertEqual(task.wakeAnswer?.blocks, [.notify(title: "Enough", text: "Stop scrolling")])
    XCTAssertEqual(task.monitor?.wakes, 1)
    let woken = try String(contentsOf: task.folder.appendingPathComponent("woken.txt"), encoding: .utf8)
    XCTAssertTrue(woken.contains("3 minutes on x.com in the last hour"), "the report is what the session is resumed with")
    XCTAssertTrue(task.steps.contains { $0.text.hasPrefix("Daemon reported: 3 minutes") })

    // The user's guidance resumes the session too (here the fake agent answers with nothing and stops
    // watching: the earlier answer stays, the monitor ends).
    task.instruct("make the limit 10 minutes", at: Date())
    XCTAssertEqual(task.state, .queued)
    task.start()
    try await settle(task)
    let guided = try? String(contentsOf: task.folder.appendingPathComponent("woken.txt"), encoding: .utf8)
    XCTAssertNil(guided, "(its folder went with the monitor)")
    XCTAssertTrue(task.steps.contains { $0.text == "You: make the limit 10 minutes" })
    XCTAssertEqual(task.monitor?.wakes ?? 1, 1, "guidance isn't a wake by the check")
    XCTAssertEqual(task.wakeAnswer?.blocks, [])
    XCTAssertEqual(task.answer?.blocks, [.notify(title: "Enough", text: "Stop scrolling")])
    XCTAssertNil(task.monitor)
    XCTAssertFalse(FileManager.default.fileExists(atPath: task.folder.path), "nothing left to keep its folder for")
  }

  /// A daemon keeps the instructions it was set up under; when Opticon's change, it's resumed with what changed, to
  /// upgrade itself, and the new ones are noted once it has.
  func testADaemonIsToldWhenTheInstructionsChange() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-upgrade-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      input=$(cat)
      home=$(dirname "$0")
      case " $* " in
        *" resume thread-9 "*)
          echo "$input" > "$home/upgrade.txt"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Nothing needed to change.\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"thread.started","thread_id":"thread-9"}'
          printf 'exit 0\n' > "$PWD/check.sh"
          echo '{"title":"Evening report","script":"check.sh","interval":300}' > "$PWD/monitor.json"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Watching\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    func settle(_ task: AgentTask) async throws {
      for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    }
    let task = AgentTask(prompt: "every evening, a report of my follow-ups", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    try await settle(task)
    XCTAssertNotNil(task.monitor)
    // Set up under the current instructions (without the clock: a second later they're the same).
    let seen = try String(contentsOf: task.instructionsSeenFile, encoding: .utf8)
    XCTAssertEqual(seen, task.currentInstructions())
    try await Task.sleep(nanoseconds: 1_100_000_000)
    XCTAssertFalse(task.upgradeIfInstructionsChanged(at: Date()), "nothing changed")

    // As if it had been set up under an older version of them, and Opticon was then updated (relaunched).
    let older = seen.replacingOccurrences(of: "Every report also gets a PDF version", with: "Some reports get a PDF version")
    XCTAssertNotEqual(older, seen)
    try older.write(to: task.instructionsSeenFile, atomically: true, encoding: .utf8)
    let daemon = try XCTUnwrap(AgentTask(restoring: task.record))
    daemon.equip(executable: fake, storage: dir, path: "/usr/bin:/bin")
    XCTAssertTrue(daemon.upgradeIfInstructionsChanged(at: Date()))
    XCTAssertEqual(daemon.state, .queued)
    daemon.start()
    try await settle(daemon)
    XCTAssertEqual(daemon.state, .done, "\(daemon.state)")
    let message = try String(contentsOf: dir.appendingPathComponent("upgrade.txt"), encoding: .utf8)
    XCTAssertTrue(message.contains("-Some reports get a PDF version") && message.contains("+Every report also gets a PDF version"), message)
    XCTAssertTrue(message.contains("Upgrade this daemon for compatibility"))
    XCTAssertNotNil(daemon.monitor, "still watching")
    XCTAssertEqual(try String(contentsOf: daemon.instructionsSeenFile, encoding: .utf8), daemon.currentInstructions(), "noted as seen")
    XCTAssertFalse(FileManager.default.fileExists(atPath: daemon.instructionsFile.path), "the full copy is tidied away")
    XCTAssertFalse(daemon.upgradeIfInstructionsChanged(at: Date()), "not asked again")
  }

  /// A task that became a report takes what's typed under its page in the report viewer: its session is resumed, told
  /// which page the user is looking at and to change it in place.
  func testAReportIsRevisedFromTheViewer() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-revise-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      input=$(cat)
      home=$(dirname "$0")
      case " $* " in
        *" resume thread-3 "*)
          echo "$input" > "$home/asked.txt"
          echo '<h1>Week, shorter</h1>' > "$PWD/report.html"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Cut it to one page.\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"thread.started","thread_id":"thread-3"}'
          echo '<h1>Week</h1>' > "$PWD/report.html"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"report\",\"title\":\"My week\",\"url\":\"report.html\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    func settle(_ task: AgentTask) async throws {
      for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    }
    let task = AgentTask(prompt: "a report of my week", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    try await settle(task)
    let page = try XCTUnwrap(task.report)
    XCTAssertTrue(ReportShown.views(page))
    XCTAssertTrue(task.canFollowUp, "its own report can be asked about")

    task.followUp("make it shorter", about: page, at: Date())
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done)
    let asked = try String(contentsOf: dir.appendingPathComponent("asked.txt"), encoding: .utf8)
    XCTAssertTrue(asked.contains("make it shorter") && asked.contains(page.path) && asked.contains("in place"), asked)
    XCTAssertEqual(task.followUpAnswer(0)?.plainText, "Cut it to one page.")
    XCTAssertEqual(task.report, page, "still the report it was")
    XCTAssertEqual(try String(contentsOf: page, encoding: .utf8), "<h1>Week, shorter</h1>\n")

    // A report a daemon posted isn't asked itself (its daemon is).
    let posted = AgentTask(report: "Evening", text: "3 things", url: page, agent: .codex, time: Date(), source: "2026-01-01-aaaaaa")
    XCTAssertFalse(posted.canFollowUp)
  }

  /// The preview of a moment goes beside a link near its window's edge (outside the report), under one in the middle,
  /// and wherever it would be cut off by the screen, somewhere it isn't.
  func testAMomentsPreviewIsPlacedByItsLink() {
    let size = CGSize(width: 340, height: 236), screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    let window = CGRect(x: 300, y: 100, width: 900, height: 800)
    func place(_ link: CGRect, _ w: CGRect = window) -> CGPoint { ReportWindowController.place(size, by: link, in: w, on: screen) }
    // Near the right edge: to its right, level with it.
    XCTAssertEqual(place(CGRect(x: 1100, y: 500, width: 60, height: 16)), CGPoint(x: 1168, y: 390))
    // Near the left edge: to its left; under it where the screen has no room at the left.
    XCTAssertEqual(place(CGRect(x: 420, y: 500, width: 60, height: 16)), CGPoint(x: 72, y: 390))
    XCTAssertEqual(place(CGRect(x: 320, y: 500, width: 60, height: 16)), CGPoint(x: 180, y: 256))
    // In the middle: under it; at the bottom of the screen, over it.
    XCTAssertEqual(place(CGRect(x: 700, y: 500, width: 60, height: 16)), CGPoint(x: 560, y: 256))
    XCTAssertEqual(place(CGRect(x: 700, y: 120, width: 60, height: 16)), CGPoint(x: 560, y: 144))
    // Near the right edge of a window at the screen's right: no room there, so under, kept on the screen.
    let atRight = CGRect(x: 700, y: 100, width: 900, height: 800)
    XCTAssertEqual(place(CGRect(x: 1500, y: 500, width: 60, height: 16), atRight), CGPoint(x: 1252, y: 256))
  }

  /// Things asked under a report while its author is busy wait their turn: each is sent when the one before is done,
  /// in the order asked, and one taken back meanwhile isn't sent.
  @MainActor func testRequestsUnderAReportWaitTheirTurn() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-queue-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      input=$(cat)
      home=$(dirname "$0")
      case " $* " in
        *" resume thread-4 "*)
          sleep 0.4
          echo "$input" | grep -o 'request [a-z]*' >> "$home/asked.txt"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Done.\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"thread.started","thread_id":"thread-4"}'
          echo '<h1>Week</h1>' > "$PWD/report.html"
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"report\",\"title\":\"My week\",\"url\":\"report.html\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let task = AgentTask(prompt: "a report of my week", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    let page = try XCTUnwrap(task.report)
    let runner = AgentRunner.shared
    runner.attachForTesting(nil)
    defer { runner.attachForTesting(nil) }
    runner.adoptForTesting(task)

    XCTAssertTrue(runner.revise(report: page, "request one", storage: dir))
    XCTAssertFalse(task.state.isFinished, "the first is sent at once")
    XCTAssertTrue(runner.revise(report: page, "request two", storage: dir))
    XCTAssertTrue(runner.revise(report: page, "request three", storage: dir))
    XCTAssertTrue(runner.revise(report: page, "request four", storage: dir))
    let waiting = try XCTUnwrap(runner.waitingRequests[task.id.string])
    XCTAssertEqual(waiting.map(\.text), ["request two", "request three", "request four"])
    runner.withdraw(waiting[1], from: task)

    for _ in 0..<400 where !(task.state.isFinished && runner.waitingRequests[task.id.string] == nil) {
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(task.state, .done)
    let asked = try String(contentsOf: dir.appendingPathComponent("asked.txt"), encoding: .utf8)
    XCTAssertEqual(asked.split(separator: "\n").map(String.init), ["request one", "request two", "request four"])
    XCTAssertEqual(task.followUps.count, 3)
  }

  /// A follow-up typed under an answer resumes the agent's thread, and its answer goes under it; saved and restored,
  /// the conversation and the thread stay. One that fails says so under its question, the answers before it intact.
  func testAFollowUpResumesTheSessionUnderTheAnswer() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-follow-up-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      input=$(cat)
      home=$(dirname "$0")
      case " $* " in
        *" resume thread-7 "*)
          echo "$input" > "$home/resumed.txt"
          if [ -f "$home/fail" ]; then echo "rate limited" >&2; exit 1; fi
          if [ -f "$home/report" ]; then
            echo '<h1>Tracker</h1>' > "$PWD/tracker.html"
            echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Made it a report.\"},{\"type\":\"report\",\"title\":\"Things to track\",\"file\":\"tracker.html\"}]}"}}'
            echo '{"type":"turn.completed"}'; exit 0
          fi
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"It shipped Dec 8.\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
        *)
          echo '{"type":"thread.started","thread_id":"thread-7"}'
          echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Three orders are on their way.\"}]}"}}'
          echo '{"type":"turn.completed"}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    func settle(_ task: AgentTask) async throws {
      for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    }
    let task = AgentTask(prompt: "what's in transit?", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    try await settle(task)
    XCTAssertTrue(task.canFollowUp)

    task.followUp("when did the JLCPCB one ship?", at: Date())
    XCTAssertEqual(task.state, .queued)
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done, "\(task.state)")
    let resumed = try String(contentsOf: dir.appendingPathComponent("resumed.txt"), encoding: .utf8)
    XCTAssertTrue(resumed.contains("when did the JLCPCB one ship?"), "the thread is resumed with the question")
    XCTAssertEqual(task.answer?.blocks, [.text("Three orders are on their way.")], "the first answer stays")
    XCTAssertEqual(task.followUpAnswer(0)?.blocks, [.text("It shipped Dec 8.")])
    XCTAssertEqual(task.latestAnswer?.blocks, [.text("It shipped Dec 8.")])

    // Saved and restored: the conversation, and the thread to resume.
    let restored = try XCTUnwrap(AgentTask(restoring: task.record))
    XCTAssertEqual(restored.followUps.map(\.question), ["when did the JLCPCB one ship?"])
    XCTAssertEqual(restored.followUpAnswer(0)?.blocks, [.text("It shipped Dec 8.")])
    XCTAssertEqual(task.record.session, "thread-7")

    // One that fails: said under its question; the card is still answered, and can be asked again.
    FileManager.default.createFile(atPath: dir.appendingPathComponent("fail").path, contents: nil)
    task.followUp("and the Tiny Tapeout one?", at: Date())
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done)
    XCTAssertNil(task.followUps.last?.answer)
    XCTAssertTrue(task.followUps.last?.failure?.contains("rate limited") ?? false, "\(String(describing: task.followUps.last))")
    XCTAssertEqual(task.followUpAnswer(0)?.blocks, [.text("It shipped Dec 8.")])
    XCTAssertTrue(task.canFollowUp)
    XCTAssertFalse(FileManager.default.fileExists(atPath: task.folder.path), "nothing to keep its scratch folder for")

    // One that answers with a page it wrote: the page stays (its folder isn't cleared when the run ends).
    try FileManager.default.removeItem(at: dir.appendingPathComponent("fail"))
    FileManager.default.createFile(atPath: dir.appendingPathComponent("report").path, contents: nil)
    task.followUp("make it into a report", at: Date())
    task.start()
    try await settle(task)
    guard case .report(_, _, let page)? = task.followUpAnswer(2)?.blocks.last else { return XCTFail("\(String(describing: task.followUps.last))") }
    XCTAssertTrue(FileManager.default.fileExists(atPath: page.path), "the report's page is still there to open")
    XCTAssertNil(task.report, "the task itself is still an answer, not a report")

    // After a relaunch: the link still finds the page, and the folder is kept (not tidied away as a stray).
    let relaunched = try XCTUnwrap(AgentTask(restoring: task.record))
    relaunched.place(storage: dir)
    guard case .report(_, _, let again)? = relaunched.followUpAnswer(2)?.blocks.last else {
      return XCTFail("\(String(describing: relaunched.followUpAnswer(2)))")
    }
    XCTAssertEqual(again.standardizedFileURL, page.standardizedFileURL)
    XCTAssertTrue(relaunched.keepsFolder)
  }

  /// A task whose answer names a page it wrote becomes a report: clicking it opens the page, and its folder
  /// stays until the task is dismissed.
  func testATaskBecomesAReport() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-report-task-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("codex")
    try #"""
      #!/bin/sh
      cat > /dev/null
      scratch="$PWD"
      echo '<h1>This week</h1>' > "$scratch/report.html"
      echo '{"type":"item.completed","item":{"type":"agent_message","text":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Mostly Xcode.\"},{\"type\":\"report\",\"title\":\"This week\",\"url\":\"report.html\"}]}"}}'
      echo '{"type":"turn.completed"}'
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let task = AgentTask(prompt: "write up my week as a page", agent: .codex, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    for _ in 0..<300 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    XCTAssertEqual(task.state, .done, "\(task.state)")
    let page = task.folder.appendingPathComponent("report.html")
    XCTAssertEqual(task.report?.standardizedFileURL, page.standardizedFileURL)
    XCTAssertEqual(task.prompt, "This week", "the report's title")
    XCTAssertTrue(task.collapsed)
    XCTAssertTrue(FileManager.default.fileExists(atPath: page.path), "the page is kept")
    XCTAssertEqual(AgentTask(restoring: task.record)?.report?.standardizedFileURL, page.standardizedFileURL)
    // Dismissed: the page goes with it.
    task.removeFolder()
    XCTAssertFalse(FileManager.default.fileExists(atPath: page.path))
  }

  /// A task is named by the day it was asked and a few hex digits (its row and its folder); older
  /// tasks' UUIDs still count.
  func testTaskIDs() {
    let day = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 9))!
    let id = AgentTaskID(at: day)
    XCTAssertTrue(id.string.hasPrefix("2026-11-12-"), id.string)
    XCTAssertEqual(id.string.count, "2026-11-12-".count + 6)
    XCTAssertTrue(AgentTaskID.isOne(id.string))
    XCTAssertTrue(AgentTaskID.isOne("F3ACC2C5-5339-4603-BE94-A954CC5BBC09"))
    XCTAssertNotEqual(AgentTaskID(at: day), AgentTaskID(at: day))
    for other in ["bin", "2026-11-12", "2026-11-12-", "2026-11-12-xyz123", "2026-11-12-ab", "notes-2026-11-12-abcdef"] {
      XCTAssertFalse(AgentTaskID.isOne(other), other)
    }
  }

  /// `opticon-pdf`: a check script, in its sandbox, asks Opticon for a PDF of the page it wrote, and gets it.
  @MainActor
  func testACheckScriptGetsAPDFFromOpticon() async throws {
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-pdf-command-\(UUID())").resolvingSymlinksInPath()
    let folder = AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: storage) }
    let requests = PDFRequests()
    requests.watch(storage: storage)
    defer { requests.stop() }
    XCTAssertTrue(FileManager.default.isExecutableFile(atPath: PDFRequests.command(storage: storage).path))
    let script = folder.appendingPathComponent("check.sh")
    try #"""
      echo '<html><body><h1>Today</h1><a href="today.pdf">PDF</a><p>3 h in Xcode.</p></body></html>' > today.html
      opticon-pdf today.html > /dev/null || exit 1
      test -s today.pdf && echo 'REPORT: Today | today.html'
      "$OPTICON_PDF" ../../outside.html 2>&1 | head -1
      """#.write(to: script, atomically: true, encoding: .utf8)
    // (The script waits for Opticon, which answers on the main thread: run it off it.)
    let result = await Task.detached { MonitorScript.run(script: script, folder: folder, storage: storage, path: "/usr/bin:/bin") }.value
    XCTAssertEqual(result.status, 0, result.errors + result.output)
    XCTAssertEqual(result.reports.map(\.title), ["Today"], result.output)
    let pdf = try Data(contentsOf: folder.appendingPathComponent("today.pdf"))
    XCTAssertTrue(pdf.starts(with: Data("%PDF".utf8)), "a PDF")
    XCTAssertGreaterThan(pdf.count, 1000)
    XCTAssertTrue(result.output.contains("no such file"), "only pages that exist: \(result.output)")
    // Nothing left behind but the page and its PDF.
    let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    XCTAssertEqual(left, ["check.sh", "today.html", "today.pdf"])
  }

  /// A long report prints on US Letter pages, as many as it takes, its text kept (not one tall page).
  @MainActor
  func testAReportPrintsOnLetterPages() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-pdf-pages-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let rows = (1...150).map { "<tr><td>Item \($0)</td><td>Shipped, tracking 1Z\($0)</td></tr>" }.joined()
    let page = dir.appendingPathComponent("report.html"), pdf = dir.appendingPathComponent("report.pdf")
    try "<html><body><h1>Things to track</h1><table>\(rows)</table><p>The end of the report.</p></body></html>"
      .write(to: page, atomically: true, encoding: .utf8)
    let ok = await withCheckedContinuation { c in ReportPDF.render(page: page, to: pdf) { c.resume(returning: $0) } }
    XCTAssertTrue(ok)
    let doc = try XCTUnwrap(PDFDocument(url: pdf))
    XCTAssertGreaterThan(doc.pageCount, 1, "split into pages")
    let box = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox)
    XCTAssertEqual(box.width, 612, accuracy: 1)
    XCTAssertEqual(box.height, 792, accuracy: 1)
    let text = doc.string ?? ""
    XCTAssertTrue(text.contains("Things to track") && text.contains("Item 150") && text.contains("The end of the report."), "all of it")
  }

  /// The sandbox level (Settings › Agents) sets how far agents and their monitors' checks reach.
  func testSandboxLevels() throws {
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-sandbox-\(UUID())").resolvingSymlinksInPath()
    let folder = storage.appendingPathComponent("Agents/task")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: storage) }
    // Checks: no network unless allowed; outside their folder nothing is writable unless there's no sandbox.
    XCTAssertTrue(MonitorScript.profile(folder: folder, storage: storage).contains("(deny network*)"))
    XCTAssertTrue(MonitorScript.profile(folder: folder, storage: storage).contains("(deny file-write*)"))
    let outside = storage.appendingPathComponent("outside.txt"), script = folder.appendingPathComponent("check.sh")
    try "echo 1 > '\(outside.path)'".write(to: script, atomically: true, encoding: .utf8)
    for level in [Settings.AgentSandbox.full] {
      XCTAssertNotNil(MonitorScript.run(script: script, folder: folder, storage: storage, path: "/usr/bin:/bin", sandbox: level).report, "\(level)")
      XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path), "\(level)")
    }
    XCTAssertNil(MonitorScript.run(script: script, folder: folder, storage: storage, path: "/usr/bin:/bin", sandbox: .none).report)
    XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path), "no sandbox: nothing is held back")
    // Agents.
    XCTAssertEqual(AgentTask.codexSandbox(.full, resuming: false), ["-s", "workspace-write"])
    XCTAssertEqual(AgentTask.codexSandbox(.none, resuming: true), ["-c", #"sandbox_mode="danger-full-access""#])
    XCTAssertFalse(AgentTask.claudePermissions(.full).joined().contains("WebFetch"))
    XCTAssertEqual(AgentTask.claudePermissions(.none), ["--dangerously-skip-permissions"])
    // Ask me: Claude in auto mode, its prompts sent to Opticon; a daemon's check still in the full sandbox.
    XCTAssertEqual(AgentTask.claudePermissions(.ask), ["--permission-mode", "auto", "--permission-prompt-tool", "stdio", "--input-format", "stream-json"])
    XCTAssertFalse(AgentTask.claudeSettings(.ask).contains("sandbox"))
    XCTAssertEqual(Settings.AgentSandbox.ask.forChecks, .full)
    // Antigravity print-mode arguments for full/none (ask uses `agy acp`).
    let agyFull = AgentTask.antigravityArguments(.full, storage: storage, resume: "conv-1", prompt: "hi")
    XCTAssertTrue(agyFull.contains("--sandbox"))
    XCTAssertTrue(agyFull.contains("--add-dir") && agyFull.contains(storage.path))
    XCTAssertTrue(agyFull.contains("-r") && agyFull.contains("conv-1"))
    XCTAssertTrue(AgentTask.antigravitySettings(.full).contains("proceed-in-sandbox"))
    XCTAssertTrue(AgentTask.antigravitySettings(.full).contains("mcp(*)"))
    let agyNone = AgentTask.antigravityArguments(.none, storage: storage, resume: nil, prompt: "hi")
    XCTAssertTrue(agyNone.contains("--dangerously-skip-permissions"))
    XCTAssertFalse(agyNone.contains("--sandbox"))
  }

  func testDescribesPermissionRequests() {
    XCTAssertEqual(AgentTask.program("/bin/zsh -lc 'curl -sI https://example.com | head -1'"), "curl")
    XCTAssertEqual(AgentTask.program("cd /tmp && FOO=1 /opt/homebrew/bin/ffmpeg -i a.mp4 b.mp4"), "ffmpeg")
    XCTAssertEqual(AgentTask.program("sudo env LANG=C rm -rf x"), "rm")
    let bash = AgentTask.describePermission(tool: "Bash", input: ["command": "ffmpeg -ss 10 -i seg.mp4 clip.mp4"])
    XCTAssertEqual(bash.title, "Run a command")
    XCTAssertEqual(bash.rule, "Bash:ffmpeg")
    let mail = AgentTask.describePermission(tool: "mcp__claude_ai_Gmail__send_email", input: ["to": "a@example.com"])
    XCTAssertEqual(mail.title, "Use Gmail: send_email")
    XCTAssertEqual(mail.rule, "mcp__claude_ai_Gmail__send_email")
    XCTAssertEqual(mail.detail, #"{"to":"a@example.com"}"#)
    // Antigravity ACP permission formatting & routine-action checks.
    let acpCmd = AgentTask.describeACPPermission(toolCall: [
      "name": "run_command",
      "args": ["CommandLine": "curl -sI https://example.com", "BypassSandbox": true],
    ])
    XCTAssertEqual(acpCmd.title, "Run a command outside its sandbox")
    XCTAssertEqual(acpCmd.rule, "Bash:curl")
    let acpMCP = AgentTask.describeACPPermission(toolCall: [
      "name": "call_mcp_tool",
      "args": ["ServerName": "github", "ToolName": "create_issue", "Arguments": ["title": "Bug"]],
    ])
    XCTAssertEqual(acpMCP.title, "Use github: create_issue")
    XCTAssertEqual(acpMCP.rule, "mcp:github:create_issue")
    XCTAssertEqual(AgentTask.acpOptionID(options: [
      ["optionId": "allow", "kind": "allow_once"],
      ["optionId": "deny", "kind": "reject_once"],
    ], allowed: true), "allow")
    XCTAssertEqual(AgentTask.acpOptionID(options: [
      ["optionId": "allow", "kind": "allow_once"],
      ["optionId": "deny", "kind": "reject_once"],
    ], allowed: false), "deny")
  }

  /// Ask me with a real agent: it asks to go beyond its sandbox, the request is allowed for the task, and it answers.
  /// Opt in: OPTICON_AGENT_ASK=claudeCode|codex|antigravity (and optionally OPTICON_AGENT_PROMPT).
  @MainActor
  func testAsksForPermission() async throws {
    guard let name = ProcessInfo.processInfo.environment["OPTICON_AGENT_ASK"], let agent = AgentSkill.Agent(rawValue: name)
    else { throw XCTSkip("set OPTICON_AGENT_ASK=claudeCode, codex or antigravity") }
    let runner = AgentRunner.shared
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agent-ask-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let db = try XCTUnwrap(TextDatabase(folder: scratch))
    runner.attachForTesting(db)
    let before = Settings.shared.agentSandbox
    Settings.shared.agentSandbox = .ask
    // (OPTICON_AGENT_ASK_MODE=manual: Claude asks about anything outside its folder, not only what auto mode won't allow.)
    if let mode = ProcessInfo.processInfo.environment["OPTICON_AGENT_ASK_MODE"] { AgentTask.askMode = mode }
    defer { AgentTask.askMode = "auto" }
    defer { Settings.shared.agentSandbox = before }
    runner.detect()
    for _ in 0..<300 where runner.available[agent] == nil { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertNotNil(runner.available[agent], "\(agent.name) not found")
    runner.submit(ProcessInfo.processInfo.environment["OPTICON_AGENT_PROMPT"]
                    ?? "Use curl to get the HTTP status line of https://example.com, and answer with just that line.",
                  agent: agent, storage: scratch, viewing: Date())
    let task = try XCTUnwrap(runner.tasks.last)
    var printed = 0, asked = 0
    for _ in 0..<(5 * 60 * 5) where !task.state.isFinished {
      try await Task.sleep(nanoseconds: 200_000_000)
      while printed < task.steps.count {
        print("step:", task.steps[printed].text.prefix(300))
        printed += 1
      }
      if let r = task.permissionRequests.first {
        print("request:", r.title, "|", r.detail.prefix(200), "| rule:", r.rule)
        asked += 1
        let deny = ProcessInfo.processInfo.environment["OPTICON_AGENT_ASK_DENY"] == "1"
        if ProcessInfo.processInfo.environment["OPTICON_AGENT_ASK_VIA"] == "notification" {
          // As the notification's Allow or Deny button would (once, not for the task).
          AgentNotifications.respond(action: deny ? AgentNotifications.denyAction : AgentNotifications.allowAction,
                                     info: ["permission": task.id.string, "request": r.id.uuidString])
          XCTAssertFalse(task.permissionRequests.contains { $0.id == r.id }, "answered from the notification")
        } else {
          task.answer(r.id, deny ? .deny : .always)
        }
      }
    }
    print("state:", task.state, "asked:", asked)
    print("answer:", task.answer.map { String(describing: $0.blocks) } ?? "nil")
    XCTAssertEqual(task.state, .done)
    XCTAssertGreaterThan(asked, 0, "it didn't ask")
    runner.tasks.forEach(runner.remove)
  }
}

/// Opt-in: how long a real daemon's record takes to make and to measure (OPTICON_DAEMON_ID, in the app's own library,
/// only read).
@MainActor
final class DaemonRecordProbe: XCTestCase {
  func testRealRecord() throws {
    guard let id = ProcessInfo.processInfo.environment["OPTICON_DAEMON_ID"] else { throw XCTSkip("set OPTICON_DAEMON_ID") }
    let storage = MCPServer.storageFolder()
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: storage))
    let record = try XCTUnwrap(db.agentTasks().first { $0.id == id })
    var t = Date()
    let task = try XCTUnwrap(AgentTask(restoring: record))
    print(String(format: "restored in %.3f s: %d steps", Date().timeIntervalSince(t), task.steps.count))
    t = Date()
    let checks = MonitorLog.read(folder: AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(id))
    print(String(format: "%d checks read in %.3f s", checks.count, Date().timeIntervalSince(t)))
    t = Date()
    let text = MonitorRecordCard.recordText(steps: task.steps, checks: checks, prompt: task.prompt, asked: task.asked)
    print(String(format: "record of %d characters made in %.3f s", text.length, Date().timeIntervalSince(t)))
    for round in 1...3 {
      t = Date()
      let box = text.boundingRect(with: CGSize(width: 608, height: CGFloat.greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
      print(String(format: "measured (%d): %.0f points tall in %.3f s", round, box.height, Date().timeIntervalSince(t)))
    }
    t = Date()
    let tall = SelectableText.height(of: text, width: 608)
    print(String(format: "measured as the view now does: %.0f points tall in %.3f s", tall, Date().timeIntervalSince(t)))
    t = Date()
    let view = NSTextView(usingTextLayoutManager: false)
    view.frame = NSRect(x: 0, y: 0, width: 608, height: 100)
    view.textStorage?.setAttributedString(text)
    view.layoutManager?.ensureLayout(for: view.textContainer!)
    print(String(format: "laid out in a text view in %.3f s", Date().timeIntervalSince(t)))
    if let answer = task.answer { print("answer blocks: \(answer.blocks.count)") }
  }
}

@MainActor
final class DaemonCommandTests: XCTestCase {
  /// An agent's `--daemon pause <id>` reaches the app as "pause:<id>": the daemon is paused (and that's saved, which
  /// is what the command waits to see), with a line in its record; "resume:<id>" sets it watching again.
  func testADaemonIsPausedAndResumedByCommand() throws {
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-daemon-command-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let db = try XCTUnwrap(TextDatabase(folder: scratch))
    db.saveAgentTask(.init(id: "2026-11-17-abcdef", prompt: "Yell at me when I doomscroll", agent: "claudeCode", asked: 1_795_000_000,
                           started: 1_795_000_000, finished: 1_795_000_060, state: "done", answer: nil, steps: nil, collapsed: true,
                           prologue: nil, transcript: nil,
                           monitor: #"{"title":"Doomscrolling","script":"check.py","interval":60,"paused":false,"wakeTimes":[],"wakes":0,"failures":0}"#))
    let runner = AgentRunner.shared
    runner.attachForTesting(db)
    defer { runner.attachForTesting(nil) }
    let task = try XCTUnwrap(runner.tasks.first)
    XCTAssertEqual(task.monitor?.paused, false)
    func saved() throws -> AgentCommand.Daemon {
      let index = try XCTUnwrap(AgentIndex(folder: scratch.path))
      return try XCTUnwrap(AgentCommand.daemons(index).first)
    }
    XCTAssertEqual(try saved(), .init(id: "2026-11-17-abcdef", title: "Doomscrolling", paused: false, interval: 60, problem: nil))

    XCTAssertTrue(runner.daemonCommand("pause:2026-11-17-abcdef"))
    XCTAssertEqual(task.monitor?.paused, true)
    XCTAssertTrue(try saved().paused, "saved: what the command line sees")
    XCTAssertEqual(task.steps.last?.text, "Paused by an agent's command")
    // Again changes nothing, and says nothing more.
    XCTAssertTrue(runner.daemonCommand("pause:2026-11-17-abcdef"))
    XCTAssertEqual(task.steps.filter { $0.text.hasPrefix("Paused") }.count, 1)

    XCTAssertTrue(runner.daemonCommand("resume:2026-11-17-abcdef"))
    XCTAssertEqual(task.monitor?.paused, false)
    XCTAssertFalse(try saved().paused)
    // Not a daemon there is, and not a command.
    XCTAssertFalse(runner.daemonCommand("pause:2026-11-17-000000"))
    XCTAssertFalse(runner.daemonCommand("delete:2026-11-17-abcdef"))
    XCTAssertEqual(task.monitor?.paused, false)
  }
}

@MainActor
final class AntigravityAgentTests: XCTestCase {
  func testRoutineACPPermissionClassification() {
    let work = URL(fileURLWithPath: "/tmp/opticon-work/Agents/task-1")
    let qt = AgentSkill.queryTool
    XCTAssertTrue(AgentTask.isRoutineACPPermission(tool: "view_file", input: ["Path": "/Users/x/Movies/Opticon/opticon.sqlite"], workDir: work))
    XCTAssertTrue(AgentTask.isRoutineACPPermission(tool: "write_file", input: ["Path": work.appendingPathComponent("report.html").path], workDir: work))
    XCTAssertTrue(AgentTask.isRoutineACPPermission(tool: "write_file", input: ["Path": "check.js"], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "write_file", input: ["Path": "/tmp/opticon-work/outside.txt"], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "write_file", input: ["Path": "../outside.txt"], workDir: work))
    XCTAssertTrue(AgentTask.isRoutineACPPermission(tool: "run_command", input: ["CommandLine": "\"\(qt)\" --sql \"SELECT 1\""], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "run_command", input: ["CommandLine": "\"\(qt)\" --sql \"SELECT 1\" && curl https://x"], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "run_command", input: ["CommandLine": "\"\(qt)\" --daemon pause abc"], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "run_command", input: ["CommandLine": "\"\(qt)\" --sql \"SELECT 1\"", "BypassSandbox": true], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "run_command", input: ["CommandLine": "curl -sI https://example.com"], workDir: work))
    XCTAssertFalse(AgentTask.isRoutineACPPermission(tool: "call_mcp_tool", input: ["ServerName": "gmail", "ToolName": "send"], workDir: work))
  }

  /// Fake `agy` in print mode (`full` sandbox): streams tool/text events, records conversation_id, sets up a
  /// daemon, and resumes with `-r <conversation_id>` when woken.
  func testAntigravityPrintModeStreamsAndResumes() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agy-print-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("agy")
    try #"""
      #!/bin/sh
      scratch="$PWD"
      printf '%s\n' "$*" > "$scratch/args.txt"
      case " $* " in
        *" -r conv-99 "*)
          echo '{"event":"init","conversation_id":"conv-99","init":{"cwd":"'"$scratch"'","permission_mode":"proceed-in-sandbox"}}'
          rm -f "$scratch/monitor.json"
          echo '{"event":"result","result":{"conversation_id":"conv-99","status":"SUCCESS","response":"{\"blocks\":[{\"type\":\"notify\",\"title\":\"Alert\",\"text\":\"Resumed cleanly\"}]}"}}' ;;
        *)
          echo '{"event":"init","conversation_id":"conv-99","init":{"cwd":"'"$scratch"'","permission_mode":"proceed-in-sandbox"}}'
          echo '{"event":"step_update","step_update":{"conversation_id":"conv-99","step_index":1,"state":"ACTIVE","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"echo checking","toolSummary":"Check recordings"}}}}'
          echo '{"event":"step_update","step_update":{"conversation_id":"conv-99","step_index":1,"state":"DONE","step_type":"tool","tool_name":"run_command"}}'
          printf 'echo triggered\n' > "$scratch/check.sh"
          echo '{"title":"Watch test","script":"check.sh","interval":60}' > "$scratch/monitor.json"
          echo '{"event":"step_update","step_update":{"conversation_id":"conv-99","step_index":2,"state":"ACTIVE","step_type":"agent_response","text_delta":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Watching.\"}]}"}}'
          echo '{"event":"step_update","step_update":{"conversation_id":"conv-99","step_index":2,"state":"DONE","step_type":"agent_response","text_delta":"\n"}}'
          echo '{"event":"result","result":{"conversation_id":"conv-99","status":"SUCCESS","response":"{\"blocks\":[{\"type\":\"text\",\"text\":\"Watching.\"}]}"}}' ;;
      esac
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let before = Settings.shared.agentSandbox
    Settings.shared.agentSandbox = .full
    defer { Settings.shared.agentSandbox = before }

    func settle(_ task: AgentTask) async throws {
      for _ in 0..<200 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    }
    let task = AgentTask(prompt: "watch my screen", agent: .antigravity, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done, "\(task.state)")
    XCTAssertEqual(task.answer?.blocks, [.text("Watching.")])
    XCTAssertTrue(task.steps.contains { $0.kind == .tool && $0.text.contains("Check recordings") && $0.text.contains("$ echo checking") })
    XCTAssertEqual(task.monitor?.session, "conv-99")
    let args = try String(contentsOf: task.folder.appendingPathComponent("args.txt"), encoding: .utf8)
    XCTAssertTrue(args.contains("--sandbox"))
    XCTAssertTrue(args.contains("--add-dir"))

    // Waking the daemon resumes the conversation via `-r conv-99`.
    task.wake(with: "triggered", at: Date())
    task.start()
    try await settle(task)
    XCTAssertEqual(task.state, .done, "\(task.state)")
    XCTAssertEqual(task.wakeAnswer?.blocks, [.notify(title: "Alert", text: "Resumed cleanly")])
    XCTAssertNil(task.monitor)
  }

  /// Fake `agy acp` in `Ask me` mode: verifies `initialize`, `session/new` with `_meta.antigravity.systemPrompt.append`,
  /// routine tool auto-approval, interactive Playback permission approval (`Allow for this task` + cached rule),
  /// streamed thought/tool/answer handling, and `session/resume` on wake.
  func testAntigravityACPAsksForPermissionAndResumes() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-agy-acp-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fake = dir.appendingPathComponent("agy")
    try #"""
      #!/usr/bin/env python3
      import json, os, sys
      assert sys.argv[1:] == ["acp"], f"unexpected argv: {sys.argv}"
      scratch = os.getcwd()
      def send(obj):
          sys.stdout.write(json.dumps(obj) + "\n")
          sys.stdout.flush()
      for raw in sys.stdin:
          msg = json.loads(raw)
          m = msg.get("method")
          rid = msg.get("id")
          if m == "initialize":
              send({"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": 1, "agentCapabilities": {"_meta": {"antigravity": {"systemPrompt": {"append": True}}}}}})
          elif m == "session/new":
              appended = msg["params"].get("_meta", {}).get("antigravity", {}).get("systemPrompt", {}).get("append", "")
              with open(os.path.join(scratch, "appended.txt"), "w") as f:
                  f.write(appended)
              send({"jsonrpc": "2.0", "id": rid, "result": {"sessionId": "acp-sess-7"}})
          elif m == "session/resume":
              sid = msg["params"]["sessionId"]
              with open(os.path.join(scratch, "resumed.txt"), "w") as f:
                  f.write(sid)
              send({"jsonrpc": "2.0", "id": rid, "result": {"sessionId": sid}})
          elif m == "session/prompt":
              sid = msg["params"]["sessionId"]
              if os.path.exists(os.path.join(scratch, "resumed.txt")):
                  os.remove(os.path.join(scratch, "monitor.json"))
                  send({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "{\"blocks\":[{\"type\":\"notify\",\"title\":\"Done\",\"text\":\"ACP resumed\"}]}"}}}})
                  send({"jsonrpc": "2.0", "id": rid, "result": {"stopReason": "end_turn"}})
                  break
              # 1) Thought chunk
              send({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "agent_thought_chunk", "content": {"type": "text", "text": "Checking example.com"}}}})
              # 2) Routine read_file permission -> should auto-approve without asking user
              send({"jsonrpc": "2.0", "id": "p1", "method": "session/request_permission", "params": {
                  "sessionId": sid,
                  "toolCall": {"toolCallId": "c1", "name": "view_file", "args": {"Path": "/tmp/a.txt"}},
                  "options": [{"optionId": "allow", "kind": "allow_once"}, {"optionId": "deny", "kind": "reject_once"}]
              }})
              r1 = json.loads(sys.stdin.readline())
              assert r1["result"]["outcome"]["optionId"] == "allow"
              # 3) Non-routine curl -> should ask user in Playback
              send({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "tool_call", "toolCallId": "c2", "name": "run_command", "args": {"CommandLine": "curl -sI https://example.com", "toolSummary": "Fetch header"}}}})
              send({"jsonrpc": "2.0", "id": "p2", "method": "session/request_permission", "params": {
                  "sessionId": sid,
                  "toolCall": {"toolCallId": "c2", "name": "run_command", "args": {"CommandLine": "curl -sI https://example.com", "BypassSandbox": True}},
                  "options": [{"optionId": "allow", "kind": "allow_once"}, {"optionId": "deny", "kind": "reject_once"}]
              }})
              r2 = json.loads(sys.stdin.readline())
              assert r2["result"]["outcome"]["optionId"] == "allow"
              # 4) Second curl -> should auto-approve via allowedRules ("Bash:curl")
              send({"jsonrpc": "2.0", "id": "p3", "method": "session/request_permission", "params": {
                  "sessionId": sid,
                  "toolCall": {"toolCallId": "c3", "name": "run_command", "args": {"CommandLine": "curl -sI https://example.org", "BypassSandbox": True}},
                  "options": [{"optionId": "allow", "kind": "allow_once"}, {"optionId": "deny", "kind": "reject_once"}]
              }})
              r3 = json.loads(sys.stdin.readline())
              assert r3["result"]["outcome"]["optionId"] == "allow"
              # Create daemon so session/resume is tested too
              with open(os.path.join(scratch, "check.sh"), "w") as f:
                  f.write("echo hit\n")
              with open(os.path.join(scratch, "monitor.json"), "w") as f:
                  f.write('{"title":"ACP Watch","script":"check.sh","interval":60}')
              send({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "{\"blocks\":[{\"type\":\"text\",\"text\":\"HTTP/2 200\"}]}"}}}})
              send({"jsonrpc": "2.0", "id": rid, "result": {"stopReason": "end_turn"}})
              break
      """#.write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let before = Settings.shared.agentSandbox
    Settings.shared.agentSandbox = .ask
    defer { Settings.shared.agentSandbox = before }

    let task = AgentTask(prompt: "check example.com", agent: .antigravity, executable: fake, storage: dir, viewing: nil, path: "/usr/bin:/bin")
    task.start()
    var asked = 0
    for _ in 0..<200 where !task.state.isFinished {
      if let r = task.permissionRequests.first {
        XCTAssertEqual(r.title, "Run a command outside its sandbox")
        XCTAssertEqual(r.rule, "Bash:curl")
        asked += 1
        task.answer(r.id, .always)
      }
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(task.state, .done, "\(task.state)")
    XCTAssertEqual(asked, 1, "routine view_file and second curl (allowed for task) should not prompt")
    XCTAssertEqual(task.answer?.blocks, [.text("HTTP/2 200")])
    XCTAssertTrue(task.steps.contains { $0.kind == .thinking && $0.text == "Checking example.com" })
    XCTAssertTrue(task.steps.contains { $0.kind == .tool && $0.text.contains("Fetch header") })
    XCTAssertEqual(task.monitor?.session, "acp-sess-7")
    let appended = try String(contentsOf: task.folder.appendingPathComponent("appended.txt"), encoding: .utf8)
    XCTAssertTrue(appended.contains("Answering from Opticon Playback"))

    // Resume via ACP `session/resume`.
    task.wake(with: "hit", at: Date())
    task.start()
    for _ in 0..<200 where !task.state.isFinished { try await Task.sleep(nanoseconds: 50_000_000) }
    XCTAssertEqual(task.state, .done, "\(task.state)")
    XCTAssertEqual(task.wakeAnswer?.blocks, [.notify(title: "Done", text: "ACP resumed")])
    XCTAssertNil(task.monitor)
  }
}
