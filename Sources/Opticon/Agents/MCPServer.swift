import AVFoundation
import Foundation
import ImageIO
import SQLite3
import UniformTypeIdentifiers

/// A Model Context Protocol server over stdio (`Opticon --mcp`), for Claude Desktop and other MCP
/// clients: search the screen history, run read-only SQL, look at frames. It only reads: the
/// database is opened read-only and recordings are only decoded.
enum MCPServer {
  static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

  /// Runs until stdin closes, then exits. Nothing but protocol messages goes to stdout.
  static func run() -> Never {
    let server = Server(storage: storageFolder())
    while let line = readLine(strippingNewline: true) {
      guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
      guard let data = line.data(using: .utf8),
        let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
      else {
        send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        continue
      }
      if let reply = server.handle(message) { send(reply) }
    }
    exit(0)
  }

  /// Where the recordings are: Opticon's setting, else ~/Movies/Opticon.
  static func storageFolder() -> URL {
    if let path = UserDefaults.standard.string(forKey: "storageFolder") ?? UserDefaults(suiteName: "com.eponymous.opticon")?.string(forKey: "storageFolder") {
      return URL(fileURLWithPath: path, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Opticon", isDirectory: true)
  }

  private static func send(_ message: [String: Any]) {
    guard var data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
    data.append(0x0A)
    FileHandle.standardOutput.write(data)
  }

  // MARK: - Requests

  final class Server {
    let storage: URL
    private lazy var db: TextDatabase? = TextDatabase.readOnly(folder: storage)

    init(storage: URL) { self.storage = storage }

    /// The reply to a JSON-RPC message (nil for notifications).
    func handle(_ m: [String: Any]) -> [String: Any]? {
      let id = m["id"]
      let method = m["method"] as? String ?? ""
      let params = m["params"] as? [String: Any] ?? [:]
      guard let id else { return nil }  // a notification (e.g. notifications/initialized)
      func result(_ r: [String: Any]) -> [String: Any] { ["jsonrpc": "2.0", "id": id, "result": r] }
      switch method {
      case "initialize":
        let asked = params["protocolVersion"] as? String ?? ""
        return result([
          "protocolVersion": MCPServer.protocolVersions.contains(asked) ? asked : MCPServer.protocolVersions[0],
          "capabilities": ["tools": [:]],
          "serverInfo": ["name": "opticon", "title": "Opticon",
                         "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"],
          "instructions": MCPServer.instructions,
        ])
      case "ping":
        return result([:])
      case "tools/list":
        return result(["tools": MCPServer.tools])
      case "tools/call":
        let name = params["name"] as? String ?? ""
        let args = params["arguments"] as? [String: Any] ?? [:]
        return result(call(name, args))
      default:
        return ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]]
      }
    }

    func call(_ name: String, _ args: [String: Any]) -> [String: Any] {
      do {
        switch name {
        case "search": return text(try search(args))
        case "sql": return text(try sql(args))
        case "get_frame": return try frame(args)
        case "guide": return text(AgentSkill.contents(storage: storage))
        case "agent_tasks": return text(try agentTasks(args))
        default: throw ToolError("Unknown tool: \(name)")
        }
      } catch {
        return ["content": [["type": "text", "text": (error as? ToolError)?.message ?? error.localizedDescription]], "isError": true]
      }
    }

    private func text(_ s: String) -> [String: Any] { ["content": [["type": "text", "text": s]]] }

    private func database() throws -> TextDatabase {
      guard let db else { throw ToolError("Opticon's database wasn't found at \(storage.path). Is Opticon set up?") }
      return db
    }

    // MARK: search

    private func search(_ args: [String: Any]) throws -> String {
      guard let q = (args["query"] as? String)?.trimmingCharacters(in: .whitespaces), !q.isEmpty else {
        throw ToolError("`query` is required.")
      }
      let limit = min(max((args["limit"] as? Int) ?? 20, 1), 100)
      let db = try database()
      let hits = db.searchAll(q, limit: limit).hits
      let tasks = Self.matchingTasks(db.agentTasks(), q)
      let more = tasks.isEmpty ? "" : "\n\n\(tasks.count) earlier question\(tasks.count == 1 ? "" : "s") asked of an agent from Opticon "
        + "match too (call `agent_tasks` with this query for the answers)."
      guard !hits.isEmpty else { return "No matches for “\(q)” in the screen history." + more }
      let f = DateFormatter()
      f.dateFormat = "yyyy-MM-dd HH:mm:ss"
      var out = "\(hits.count) result\(hits.count == 1 ? "" : "s") for “\(q)”, newest first (times local; "
        + "pass `time` to get_frame to see the screen). [Brackets] mark the matched words.\n"
      for h in hits {
        let when = f.string(from: Date(timeIntervalSince1970: h.time))
        let start = h.start < h.time - 1 ? " (on screen from \(f.string(from: Date(timeIntervalSince1970: h.start))))" : ""
        let source = h.fromCaption ? "said in audio" : h.matchedContext ? "window/URL" : "on screen"
        let ctx = [h.app, h.window, h.url].compactMap { $0 }.joined(separator: " · ")
        out += "\n- \(when)\(start) — \(source)\(ctx.isEmpty ? "" : " — \(ctx)")\n  \(h.snippet)\n  time: \(String(format: "%.3f", h.time))"
      }
      return out + more
    }

    // MARK: agent tasks

    /// Questions asked of an agent from Opticon (Playback's search bar, suggestions) and their answers.
    private func agentTasks(_ args: [String: Any]) throws -> String {
      let q = (args["query"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
      let limit = min(max((args["limit"] as? Int) ?? 10, 1), 50)
      let all = try database().agentTasks()
      let found = Array((q.isEmpty ? all.reversed() : Self.matchingTasks(all, q)).prefix(limit))
      guard !found.isEmpty else {
        return q.isEmpty ? "No questions have been asked of an agent yet." : "No earlier questions or answers match “\(q)”."
      }
      let f = DateFormatter()
      f.dateFormat = "yyyy-MM-dd HH:mm:ss"
      var out = "\(found.count) question\(found.count == 1 ? "" : "s") asked of an agent"
        + (q.isEmpty ? "" : " matching “\(q)”") + ", newest first (times local):\n"
      // One answer in full; several shortened (ask again with a narrower query for the rest).
      let maxAnswer = found.count == 1 ? 20_000 : 1_500
      for t in found {
        let answer = Self.answerText(t)
        let short = answer.count > maxAnswer ? String(answer.prefix(maxAnswer)) + " …" : answer
        out += "\n## \(f.string(from: Date(timeIntervalSince1970: t.asked))) — \(t.agent), \(t.state)\n"
          + "Question: \(t.prompt)\n" + (short.isEmpty ? "" : "Answer:\n\(short)\n")
      }
      return out
    }

    /// The answer as text (Markdown, moments as local times, charts as lists); an error as written.
    private static func answerText(_ t: TextDatabase.AgentTaskRecord) -> String {
      guard let raw = t.answer, !raw.isEmpty else { return "" }
      return t.state == "failed" ? raw : AgentAnswer.parse(raw).plainText
    }

    /// Tasks whose question or answer has every word of `query` (case- and accent-insensitive), newest first.
    static func matchingTasks(_ tasks: [TextDatabase.AgentTaskRecord], _ query: String) -> [TextDatabase.AgentTaskRecord] {
      let words = query.split(whereSeparator: \.isWhitespace)
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"*")) }.filter { !$0.isEmpty && $0 != "OR" }
      guard !words.isEmpty else { return [] }
      return tasks.reversed().filter { t in
        let text = t.prompt + "\n" + answerText(t)
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
      }
    }

    // MARK: sql

    private func sql(_ args: [String: Any]) throws -> String {
      guard let query = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
        throw ToolError("`query` is required.")
      }
      let maxRows = min(max((args["max_rows"] as? Int) ?? 100, 1), 1000)
      var handle: OpaquePointer?
      let path = storage.appendingPathComponent("opticon.sqlite").path
      guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let handle else {
        throw ToolError("Couldn't open \(path) read-only.")
      }
      defer { sqlite3_close_v2(handle) }
      sqlite3_busy_timeout(handle, 3000)
      sqlite3_exec(handle, "PRAGMA query_only = ON", nil, nil, nil)
      var stmt: OpaquePointer?
      // What's left after the first statement, read while the query's C string is still alive.
      var rest = ""
      let rc = query.withCString { cQuery -> Int32 in
        var tail: UnsafePointer<CChar>?
        let rc = sqlite3_prepare_v2(handle, cQuery, -1, &stmt, &tail)
        if let tail { rest = String(cString: tail) }
        return rc
      }
      guard rc == SQLITE_OK, let stmt else {
        throw ToolError("SQL error: \(String(cString: sqlite3_errmsg(handle)))")
      }
      defer { sqlite3_finalize(stmt) }
      if !rest.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ";"))).isEmpty {
        throw ToolError("One statement at a time, please.")
      }
      guard sqlite3_stmt_readonly(stmt) != 0 else { throw ToolError("Only read-only queries (SELECT, WITH, read PRAGMAs).") }
      let cols = Int(sqlite3_column_count(stmt))
      var lines = [(0..<cols).map { String(cString: sqlite3_column_name(stmt, Int32($0))) }.joined(separator: "\t")]
      var rows = 0, more = false
      while true {
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_DONE { break }
        guard rc == SQLITE_ROW else { throw ToolError("SQL error: \(String(cString: sqlite3_errmsg(handle)))") }
        if rows == maxRows { more = true; break }
        lines.append((0..<cols).map { Self.cell(stmt, Int32($0)) }.joined(separator: "\t"))
        rows += 1
      }
      return lines.joined(separator: "\n") + "\n(\(rows) row\(rows == 1 ? "" : "s")\(more ? "; more not shown — add LIMIT/OFFSET or raise max_rows" : ""))"
    }

    private static func cell(_ stmt: OpaquePointer, _ i: Int32) -> String {
      switch sqlite3_column_type(stmt, i) {
      case SQLITE_NULL: return "NULL"
      case SQLITE_INTEGER: return String(sqlite3_column_int64(stmt, i))
      case SQLITE_FLOAT: return String(sqlite3_column_double(stmt, i))
      case SQLITE_BLOB: return "<blob \(sqlite3_column_bytes(stmt, i)) bytes>"
      default:
        var s = sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
        s = s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "⏎")
        return s.count > 600 ? String(s.prefix(600)) + "…" : s
      }
    }

    // MARK: get_frame

    private func frame(_ args: [String: Any]) throws -> [String: Any] {
      guard let t = AgentAnswer.time(args["time"]) else {
        throw ToolError("`time` is required: Unix seconds (from search or frames.time) or a local \"YYYY-MM-DD HH:MM:SS\".")
      }
      let db = try database()
      guard var ref = db.nearestFrame(to: t) else { throw ToolError("No recorded frames.") }
      // The newest frames can be in the video still being written, not readable yet: step back.
      var decoded = Self.decode(url: storage.appendingPathComponent(ref.path), index: ref.index)
      var tries = 0
      while decoded == nil, tries < 30, let earlier = db.nearestFrame(to: ref.time, beforeOnly: true) {
        ref = earlier
        decoded = Self.decode(url: storage.appendingPathComponent(ref.path), index: ref.index)
        tries += 1
      }
      guard let full = decoded else { throw ToolError("Couldn't decode the frame at \(ref.path) #\(ref.index).") }
      var img = full
      if let r = args["region"] as? [String: Any] {
        func v(_ k: String, _ d: Double) -> Double { (r[k] as? NSNumber)?.doubleValue ?? d }
        let W = Double(full.width), H = Double(full.height)
        let rect = CGRect(x: v("x", 0) * W, y: v("y", 0) * H, width: v("w", 1) * W, height: v("h", 1) * H)
          .integral.intersection(CGRect(x: 0, y: 0, width: W, height: H))
        if !rect.isEmpty, let c = full.cropping(to: rect) { img = c }
      }
      let maxSize = CGFloat(min(max((args["max_size"] as? Int) ?? 1568, 256), 4096))
      guard let jpeg = Self.jpeg(Self.scaled(img, max: maxSize)) else { throw ToolError("Couldn't encode the image.") }
      let f = DateFormatter()
      f.dateFormat = "yyyy-MM-dd HH:mm:ss"
      let ctx = db.context(segmentPath: ref.path, frameIndex: ref.index)
      var caption = "Frame captured \(f.string(from: Date(timeIntervalSince1970: ref.time))) (time \(String(format: "%.3f", ref.time))"
      if abs(ref.time - t) > 5 { caption += "; nearest to the requested time, \(Int(abs(ref.time - t))) s away" }
      caption += ")"
      if let ctx { caption += " — " + [ctx.app, ctx.window, ctx.url].compactMap { $0 }.joined(separator: " · ") }
      return ["content": [
        ["type": "image", "data": jpeg.base64EncodedString(), "mimeType": "image/jpeg"],
        ["type": "text", "text": caption],
      ]]
    }

    static func decode(url: URL, index: Int) -> CGImage? {
      let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
      gen.requestedTimeToleranceBefore = .zero
      gen.requestedTimeToleranceAfter = .zero
      gen.appliesPreferredTrackTransform = true
      let time = CMTime(value: CMTimeValue(index), timescale: SegmentFormat.playbackFPS)
      let done = DispatchSemaphore(value: 0)
      let box = ImageBox()
      gen.generateCGImageAsynchronously(for: time) { image, _, _ in
        box.image = image
        done.signal()
      }
      _ = done.wait(timeout: .now() + 20)
      return box.image
    }

    private final class ImageBox: @unchecked Sendable { var image: CGImage? }

    static func scaled(_ img: CGImage, max side: CGFloat) -> CGImage {
      let scale = min(1, side / CGFloat(Swift.max(img.width, img.height)))
      guard scale < 1 else { return img }
      let w = Swift.max(1, Int(CGFloat(img.width) * scale)), h = Swift.max(1, Int(CGFloat(img.height) * scale))
      guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
      else { return img }
      ctx.interpolationQuality = .high
      ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
      return ctx.makeImage() ?? img
    }

    static func jpeg(_ img: CGImage) -> Data? {
      let data = NSMutableData()
      guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
      return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
  }

  struct ToolError: Error {
    let message: String
    init(_ m: String) { message = m }
  }

  // MARK: - Descriptions

  static let instructions = """
    Opticon is the user's screen history on this Mac: a screenshot every ~2 seconds, with the text on screen \
    (OCR), the front app, window title and browser URL, mouse clicks, and optionally transcribed audio. Use it \
    when the user asks what they saw, read, did or worked on, or how they spent their time. Start with `search` \
    for words or names; use `get_frame` to look at a moment (and to check what OCR text means); use `sql` for \
    timelines and time-per-app questions — call `guide` first for the schema and ready-made queries. The user's \
    earlier questions to an agent from Opticon (day summaries, transcripts…) and their answers are in \
    `agent_tasks`: check there before redoing work. Times are \
    Unix seconds; tell the user local times. For a transcript of a meeting or call, follow the guide's \
    "Transcripts" steps: group voices by their speaker embeddings, then name speakers from the call window in the \
    frames (name tiles, the highlighted speaker), on-screen text and what's said. This is private data: answer \
    the question, don't dump it.
    """

  static let tools: [[String: Any]] = [
    [
      "name": "search",
      "title": "Search screen history",
      "description": "Full-text search over everything that was on screen (OCR and app text), app names, window titles, URLs and transcribed audio. Returns the matching moments, newest first, with time, app, window, URL and the matching text. Supports \"exact phrase\", prefix* and OR.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "query": ["type": "string", "description": "Words to find, e.g. \"invoice acme\" or \"kubernetes error\""],
          "limit": ["type": "integer", "description": "Most results to return (default 20, max 100)"],
        ],
        "required": ["query"],
      ],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
    [
      "name": "get_frame",
      "title": "See the screen at a moment",
      "description": "The recorded screen at a moment, as an image (the nearest captured frame), with its app/window/URL. Optionally crop to a region.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "time": ["description": "Unix seconds (e.g. from search results or frames.time), or a local time \"YYYY-MM-DD HH:MM:SS\"",
                   "type": ["number", "string"]],
          "region": ["type": "object", "description": "Crop, normalized 0–1 with a top-left origin (like line_spans and bookmarks)",
                     "properties": ["x": ["type": "number"], "y": ["type": "number"], "w": ["type": "number"], "h": ["type": "number"]]],
          "max_size": ["type": "integer", "description": "Longest side in pixels (default 1568)"],
        ],
        "required": ["time"],
      ],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
    [
      "name": "sql",
      "title": "Query the screen history database",
      "description": "Run one read-only SQL query (SQLite) against Opticon's database: frames, contexts (app/window/URL/document), line_spans + lines (text and where/when it was on screen), captions, bookmarks, app_switches, idle_periods, displays, agent_tasks (earlier questions and answers). Call `guide` first for the schema and example queries. Results are tab-separated.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "query": ["type": "string", "description": "A single SELECT / WITH query"],
          "max_rows": ["type": "integer", "description": "Most rows to return (default 100, max 1000)"],
        ],
        "required": ["query"],
      ],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
    [
      "name": "agent_tasks",
      "title": "Earlier questions and answers",
      "description": "Questions the user asked an agent from Opticon (Playback's search bar, suggested questions such as day summaries and meeting transcripts) and the answers, newest first. With `query`, only those whose question or answer contains every word. Check here before redoing work that may already have been answered.",
      "inputSchema": [
        "type": "object",
        "properties": [
          "query": ["type": "string", "description": "Words to find in the question or answer; omit for the most recent"],
          "limit": ["type": "integer", "description": "Most to return (default 10, max 50); a single result's answer is given in full"],
        ],
      ],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
    [
      "name": "guide",
      "title": "How to query Opticon",
      "description": "The database schema, how times and coordinates work, and ready-made queries (timelines, time per app/site, clicks, captions, bookmarks). Read before using `sql`.",
      "inputSchema": ["type": "object", "properties": [:]],
      "annotations": ["readOnlyHint": true, "openWorldHint": false],
    ],
  ]
}
