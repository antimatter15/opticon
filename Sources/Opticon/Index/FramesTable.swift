import Foundation
import SQLite3

/// `frames`, for SQL, once the text is in packs: every frame as a row, as the table was. The
/// frames of sealed recordings are rows of the index's own table (`main.frames`), and the open
/// recordings' are in a file of their own (`recent.frames`). A view of the two is what the app's
/// own queries read, but SQLite can't look a row up in such a view from inside a join: it reads
/// the whole of it first, every frame there is (1.5 s for 2.3 million of them, for a query that
/// wants thirty). This table asks each of the two for just the rows a query wants, by what it
/// says about them (an id, a recording, times, a context, an order by time), so the tables' own
/// indexes answer, as they did when there was one table.
///
///     CREATE VIRTUAL TABLE temp.frames USING opticon_frames
enum FramesTable {
  static let columns = ["id", "segment_id", "frame_index", "time", "context_id", "ocr_state", "input", "win_x", "win_y", "win_w", "win_h", "display_id"]

  /// The comparisons handed down, by SQLite's number for each: how they're written, and a letter for the plan.
  private static let operators: [(op: Int32, sql: String, letter: Character)] = [
    (SQLITE_INDEX_CONSTRAINT_EQ, "=", "e"), (SQLITE_INDEX_CONSTRAINT_GT, ">", "g"), (SQLITE_INDEX_CONSTRAINT_GE, ">=", "h"),
    (SQLITE_INDEX_CONSTRAINT_LT, "<", "l"), (SQLITE_INDEX_CONSTRAINT_LE, "<=", "m"),
  ]

  struct VTab {
    var base: sqlite3_vtab
    var db: OpaquePointer?
    var hasRecent: Bool
  }

  struct Cursor {
    var base: sqlite3_vtab_cursor
    var reading: UnsafeMutableRawPointer
  }

  /// What a cursor is in the middle of: the statement it's reading the two tables with.
  final class Reading {
    let db: OpaquePointer?
    let hasRecent: Bool
    /// A statement for each way it's been asked (a join asks the same way row after row).
    var statements: [String: OpaquePointer] = [:]
    var current: OpaquePointer?
    var atEnd = true

    init(db: OpaquePointer?, hasRecent: Bool) {
      self.db = db
      self.hasRecent = hasRecent
    }

    deinit {
      for (_, s) in statements { sqlite3_finalize(s) }
    }

    /// The statement for a plan: pairs of a column's number and a comparison's letter, one for
    /// each value handed over, then perhaps `o`, a column and `a` or `d` for the order.
    func statement(for plan: String) -> OpaquePointer? {
      if let s = statements[plan] {
        sqlite3_reset(s)
        return s
      }
      var conditions: [String] = []
      var order = ""
      let letters = Array(plan)
      var i = 0, n = 0
      while i + 1 < letters.count {
        if letters[i] == "o", i + 2 < letters.count, let column = letters[i + 1].wholeNumberValue {
          order = " ORDER BY \(column + 1) \(letters[i + 2] == "d" ? "DESC" : "ASC")"
          i += 3
          continue
        }
        guard let column = letters[i].wholeNumberValue, let op = FramesTable.operators.first(where: { $0.letter == letters[i + 1] }) else { return nil }
        n += 1
        conditions.append("\(FramesTable.columns[column]) \(op.sql) ?\(n)")
        i += 2
      }
      let list = FramesTable.columns.joined(separator: ", ")
      var sql = "SELECT \(list) FROM main.frames" + (conditions.isEmpty ? "" : " WHERE " + conditions.joined(separator: " AND "))
      if hasRecent {
        // (A recording that's just been sealed is in both for a moment: it's the index's that count.)
        sql += " UNION ALL SELECT \(list) FROM recent.frames WHERE "
          + (conditions + ["NOT EXISTS (SELECT 1 FROM main.segments s WHERE s.id = segment_id AND s.sealed = 1)"]).joined(separator: " AND ")
      }
      sql += order
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return nil }
      statements[plan] = s
      return s
    }
  }

  static func reading(_ cursor: UnsafeMutablePointer<sqlite3_vtab_cursor>?) -> Reading? {
    guard let c = cursor.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: Cursor.self) }) else { return nil }
    return Unmanaged<Reading>.fromOpaque(c.pointee.reading).takeUnretainedValue()
  }

  static let module: UnsafePointer<sqlite3_module> = {
    let ptr = UnsafeMutablePointer<sqlite3_module>.allocate(capacity: 1)
    var m = sqlite3_module()
    m.iVersion = 0
    let connect: @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int32, UnsafePointer<UnsafePointer<CChar>?>?,
                                 UnsafeMutablePointer<UnsafeMutablePointer<sqlite3_vtab>?>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 = { db, _, _, _, table, _ in
      guard sqlite3_declare_vtab(db, """
        CREATE TABLE x(id INTEGER, segment_id INTEGER, frame_index INTEGER, time REAL, context_id INTEGER, ocr_state INTEGER, input,
                       win_x REAL, win_y REAL, win_w REAL, win_h REAL, display_id INTEGER)
        """) == SQLITE_OK else { return SQLITE_ERROR }
      var s: OpaquePointer?
      var hasRecent = false
      if sqlite3_prepare_v2(db, "SELECT 1 FROM pragma_database_list WHERE name = 'recent'", -1, &s, nil) == SQLITE_OK { hasRecent = sqlite3_step(s) == SQLITE_ROW }
      sqlite3_finalize(s)
      let t = UnsafeMutablePointer<VTab>.allocate(capacity: 1)
      t.initialize(to: VTab(base: sqlite3_vtab(), db: db, hasRecent: hasRecent))
      table?.pointee = UnsafeMutableRawPointer(t).assumingMemoryBound(to: sqlite3_vtab.self)
      return SQLITE_OK
    }
    let disconnect: @convention(c) (UnsafeMutablePointer<sqlite3_vtab>?) -> Int32 = { table in
      table.map { UnsafeMutableRawPointer($0).assumingMemoryBound(to: VTab.self) }?.deallocate()
      return SQLITE_OK
    }
    m.xCreate = connect
    m.xConnect = connect
    m.xDestroy = disconnect
    m.xDisconnect = disconnect
    m.xBestIndex = { _, info in
      guard let info else { return SQLITE_ERROR }
      var plan = ""
      var values: Int32 = 0
      // What's known about the rows wanted, to say about how many there'll be.
      var equal = Set<Int32>(), bounded = Set<Int32>()
      for i in 0..<Int(info.pointee.nConstraint) {
        let c = info.pointee.aConstraint[i]
        // (`rowid` is the id.)
        let column = c.iColumn == -1 ? 0 : c.iColumn
        guard c.usable != 0, (0...5).contains(column), let op = operators.first(where: { $0.op == Int32(c.op) }), values < 12 else { continue }
        values += 1
        info.pointee.aConstraintUsage[i].argvIndex = values
        info.pointee.aConstraintUsage[i].omit = 1
        plan += "\(column)\(op.letter)"
        if op.letter == "e" { equal.insert(column) } else { bounded.insert(column) }
      }
      // In order of time, or of id, if that's all the order asked for.
      if info.pointee.nOrderBy == 1 {
        let column = info.pointee.aOrderBy[0].iColumn == -1 ? 0 : info.pointee.aOrderBy[0].iColumn
        if column == 0 || column == 3 {
          plan += "o\(column)\(info.pointee.aOrderBy[0].desc != 0 ? "d" : "a")"
          info.pointee.orderByConsumed = 1
        }
      }
      let rows: Int64 = equal.contains(0) || (equal.contains(1) && equal.contains(2)) ? 1
        : equal.contains(1) ? (bounded.contains(3) || equal.contains(3) ? 20 : 300)
        : equal.contains(4) ? (bounded.contains(3) ? 200 : 2_000)
        : equal.contains(3) ? 2
        : bounded.contains(3) ? 200_000
        : bounded.contains(0) ? 500_000
        : equal.contains(5) ? 100_000
        : 3_000_000
      info.pointee.estimatedRows = rows
      info.pointee.estimatedCost = Double(rows) * 2 + 10
      if rows == 1 { info.pointee.idxFlags = SQLITE_INDEX_SCAN_UNIQUE }
      let bytes = Array(plan.utf8CString)
      guard let copy = sqlite3_malloc(Int32(bytes.count))?.assumingMemoryBound(to: CChar.self) else { return SQLITE_NOMEM }
      bytes.withUnsafeBufferPointer { copy.update(from: $0.baseAddress!, count: bytes.count) }
      info.pointee.idxStr = copy
      info.pointee.needToFreeIdxStr = 1
      return SQLITE_OK
    }
    m.xOpen = { table, cursor in
      guard let t = table.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: VTab.self) }) else { return SQLITE_ERROR }
      let reading = Reading(db: t.pointee.db, hasRecent: t.pointee.hasRecent)
      let c = UnsafeMutablePointer<Cursor>.allocate(capacity: 1)
      c.initialize(to: Cursor(base: sqlite3_vtab_cursor(), reading: Unmanaged.passRetained(reading).toOpaque()))
      cursor?.pointee = UnsafeMutableRawPointer(c).assumingMemoryBound(to: sqlite3_vtab_cursor.self)
      return SQLITE_OK
    }
    m.xClose = { cursor in
      guard let c = cursor.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: Cursor.self) }) else { return SQLITE_OK }
      Unmanaged<Reading>.fromOpaque(c.pointee.reading).release()
      c.deallocate()
      return SQLITE_OK
    }
    m.xFilter = { cursor, _, plan, count, values in
      guard let r = reading(cursor) else { return SQLITE_ERROR }
      if let s = r.current { sqlite3_reset(s) }
      r.current = nil
      r.atEnd = true
      guard let s = r.statement(for: plan.map { String(cString: $0) } ?? "") else { return SQLITE_ERROR }
      sqlite3_clear_bindings(s)
      for i in 0..<Int(count) {
        if let v = values?[i] { sqlite3_bind_value(s, Int32(i + 1), v) }
      }
      r.current = s
      let rc = sqlite3_step(s)
      r.atEnd = rc != SQLITE_ROW
      return rc == SQLITE_ROW || rc == SQLITE_DONE ? SQLITE_OK : SQLITE_ERROR
    }
    m.xNext = { cursor in
      guard let r = reading(cursor), let s = r.current else { return SQLITE_ERROR }
      let rc = sqlite3_step(s)
      r.atEnd = rc != SQLITE_ROW
      return rc == SQLITE_ROW || rc == SQLITE_DONE ? SQLITE_OK : SQLITE_ERROR
    }
    m.xEof = { cursor in
      guard let r = reading(cursor) else { return 1 }
      return r.atEnd ? 1 : 0
    }
    m.xColumn = { cursor, context, column in
      guard let r = reading(cursor), let s = r.current, !r.atEnd else { return SQLITE_ERROR }
      sqlite3_result_value(context, sqlite3_column_value(s, column))
      return SQLITE_OK
    }
    m.xRowid = { cursor, rowid in
      guard let r = reading(cursor), let s = r.current, !r.atEnd else { return SQLITE_ERROR }
      rowid?.pointee = sqlite3_column_int64(s, 0)
      return SQLITE_OK
    }
    ptr.initialize(to: m)
    return UnsafePointer(ptr)
  }()
}
