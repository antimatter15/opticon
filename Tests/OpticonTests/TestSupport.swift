import SQLite3
import Foundation
@testable import Opticon

// Conveniences only the tests use.

/// Rows of the index, read as an agent reads them (values as text; NULL = ""): by the sqlite3 tool,
/// or, for an index whose text is in packs, on a connection that has the frames of recordings still
/// open too (they're in a file of their own then, which the tool doesn't know of).
func indexRows(_ folder: URL, _ sql: String, separator: String = "|") throws -> [[String]] {
  let path = folder.appendingPathComponent("opticon.sqlite").path
  if !TextDatabase.textIsInPacks(at: folder) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = ["-readonly", "-separator", separator, path, sql]
    let out = Pipe()
    p.standardOutput = out
    try p.run()
    p.waitUntilExit()
    let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return text.split(separator: "\n").map { $0.components(separatedBy: separator) }
  }
  var handle: OpaquePointer?
  guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
  defer { sqlite3_close_v2(handle) }
  TextDatabase.prepare(connection: handle, toIndexAt: path)
  var stmt: OpaquePointer?
  guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
    throw NSError(domain: "indexRows", code: 1, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(handle))])
  }
  defer { sqlite3_finalize(stmt) }
  var rows: [[String]] = []
  while sqlite3_step(stmt) == SQLITE_ROW {
    rows.append((0..<sqlite3_column_count(stmt)).map { i in
      switch sqlite3_column_type(stmt, i) {
      case SQLITE_NULL: return ""
      case SQLITE_FLOAT: return String(sqlite3_column_double(stmt, i))
      default: return sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
      }
    })
  }
  return rows
}

extension TextDatabase {
  /// Search results alone (the app takes results and timeline ranges together, from `searchAll`).
  func search(_ raw: String, limit: Int = 300) -> [SearchHit] { searchAll(raw, limit: limit).hits }

  /// When the query was on screen (screen text or app/window/URL).
  func matchingRanges(_ raw: String) -> [ClosedRange<TimeInterval>] { searchAll(raw).ranges }
}

extension SpeakerDiarizer {
  /// The speakers in a chunk of 16 kHz mono audio, or nil if the models aren't available.
  func diarize(_ samples: [Float]) -> Result? { analyze(samples).map { Self.combine($0) } }
}

extension OpticonLink {
  /// The link for a moment (and region), as `parse` reads it.
  var url: URL {
    var c = URLComponents()
    c.scheme = Self.scheme
    c.host = "playback"
    var items = [URLQueryItem(name: "t", value: String(format: "%.3f", time))]
    if let r = region {
      items.append(URLQueryItem(name: "crop", value: [r.minX, r.minY, r.width, r.height].map { String(format: "%.4f", $0) }.joined(separator: ",")))
    }
    c.queryItems = items
    return c.url!
  }
}
