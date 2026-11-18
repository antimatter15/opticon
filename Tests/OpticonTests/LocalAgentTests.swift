import XCTest
@testable import Opticon

/// What the on-device agent's tools read (`LocalAgent.Reader`): the text on screen through the
/// app's search and its text at a moment, wherever that's kept (the tables it began in, or sealed
/// packs and the open recordings' file: `swift test` and `OPTICON_TEXT_STORE=packs swift test`
/// run this both ways), and the rest in SQL that has every frame.
final class LocalAgentTests: XCTestCase {
  private let sealed = "2026-03-01/10-00-00.mp4", open = "2026-03-02/09-00-00.mp4"
  private let first = 1_772_359_200.0, second = 1_772_442_000.0

  /// Two recordings: one finished (sealed, where the text is in packs), one still open. A flight's
  /// page in Safari, then a terminal; the next day the flight again, in Mail.
  private func library() throws -> (db: TextDatabase, folder: URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-local-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    func box(_ text: String, _ y: Double, x: Double = 0.1) -> TextDatabase.TextBox { .init(text: text, rect: CGRect(x: x, y: y, width: 0.5, height: 0.02)) }
    let safari = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Flight status", url: "https://example.com/flights")
    let terminal = AppContext(app: "Terminal", bundleID: "com.apple.Terminal", window: "zsh", url: nil)
    let mail = AppContext(app: "Mail", bundleID: "com.apple.mail", window: "Inbox", url: nil)
    for i in 0..<6 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: sealed, segmentStart: first, index: i, time: first + Double(i) * 2, context: i < 3 ? safari : terminal))
      db.setText(frameID: id, boxes: i < 3
        ? [box("Departures", 0.1), box("Joel's flight UA 212 lands at 6:40 PM", 0.3), box("Gate C4", 0.5)]
        : [box("swift build", 0.2), box("Build complete", 0.4)])
    }
    for i in 0..<3 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: open, segmentStart: second, index: i, time: second + Double(i) * 2, context: mail))
      db.setText(frameID: id, boxes: [box("Re: the flight on Friday", 0.2), box("See you at arrivals", 0.3)])
    }
    db.markCompacted(segmentPath: sealed)
    while db.sealNext() {}
    _ = db.enterPacksIfReady()
    // (Asked for packs: the tables the text began in are gone, and nothing here is to need them.)
    if TextDatabase.StoreMode.configured == .packs {
      XCTAssertEqual(db.storeMode, .packs)
      XCTAssertThrowsError(try db.agentSQL("SELECT count(*) FROM line_spans"))
    }
    return (db, folder)
  }

  func testWordsOnScreenAreFoundThroughTheAppsSearch() throws {
    let (db, folder) = try library()
    let reader = try LocalAgent.Reader(folder)
    // All the words on screen at once: the newest first.
    var rows = reader.onScreen(["flight"], since: 0, earliestFirst: false)
    XCTAssertEqual(rows.map { $0[1] }, ["Mail", "Safari"], "\(rows)")
    XCTAssertEqual(rows.map { $0[2] }, ["Inbox", "Flight status"])
    XCTAssertEqual(rows.map { $0[3] }, ["Re: the flight on Friday", "Joel's flight UA 212 lands at 6:40 PM"])
    XCTAssertEqual(rows.map { AgentAnswer.time($0[0]).map { $0 >= second } }, [true, false], "each at a moment of its recording")
    // The earliest first; and only since a time.
    rows = reader.onScreen(["flight"], since: 0, earliestFirst: true)
    XCTAssertEqual(rows.map { $0[1] }, ["Safari", "Mail"], "\(rows)")
    XCTAssertEqual(rows.first?[3], "Joel's flight UA 212 lands at 6:40 PM")
    XCTAssertEqual(reader.onScreen(["flight"], since: second - 60, earliestFirst: false).map { $0[1] }, ["Mail"])
    // Words of different lines of one screen; a word begun.
    XCTAssertEqual(reader.onScreen(["joel", "gate"], since: 0, earliestFirst: false).map { $0[1] }, ["Safari"])
    XCTAssertEqual(reader.onScreen(["arriv"], since: 0, earliestFirst: false).map { $0[3] }, ["See you at arrivals"])
    // Never on screen together: any of them.
    rows = reader.onScreen(["build", "arrivals"], since: 0, earliestFirst: false)
    XCTAssertEqual(rows.map { $0[1] }, ["Mail", "Terminal"], "\(rows)")
    XCTAssertEqual(reader.onScreen(["nothere"], since: 0, earliestFirst: false), [])
    XCTAssertEqual(reader.onScreen(["nothere", "neither"], since: 0, earliestFirst: true), [])
    _ = db
  }

  func testTheScreenAtAMomentIsReadWhereverItsTextIs() throws {
    let (db, folder) = try library()
    let reader = try LocalAgent.Reader(folder)
    // A sealed recording's frame, and an open one's: the nearest frame, its app and window, its lines from the top.
    var screen = try XCTUnwrap(reader.screen(at: first + 2.4))
    XCTAssertEqual(screen.time, first + 2)
    XCTAssertEqual(Array(screen.frame.dropFirst()), ["Safari", "Flight status", "https://example.com/flights"])
    XCTAssertEqual(screen.lines, ["Departures", "Joel's flight UA 212 lands at 6:40 PM", "Gate C4"])
    screen = try XCTUnwrap(reader.screen(at: first + 9))
    XCTAssertEqual(screen.lines, ["swift build", "Build complete"])
    screen = try XCTUnwrap(reader.screen(at: second + 60))
    XCTAssertEqual(Array(screen.frame.dropFirst()), ["Mail", "Inbox", ""])
    XCTAssertEqual(screen.lines, ["Re: the flight on Friday", "See you at arrivals"])
    XCTAssertNil(reader.screen(at: first + 4000), "nothing within two minutes")
    // Where a line with some words is.
    let segment = try XCTUnwrap(db.agentSQL("SELECT id FROM segments WHERE path = ?", arguments: [sealed]).rows.first?[0])
    let box = try XCTUnwrap(reader.box(of: "flight lands", segment: segment, time: first + 2))
    XCTAssertEqual(box.minY, 0.3, accuracy: 0.001)
    XCTAssertEqual(box.minX, 0.1, accuracy: 0.001)
    XCTAssertNil(reader.box(of: "flight gate", segment: segment, time: first + 2), "not on one line")
    XCTAssertNil(reader.box(of: "flight", segment: segment, time: first + 8), "not on screen then")
  }

  #if canImport(FoundationModels)
  /// The tools themselves, as the model calls them (the model isn't run).
  func testTheToolsSayWhatTheyFind() async throws {
    guard #available(macOS 26, *) else { throw XCTSkip("the on-device model's tools are for macOS 26 and later") }
    let (_, folder) = try library()
    let reader = try LocalAgent.Reader(folder)
    let found = try await LocalAgent.SearchTool(db: reader, report: { _, _ in }).call(arguments: .init(keywords: "joel flight", daysBack: 30, earliestFirst: true))
    XCTAssertTrue(found.contains("ON SCREEN (time | app | window | text):\n"), found)
    XCTAssertTrue(found.contains(" | Safari | Flight status | Joel's flight UA 212 lands at 6:40 PM"), found)
    XCTAssertTrue(found.contains("SPOKEN (time | speaker | words):\n(none)"), found)
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let screen = try await LocalAgent.ScreenTool(db: reader, look: nil, report: { _, _ in })
      .call(arguments: .init(time: stamp.string(from: Date(timeIntervalSince1970: second + 3)), question: "what's the mail about?"))
    XCTAssertTrue(screen.hasSuffix(" | Mail | Inbox | \nTEXT ON SCREEN:\nRe: the flight on Friday\nSee you at arrivals"), screen)
    let nothing = try await LocalAgent.ScreenTool(db: reader, look: nil, report: { _, _ in })
      .call(arguments: .init(time: stamp.string(from: Date(timeIntervalSince1970: first + 4000)), question: "anything?"))
    XCTAssertEqual(nothing, "Nothing was recorded then.")
    let activity = try await LocalAgent.ActivityTool(db: reader, report: { _, _ in })
      .call(arguments: .init(from: stamp.string(from: Date(timeIntervalSince1970: second - 60)), to: stamp.string(from: Date(timeIntervalSince1970: second + 60))))
    XCTAssertTrue(activity.contains("Mail | Inbox | "), activity)
  }
  #endif

  func testTheRestIsAskedInSQLThatHasEveryFrame() throws {
    let (_, folder) = try library()
    let reader = try LocalAgent.Reader(folder)
    // (Of the open recording too, which once the text is in packs is in a file of its own.)
    XCTAssertEqual(reader.rows("SELECT count(*) FROM frames"), [["9"]])
    XCTAssertEqual(reader.rows("SELECT count(*) FROM frames WHERE time >= ?", second), [["3"]])
    XCTAssertEqual(reader.rows("SELECT c.app, count(*) FROM frames f JOIN contexts c ON c.id = f.context_id WHERE f.time BETWEEN ? AND ? GROUP BY c.app ORDER BY c.app", first, second + 100),
                   [["Mail", "3"], ["Safari", "3"], ["Terminal", "3"]])
    XCTAssertEqual(reader.rows("SELECT ? || ?", "a\nb", 3), [["a b3"]], "what's asked for is given as it is, and newlines flattened")
    XCTAssertTrue(reader.exists("SELECT 1 FROM frames WHERE time BETWEEN ? AND ? LIMIT 1", second - 90, second + 90))
    XCTAssertFalse(reader.exists("SELECT 1 FROM frames WHERE time BETWEEN ? AND ? LIMIT 1", first + 4000, first + 4100))
    XCTAssertEqual(reader.rows("DELETE FROM frames"), [], "only reading")
  }
}
