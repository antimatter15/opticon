import AppKit
import SwiftUI
import XCTest
@testable import Opticon

/// Renders the setup screens to PNGs in build/shots for visual review. Opt in with OPTICON_RENDER=1.
@MainActor
final class RenderTests: XCTestCase {
  func testDenseHighlightsRemainVisibleWithoutAnimation() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let view = VStack(spacing: 8) {
      ForEach(0..<20, id: \.self) { _ in
        HStack(spacing: 10) {
          ForEach(0..<5, id: \.self) { _ in
            Text("matching text").padding(4).overlay { MatchHighlight(animated: false) }
          }
        }
      }
    }.padding(20)
    try snapshot(view, size: NSSize(width: 640, height: 720), to: out.appendingPathComponent("dense-highlights.png"))
  }

  /// The debug view's mouse trail (Option held): a move, a drag, a double click and a scroll, and a click from an earlier frame, on a blank frame.
  func testRenderMouseTrail() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let json = """
      [[0,-5800,300,120],[0,-4600,600,150],[2,-4300,640,160,0,1,"AXLink Docs"],[3,-4250,640,160,0],[0,-3000,300,350],[0,-1900,120,500],[0,-1700,300,420],[0,-1500,520,380],[0,-1300,700,400],[2,-1200,760,410,0,2,"AXButton Send"],[3,-1150,760,410,0],
       [0,-900,800,600],[2,-700,820,640,0,1,"AXRow Inbox"],[1,-600,900,660,0],[1,-500,1000,700,0],[3,-450,1050,710,0],
       [0,-300,1150,520],[4,-200,1160,500,0,-30,1],[0,-50,1200,480]]
      """
    let trail = MouseTrail(events: InputRecorder.stored(json), imageSize: CGSize(width: 1400, height: 900),
                           frame: CGRect(x: 0, y: 0, width: 700, height: 450), labels: true)
    try snapshot(ZStack { Color(white: 0.2); trail }, size: NSSize(width: 700, height: 450), to: out.appendingPathComponent("mouse-trail.png"))
    // Dense and crossing itself (a figure eight at 60 events a second, slightly jittery), as real input is.
    var dense: [InputRecorder.StoredEvent] = []
    for i in 0..<330 {
      let t = Double(i) / 330 * 2 * .pi * 1.6
      let jitter = Double((i * 7919) % 5) - 2
      dense.append(.init(kind: .move, ms: -5500 + i * 16, x: 700 + 420 * sin(t) + jitter, y: 450 + 220 * sin(2 * t) + jitter))
    }
    let eight = MouseTrail(events: dense, imageSize: CGSize(width: 1400, height: 900), frame: CGRect(x: 0, y: 0, width: 700, height: 450))
    try snapshot(ZStack { Color(white: 0.2); eight }, size: NSSize(width: 700, height: 450), to: out.appendingPathComponent("mouse-trail-dense.png"))
  }

  /// The agent tasks' column, open (with the caret above it) and folded into its pill.
  @MainActor
  func testRenderAgentTasksFolding() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let runner = AgentRunner.shared
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-fold-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    runner.attachForTesting(TextDatabase(folder: scratch))
    defer { runner.attachForTesting(nil) }
    let answer = AgentTask(preview: "how did I spend this afternoon?", agent: .claudeCode, answer: AgentAnswer.parse("Mostly in iTerm2."), steps: [])
    answer.collapsed = true
    let refine = AgentTask(preview: "Refine", agent: .claudeCode, answer: nil, steps: [])
    let transcript = AgentTask(transcript: 1_762_000_000, title: "Weekly design review", from: refine)
    let running = AgentTask(preview: "what was the error in the terminal?", agent: .codex, answer: nil, steps: ["$ sqlite3 …"], running: true)
    for t in [answer, transcript, running] { runner.addForPreview(t) }
    defer { for t in [answer, transcript, running] { runner.remove(t) } }
    let model = PlaybackModel()
    let saved = UserDefaults.standard.object(forKey: "agentTasksFolded")
    defer { UserDefaults.standard.set(saved, forKey: "agentTasksFolded") }
    for folded in [false, true] {
      UserDefaults.standard.set(folded, forKey: "agentTasksFolded")
      let view = ZStack(alignment: .bottomLeading) {
        Color(white: 0.25)
        AgentTasksColumn(runner: runner, model: model).padding(20)
      }
      try snapshot(view.environment(\.colorScheme, .dark), size: NSSize(width: 440, height: 420),
                   to: out.appendingPathComponent("agent-tasks-\(folded ? "folded" : "open").png"), light: false)
    }
  }

  func testOnlyStorageTabStartsMeasurement() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let saved = UserDefaults.standard.string(forKey: "settingsTab")
    defer { UserDefaults.standard.set(saved, forKey: "settingsTab") }
    let incognito = IncognitoMonitor()
    let perms = PermissionState(incognito: incognito), controller = RecordingController()
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    for tab in [SettingsTab.general, .storage] {
      let counter = OSAllocatedCounter()
      UserDefaults.standard.set(tab.rawValue, forKey: "settingsTab")
      let view = SettingsView(settings: .shared, perms: perms, controller: controller, status: IndexStatus(), runSetup: {},
                              measureStorage: { _ in counter.add(); return (0, []) })
      try snapshot(view, size: NSSize(width: 520, height: 680), to: out.appendingPathComponent("storage-gating-\(tab.rawValue).png"))
      XCTAssertEqual(counter.value, tab == .general ? 0 : 1)
    }
  }

  /// Settings › Storage › Import, as it is with nothing found, with Rewind's recordings found, and while they're imported.
  func testRenderImport() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let day = { (y: Int, m: Int, d: Int) in Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) }
    var rewind = ImportCenter.Source(id: "rewind", app: .rewind, name: "Rewind", bundleID: "com.memoryvault.MemoryVault", videos: 17_074, bytes: 148_300_000_000,
                                     oldest: day(2023, 12, 8), newest: day(2025, 4, 6))
    var unknown = rewind, here = rewind, copied = rewind, nearly = rewind
    nearly.newVideos = 2
    rewind.newVideos = 3_210
    rewind.newBytes = 27_400_000_000
    here.newVideos = 0
    copied.newVideos = 3_210
    copied.newBytes = 27_400_000_000
    copied.sharesDisk = false
    unknown.newVideos = nil
    var coast = ImportCenter.Source(id: "coast", app: .coast, name: "Coast", bundleID: ImportApp.coast.bundleID, videos: 108, bytes: 172_000_000,
                                    oldest: day(2026, 11, 18), newest: day(2026, 11, 18))
    coast.newVideos = 108
    coast.newBytes = 172_000_000
    var dayflow = ImportCenter.Source(id: "dayflow", app: .dayflow, name: "Dayflow", bundleID: ImportApp.dayflow.bundleID, videos: 241, bytes: 185_000_000,
                                      oldest: day(2026, 11, 2), newest: day(2026, 11, 4))
    dayflow.newVideos = 0
    var screenpipe = ImportCenter.Source(id: "screenpipe", app: .screenpipe, name: "Screenpipe", bundleID: ImportApp.screenpipe.bundleID, videos: 85,
                                         bytes: 109_000_000, oldest: day(2026, 11, 1), newest: day(2026, 11, 2))
    screenpipe.newVideos = 85
    screenpipe.newBytes = 109_000_000
    screenpipe.sharesDisk = false
    let states: [(String, ImportCenter.Source, ImportCenter.Activity)] = [
      ("new", rewind, .idle), ("here", here, .idle), ("nearly", nearly, .idle), ("unknown", unknown, .idle), ("copied", copied, .idle),
      ("reading", rewind, .reading(0.37)), ("importing", rewind, .importing(videos: 1_234, total: 17_074, day: "2024-03-05", frames: 168_402)),
      ("stopping", rewind, .stopping), ("coast", coast, .idle), ("dayflow", dayflow, .idle), ("screenpipe", screenpipe, .idle),
      ("finished", rewind, .finished(ImportCenter.describe(.init(videos: 3_210, frames: 421_345, alreadyImported: 13_800, overlapping: 60, trimmed: 4)))),
      ("nothing", here, .finished(ImportCenter.describe(.init(alreadyImported: 17_074)))),
      ("failed", rewind, .failed("The import didn't finish: not enough free space to read Rewind's database: it takes about 21 GB while the import runs, and 9 GB are free.")),
    ]
    for (name, source, activity) in states {
      let view = Form {
        Section {
          ImportSourceRow(source: source, activity: activity)
        } header: {
          Text("Import")
        }
      }.formStyle(.grouped)
      try snapshot(view, size: NSSize(width: 520, height: 190), to: out.appendingPathComponent("import-\(name).png"))
    }
    // The whole tab, with something found and with nothing.
    let saved = UserDefaults.standard.string(forKey: "settingsTab")
    defer { UserDefaults.standard.set(saved, forKey: "settingsTab") }
    UserDefaults.standard.set(SettingsTab.storage.rawValue, forKey: "settingsTab")
    let incognito = IncognitoMonitor()
    let perms = PermissionState(incognito: incognito), controller = RecordingController()
    for (name, sources) in [("found", [rewind]), ("all", [rewind, coast, dayflow, screenpipe]), ("none", [])] {
      let center = ImportCenter(database: { nil }, storage: { FileManager.default.temporaryDirectory },
                                rewind: FileManager.default.temporaryDirectory.appendingPathComponent("no-rewind-\(UUID())"))
      center.sources = sources
      // (What's put here is what's drawn: it isn't looked for again as the view appears.)
      center.looking = !sources.isEmpty
      let view = SettingsView(settings: .shared, perms: perms, controller: controller, status: IndexStatus(), runSetup: {}, height: 560,
                              measureStorage: { _ in (148_300_000_000, []) }, imports: center)
      try snapshot(view, size: NSSize(width: 520, height: 560), to: out.appendingPathComponent("settings-storage-import-\(name).png"))
    }
  }

  func testRenderOnboarding() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let incognito = IncognitoMonitor()
    let perms = PermissionState(incognito: incognito)
    let savedExcluded = Settings.shared.excludedApps
    defer { Settings.shared.excludedApps = savedExcluded }
    Settings.shared.excludedApps = ["com.apple.MobileSMS"]
    let savedSites = Settings.shared.excludedSites
    defer { Settings.shared.excludedSites = savedSites }
    Settings.shared.excludedSites = ["chase.com"]
    let savedFolders = Settings.shared.excludedFolders
    defer { Settings.shared.excludedFolders = savedFolders }
    Settings.shared.excludedFolders = [NSHomeDirectory() + "/Documents/Taxes"]
    for step in SetupStep.allCases {
      let view = OnboardingView(settings: Settings.shared, perms: perms, finish: { _ in }, step: step, restoresProgress: false)
      try snapshot(view, size: NSSize(width: 760, height: 520), to: out.appendingPathComponent("onboarding-\(step.rawValue).png"))
    }
    let ctl = RecordingController()
    let savedTab = UserDefaults.standard.string(forKey: "settingsTab")
    defer { UserDefaults.standard.set(savedTab, forKey: "settingsTab") }
    for tab in SettingsTab.allCases {
      UserDefaults.standard.set(tab.rawValue, forKey: "settingsTab")
      try snapshot(SettingsView(settings: Settings.shared, perms: perms, controller: ctl, status: IndexStatus(), runSetup: {}, height: 820),
                   size: NSSize(width: 520, height: 820), to: out.appendingPathComponent("settings-\(tab.rawValue).png"))
    }
    try snapshot(Form { Section("Acknowledgements") { AcknowledgementsList() } }.formStyle(.grouped),
                 size: NSSize(width: 520, height: 420), to: out.appendingPathComponent("settings-acknowledgements.png"))
  }

  func testRenderPlayback() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-render-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let today = Calendar.current.startOfDay(for: Date())
    var written: [(url: URL, start: Date, times: [TimeInterval])] = []
    for (h, m) in [(9, 0), (11, 30), (14, 10)] {
      let start = today.addingTimeInterval(Double(h * 3600 + m * 60))
      let segURL = SegmentFormat.newSegmentURL(in: folder, at: start)
      let w = try XCTUnwrap(SegmentWriter(url: segURL, width: 1280, height: 800))
      written.append((segURL, start, (0..<30).map { start.timeIntervalSince1970 + Double($0) * 60 }))
      for i in 0..<30 {
        let ctx = CGContext(data: nil, width: 1280, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.3 + Double(h) / 30, blue: 0.6, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1280, height: 800))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        ctx.fill(CGRect(x: 100 + i * 20, y: 300, width: 300, height: 200))
        var ok = false
        for _ in 0..<50 where !ok {
          ok = w.append(ctx.makeImage()!)
          if !ok { try await Task.sleep(nanoseconds: 10_000_000) }
        }
      }
      w.finish()
    }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let ctx = AppContext(app: "Google Chrome", bundleID: "com.google.Chrome", window: "Q4 Planning — Google Docs",
                         url: "https://docs.google.com/document/d/abc123/edit")
    for seg in written {
      let rel = RecordingEditor.relativePath(seg.url, in: folder)
      for (i, t) in seg.times.enumerated() {
        let variants = [ctx,
                        AppContext(app: "iTerm2", bundleID: "com.googlecode.iterm2", window: "zsh"),
                        AppContext(app: "Google Chrome", bundleID: "com.google.Chrome", window: "Home / X", url: "https://x.com/home"),
                        AppContext(app: "Messages", bundleID: "com.apple.MobileSMS", window: "Messages")]
        let c = variants[(i / 6 + Int(seg.start.timeIntervalSince1970 / 3600)) % variants.count]
        let id = db.insertFrame(segmentPath: rel, segmentStart: seg.start.timeIntervalSince1970, index: i, time: t, context: c)!
        db.setText(frameID: id, boxes: [
          .init(text: "Quarterly planning draft \(i % 3)", rect: CGRect(x: 0.1, y: 0.12, width: 0.3, height: 0.04)),
          .init(text: "Budget review with the planning team", rect: CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.04)),
          .init(text: "Footnote: figures are preliminary", rect: CGRect(x: 0.35, y: 0.9, width: 0.3, height: 0.04)),
        ])
      }
    }
    // Speech from the Mac's audio around the first frame of each segment.
    db.addCaptions(written.map { Caption(start: $0.times[0] - 1.5, end: $0.times[0] + 1,
                                         text: "Bill Ackman on opportunities in the market.") })
    // A short conversation after it in the last segment, for the transcript card.
    let convo = ["Thanks for having me on the show.", "So where do you see the biggest opportunities right now?",
                 "Honestly, I think it's in companies with real pricing power.", "And what about interest rates this year?",
                 "They'll probably stay higher than people expect, at least for a while."]
    db.addCaptions(convo.enumerated().map { i, t in
      Caption(start: written[2].times[0] + 3 + Double(i) * 5, end: written[2].times[0] + 7 + Double(i) * 5, text: t,
              source: i == 1 || i == 3 ? .microphone : .system)
    })
    for i in 0..<60 {  // not yet OCR'd, so the indexing indicator shows
      db.insertFrame(segmentPath: "pending.mp4", segmentStart: 0, index: i, time: 1000 + Double(i), context: nil)
    }
    // A few bookmarks across the day.
    let regions = [CGRect(x: 0.05, y: 0.3, width: 0.45, height: 0.35), CGRect(x: 0.4, y: 0.4, width: 0.18, height: 0.12),
                   CGRect(x: 0.1, y: 0.2, width: 0.22, height: 0.5), CGRect(x: 0.3, y: 0.35, width: 0.3, height: 0.1),
                   CGRect(x: 0.5, y: 0.3, width: 0.12, height: 0.25), CGRect(x: 0.2, y: 0.5, width: 0.25, height: 0.18)]
    var k = 0
    for seg in RecordingsLibrary.loadSegments(in: folder, db: db) {
      let rel = RecordingEditor.relativePath(seg.url, in: folder)
      for t in [seg.frameTimes[5], seg.frameTimes[20]] {
        let id = db.addBookmark(segmentPath: rel, time: t, region: regions[k % regions.count], kind: .bookmark)!
        db.setBookmarkText(id: id, text: "Quarterly planning draft\nBudget review with the planning team")
        k += 1
      }
    }
    // One inactive stretch in the middle segment.
    if let mid = RecordingsLibrary.loadSegments(in: folder, db: db).dropFirst().first {
      db.collapseIdle(segmentPath: RecordingEditor.relativePath(mid.url, in: folder),
                      stretches: [(mid.frameTimes[0], mid.frameTimes[29])])
    }
    let model = PlaybackModel()
    model.database = db
    model.startIndexPolling()
    await model.load(folder: folder)
    model.seek(to: 45)
    model.query = "planning"
    for _ in 0..<100 where model.hits.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    model.selectHit(1)
    for _ in 0..<50 where model.highlights.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-search.png"))
    // Agent tasks beside the search bar: one answered (text, thumbnails, a crop, charts), one running.
    let runner = AgentRunner.shared
    runner.detect()
    let t0 = model.frames[30].time, t1 = model.frames[50].time
    runner.addForPreview(AgentTask(preview: "how did I spend this afternoon?", agent: .claudeCode, answer: AgentAnswer.parse("""
      {"blocks": [
        {"type": "text", "text": "Mostly **planning**: the quarterly draft, then the budget review."},
        {"type": "moment", "time": \(t0), "caption": "Quarterly planning draft"},
        {"type": "crop", "time": \(t1), "x": 0.05, "y": 0.3, "w": 0.45, "h": 0.35, "caption": "Budget table"},
        {"type": "bar_chart", "title": "Time per app", "unit": "h", "bars": [{"label": "iTerm2", "value": 2.5}, {"label": "Messages", "value": 1.25}, {"label": "Planning", "value": 0.75, "app": "docs.google.com"}, {"label": "Other", "value": 0.5, "color": "gray"}]},
        {"type": "pie_chart", "title": "Sites", "unit": "min", "slices": [{"label": "x.com", "value": 45}, {"label": "docs.google.com", "value": 30}, {"label": "Other", "value": 12, "color": "#8E8E93"}]}
      ]}
      """), steps: ["$ sqlite3 -readonly opticon.sqlite …"]))
    runner.addForPreview(AgentTask(preview: "what was the error in the terminal this morning?", agent: .codex, answer: nil,
                                   steps: ["$ sqlite3 -readonly opticon.sqlite \"SELECT … FROM lines_fts WHERE lines_fts MATCH 'error'\""],
                                   running: true))
    for _ in 0..<100 where runner.available.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    try await Task.sleep(nanoseconds: 800_000_000)  // thumbnails
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-agent.png"))
    runner.tasks.forEach(runner.remove)
    // A long question: the field wraps and grows; nothing matches it, said once above.
    model.query = "can you write me a step by step guide for deploying the app to TestFlight external beta testers, with screenshots of each screen in App Store Connect"
    for _ in 0..<150 where !model.noMatches { try await Task.sleep(nanoseconds: 20_000_000) }
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-long-query.png"))
    model.query = ""
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-idle.png"))
    try snapshot(PlaybackView(model: model, close: {}, showCalendar: true), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-calendar.png"))
    // A moment with speech: captions above the search bar.
    model.seek(toTime: written[2].times[0])
    for _ in 0..<100 where model.captionsNow.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-captions.png"))
    XCTAssertFalse(model.captionsNow.isEmpty)
    // Clicking a caption opens the transcript of that stretch.
    model.transcriptTime = model.captionsNow.first?.start
    XCTAssertEqual(model.transcript(around: model.transcriptTime ?? 0).count, 6)
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-transcript.png"))
    model.transcriptTime = nil
    // Searching words that were only said, not shown: caption results, highlighted in the caption.
    model.query = "opportunities"
    for _ in 0..<100 where model.hits.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertTrue(model.hits.allSatisfy(\.fromCaption))
    model.selectHit(0)
    try await Task.sleep(nanoseconds: 500_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-caption-search.png"))
    model.query = ""
    // A match low on the screen: the timeline gets out of its way, the search bar stays.
    model.query = "footnote"
    for _ in 0..<100 where model.hits.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    if !model.hits.isEmpty { model.selectHit(0) }
    try await Task.sleep(nanoseconds: 600_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-match-low.png"))
    XCTAssertTrue(model.timelineHidden)
    model.query = ""
    try await Task.sleep(nanoseconds: 300_000_000)
    model.selection = CGRect(x: 0.42, y: 0.35, width: 0.3, height: 0.25)
    model.selectionCorner = .bottomRight
    try await Task.sleep(nanoseconds: 200_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-selection.png"))
    model.selectionCorner = .topLeft
    try await Task.sleep(nanoseconds: 200_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-selection-topleft.png"))
    // A selection reaching down under the search bar and timeline: they collapse into a nub.
    model.selection = CGRect(x: 0.3, y: 0.55, width: 0.4, height: 0.42)
    model.selectionCorner = .bottomRight
    model.setChromeCollapsed(true)
    try await Task.sleep(nanoseconds: 600_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-selection-collapsed.png"))
    model.selection = nil
    // Pinched in: the timeline zoomed out to about a week, a lump per day.
    model.setTimelineSpan(.infinity)
    try await Task.sleep(nanoseconds: 800_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-week.png"))
    model.setTimelineSpan(PlaybackModel.defaultTimelineSpan)
    try await Task.sleep(nanoseconds: 800_000_000)
    // A time range picked on the timeline: Save/Copy Video centered (whole screen)…
    if let t = model.currentTime?.timeIntervalSince1970 {
      model.clipRange = (t - 1800)...t
      try await Task.sleep(nanoseconds: 800_000_000)  // the range's end frames
      try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                   to: out.appendingPathComponent("playback-clip.png"))
      // …or on the region's toolbar when a region is selected too.
      model.selection = CGRect(x: 0.42, y: 0.25, width: 0.3, height: 0.25)
      model.selectionCorner = .bottomRight
      try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                   to: out.appendingPathComponent("playback-clip-region.png"))
      model.selection = nil
      model.clipRange = nil
    }
    XCTAssertFalse(model.chromeCollapsed, "clearing the selection restores the search bar and timeline")

    // The Bookmarks window (the newest bookmark with a note).
    if let newest = db.bookmarks().first { db.setBookmarkNote(id: newest.id, note: "Check the budget numbers with Priya before Friday's review") }
    let bm = BookmarksModel(db: db, folder: folder)
    bm.reload()
    for _ in 0..<50 where bm.bookmarks.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    for b in bm.bookmarks { _ = await bm.image(for: b) }
    if let first = bm.bookmarks.first { bm.click(first, modifiers: []) }
    try snapshot(BookmarksView(model: bm), size: NSSize(width: 1200, height: 900), to: out.appendingPathComponent("bookmarks.png"), light: true)

    // Bookmarks mode inside Playback.
    model.toggleBookmarks()
    let inPlayback = try XCTUnwrap(model.bookmarks)
    inPlayback.reload()
    for _ in 0..<50 where inPlayback.bookmarks.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    for b in inPlayback.bookmarks { _ = await inPlayback.image(for: b) }
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-bookmarks.png"))
    // Searching among bookmarks from the bar that stays at the bottom.
    model.query = "budget"
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-bookmarks-search.png"))
    model.query = ""
    model.toggleBookmarks()
    XCTAssertNil(model.bookmarks)
    // A bookmarked frame shows its region outlined.
    if let b = model.dayBookmarks.first {
      model.seek(toTime: b.time)
      for _ in 0..<100 where model.bookmarkRegionsOnFrame.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
      try await Task.sleep(nanoseconds: 400_000_000)
      try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                   to: out.appendingPathComponent("playback-bookmark-outline.png"))
      XCTAssertFalse(model.bookmarkRegionsOnFrame.isEmpty)
      // With a note: on a sticky note beside the region, not in its toolbar.
      model.setBookmarkNote(id: b.id, note: "Check these numbers with Priya before Friday's review")
      try await Task.sleep(nanoseconds: 300_000_000)
      try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                   to: out.appendingPathComponent("playback-bookmark-note.png"))
      model.setBookmarkNote(id: b.id, note: "")
      // One bookmark on the frame and nothing selected: ⌘C / ⇧⌘C act on it; a selection takes over.
      XCTAssertEqual(model.shortcutBookmarkRegion, model.bookmarkRegionsOnFrame.first)
      model.selection = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
      XCTAssertNil(model.shortcutBookmarkRegion)
      model.selection = nil
    }
    model.selection = nil
    model.pendingDeleteRange = model.currentTime.map { $0.addingTimeInterval(-600)...$0.addingTimeInterval(600) }
    model.deleting = true
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback.png"))
    // With a search under way: the searched words are offered too.
    model.cancelDelete()
    model.query = "budget"
    model.deleting = true
    try await Task.sleep(nanoseconds: 300_000_000)
    try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                 to: out.appendingPathComponent("playback-delete-search.png"))
    model.query = ""
    // "Or everything from <app>": its frames are marked on the timeline.
    model.cancelDelete()
    model.deletingTarget = ExclusionTarget(model.context)
    model.deleting = true
    let excluding = PlaybackView(model: model, close: {})
    try snapshot(excluding, size: NSSize(width: 1440, height: 900), to: out.appendingPathComponent("playback-exclude.png"))
    for _ in 0..<100 where model.pendingDeleteStretches.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    try snapshot(excluding, size: NSSize(width: 1440, height: 900), to: out.appendingPathComponent("playback-exclude.png"))
  }

  func testRenderPauseStrip() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    try snapshot(PauseStrip(minutes: Settings.pausePresetMinutes, onBattery: false, onSelect: { _ in }).background(Color(white: 0.92)),
                 size: NSSize(width: 250, height: 36), to: out.appendingPathComponent("pause-strip.png"))
    try snapshot(PauseStrip(minutes: Settings.pausePresetMinutes, onBattery: false, extending: true, onSelect: { _ in }).background(Color(white: 0.92)),
                 size: NSSize(width: 250, height: 36), to: out.appendingPathComponent("pause-strip-extending.png"))
  }

  func testWizardResumesAtSavedStep() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let saved = Settings.shared.onboardingStep
    defer { Settings.shared.onboardingStep = saved }
    Settings.shared.onboardingStep = SetupStep.screen.rawValue   // quit while on Permissions
    let incognito = IncognitoMonitor()
    let view = OnboardingView(settings: Settings.shared, perms: PermissionState(incognito: incognito),
                              finish: { _ in })                    // restoresProgress defaults to true
    try snapshot(view, size: NSSize(width: 760, height: 520), to: out.appendingPathComponent("wizard-resumed.png"))
  }

  func testRenderPermissionGuideLightAndDark() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let appURL = URL(fileURLWithPath: "/Applications/Opticon.app")
    for dark in [false, true] {
      for staticRender in [true, false] {
        let view = GuidePanelContentView(kind: .accessibility, appName: "Opticon", bundleURL: appURL,
                                         appIcon: NSWorkspace.shared.icon(forFile: appURL.path), arrowRecoil: ArrowRecoilModel(),
                                         onDraggableCreated: { _ in }, onBack: {}, isStaticRender: staticRender)
        try snapshot(view.padding(20).background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 600, height: 200),
                     to: out.appendingPathComponent("guide-\(dark ? "dark" : "light")-\(staticRender ? "static" : "live").png"), light: !dark)
      }
    }
  }

  /// The menu bar icon with and without the "agents running" dot, large.
  func testRenderAgentBadge() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
    func icon(_ name: String) -> NSImage { NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(config)! }
    let images = ["record.circle", "pause.circle", "eye.slash.circle"].flatMap { [icon($0), StatusBarController.badged(icon($0))] }
    try snapshot(HStack(spacing: 24) {
                   ForEach(Array(images.enumerated()), id: \.offset) { _, img in
                     Image(nsImage: img).renderingMode(.template).resizable().aspectRatio(contentMode: .fit).frame(height: 60)
                   }
                 }.padding(20).background(Color(nsColor: .windowBackgroundColor)),
                 size: NSSize(width: 620, height: 110), to: out.appendingPathComponent("agent-badge.png"))
  }

  /// Settings › Captions' speech recognition engines, in each state.
  func testRenderCaptionEngines() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let states: [(String, CaptionEngines.Newer, Bool)] = [
      ("installed", .installed, true), ("not-downloaded", .notDownloaded, true), ("downloading", .downloading(0.42), true),
      ("downloading-elsewhere", .downloading(nil), true), ("failed", .failed("The network connection was lost."), true),
      ("unsupported", .unsupported, true), ("old-macos", .needsNewerMacOS, true), ("neither", .unsupported, false),
    ]
    for light in [true, false] {
      try snapshot(Form {
                     ForEach(states, id: \.0) { name, newer, older in
                       Section(name) { CaptionEnginesView(engines: CaptionEngines(showing: newer, olderAvailable: older)) }
                     }
                   }.formStyle(.grouped),
                   size: NSSize(width: 620, height: 1700), to: out.appendingPathComponent("caption-engines-\(light ? "light" : "dark").png"), light: light)
    }
  }

  /// Playback's edge vignette over dark, mid and light screens.
  func testRenderEdgeGlow() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    for (name, bg) in [("dark", Color(white: 0.1)), ("mid", Color(white: 0.45)), ("light", Color(white: 0.93))] {
      try snapshot(ZStack { bg; PlaybackEdgeGlow() },
                   size: NSSize(width: 900, height: 560), to: out.appendingPathComponent("edge-glow-\(name).png"))
    }
  }

  /// The setup gesture icon, large, for judging the drawing.
  func testRenderFingertipIcon() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    _ = NSApplication.shared
    // The SVG loads as a vector image.
    XCTAssertEqual(FingertipSwipeIcon.image.representations.map { "\(type(of: $0))" }, ["_NSSVGImageRep"])
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    for (dark, name) in [(false, "light"), (true, "dark")] {
      try snapshot(HStack(spacing: 40) {
                     Image(systemName: "rectangle.and.hand.point.up.left").font(.system(size: 120))
                     FingertipSwipeIcon(size: 160); FingertipSwipeIcon(size: 34)
                   }
                     .padding(30).background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 620, height: 240), to: out.appendingPathComponent("fingertip-icon-\(name).png"), light: !dark)
    }
  }

  /// The whole history, Big Bang to the welcome card, as one video of Playback (the app's own parts, with its
  /// timeline along the bottom; the desktop is a web view, which this way of drawing leaves black): build/Opticon-history.mp4. OPTICON_EXPORT_PART="i/n" exports only
  /// the i-th of n equal parts (to build/Opticon-history-part-i.mp4), to run several at once and join.
  @MainActor
  func testExportPrologueVideo() async throws {
    let env = ProcessInfo.processInfo.environment
    guard env["OPTICON_EXPORT_PROLOGUE"] == "1" else { throw XCTSkip("set OPTICON_EXPORT_PROLOGUE=1") }
    let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build").standardizedFileURL
    let size = NSSize(width: 1440, height: 900)
    let fps = Double(ClipExporter.historyFPS)
    let whole = 0...CosmicPrologue.epoch
    let total = ClipExporter.historyFrameCount(whole, maxSeconds: .infinity)
    // This part's frames, on the same grid as the whole.
    var first = 0, count = total, name = "Opticon-history.mp4"
    if let part = env["OPTICON_EXPORT_PART"]?.split(separator: "/").compactMap({ Int($0) }), part.count == 2 {
      first = total * part[0] / part[1]
      count = total * (part[0] + 1) / part[1] - first
      name = "Opticon-history-part-\(part[0]).mp4"
    }
    let at = { (k: Int) in whole.lowerBound + (whole.upperBound - whole.lowerBound) * Double(k) / Double(total - 1) }
    let range = at(first)...at(first + count - 1)
    let url = build.appendingPathComponent(name)

    let model = PlaybackModel()
    model.setPrologue(range.lowerBound)
    let host = NSHostingView(rootView: PlaybackView(model: model, close: {}))
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: .darkAqua)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds: 1_500_000_000)  // the timeline slides up
    print("Exporting frames \(first)..<\(first + count) of \(total) (\(total / Int(fps)) s in all) to \(url.path)")
    var last = -1
    try await ClipExporter.exportHistory(range, size: size, crop: nil, to: url, maxSeconds: .infinity, frames: count, render: { p in
      model.setPrologue(p)
      await Task.yield()
      host.layoutSubtreeIfNeeded()
      // Drawn straight at the video's size (1920 × 1200), not the window's 2×: much quicker.
      guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1920, pixelsHigh: 1200, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else { return nil }
      rep.size = size
      host.cacheDisplay(in: host.bounds, to: rep)
      return rep.cgImage
    }) { done in
      let pct = Int(done * 100)
      if pct / 5 != last / 5 { print("… \(pct)%"); last = pct }
    }
  }

  /// The history of everything before the first recording: the middle of each chapter, the gap,
  /// and the welcome card, to build/shots/prologue-*.png. (The app's own parts: the timeline, the search bar,
  /// the card. The desktop behind them is a web view, which this way of taking a picture leaves black: for
  /// pictures of it see scripts/web-compare.py and build/webshot.)
  @MainActor
  func testRenderPrologue() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_RENDER"] == "1" else { throw XCTSkip("set OPTICON_RENDER=1") }
    let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/shots")
    let model = PlaybackModel()
    let only = ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_AT"].flatMap(Double.init)
    var stops: [(String, Double)] = CosmicPrologue.chapters.indices.map { i in
      ("\(i)", CosmicPrologue.starts[i] + CosmicPrologue.chapters[i].length * 0.5)
    }
    stops.append(("epoch", CosmicPrologue.epoch))
    if let only { stops = [("at", only)] }
    // "chapter:event:fraction,…" to render particular events.
    if let spec = ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_EVENTS"] {
      stops = spec.split(separator: ",").map { item in
        let f = item.split(separator: ":").map { Double($0)! }
        let i = Int(f[0]), k = Int(f[1])
        let events = CosmicPrologue.chapters[i].events
        let before = events[..<k].reduce(0) { $0 + $1.weight } * CosmicPrologue.unit
        return ("e\(i)-\(k)", CosmicPrologue.starts[i] + before + f[2] * events[k].weight * CosmicPrologue.unit)
      }
    }
    if let span = ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_SPAN"].flatMap(Double.init) { model.prologueSpan = span }
    for (name, p) in stops {
      model.setPrologue(p)
      // Optionally a search and a selection, to see them over the history.
      if let q = ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_QUERY"] {
        model.prologueSceneSize = CGSize(width: 1440, height: 900)  // (as the scene on screen reports it)
        model.query = q
        try await Task.sleep(nanoseconds: 2_000_000_000)  // (time to find the matches)
      }
      if ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_CLICK"] != nil { model.clickedScreen(at: CGPoint(x: 900, y: 420)) }
      if ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_CLIP"] != nil { model.prologueClip = (p - 6)...(p + 4) }
      if ProcessInfo.processInfo.environment["OPTICON_PROLOGUE_SELECT"] != nil { model.selection = CGRect(x: 0.1, y: 0.15, width: 0.3, height: 0.35) }
      try await Task.sleep(nanoseconds: 300_000_000)
      try snapshot(PlaybackView(model: model, close: {}), size: NSSize(width: 1440, height: 900),
                   to: out.appendingPathComponent("prologue-\(name).png"))
    }
  }

  private func snapshot<V: View>(_ view: V, size: NSSize, to url: URL, light: Bool = true) throws {
    // build/shots may not exist yet (a fresh checkout); writing there then fails with an unhelpful
    // "InvalidTransition … failed(deinit)" error rather than "no such directory".
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let host = NSHostingView(rootView: view)
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
  }
}
