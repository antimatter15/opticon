import Foundation
import SQLite3

/// The index as SQL asks it: a connection of its own that only reads, on which a statement sees
/// the index's tables and, once the text on screen is in packs, `screen_text`
/// (ScreenTextTable.swift) and `frames` with the open recordings' frames too (FramesTable.swift).
/// It's what the MCP server's `sql` tool, `Opticon --sql` and the `OpticonQuery` tool run
/// statements on. Nothing here needs the rest of the app: `OpticonQuery` is these few files
/// alone, so that a statement asked from a terminal doesn't wait for the app's own program to
/// load (ten milliseconds or so before it has run a line).
///
/// One statement at a time, on one thread at a time (whoever holds it sees to that).
final class AgentIndex {
  /// What a statement came to.
  struct Answer {
    var columns: [String]
    /// A value as text; nil for NULL.
    var rows: [[String?]]
    /// There were more rows than were asked for.
    var more: Bool
  }

  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  /// An open recording's lines and sightings, worked out from its frames as they are.
  struct Open {
    var stamp: Int64
    var frames: Int
    var times: [TimeInterval]
    var lines: [String]
    var sightings: [PackStore.Sighting]
    /// Each sighting's box as it was read where it was first seen.
    var rects: [CGRect]
  }

  /// An open recording's frames as they're read from its file: what its sightings are worked out from.
  private struct OpenFrames {
    var stamp: Int64
    var count: Int
    var times: [TimeInterval] = []
    var links: [Int] = []
    var fast: [Bool] = []
    /// What was read on each frame (nil: not read), its texts numbered.
    var boxes: [[PackStore.NumberedBox]?] = []
    var texts = PackStore.Texts()
  }

  let path: String
  private(set) var db: OpaquePointer?
  /// Whether the index's text is in packs (else it's in the tables it began in, which SQL reads as they are).
  private(set) var inPacks = false
  private(set) var hasRecent = false
  /// The sealed recordings, read with this connection.
  private(set) var store: PackStore.Store?
  /// Why what's sealed can't be read by this build, if it can't (`PackStore.Store.unreadable`):
  /// nothing is answered then.
  private var unreadable: String?
  private var statements: [String: OpaquePointer] = [:]
  /// For what takes more than this connection: the index asked on every core, the recordings read several at once.
  private var searching: PackStore.Search?
  /// The count of changes to what's sealed that what's kept here was read at.
  private var generation: Int64 = -1
  private var parts: [Int64] = []
  private var open: [Int64: Open] = [:]
  private var openFrames: [Int64: OpenFrames] = [:]
  /// The sealed recordings read last by number (a join asks for the same one row after row), with their frames' times.
  private var kept: [(segment: Int64, recording: PackStore.Recording, times: [TimeInterval])] = []
  private var madeLines = false

  /// Told what's been done as the index is opened (`OPTICON_SQL_TIMES`).
  nonisolated(unsafe) static var mark: ((String) -> Void)?

  convenience init?(folder: URL) { self.init(folder: folder.path) }

  /// Nil if there's no index in `folder`, or it can't be opened. (The folder as a path, and its
  /// files looked for with `access`: the tool that's only this is done before Foundation's URLs
  /// and file manager would have been ready.)
  init?(folder: String) {
    let folder = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
    path = folder + "/opticon.sqlite"
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
      sqlite3_close_v2(db)
      db = nil
      return nil
    }
    sqlite3_busy_timeout(db, 3000)
    Self.mark?("  the file open")
    guard movedToPacks() else { return }
    inPacks = true
    Self.mark?("  what's in it read")
    // The open recordings' file, if there is one and it can be read.
    let recent = folder + "/opticon-recent.sqlite"
    if access(recent, R_OK) == 0, let s = prepared("ATTACH DATABASE ?1 AS recent") {
      sqlite3_bind_text(s, 1, recent, -1, PackStore.transient)
      hasRecent = sqlite3_step(s) == SQLITE_DONE
      sqlite3_reset(s)
      if hasRecent, scalar("SELECT count(*) FROM recent.sqlite_master") == nil {
        sqlite3_exec(db, "DETACH DATABASE recent", nil, nil, nil)
        hasRecent = false
      }
    }
    Self.mark?("  the open recordings' file attached")
    store = try? PackStore.Store(adopting: db, path: path, create: false)
    // (Sealed by a newer build than this, or in a version it no longer reads: not misread.)
    unreadable = store?.unreadable
    sqlite3_create_module_v2(db, "screen_text", ScreenTextTable.module, Unmanaged.passUnretained(self).toOpaque(), nil)
    // `frames`: asked of the two tables frames are in by what a statement says of the rows it wants.
    if sqlite3_create_module_v2(db, "opticon_frames", FramesTable.module, nil, nil) == SQLITE_OK {
      sqlite3_exec(db, "CREATE VIRTUAL TABLE temp.frames USING opticon_frames", nil, nil, nil)
    }
  }

  deinit {
    for (_, s) in statements { sqlite3_finalize(s) }
    store?.forgetStatements()
    sqlite3_close_v2(db)
  }

  /// Whether the file says its text is in packs.
  private func movedToPacks() -> Bool {
    scalar("SELECT 1 FROM main.sqlite_master WHERE type='table' AND name='store_state'") != nil
      && text("SELECT value FROM store_state WHERE key='mode'") == "packs"
  }

  /// Opened while the text was in the old tables, which have since gone into packs: another is to be opened.
  var isStale: Bool { !inPacks && movedToPacks() }

  // MARK: Statements

  /// One read-only statement: the names of its columns, and its rows (at most `maxRows`).
  /// `arguments`: what the statement's `?`s stand for, in order (numbers and text; anything else, NULL).
  func run(_ statement: String, arguments: [Any] = [], maxRows: Int = 1000) throws -> Answer {
    let (columns, rows, more) = try execute(statement, arguments: arguments, maxRows: maxRows) { stmt, i -> String? in
      switch sqlite3_column_type(stmt, i) {
      case SQLITE_NULL: return nil
      case SQLITE_INTEGER: return String(sqlite3_column_int64(stmt, i))
      case SQLITE_FLOAT: return String(sqlite3_column_double(stmt, i))
      case SQLITE_BLOB: return "<blob \(sqlite3_column_bytes(stmt, i)) bytes>"
      default: return sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
      }
    }
    return Answer(columns: columns, rows: rows, more: more)
  }

  /// The same, with each value as what it is: an Int64, a Double, a String, Data for a blob, or NSNull for NULL.
  /// For scripts (`Opticon --js`).
  func values(_ statement: String, arguments: [Any] = [], maxRows: Int = 10_000) throws -> (columns: [String], rows: [[Any]], more: Bool) {
    try execute(statement, arguments: arguments, maxRows: maxRows) { stmt, i -> Any in
      switch sqlite3_column_type(stmt, i) {
      case SQLITE_NULL: return NSNull()
      case SQLITE_INTEGER: return sqlite3_column_int64(stmt, i)
      case SQLITE_FLOAT: return sqlite3_column_double(stmt, i)
      case SQLITE_BLOB:
        let n = Int(sqlite3_column_bytes(stmt, i))
        guard n > 0, let bytes = sqlite3_column_blob(stmt, i) else { return Data() }
        return Data(bytes: bytes, count: n)
      default: return sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
      }
    }
  }

  private func execute<T>(_ statement: String, arguments: [Any], maxRows: Int,
                          value: (OpaquePointer, Int32) -> T) throws -> (columns: [String], rows: [[T]], more: Bool) {
    if let unreadable { throw Failure(description: "Can't read this index: \(unreadable).") }
    var stmt: OpaquePointer?
    // What's left after the first statement, read while the statement's C string is still alive.
    var rest = ""
    let rc = statement.withCString { text -> Int32 in
      var tail: UnsafePointer<CChar>?
      let rc = sqlite3_prepare_v2(db, text, -1, &stmt, &tail)
      if let tail { rest = String(cString: tail) }
      return rc
    }
    guard rc == SQLITE_OK, let stmt else { throw Failure(description: "SQL error: \(String(cString: sqlite3_errmsg(db)))") }
    defer { sqlite3_finalize(stmt) }
    if !rest.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ";"))).isEmpty {
      throw Failure(description: "One statement at a time, please.")
    }
    guard sqlite3_stmt_readonly(stmt) != 0 else { throw Failure(description: "Only read-only queries (SELECT, WITH, read PRAGMAs).") }
    for (i, argument) in arguments.enumerated() {
      let n = Int32(i + 1)
      switch argument {
      case let d as Double: sqlite3_bind_double(stmt, n, d)
      case let i as Int: sqlite3_bind_int64(stmt, n, Int64(i))
      case let i as Int64: sqlite3_bind_int64(stmt, n, i)
      case let b as Bool: sqlite3_bind_int64(stmt, n, b ? 1 : 0)
      case let s as String: sqlite3_bind_text(stmt, n, s, -1, PackStore.transient)
      default: sqlite3_bind_null(stmt, n)
      }
    }
    let count = sqlite3_column_count(stmt)
    let columns = (0..<count).map { String(cString: sqlite3_column_name(stmt, $0)) }
    var rows: [[T]] = [], more = false
    while true {
      let rc = sqlite3_step(stmt)
      if rc == SQLITE_DONE { break }
      guard rc == SQLITE_ROW else { throw Failure(description: "SQL error: \(String(cString: sqlite3_errmsg(db)))") }
      if rows.count == maxRows {
        more = true
        break
      }
      rows.append((0..<count).map { value(stmt, $0) })
    }
    return (columns, rows, more)
  }

  private func prepared(_ sql: String) -> OpaquePointer? {
    if let s = statements[sql] {
      sqlite3_reset(s)
      return s
    }
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return nil }
    statements[sql] = s
    return s
  }

  private func scalar(_ sql: String) -> Int64? {
    guard let s = prepared(sql) else { return nil }
    defer { sqlite3_reset(s) }
    return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_int64(s, 0) : nil
  }

  private func text(_ sql: String) -> String? {
    guard let s = prepared(sql) else { return nil }
    defer { sqlite3_reset(s) }
    return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_text(s, 0).map { String(cString: $0) } : nil
  }

  // MARK: Sealed recordings (for `screen_text`)

  /// Before a statement's rows are read: what's kept from before is let go if what's sealed has changed since.
  func refresh() {
    let now = scalar("SELECT generation FROM numbering") ?? -1
    guard now != generation else { return }
    generation = now
    kept.removeAll()
    parts = []
    if let s = prepared("SELECT part FROM parts ORDER BY part") {
      while sqlite3_step(s) == SQLITE_ROW { parts.append(sqlite3_column_int64(s, 0)) }
      sqlite3_reset(s)
    }
    if searching?.generation != now { searching = nil }
  }

  /// Whether there's an index to ask at all (something is sealed).
  var hasParts: Bool { !parts.isEmpty }

  /// Connections of its own to do a great deal at once with: made when first asked for.
  func search() -> PackStore.Search? {
    if searching == nil { searching = try? PackStore.Search(path: path) }
    return searching
  }

  /// Whether those connections are open already (they take a few milliseconds to open: worth it
  /// for a statement that reads hundreds of recordings, or once they're there).
  var isWarm: Bool { searching?.isWarm ?? false }

  /// The lines that match an FTS5 expression (`PackStore.Search.lines`: the lines that are in the
  /// index alone and the lines of passages), asked a part after another on this
  /// connection for as long as that's quick, and the rest on every core.
  func lines(matching expression: String, among: ClosedRange<Int64>? = nil, part: Int64? = nil) throws -> [Int64] {
    guard let store else { return [] }
    // (One recording's lines: its part of the index alone.)
    if let part { return try PackStore.Search.lines(inPart: part, matching: expression, among: among, with: store).get() }
    var found = [[Int64]](repeating: [], count: parts.count)
    let started = DispatchTime.now().uptimeNanoseconds
    var done = 0
    while done < parts.count {
      found[done] = try PackStore.Search.lines(inPart: parts[done], matching: expression, among: among, with: store).get()
      done += 1
      if parts.count - done >= 2, DispatchTime.now().uptimeNanoseconds - started > (isWarm ? 500_000 : 3_000_000), let search = search() {
        return found.flatMap { $0 } + (try search.lines(matching: expression, among: among, parts: Array(parts[done...])))
      }
    }
    return found.flatMap { $0 }
  }

  /// A sealed recording asked for by number, and its frames' times: the last few are kept.
  func recording(_ segment: Int64) -> (recording: PackStore.Recording, times: [TimeInterval])? {
    if let i = kept.firstIndex(where: { $0.segment == segment }) { return (kept[i].recording, kept[i].times) }
    guard let store, let recording = PackStore.Recording(segment, in: store), let times = store.times(of: segment) else { return nil }
    kept.append((segment, recording, times))
    if kept.count > 8 { kept.removeFirst() }
    return (recording, times)
  }

  // MARK: Open recordings

  /// The recordings in the file of open recordings.
  func openRecordings() -> [Int64] {
    guard hasRecent, let s = prepared("""
      SELECT DISTINCT r.segment_id FROM recent.frames r
      WHERE NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = r.segment_id AND s.sealed = 1)
      """) else { return [] }
    var out: [Int64] = []
    while sqlite3_step(s) == SQLITE_ROW { out.append(sqlite3_column_int64(s, 0)) }
    sqlite3_reset(s)
    return out
  }

  /// When an open recording's first and last frames are (nil: it has none).
  func openSpan(_ segment: Int64) -> (first: TimeInterval, last: TimeInterval)? {
    guard hasRecent, let s = prepared("SELECT min(time), max(time), count(*) FROM recent.frames WHERE segment_id = ?1") else { return nil }
    sqlite3_bind_int64(s, 1, segment)
    defer { sqlite3_reset(s) }
    guard sqlite3_step(s) == SQLITE_ROW, sqlite3_column_int64(s, 2) > 0 else { return nil }
    return (sqlite3_column_double(s, 0), sqlite3_column_double(s, 1))
  }

  /// An open recording's frames, read from its file (kept until a frame of it changes).
  private func frames(of segment: Int64) -> OpenFrames? {
    guard hasRecent, let check = prepared("SELECT count(*), coalesce(max(stamp), 0) FROM recent.frames WHERE segment_id = ?1") else { return nil }
    sqlite3_bind_int64(check, 1, segment)
    guard sqlite3_step(check) == SQLITE_ROW else {
      sqlite3_reset(check)
      return nil
    }
    let count = Int(sqlite3_column_int64(check, 0)), stamp = sqlite3_column_int64(check, 1)
    sqlite3_reset(check)
    guard count > 0 else {
      openFrames[segment] = nil
      open[segment] = nil
      return nil
    }
    if let known = openFrames[segment], known.stamp == stamp, known.count == count { return known }
    open[segment] = nil
    guard let s = prepared("""
      SELECT f.id, f.time, f.link, t.fast, t.raw, t.text, t.base
      FROM recent.frames f LEFT JOIN recent.frame_text t ON t.frame_id = f.id
      WHERE f.segment_id = ?1 ORDER BY f.frame_index
      """) else { return nil }
    sqlite3_bind_int64(s, 1, segment)
    var read = OpenFrames(stamp: stamp, count: count)
    // (Frames whose text is whole, by id: others are changes from one of them, and come after it.)
    var whole: [Int64: [PackStore.NumberedBox]] = [:]
    var later: [(at: Int, base: Int64, raw: [UInt8])] = []
    while sqlite3_step(s) == SQLITE_ROW {
      let id = sqlite3_column_int64(s, 0)
      read.times.append(sqlite3_column_double(s, 1))
      read.links.append(Int(sqlite3_column_int64(s, 2)))
      read.fast.append(sqlite3_column_int64(s, 3) != 0)
      if sqlite3_column_type(s, 5) == SQLITE_NULL {
        read.boxes.append(nil)
        continue
      }
      let raw = PackStore.decompress(sqlite3_column_blob(s, 5), Int(sqlite3_column_bytes(s, 5)), raw: Int(sqlite3_column_int64(s, 4)))
      if sqlite3_column_type(s, 6) == SQLITE_NULL {
        let boxes = PackStore.decode(numbered: raw, &read.texts)
        whole[id] = boxes
        read.boxes.append(boxes)
      } else {
        later.append((read.boxes.count, sqlite3_column_int64(s, 6), raw))
        read.boxes.append([])
      }
    }
    sqlite3_reset(s)
    for l in later { read.boxes[l.at] = whole[l.base].flatMap { PackStore.decode(numbered: l.raw, against: $0, &read.texts) } ?? [] }
    openFrames[segment] = read
    return read
  }

  /// Every different line of an open recording (without the spaces at its ends): what could match
  /// a query is looked for among these before its sightings are worked out.
  func openTexts(_ segment: Int64) -> [String] { frames(of: segment)?.texts.texts ?? [] }

  /// An open recording's lines and sightings, worked out from its frames as they are now (kept
  /// until a frame of it changes), deciding what's one sighting as sealing it will.
  func open(_ segment: Int64) -> Open? {
    guard let read = frames(of: segment) else { return nil }
    if let known = open[segment] { return known }
    var made = Open(stamp: read.stamp, frames: read.count, times: read.times, lines: [], sightings: [], rects: [])
    let placed = PackStore.placedSightings(times: read.times, frames: read.boxes, texts: read.texts.texts, links: read.links, fast: read.fast)
    for (n, line) in placed.enumerated() {
      made.lines.append(line.text)
      for var sighting in line.sightings {
        sighting.line = n
        made.sightings.append(sighting)
      }
      made.rects += line.rects
    }
    open[segment] = made
    return made
  }

  // MARK: FTS5, asked of a few lines

  /// Where lines are put to ask FTS5 which of them match: tokenized as the index's lines are.
  /// (Only its index: emptied whole each time, and it's only asked which lines.)
  private func makeLines() {
    guard !madeLines else { return }
    madeLines = sqlite3_exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS temp.screen_text_lines USING fts5(text, content='', tokenize='unicode61 remove_diacritics 2')", nil, nil, nil) == SQLITE_OK
  }

  /// What FTS5 says is wrong with a query, if anything: it's asked of no lines.
  func expressionError(_ expression: String) -> String? {
    makeLines()
    sqlite3_exec(db, "INSERT INTO temp.screen_text_lines(screen_text_lines) VALUES('delete-all')", nil, nil, nil)
    guard let s = prepared("SELECT rowid FROM temp.screen_text_lines WHERE screen_text_lines MATCH ?1") else { return String(cString: sqlite3_errmsg(db)) }
    defer { sqlite3_reset(s) }
    sqlite3_bind_text(s, 1, expression, -1, PackStore.transient)
    let rc = sqlite3_step(s)
    return rc == SQLITE_DONE || rc == SQLITE_ROW ? nil : String(cString: sqlite3_errmsg(db))
  }

  /// Which of some lines match an FTS5 query, by FTS5: they're put in a table of its own (a
  /// statement for all of them), it's asked, and they're taken out.
  func linesMatching(_ expression: String, among lines: [String]) -> Result<[Bool], Failure> {
    var matching = [Bool](repeating: false, count: lines.count)
    guard !lines.isEmpty else { return .success(matching) }
    guard let json = (try? JSONSerialization.data(withJSONObject: lines)).flatMap({ String(data: $0, encoding: .utf8) }) else {
      return .failure(Failure(description: "couldn't read a recording's lines"))
    }
    makeLines()
    sqlite3_exec(db, "INSERT INTO temp.screen_text_lines(screen_text_lines) VALUES('delete-all')", nil, nil, nil)
    guard let insert = prepared("INSERT INTO temp.screen_text_lines(rowid, text) SELECT key + 1, value FROM json_each(?1)") else {
      return .failure(Failure(description: String(cString: sqlite3_errmsg(db))))
    }
    sqlite3_bind_text(insert, 1, json, -1, PackStore.transient)
    sqlite3_step(insert)
    sqlite3_reset(insert)
    guard let s = prepared("SELECT rowid FROM temp.screen_text_lines WHERE screen_text_lines MATCH ?1") else {
      return .failure(Failure(description: String(cString: sqlite3_errmsg(db))))
    }
    defer { sqlite3_reset(s) }
    sqlite3_bind_text(s, 1, expression, -1, PackStore.transient)
    while true {
      let rc = sqlite3_step(s)
      if rc == SQLITE_DONE { break }
      guard rc == SQLITE_ROW else { return .failure(Failure(description: String(cString: sqlite3_errmsg(db)))) }
      let row = Int(sqlite3_column_int64(s, 0)) - 1
      if matching.indices.contains(row) { matching[row] = true }
    }
    return .success(matching)
  }
}

/// `--sql "<statement>" [--storage <folder>] [--max-rows <n>]`: one read-only statement run on
/// the index (`AgentIndex`), its rows printed a line each, values separated by tabs (the names of
/// the columns first). What an agent or a script uses in place of the sqlite3 tool, which doesn't
/// see recordings still open or the text on screen once that's in packs. The same from
/// `Opticon --sql` and from `OpticonQuery --sql`, which is only this.
enum AgentCommand {
  /// The app's storage folder: what it's been set to, or `~/Movies/Opticon`.
  static func storageFolder() -> URL {
    // (The app's settings: its own when this is the app's program, else read by its name. Asking for its own by name
    // only logs a complaint.)
    let settings = Bundle.main.bundleIdentifier == "com.eponymous.opticon" ? UserDefaults.standard : UserDefaults(suiteName: "com.eponymous.opticon")
    if let path = UserDefaults.standard.string(forKey: "storageFolder") ?? settings?.string(forKey: "storageFolder") {
      return URL(fileURLWithPath: path, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Opticon", isDirectory: true)
  }

  static func sql() -> Never {
    signal(SIGPIPE, SIG_IGN)
    let args = CommandLine.arguments
    func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    // (OPTICON_SQL_TIMES=1: how long since the process began, at each step, on standard error.)
    let timed = ProcessInfo.processInfo.environment["OPTICON_SQL_TIMES"] != nil
    func mark(_ what: String) {
      if timed { try? FileHandle.standardError.write(contentsOf: Data(String(format: "%7.2f ms  %@\n", sinceLaunch() * 1000, what).utf8)) }
    }
    mark("started")
    if args.contains("--daemons") || args.contains("--daemon") { daemon() }
    if timed { AgentIndex.mark = mark }
    let folder = value("--storage") ?? storageFolder().path
    guard let statement = value("--sql"), let index = AgentIndex(folder: folder) else {
      try? FileHandle.standardError.write(contentsOf: Data("usage: --sql \"SELECT …\" [--storage <folder>] [--max-rows <n>] (no index at \(folder)?)\n".utf8))
      exit(2)
    }
    mark("the index open")
    do {
      let answer = try index.run(statement, maxRows: value("--max-rows").flatMap(Int.init) ?? 10_000)
      mark("answered")
      func clean(_ s: String?) -> String { (s ?? "").replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "⏎") }
      var out = answer.columns.joined(separator: "\t") + "\n"
      for row in answer.rows { out += row.map(clean).joined(separator: "\t") + "\n" }
      try? FileHandle.standardOutput.write(contentsOf: Data(out.utf8))
      if answer.more { try? FileHandle.standardError.write(contentsOf: Data("(more rows not shown: add LIMIT/OFFSET or raise --max-rows)\n".utf8)) }
      exit(0)
    } catch {
      try? FileHandle.standardError.write(contentsOf: Data("\(error)\n".utf8))
      exit(1)
    }
  }

  /// What a daemon command is sent to the running app as: a notification by this name whose object is
  /// "pause:<id>" or "resume:<id>". (The database is only read from here, and the app keeps each daemon's state in
  /// memory; the object is text because a sandboxed sender's dictionary isn't delivered.)
  static let daemonNotification = "com.eponymous.opticon.daemon"

  struct Daemon: Equatable {
    var id: String, title: String, paused: Bool, interval: Double, problem: String?
  }

  /// The daemons there are, oldest first, as the index has them.
  static func daemons(_ index: AgentIndex) -> [Daemon] {
    let rows = (try? index.run("SELECT id, prompt, monitor FROM agent_tasks WHERE monitor IS NOT NULL ORDER BY asked", maxRows: 1_000))?.rows ?? []
    return rows.compactMap { row in
      guard row.count == 3, let id = row[0], let json = row[2],
        let m = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
      else { return nil }
      return Daemon(id: id, title: m["title"] as? String ?? row[1] ?? "", paused: m["paused"] as? Bool ?? false,
                    interval: m["interval"] as? Double ?? 60, problem: m["problem"] as? String)
    }
  }

  /// `--daemons`: the daemons, a line each (id, watching or paused, how often it checks, its title).
  /// `--daemon pause|resume <id>`: asks the running app to, and waits to see that it has.
  static func daemon() -> Never {
    signal(SIGPIPE, SIG_IGN)
    let args = CommandLine.arguments
    func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    func fail(_ message: String, _ status: Int32) -> Never {
      try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
      exit(status)
    }
    let folder = value("--storage") ?? storageFolder().path
    guard let index = AgentIndex(folder: folder) else { fail("No index at \(folder).", 2) }
    if args.contains("--daemons") {
      var out = "id\tstate\tinterval\ttitle\n"
      for d in daemons(index) {
        out += "\(d.id)\t\(d.paused ? "paused" : "watching")\t\(Int(d.interval))\t\(d.title.replacingOccurrences(of: "\n", with: " "))\n"
      }
      try? FileHandle.standardOutput.write(contentsOf: Data(out.utf8))
      exit(0)
    }
    let usage = "usage: --daemons | --daemon pause <id> | --daemon resume <id>"
    guard let i = args.firstIndex(of: "--daemon"), i + 2 < args.count, ["pause", "resume"].contains(args[i + 1]) else { fail(usage, 2) }
    let action = args[i + 1], id = args[i + 2], pausing = action == "pause"
    guard let before = daemons(index).first(where: { $0.id == id }) else {
      fail("No daemon with the id \(id). `--daemons` lists them.", 1)
    }
    if before.paused == pausing, before.problem == nil || pausing {
      print("\(before.title): already \(pausing ? "paused" : "watching").")
      exit(0)
    }
    DistributedNotificationCenter.default().postNotificationName(.init(daemonNotification), object: "\(action):\(id)", userInfo: nil, deliverImmediately: true)
    // The app does it and saves it: seen here when the index says so.
    for _ in 0..<50 {
      usleep(100_000)
      if let now = daemons(index).first(where: { $0.id == id }), now.paused == pausing {
        print("\(now.title): \(pausing ? "paused. Its check won't run until it's resumed." : "watching again.")")
        exit(0)
      }
    }
    fail("Opticon didn't \(action) it within 5 seconds: is the app running? Nothing was changed from here.", 1)
  }

  /// Seconds since this process was started.
  static func sinceLaunch() -> Double {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return 0 }
    let began = info.kp_proc.p_starttime
    var now = timeval()
    gettimeofday(&now, nil)
    return Double(now.tv_sec - began.tv_sec) + Double(now.tv_usec - began.tv_usec) / 1_000_000
  }
}
