import Foundation

/// The apps whose recordings Opticon can bring in (Settings › Storage › Import), where each keeps
/// them, and how they're read.
enum ImportApp: String, CaseIterable, Sendable {
  case rewind, coast, dayflow, screenpipe
  /// Another Opticon library (a storage folder of its own: an old one, or another Mac's), wherever it's been put.
  case opticon

  var name: String {
    switch self {
    case .opticon: return "Another Opticon library"
    case .rewind: return "Rewind"
    case .coast: return "Coast"
    case .dayflow: return "Dayflow"
    case .screenpipe: return "Screenpipe"
    }
  }

  /// The app itself, for its icon if it's still installed.
  var bundleID: String {
    switch self {
    case .rewind: return "com.memoryvault.MemoryVault"
    case .coast: return "inc.attention.rem"
    case .dayflow: return "teleportlabs.com.Dayflow"
    case .screenpipe: return "screenpi.pe"
    case .opticon: return "com.eponymous.opticon"
    }
  }

  /// What of its recordings is brought in.
  var what: String {
    switch self {
    case .rewind:
      return "Screen recordings with the text on them, the app and window in front, and starred moments. Audio isn't imported."
    case .coast:
      return "Screen recordings with the text on them and the app, window and web page in front. Meetings aren't imported."
    case .dayflow:
      return "Its screen recordings (a picture every few seconds). Dayflow kept no text, so Opticon reads it itself; its timeline isn't imported."
    case .screenpipe:
      return "Screen recordings with the app, window and web page in front (of the screen it recorded most); Opticon reads their text itself. Audio isn't imported."
    case .opticon:
      return "Its recordings with the text read on them, the app, window and web page in front, and its bookmarks. Captions, mouse input and agents' answers aren't imported."
    }
  }

  /// Where it keeps its library.
  var defaultFolder: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    switch self {
    case .rewind: return RewindImporter.defaultRewindFolder
    case .coast: return support.appendingPathComponent("inc.attention.rem", isDirectory: true)
    case .dayflow: return support.appendingPathComponent("Dayflow", isDirectory: true)
    case .screenpipe: return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".screenpipe", isDirectory: true)
    // (Nowhere in particular: it's imported from the folder chosen.)
    case .opticon: return URL(fileURLWithPath: "/nonexistent-opticon-library", isDirectory: true)
    }
  }

  static var defaultFolders: [ImportApp: URL] {
    Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.defaultFolder) })
  }

  /// Its library in `folder`, if there's one there (with any videos).
  func find(in folder: URL) -> LibraryImport.Found? {
    switch self {
    case .rewind: return RewindImporter.find(in: folder)
    case .coast: return (try? CoastLibrary(folder))?.found()
    case .dayflow: return (try? DayflowLibrary(folder))?.found()
    case .screenpipe: return (try? ScreenpipeLibrary(folder))?.found()
    case .opticon: return (try? OpticonLibrary(folder))?.found()
    }
  }

  /// Imports its library in `folder` (all but Rewind's: see `RewindImporter`).
  func run(from folder: URL, storage: URL, database: TextDatabase?, limit: Int? = nil,
           progress: (LibraryImport.Progress) -> Void = { _ in }, stop: () -> Bool = { false }) throws -> LibraryImport.Summary {
    let library: ForeignLibrary
    switch self {
    case .rewind:
      return try RewindImporter(.init(rewind: folder, storage: storage, limit: limit, database: database)).run(progress: progress, stop: stop)
    case .coast: library = try CoastLibrary(folder)
    case .dayflow: library = try DayflowLibrary(folder)
    case .screenpipe: library = try ScreenpipeLibrary(folder)
    case .opticon:
      // (Into the storage folder it's not: a library isn't imported into itself.)
      guard folder.standardizedFileURL.resolvingSymlinksInPath() != storage.standardizedFileURL.resolvingSymlinksInPath() else {
        throw LibraryImport.Failure(description: "that's the library Opticon is using")
      }
      let opticon = try OpticonLibrary(folder)
      var summary = try LibraryImport.run(opticon, storage: storage, database: database, limit: limit, mark: rawValue,
                                          progress: progress, stop: stop)
      if let db = database ?? TextDatabase(folder: storage) { summary.bookmarks += opticon.importBookmarks(into: db) }
      return summary
    }
    return try LibraryImport.run(library, storage: storage, database: database, limit: limit, mark: rawValue, progress: progress, stop: stop)
  }
}

/// A video file a library names by a path: where it is now (as named, or in `folder` under the same
/// last components if the library has been moved).
private func located(_ path: String, in folder: URL, under subfolder: String) -> URL {
  let named = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(subfolder).appendingPathComponent(path)
  guard !FileManager.default.fileExists(atPath: named.path), path.hasPrefix("/") else { return named }
  let parts = named.pathComponents
  for keep in 1...min(3, parts.count) {
    let moved = folder.appendingPathComponent(subfolder).appendingPathComponent(parts.suffix(keep).joined(separator: "/"))
    if FileManager.default.fileExists(atPath: moved.path) { return moved }
  }
  return named
}

/// What a video takes on disk.
private func bytes(_ url: URL) -> Int64 {
  Int64(max(0, LibraryImport.size(url)))
}

// MARK: Coast

/// Coast's library (`~/Library/Application Support/inc.attention.rem`): `rem.db`, and `videos/<hash>`,
/// HEVC files of a frame for every two seconds or so, one a second. Each `frame` row is a frame of a
/// video (`video_index`), its time in milliseconds; its text is kept like Rewind's, a string (the
/// front window's text, then the rest) with an `ocr` row per piece of it, in pixels of the frame.
/// What's in front is the frame's `segment` (app and URL) and its focused `window_bound` (title, URL).
/// Frames not yet put in a video (the last minute or so) are left for later.
final class CoastLibrary: ForeignLibrary {
  private let folder: URL
  private let db: ForeignDatabase
  private let deletions: Bool

  init(_ folder: URL) throws {
    self.folder = folder
    db = try ForeignDatabase(folder.appendingPathComponent("rem.db"))
    guard db.has("frame"), db.has("video"), db.has("ocr") else {
      throw LibraryImport.Failure(description: "rem.db isn't a Coast database")
    }
    deletions = db.has("deleted_at", in: "segment")
  }

  func found() -> LibraryImport.Found? {
    var spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)] = []
    db.each("SELECT v.path, min(f.timestamp), max(f.timestamp) FROM video v JOIN frame f ON f.video = v.id GROUP BY v.id") { r in
      guard let path = r.string(0), let start = r.time(1, milliseconds: true), let end = r.time(2, milliseconds: true) else { return }
      spans.append((start, end, bytes(located(path, in: folder, under: "videos"))))
    }
    return spans.isEmpty ? nil : LibraryImport.Found(folder: folder, spans: spans)
  }

  func videos() -> [ForeignVideo] {
    var out: [ForeignVideo] = []
    db.each("SELECT v.id, v.path, min(f.timestamp) AS t FROM video v JOIN frame f ON f.video = v.id GROUP BY v.id ORDER BY t") { r in
      guard let path = r.string(1) else { return }
      out.append(ForeignVideo(id: r.int(0), file: located(path, in: folder, under: "videos"), label: path))
    }
    return out
  }

  func frames(of video: ForeignVideo) -> [ForeignFrame] {
    var out: [ForeignFrame] = []
    db.each("""
      SELECT f.id, f.video_index, f.timestamp, coalesce(nullif(w.window_title, ''), f.title), coalesce(nullif(w.url, ''), s.url), a.bundle_id, a.display_name,
        \(deletions ? "s.deleted_at" : "NULL")
      FROM frame f LEFT JOIN segment s ON s.id = f.segment LEFT JOIN application a ON a.id = s.application
        LEFT JOIN window_bound w ON w.id = (SELECT id FROM window_bound WHERE frame = f.id AND is_focussed_window = 1 LIMIT 1)
      WHERE f.video = ? ORDER BY f.video_index
      """, [video.id]) { r in
      // (A stretch deleted in Coast stays out.)
      guard r.isNull(7), !r.isNull(1), let time = r.time(2, milliseconds: true) else { return }
      out.append(ForeignFrame(id: r.int(0), index: Int(r.int(1)), time: time, bundleID: r.string(5), app: r.string(6),
                              window: r.string(3), url: r.string(4)))
    }
    return out
  }

  func text(of frames: [ForeignFrame]) -> [[TextDatabase.TextBox]?] {
    var out = [[TextDatabase.TextBox]?](repeating: nil, count: frames.count)
    guard let low = frames.map(\.id).min(), let high = frames.map(\.id).max() else { return out }
    var index: [Int64: Int] = [:]
    for (i, f) in frames.enumerated() { index[f.id] = i }
    // Each frame's string (as UTF-16, what the pieces' places are counted in) and its size in pixels.
    var strings = [[UInt16]?](repeating: nil, count: frames.count)
    var sizes = [CGSize](repeating: .zero, count: frames.count)
    db.each("SELECT id, foreground, background, width, height FROM frame WHERE id BETWEEN ? AND ? AND foreground IS NOT NULL", [low, high]) { r in
      guard let i = index[r.int(0)] else { return }
      strings[i] = r.utf16(1) + r.utf16(2)
      sizes[i] = CGSize(width: r.double(3), height: r.double(4))
      out[i] = []
    }
    db.each("SELECT frame, x, y, width, height, text_offset, text_length FROM ocr WHERE frame BETWEEN ? AND ? ORDER BY frame, id", [low, high]) { r in
      guard let i = index[r.int(0)], let units = strings[i], sizes[i].width > 0, sizes[i].height > 0 else { return }
      let offset = Int(r.int(5)), length = Int(r.int(6))
      guard offset >= 0, length > 0, offset + length <= units.count else { return }
      let text = units.withUnsafeBufferPointer { String(decoding: UnsafeBufferPointer(rebasing: $0[offset..<(offset + length)]), as: UTF16.self) }
      let size = sizes[i]
      let rect = CGRect(x: r.double(1) / size.width, y: r.double(2) / size.height, width: r.double(3) / size.width, height: r.double(4) / size.height)
      out[i]?.append(TextDatabase.TextBox(text: text, rect: rect))
    }
    return out
  }
}

// MARK: Dayflow

/// Dayflow's library (`~/Library/Application Support/Dayflow`): `chunks.sqlite`, and `recordings/`,
/// HEVC files of a picture every ten seconds, one a second. Each `screenshots` row is a frame of one
/// (`file_path`, `frame_index`) and when it was taken. It keeps no text, and no app or window.
final class DayflowLibrary: ForeignLibrary {
  private let folder: URL
  private let db: ForeignDatabase
  /// Each video's path as the database names it, by the video's id (its first screenshot's).
  private var paths: [Int64: String] = [:]

  init(_ folder: URL) throws {
    self.folder = folder
    db = try ForeignDatabase(folder.appendingPathComponent("chunks.sqlite"))
    guard db.has("screenshots"), db.has("frame_index", in: "screenshots") else {
      throw LibraryImport.Failure(description: "chunks.sqlite isn't a Dayflow database with screenshots in videos")
    }
  }

  private static let live = "is_deleted = 0 AND frame_index IS NOT NULL"

  func found() -> LibraryImport.Found? {
    var spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)] = []
    db.each("SELECT file_path, min(captured_at), max(captured_at) FROM screenshots WHERE \(Self.live) GROUP BY file_path") { r in
      guard let path = r.string(0), let start = r.time(1), let end = r.time(2) else { return }
      let file = located(path, in: folder, under: "recordings")
      guard FileManager.default.fileExists(atPath: file.path) else { return }
      spans.append((start, end, bytes(file)))
    }
    return spans.isEmpty ? nil : LibraryImport.Found(folder: folder, spans: spans)
  }

  func videos() -> [ForeignVideo] {
    var out: [ForeignVideo] = []
    db.each("SELECT min(id), file_path, min(captured_at) AS t FROM screenshots WHERE \(Self.live) GROUP BY file_path ORDER BY t") { r in
      guard let path = r.string(1) else { return }
      paths[r.int(0)] = path
      out.append(ForeignVideo(id: r.int(0), file: located(path, in: folder, under: "recordings"), label: (path as NSString).lastPathComponent))
    }
    return out
  }

  func frames(of video: ForeignVideo) -> [ForeignFrame] {
    guard let path = paths[video.id] else { return [] }
    var out: [ForeignFrame] = []
    db.each("SELECT id, frame_index, captured_at FROM screenshots WHERE file_path = ? AND \(Self.live) ORDER BY frame_index", [path]) { r in
      guard let time = r.time(2) else { return }
      out.append(ForeignFrame(id: r.int(0), index: Int(r.int(1)), time: time))
    }
    return out
  }
}

// MARK: Screenpipe

/// Screenpipe's library (`~/.screenpipe`): its database (`db.sqlite`, or in newer versions
/// `storage/<id>/index.sqlite`), and `data/`, HEVC files of a screen's frames, one for every few
/// seconds. Each `frames` row is a frame of one (`video_chunk_id`, `offset_index`), its time (UTC),
/// app, window and URL. A screen at a time: the one with the most frames. Its text is kept in files
/// of its own in newer versions, and without where it was on screen in older ones, so Opticon reads
/// it again. Frames kept only as pictures (not in a video) are left out.
final class ScreenpipeLibrary: ForeignLibrary {
  private let folder: URL
  private let db: ForeignDatabase
  /// The screen whose frames are brought in.
  private let device: String?
  private let urls: Bool

  init(_ folder: URL) throws {
    self.folder = folder
    guard let file = Self.database(in: folder) else { throw LibraryImport.Failure(description: "no Screenpipe database in \(folder.path)") }
    db = try ForeignDatabase(file)
    guard db.has("frames"), db.has("video_chunks"), db.has("offset_index", in: "frames") else {
      throw LibraryImport.Failure(description: "\(file.lastPathComponent) isn't a Screenpipe database")
    }
    urls = db.has("browser_url", in: "frames")
    var device: String?
    if db.has("device_name", in: "frames") {
      device = ""
      db.each("SELECT device_name, count(*) AS n FROM frames WHERE video_chunk_id IS NOT NULL GROUP BY device_name ORDER BY n DESC LIMIT 1") { r in
        device = r.string(0) ?? ""
      }
    }
    self.device = device
  }

  /// Where its database is: the newest of the ones it has had.
  private static func database(in folder: URL) -> URL? {
    let fm = FileManager.default
    var candidates = [folder.appendingPathComponent("db.sqlite")]
    let storage = folder.appendingPathComponent("storage", isDirectory: true)
    for name in (try? fm.contentsOfDirectory(atPath: storage.path)) ?? [] {
      candidates.append(storage.appendingPathComponent(name).appendingPathComponent("index.sqlite"))
    }
    func changed(_ url: URL) -> Date {
      let log = URL(fileURLWithPath: url.path + "-wal")
      return [url, log].compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max() ?? .distantPast
    }
    return candidates.filter { fm.fileExists(atPath: $0.path) }.max { changed($0) < changed($1) }
  }

  /// Its frames, of the screen brought in.
  private var onDevice: String { device == nil ? "1" : "f.device_name = ?" }
  private var deviceArgs: [Any] { device.map { [$0] } ?? [] }

  func found() -> LibraryImport.Found? {
    var spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)] = []
    db.each("""
      SELECT v.file_path, min(f.timestamp), max(f.timestamp) FROM video_chunks v JOIN frames f ON f.video_chunk_id = v.id
      WHERE \(onDevice) GROUP BY v.id
      """, deviceArgs) { r in
      guard let path = r.string(0), let start = r.time(1), let end = r.time(2) else { return }
      let file = located(path, in: folder, under: "data")
      guard FileManager.default.fileExists(atPath: file.path) else { return }
      spans.append((start, end, bytes(file)))
    }
    return spans.isEmpty ? nil : LibraryImport.Found(folder: folder, spans: spans)
  }

  func videos() -> [ForeignVideo] {
    var out: [ForeignVideo] = []
    db.each("""
      SELECT v.id, v.file_path, min(f.timestamp) AS t FROM video_chunks v JOIN frames f ON f.video_chunk_id = v.id
      WHERE \(onDevice) GROUP BY v.id ORDER BY t
      """, deviceArgs) { r in
      guard let path = r.string(1) else { return }
      out.append(ForeignVideo(id: r.int(0), file: located(path, in: folder, under: "data"), label: (path as NSString).lastPathComponent))
    }
    return out
  }

  func frames(of video: ForeignVideo) -> [ForeignFrame] {
    var out: [ForeignFrame] = []
    db.each("""
      SELECT id, offset_index, timestamp, app_name, window_name, \(urls ? "browser_url" : "NULL")
      FROM frames WHERE video_chunk_id = ? ORDER BY offset_index
      """, [video.id]) { r in
      guard let time = r.time(2) else { return }
      out.append(ForeignFrame(id: r.int(0), index: Int(r.int(1)), time: time, app: r.string(3), window: r.string(4), url: r.string(5)))
    }
    return out
  }
}

/// Another Opticon library (a storage folder: `opticon.sqlite` and its day folders of videos), read only: its index
/// says which videos there are, each frame's time and what was in front, and has the text read on each frame (in
/// its packs, or its tables), which comes along so nothing is read again. Read as Opticon reads its own: its frames
/// in both its files (the index's and the open recordings').
final class OpticonLibrary: ForeignLibrary {
  private let folder: URL
  private let sql: AgentIndex
  /// The same index as Playback reads it, for the text on the frames.
  private let index: TextDatabase
  /// Each video's path in the library, by its id (the text of a frame is asked for by its recording's path).
  private var paths: [Int64: String] = [:]
  /// Each frame's video and whether it was read, by the frame's id.
  private var frameInfo: [Int64: (video: Int64, read: Bool)] = [:]

  init(_ folder: URL) throws {
    self.folder = folder
    guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("opticon.sqlite").path),
      let sql = AgentIndex(folder: folder), let index = TextDatabase.readOnly(folder: folder) else {
      throw LibraryImport.Failure(description: "\(folder.lastPathComponent) isn't an Opticon library")
    }
    self.sql = sql
    self.index = index
  }

  private func rows(_ statement: String, _ args: [Any] = []) -> [[Any]] {
    (try? sql.values(statement, arguments: args, maxRows: Int.max).rows) ?? []
  }

  private static func int(_ v: Any) -> Int64 { (v as? Int64) ?? Int64((v as? Double) ?? 0) }
  private static func double(_ v: Any) -> Double { (v as? Double) ?? Double((v as? Int64) ?? 0) }
  private static func string(_ v: Any) -> String? { v as? String }

  func found() -> LibraryImport.Found? {
    let spans = rows("SELECT s.path, min(f.time), max(f.time) FROM segments s JOIN frames f ON f.segment_id = s.id GROUP BY s.id")
      .compactMap { r -> (start: TimeInterval, end: TimeInterval, bytes: Int64)? in
        guard let path = Self.string(r[0]) else { return nil }
        return (Self.double(r[1]), Self.double(r[2]), Int64(LibraryImport.size(folder.appendingPathComponent(path))))
      }
    return spans.isEmpty ? nil : LibraryImport.Found(folder: folder, spans: spans)
  }

  func videos() -> [ForeignVideo] {
    rows("SELECT id, path FROM segments WHERE EXISTS (SELECT 1 FROM frames f WHERE f.segment_id = segments.id) ORDER BY start, id")
      .compactMap { r in
        guard let path = Self.string(r[1]) else { return nil }
        let id = Self.int(r[0])
        paths[id] = path
        return ForeignVideo(id: id, file: folder.appendingPathComponent(path), label: path)
      }
  }

  func frames(of video: ForeignVideo) -> [ForeignFrame] {
    rows("""
      SELECT f.id, f.frame_index, f.time, c.bundle_id, c.app, c.window, c.url, f.ocr_state
      FROM frames f LEFT JOIN contexts c ON c.id = f.context_id WHERE f.segment_id = ? ORDER BY f.frame_index
      """, [video.id]).map { r in
      let id = Self.int(r[0]), state = Self.int(r[7])
      frameInfo[id] = (video.id, state == 1 || state == 3)
      return ForeignFrame(id: id, index: Int(Self.int(r[1])), time: Self.double(r[2]), bundleID: Self.string(r[3]), app: Self.string(r[4]),
                          window: Self.string(r[5]), url: Self.string(r[6]))
    }
  }

  func text(of frames: [ForeignFrame]) -> [[TextDatabase.TextBox]?] {
    frames.map { f in
      guard let info = frameInfo[f.id], let path = paths[info.video] else { return nil }
      let boxes = index.boxes(segmentPath: path, frameIndex: f.index)
      // (A frame it never read has no text yet: Opticon reads it itself in time. One read with nothing on it: none.)
      return boxes.isEmpty && !info.read ? nil : boxes
    }
  }

  /// Its bookmarks, on the frames imported (where there's an imported frame at their moment): how many were added.
  func importBookmarks(into target: TextDatabase) -> Int {
    var added = 0
    var existing = Set(target.bookmarks().map { Int(($0.time * 100).rounded()) })
    for r in rows("SELECT time, x, y, w, h, kind FROM bookmarks ORDER BY time") {
      let t = Self.double(r[0])
      guard let frame = target.nearestFrame(to: t), abs(frame.time - t) < 0.05,
        existing.insert(Int((frame.time * 100).rounded())).inserted else { continue }
      let region = CGRect(x: Self.double(r[1]), y: Self.double(r[2]), width: Self.double(r[3]), height: Self.double(r[4]))
      let kind = TextDatabase.Bookmark.Kind(rawValue: Self.string(r[5]) ?? "") ?? .bookmark
      if target.addBookmark(segmentPath: frame.path, time: frame.time, region: region, kind: kind) != nil { added += 1 }
    }
    return added
  }
}
