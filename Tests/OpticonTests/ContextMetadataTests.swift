import XCTest
@testable import Opticon

/// The front window's document and bounds, and app switches.
final class ContextMetadataTests: XCTestCase {
  private func tempDB() throws -> (TextDatabase, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-ctx-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return (try XCTUnwrap(TextDatabase(folder: folder)), folder)
  }

  func testStoresDocumentAndWindowBounds() throws {
    let (db, folder) = try tempDB()
    defer { try? FileManager.default.removeItem(at: folder) }
    var ctx = AppContext(app: "Xcode", bundleID: "com.apple.dt.Xcode", window: "Main.swift", url: nil,
                         document: "/Users/me/Project/Main.swift")
    ctx.windowFrame = CGRect(x: 0.1, y: 0.05, width: 0.6, height: 0.9)
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 0, time: 1000, context: ctx)
    // Same app and document, window moved: same context row, new bounds on the frame.
    ctx.windowFrame = CGRect(x: 1.2, y: 0, width: 0.5, height: 0.5)  // on another display
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 1, time: 1002, context: ctx)
    // Without a document: its own context.
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 2, time: 1004,
                   context: AppContext(app: "Xcode", bundleID: "com.apple.dt.Xcode", window: "Main.swift", url: nil))

    XCTAssertEqual(db.context(segmentPath: "2026-11-06/10-00-00.mp4", frameIndex: 0)?.document, "/Users/me/Project/Main.swift")
    XCTAssertNil(db.context(segmentPath: "2026-11-06/10-00-00.mp4", frameIndex: 2)?.document)

    let raw = try sqliteRows(folder, "SELECT f.frame_index, f.context_id, f.win_x, f.win_y, f.win_w, f.win_h FROM frames f ORDER BY f.frame_index")
    XCTAssertEqual(raw.count, 3)
    XCTAssertEqual(raw[0][1], raw[1][1], "moving the window doesn't make a new context")
    XCTAssertNotEqual(raw[0][1], raw[2][1])
    XCTAssertEqual(raw[0][2...5].map { Double($0)! }, [0.1, 0.05, 0.6, 0.9])
    XCTAssertEqual(Double(raw[1][2])!, 1.2)
    XCTAssertEqual(raw[2][2], "", "no bounds: NULL")
  }

  /// A frame keeps the time zone the Mac was in; Playback says what time it was there when that differs.
  func testTimeZoneIsKeptAndShownWhenElsewhere() throws {
    let (db, folder) = try tempDB()
    defer { try? FileManager.default.removeItem(at: folder) }
    var ctx = AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Docs", url: nil)
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 0, time: 1000, context: ctx)
    ctx.timeZone = "Asia/Tokyo"
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 1, time: 1002, context: ctx)
    db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 2, time: 1004, context: ctx)
    XCTAssertNil(db.context(segmentPath: "2026-11-06/10-00-00.mp4", frameIndex: 0)?.timeZone)
    XCTAssertEqual(db.context(segmentPath: "2026-11-06/10-00-00.mp4", frameIndex: 1)?.timeZone, "Asia/Tokyo")
    let raw = try sqliteRows(folder, "SELECT context_id FROM frames ORDER BY frame_index")
    XCTAssertNotEqual(raw[0][0], raw[1][0], "another time zone is another context")
    XCTAssertEqual(raw[1][0], raw[2][0])

    let la = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
    let noon = Date(timeIntervalSince1970: 1_794_427_200)  // 2026-11-11 12:00 PST
    XCTAssertEqual(TimeFormat.elsewhere(noon, zone: "Asia/Tokyo", here: la), "Thu 5:00 AM in Tokyo")
    XCTAssertEqual(TimeFormat.elsewhere(noon, zone: "America/New_York", here: la), "3:00 PM in New York")
    XCTAssertNil(TimeFormat.elsewhere(noon, zone: "America/Tijuana", here: la), "same clock: nothing to add")
    XCTAssertNil(TimeFormat.elsewhere(noon, zone: nil, here: la))
  }

  func testSearchResultTimesShowAnotherYear() {
    let cal = Calendar.current
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 13))!
    let thisYear = cal.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 14, minute: 10))!
    let lastYear = cal.date(from: DateComponents(year: 2025, month: 11, day: 4, hour: 14, minute: 10))!
    XCTAssertEqual(TimeFormat.dayMinutes(thisYear, now: now), TimeFormat.dayMinutes.string(from: thisYear))
    XCTAssertFalse(TimeFormat.dayMinutes(thisYear, now: now).contains("2026"))
    XCTAssertTrue(TimeFormat.dayMinutes(lastYear, now: now).contains("2025"))
    let day = TimeFormat.formatter("EEE, MMM d"), dayYear = TimeFormat.formatter("EEE, MMM d, yyyy")
    XCTAssertEqual(TimeFormat.pick(thisYear, day, dayYear, now: now), day.string(from: thisYear))
    XCTAssertEqual(TimeFormat.pick(lastYear, day, dayYear, now: now), dayYear.string(from: lastYear))
  }

  func testAppSwitches() throws {
    let (db, folder) = try tempDB()
    defer { try? FileManager.default.removeItem(at: folder) }
    db.addAppSwitch(time: 10, app: "Safari", bundleID: "com.apple.Safari")
    db.addAppSwitch(time: 12.5, app: nil, bundleID: nil)
    db.addAppSwitch(time: 20, app: "Xcode", bundleID: "com.apple.dt.Xcode")
    let s = db.appSwitches(from: 0, to: 100)
    XCTAssertEqual(s.map(\.time), [10, 12.5, 20])
    XCTAssertEqual(s.map(\.app), ["Safari", nil, "Xcode"])
  }

  func testDocumentPathFromAX() {
    XCTAssertEqual(ContextReader.documentPath("file:///Users/me/My%20Doc.pages" as NSString), "/Users/me/My Doc.pages")
    XCTAssertEqual(ContextReader.documentPath("https://example.com/x" as NSString), "https://example.com/x")
    XCTAssertNil(ContextReader.documentPath("" as NSString))
    XCTAssertNil(ContextReader.documentPath(nil))
  }

  /// Rows from the database file, as an agent reads them (values as text; NULL = "").
  private func sqliteRows(_ folder: URL, _ sql: String) throws -> [[String]] { try indexRows(folder, sql) }
}
