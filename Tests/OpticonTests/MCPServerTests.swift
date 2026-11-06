import XCTest
@testable import Opticon

final class MCPServerTests: XCTestCase {
  private func tempFolder() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-mcp-\(UUID())")
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: u) }
    return u
  }

  func testProtocolAndTools() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let id = db.insertFrame(segmentPath: "2026-11-06/10-00-00.mp4", segmentStart: 1000, index: 0, time: 1000,
                            context: AppContext(app: "Safari", bundleID: "com.apple.Safari", window: "Invoices", url: "https://example.com"))!
    db.setText(frameID: id, boxes: [.init(text: "Quarterly invoice for Acme", rect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.05))])
    let server = MCPServer.Server(storage: folder)

    let initResult = try XCTUnwrap(server.handle(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                                  "params": ["protocolVersion": "2025-03-26"]])?["result"] as? [String: Any])
    XCTAssertEqual(initResult["protocolVersion"] as? String, "2025-03-26")
    XCTAssertNil(server.handle(["jsonrpc": "2.0", "method": "notifications/initialized"]))
    let tools = try XCTUnwrap((server.handle(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])?["result"] as? [String: Any])?["tools"] as? [[String: Any]])
    XCTAssertEqual(tools.compactMap { $0["name"] as? String }, ["search", "get_frame", "sql", "guide"])
    XCTAssertNotNil(server.handle(["jsonrpc": "2.0", "id": 3, "method": "bogus"])?["error"])

    func call(_ name: String, _ args: [String: Any]) -> (text: String, isError: Bool) {
      let r = server.call(name, args)
      let text = (r["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
      return (text, r["isError"] as? Bool ?? false)
    }
    let search = call("search", ["query": "invoice"])
    XCTAssertFalse(search.isError)
    XCTAssertTrue(search.text.contains("[invoice]") || search.text.contains("[Invoice]"), search.text)
    XCTAssertTrue(search.text.contains("time: 1000.000"), search.text)

    XCTAssertEqual(call("sql", ["query": "SELECT count(*) AS n FROM frames"]).text, "n\n1\n(1 row)")
    XCTAssertTrue(call("sql", ["query": "DELETE FROM frames"]).isError)
    XCTAssertTrue(call("sql", ["query": "SELECT 1; DROP TABLE frames"]).isError)
    XCTAssertTrue(call("sql", ["query": "SELECT * FROM nope"]).isError)
    XCTAssertEqual(call("sql", ["query": "SELECT count(*) FROM frames"]).text.split(separator: "\n")[1], "1", "still there")
    XCTAssertTrue(call("guide", [:]).text.contains("app_switches"))
    XCTAssertTrue(call("get_frame", [:]).isError)
  }

  func testDesktopConfigInstall() throws {
    let folder = try tempFolder()
    ClaudeDesktopConnector.supportFolderOverride = folder
    defer { ClaudeDesktopConnector.supportFolderOverride = nil }
    let file = folder.appendingPathComponent("claude_desktop_config.json")
    try #"{"preferences":{"x":1},"mcpServers":{"other":{"command":"/bin/other"}}}"#.write(to: file, atomically: true, encoding: .utf8)

    XCTAssertEqual(ClaudeDesktopConnector.status(), .notInstalled)
    try ClaudeDesktopConnector.install()
    XCTAssertEqual(ClaudeDesktopConnector.status(), .installed)
    let config = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    let servers = try XCTUnwrap(config["mcpServers"] as? [String: Any])
    XCTAssertNotNil(servers["other"], "other servers kept")
    XCTAssertEqual((config["preferences"] as? [String: Any])?["x"] as? Int, 1, "other settings kept")
    XCTAssertEqual((servers["opticon"] as? [String: Any])?["args"] as? [String], ["--mcp"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path + ".opticon-backup"))

    try ClaudeDesktopConnector.uninstall()
    XCTAssertEqual(ClaudeDesktopConnector.status(), .notInstalled)
    let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    XCTAssertNotNil((after["mcpServers"] as? [String: Any])?["other"])

    // A file that isn't JSON is left alone.
    try "not json".write(to: file, atomically: true, encoding: .utf8)
    XCTAssertThrowsError(try ClaudeDesktopConnector.install())
    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "not json")
  }
}
