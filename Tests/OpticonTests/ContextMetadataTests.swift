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

  /// Rows from the database file via the sqlite3 tool (values as text; NULL = "").
  private func sqliteRows(_ folder: URL, _ sql: String) throws -> [[String]] {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = ["-readonly", "-separator", "|", folder.appendingPathComponent("opticon.sqlite").path, sql]
    let out = Pipe()
    p.standardOutput = out
    try p.run()
    p.waitUntilExit()
    let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return text.split(separator: "\n").map { $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
  }
}
