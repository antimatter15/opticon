import AppKit
import Foundation
import SQLite3

/// Brings a Rewind library (`~/Library/Application Support/com.memoryvault.MemoryVault`) into
/// Opticon's storage folder, without reading a single frame again:
///
/// - **Video**: each of Rewind's chunks (an HEVC file of up to 150 frames at 30 a second) becomes a
///   recording here, `<yyyy-MM-dd>/<HH-mm-ss>.mp4` by its first frame's time. The file is a
///   copy-on-write clone with its header's timing changed so frame N is at N/15 s (`MP4Timing`):
///   no re-encoding, and no more disk space while both are on the same APFS volume.
/// - **Frames**: Rewind's `frame` rows give each video frame's capture time (UTC).
/// - **Text**: Rewind read each frame with the same on-device OCR and kept it as one string per frame
///   (`searchRanking_content`: the front window's text, then the rest), with a `node` per piece of
///   text: where it starts in that string, how long it is (in UTF-16 units) and its box on screen
///   (top-left origin, 0…1). Those are exactly `TextDatabase.TextBox`es, so they go through the same
///   line-span code a captured frame's text does.
/// - **Context**: Rewind's `segment` (a stretch in one app, window and URL) is each frame's context.
/// - **Stars** become bookmarks of the whole frame.
///
/// Rewind's database is encrypted (SQLCipher) with a passphrase that's the same for everyone; it's
/// decrypted into a temporary file in the storage folder (`SQLCipher`), from a snapshot, and never
/// written to. Frames Rewind hadn't read are left unread: Opticon reads them itself in time.
///
/// Only what Opticon has nothing of is brought in: a frame from a time there's a recording here
/// already (Opticon's own, made while Rewind was recording too, or one imported before) is left
/// out, and a video with some such frames is made again without them. So running it again
/// carries on where it stopped, and adds nothing twice.
final class RewindImporter {
  typealias Failure = LibraryImport.Failure
  typealias Progress = LibraryImport.Progress
  typealias Summary = LibraryImport.Summary
  typealias Stretches = LibraryImport.Stretches
  typealias Found = LibraryImport.Found
  static let joining = LibraryImport.joining

  /// What Rewind's app encrypts every database with (the key itself also depends on each file's
  /// salt); it's what the published export tools use.
  static let passphrase = "soiZ58XZJhdka55hLUp18yOtTUTDXz7Diu7Z4JzuwhRwGG13N6Z9RTVU1fGiKkuF"

  static var defaultRewindFolder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("com.memoryvault.MemoryVault", isDirectory: true)
  }

  struct Options {
    var rewind = RewindImporter.defaultRewindFolder
    var storage: URL
    /// An already decrypted copy of Rewind's database to read (else it's decrypted first, and the
    /// copy removed afterwards).
    var plainDatabase: URL?
    var passphrase = RewindImporter.passphrase
    /// At most this many videos (the oldest not yet imported): to try it out.
    var limit: Int?
    /// The index to write to, when it's open here already (the app's own, with recording going on:
    /// each video goes in as a piece of work of its own, among whatever else is written). Nil: the
    /// storage folder's is opened, nothing else is taken to be writing it, and everything goes in
    /// together (`TextDatabase.bulkLoading`).
    var database: TextDatabase?
  }

  private let options: Options
  private let fm = FileManager.default

  init(_ options: Options) {
    self.options = options
  }

  /// `stop`: asked before each video; once true, what's been imported is finished off properly and
  /// the rest is left for another run.
  func run(progress: (Progress) -> Void = { _ in }, stop: () -> Bool = { false }) throws -> Summary {
    let started = Date()
    let chunks = options.rewind.appendingPathComponent("chunks", isDirectory: true)
    let work = options.storage.appendingPathComponent(".rewind-import", isDirectory: true)
    var scratch: [URL] = []
    defer {
      for url in scratch { try? fm.removeItem(at: url) }
      if (try? fm.contentsOfDirectory(atPath: work.path))?.isEmpty == true { try? fm.removeItem(at: work) }
    }
    var reading = Progress()
    reading.reading = 0
    progress(reading)
    let plain = try withoutActuallyEscaping(progress) { progress in
      try options.plainDatabase ?? readableDatabase(in: work, scratch: &scratch) { fraction in
        var reading = Progress()
        reading.reading = fraction
        progress(reading)
      }
    }
    let source = try RewindDatabase(plain, chunks: chunks)
    var summary = try LibraryImport.run(source, storage: options.storage, database: options.database, limit: options.limit, mark: "rewind",
                                        progress: progress, stop: stop)
    summary.seconds = Date().timeIntervalSince(started)
    return summary
  }

  // MARK: Videos again

  struct Restored {
    /// Videos made again.
    var made = 0
    /// Already there.
    var present = 0
    /// Rewind's videos the index has no recording of (they weren't imported).
    var notInIndex = 0
    /// Recordings whose chunk Rewind no longer has.
    var missingChunks = 0
    var failed: [(path: String, reason: String)] = []
    /// Videos with fewer frames than the index has for their recording.
    var short = 0
    var seconds: TimeInterval = 0
  }

  /// Makes again the video files of imported recordings whose files are gone, under `folder`
  /// (`<yyyy-MM-dd>/<HH-mm-ss>.mp4`, as the import made them: a clone of Rewind's chunk with its
  /// timing set). Which recordings there are, and where, is read from an index (`index`: its file,
  /// opened read-only and never written: a copy will do); Rewind's own files are only read, and
  /// nothing but `folder` is written to.
  func restoreVideos(index: URL, into folder: URL, progress: (Int, Int) -> Void = { _, _ in }) throws -> Restored {
    let started = Date()
    let chunks = options.rewind.appendingPathComponent("chunks", isDirectory: true)
    let work = folder.appendingPathComponent(".rewind-import", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    var scratch: [URL] = []
    defer {
      for url in scratch { try? fm.removeItem(at: url) }
      if (try? fm.contentsOfDirectory(atPath: work.path))?.isEmpty == true { try? fm.removeItem(at: work) }
    }
    // The recordings the index has: where each is, when it starts, how many frames.
    var known: [String: (start: TimeInterval, frames: Int)] = [:]
    var db: OpaquePointer?
    guard sqlite3_open_v2("file:\(index.path)?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
      sqlite3_close_v2(db)
      throw Failure(description: "can't open the index at \(index.path)")
    }
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT s.path, s.start, (SELECT count(*) FROM frames f WHERE f.segment_id = s.id) FROM segments s", -1, &s, nil) == SQLITE_OK else {
      sqlite3_close_v2(db)
      throw Failure(description: "can't read the recordings of the index at \(index.path)")
    }
    while sqlite3_step(s) == SQLITE_ROW {
      guard let path = sqlite3_column_text(s, 0) else { continue }
      known[String(cString: path)] = (sqlite3_column_double(s, 1), Int(sqlite3_column_int64(s, 2)))
    }
    sqlite3_finalize(s)
    sqlite3_close_v2(db)

    let plain = try options.plainDatabase ?? readableDatabase(in: work, scratch: &scratch)
    let source = try RewindDatabase(plain, chunks: chunks)
    let videos = source.videos()
    let dayFormatter = SegmentFormat.dayFormatter, timeFormatter = SegmentFormat.timeFormatter
    var out = Restored()
    for (count, video) in videos.enumerated() {
      autoreleasepool {
        guard let first = source.frames(of: video).first else { return }
        let start = Date(timeIntervalSince1970: first.time)
        // The name the import gave it: its first frame's time, or the next free one if another began in the same second.
        var relative: String?
        var n = 0
        while true {
          let name = "\(dayFormatter.string(from: start))/\(timeFormatter.string(from: start))\(n == 0 ? "" : "-\(n)").\(SegmentFormat.videoExtension)"
          guard let recording = known[name] else { break }
          if abs(recording.start - first.time) < 0.0015 {
            relative = name
            break
          }
          n += 1
        }
        guard let relative, let recording = known[relative] else {
          out.notInIndex += 1
          return
        }
        let destination = folder.appendingPathComponent(relative)
        if fm.fileExists(atPath: destination.path) {
          out.present += 1
          return
        }
        let file = video.file
        guard fm.fileExists(atPath: file.path) else {
          out.missingChunks += 1
          return
        }
        do {
          try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
          try LibraryImport.clone(file, to: destination)
          let frames = try MP4Timing.setFrameRate(of: destination, to: Int(SegmentFormat.playbackFPS))
          if frames < recording.frames { out.short += 1 }
          out.made += 1
        } catch {
          try? fm.removeItem(at: destination)
          out.failed.append((relative, "\(error)"))
        }
      }
      if count % 500 == 0 { progress(count, videos.count) }
    }
    out.seconds = Date().timeIntervalSince(started)
    return out
  }

  // MARK: Rewind's database

  /// A plain SQLite copy of Rewind's database in `work`, made from a snapshot of it (so Rewind, if
  /// it's running, can't change it halfway, and its own files are only read).
  private func readableDatabase(in work: URL, scratch: inout [URL], progress: ((Double) -> Void)? = nil) throws -> URL {
    let encrypted = options.rewind.appendingPathComponent("db-enc.sqlite3")
    let legacy = options.rewind.appendingPathComponent("db.sqlite3")  // before Rewind encrypted it
    let original = fm.fileExists(atPath: encrypted.path) ? encrypted : legacy
    guard fm.fileExists(atPath: original.path) else {
      throw Failure(description: "no Rewind database in \(options.rewind.path)")
    }
    try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let snapshot = work.appendingPathComponent("snapshot.sqlite3")
    let snapshotLog = URL(fileURLWithPath: snapshot.path + "-wal")
    let plain = work.appendingPathComponent("rewind.sqlite3")
    for url in [snapshot, snapshotLog, plain, URL(fileURLWithPath: snapshot.path + "-shm")] {
      try? fm.removeItem(at: url)
      scratch.append(url)
    }
    try LibraryImport.clone(original, to: snapshot)
    let log = URL(fileURLWithPath: original.path + "-wal")
    if fm.fileExists(atPath: log.path) { try LibraryImport.clone(log, to: snapshotLog) }
    // (A database from before encryption is read as it is: SQLite takes in the snapshot's own log.)
    guard SQLCipher.isEncrypted(snapshot) else { return snapshot }
    // The readable copy is as large as the database, for as long as the import takes.
    let needed = Int64(LibraryImport.size(snapshot)) + (1 << 30)
    if let free = try? work.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < needed {
      let gigabytes = { (bytes: Int64) in String(format: "%.0f GB", Double(bytes) / 1e9) }
      throw Failure(description: "not enough free space to read Rewind's database: it takes about \(gigabytes(needed)) while the import runs, and \(gigabytes(free)) are free")
    }
    let result = try SQLCipher.decrypt(database: snapshot, wal: snapshotLog, passphrase: options.passphrase, to: plain, progress: progress)
    if result.damaged > 0 { NSLog("Opticon: \(result.damaged) damaged pages in Rewind's database") }
    return plain
  }

  /// What an import that was cut short left in a storage folder: the readable copy of Rewind's
  /// database (as large as the database). For when no import is running.
  static func removeLeftovers(in storage: URL) {
    try? FileManager.default.removeItem(at: storage.appendingPathComponent(".rewind-import", isDirectory: true))
  }

  /// The Rewind library in `folder`, if there is one: a database and videos (`chunks/<yyyyMM>/<dd>/<name>`).
  static func find(in folder: URL = defaultRewindFolder) -> Found? {
    let fm = FileManager.default
    guard fm.fileExists(atPath: folder.appendingPathComponent("db-enc.sqlite3").path) || fm.fileExists(atPath: folder.appendingPathComponent("db.sqlite3").path) else { return nil }
    let chunks = folder.appendingPathComponent("chunks", isDirectory: true)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC") ?? .current
    var found = Found(folder: folder)
    // (A video is begun some while after its first frame was captured: Rewind writes it out once it
    // has its frames. On a library of 17,076 videos all imported, ten minutes takes 2 for new, the
    // two that can't be imported.)
    found.lead = 600
    var spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)] = []
    var doubtful = 0
    var first: Date?, last: Date?
    for month in (try? fm.contentsOfDirectory(atPath: chunks.path)) ?? [] {
      guard month.count == 6, let year = Int(month.prefix(4)), let m = Int(month.suffix(2)) else { continue }
      for day in (try? fm.contentsOfDirectory(atPath: chunks.appendingPathComponent(month).path)) ?? [] {
        guard let d = Int(day), let date = utc.date(from: DateComponents(year: year, month: m, day: d)) else { continue }
        let folder = chunks.appendingPathComponent(month).appendingPathComponent(day)
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .isRegularFileKey])) ?? []
        var any = false
        for file in files {
          guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .isRegularFileKey]),
            values.isRegularFile == true, !file.lastPathComponent.hasPrefix(".") else { continue }
          any = true
          found.videos += 1
          let size = Int64(values.fileSize ?? 0)
          found.bytes += size
          // (A video is made over a few minutes of the day its folder is named for, give or take the time zone.)
          if let made = values.creationDate, let changed = values.contentModificationDate, changed >= made,
             made.timeIntervalSince(date) > -86_400, changed.timeIntervalSince(date) < 2 * 86_400, changed.timeIntervalSince(made) < 3600 {
            spans.append((made.timeIntervalSince1970, changed.timeIntervalSince1970, size))
          } else {
            doubtful += 1
          }
        }
        if any {
          first = min(first ?? date, date)
          last = max(last ?? date, date)
        }
      }
    }
    guard found.videos > 0 else { return nil }
    if doubtful * 50 <= found.videos, let oldest = spans.map(\.start).min(), let newest = spans.map(\.end).max() {
      found.spans = spans
      found.oldest = Date(timeIntervalSince1970: oldest)
      found.newest = Date(timeIntervalSince1970: newest)
    } else {
      found.oldest = first
      found.newest = last
    }
    return found
  }
}

/// Rewind's database, read only.
private final class RewindDatabase: ForeignLibrary {
  /// Where its videos are.
  private let chunks: URL
  private var db: OpaquePointer?
  private var statements: [String: OpaquePointer] = [:]
  /// Where each frame's text is: Rewind's newer search table, or the one before it.
  private let textQuery: String

  init(_ url: URL, chunks: URL) throws {
    self.chunks = chunks
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      sqlite3_close_v2(db)
      throw RewindImporter.Failure(description: "can't open Rewind's database (\(url.lastPathComponent))")
    }
    sqlite3_exec(db, "PRAGMA cache_size = -131072", nil, nil, nil)
    func has(_ table: String, _ db: OpaquePointer?) -> Bool {
      var s: OpaquePointer?
      defer { sqlite3_finalize(s) }
      guard sqlite3_prepare_v2(db, "SELECT 1 FROM \(table) LIMIT 1", -1, &s, nil) == SQLITE_OK else { return false }
      return sqlite3_step(s) == SQLITE_ROW
    }
    guard has("frame", db), has("video", db), has("node", db) else {
      sqlite3_close_v2(db)
      throw RewindImporter.Failure(description: "\(url.lastPathComponent) isn't a Rewind database (or couldn't be decrypted)")
    }
    let content = has("searchRanking_content", db)
      ? "SELECT d.frameId, c.c0, c.c1 FROM doc_segment d JOIN searchRanking_content c ON c.id = d.docid"
      : "SELECT d.frameId, c.c0text, c.c1otherText FROM doc_segment d JOIN search_content c ON c.docid = d.docid"
    textQuery = content + " WHERE d.frameId BETWEEN ? AND ?"
  }

  deinit {
    for (_, s) in statements { sqlite3_finalize(s) }
    sqlite3_close_v2(db)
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

  private static func string(_ s: OpaquePointer, _ i: Int32) -> String? {
    guard let text = sqlite3_column_text(s, i) else { return nil }
    let value = String(cString: text)
    return value.isEmpty ? nil : value
  }

  /// Every video, oldest first.
  func videos() -> [ForeignVideo] {
    guard let s = prepared("SELECT id, path FROM video ORDER BY id") else { return [] }
    var out: [ForeignVideo] = []
    while sqlite3_step(s) == SQLITE_ROW {
      let path = Self.string(s, 1) ?? ""
      out.append(ForeignVideo(id: sqlite3_column_int64(s, 0), file: chunks.appendingPathComponent(path), label: path))
    }
    sqlite3_reset(s)
    return out
  }

  /// A video's frames in the order they're in it, each with the app, window and URL of its stretch.
  func frames(of video: ForeignVideo) -> [ForeignFrame] {
    guard let s = prepared("""
      SELECT f.id, f.createdAt, f.isStarred, s.bundleID, s.windowName, s.browserUrl
      FROM frame f LEFT JOIN segment s ON s.id = f.segmentId WHERE f.videoId = ? ORDER BY f.videoFrameIndex
      """) else { return [] }
    sqlite3_bind_int64(s, 1, video.id)
    var out: [ForeignFrame] = []
    while sqlite3_step(s) == SQLITE_ROW {
      guard let stamp = sqlite3_column_text(s, 1), let time = LibraryImport.time(stamp) else { continue }
      // (Frame N of the video is the Nth listed: its index is where it is in the list.)
      out.append(ForeignFrame(id: sqlite3_column_int64(s, 0), index: out.count, time: time, starred: sqlite3_column_int64(s, 2) != 0,
                              bundleID: Self.string(s, 3), window: Self.string(s, 4), url: Self.string(s, 5)))
    }
    sqlite3_reset(s)
    return out
  }

  /// The text on each of `frames`, as boxes; nil for a frame Rewind kept no text for.
  func text(of frames: [ForeignFrame]) -> [[TextDatabase.TextBox]?] {
    var out = [[TextDatabase.TextBox]?](repeating: nil, count: frames.count)
    guard let low = frames.map(\.id).min(), let high = frames.map(\.id).max() else { return out }
    // (A video's frames are nearly always a run of ids; another video's in between are passed over.)
    var index: [Int64: Int] = [:]
    for (i, f) in frames.enumerated() { index[f.id] = i }

    // Each frame's string: the front window's text, then the rest, as UTF-16 (what the nodes count in).
    var strings = [[UInt16]?](repeating: nil, count: frames.count)
    if let s = prepared(textQuery) {
      sqlite3_bind_int64(s, 1, low)
      sqlite3_bind_int64(s, 2, high)
      while sqlite3_step(s) == SQLITE_ROW {
        guard let i = index[sqlite3_column_int64(s, 0)] else { continue }
        var units: [UInt16] = []
        for column in [Int32(1), 2] {
          guard let p = sqlite3_column_text16(s, column) else { continue }
          let count = Int(sqlite3_column_bytes16(s, column)) / 2
          units.append(contentsOf: UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt16.self), count: count))
        }
        strings[i] = units
        out[i] = []
      }
      sqlite3_reset(s)
    }
    guard let s = prepared("""
      SELECT frameId, textOffset, textLength, leftX, topY, width, height FROM node
      WHERE frameId BETWEEN ? AND ? ORDER BY frameId, id
      """) else { return out }
    sqlite3_bind_int64(s, 1, low)
    sqlite3_bind_int64(s, 2, high)
    while sqlite3_step(s) == SQLITE_ROW {
      guard let i = index[sqlite3_column_int64(s, 0)], let units = strings[i] else { continue }
      let offset = Int(sqlite3_column_int64(s, 1)), length = Int(sqlite3_column_int64(s, 2))
      guard offset >= 0, length > 0, offset + length <= units.count else { continue }
      let text = units.withUnsafeBufferPointer { String(decoding: UnsafeBufferPointer(rebasing: $0[offset..<(offset + length)]), as: UTF16.self) }
      let rect = CGRect(x: sqlite3_column_double(s, 3), y: sqlite3_column_double(s, 4),
                        width: sqlite3_column_double(s, 5), height: sqlite3_column_double(s, 6))
      out[i]?.append(TextDatabase.TextBox(text: text, rect: rect))
    }
    sqlite3_reset(s)
    return out
  }
}

// MARK: `Opticon --import-rewind`

/// The importer as a command: `Opticon --import-rewind [--from <Rewind's folder>] [--to <storage
/// folder>] [--database <decrypted copy>] [--limit <videos>] [--keep-forever]`. No UI, no recording.
enum RewindImportCommand {
  static func run() -> Never {
    let args = CommandLine.arguments
    func value(_ flag: String) -> String? {
      args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }
    func say(_ text: String) { FileHandle.standardError.write((text + "\n").data(using: .utf8)!) }
    // The app's own settings: the standard ones when this is the app's binary (a suite can't be named
    // after the bundle it's in), else its domain by name.
    let defaults: UserDefaults? = Bundle.main.bundleIdentifier == "com.eponymous.opticon" ? .standard : UserDefaults(suiteName: "com.eponymous.opticon")
    // The library the app itself uses (its setting, else ~/Movies/Opticon), unless told another.
    let appStorage = MCPServer.storageFolder()
    let storage = value("--to").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? appStorage
    var options = RewindImporter.Options(storage: storage)
    if let from = value("--from") { options.rewind = URL(fileURLWithPath: from, isDirectory: true) }
    if let plain = value("--database") { options.plainDatabase = URL(fileURLWithPath: plain) }
    if let limit = value("--limit").flatMap(Int.init) { options.limit = limit }

    // Two writers on one index would trip over each other's notes of what's in it.
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.eponymous.opticon")
      .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    if !others.isEmpty, !args.contains("--while-running") {
      say("Opticon is running: quit it first (it writes the same index), then run this again.")
      exit(2)
    }
    // Opticon deletes recordings older than "Keep recordings for" (30 days unless changed) when it
    // starts, and Rewind's are older than that: importing them only to lose them helps no one.
    // (Only for the library the app itself uses: another folder is nobody's to tidy.)
    let retention = defaults?.object(forKey: "retentionDays") as? Int ?? 30
    if retention > 0, storage.standardizedFileURL == appStorage.standardizedFileURL {
      guard args.contains("--keep-forever") else {
        say("""
          Opticon is set to keep recordings for \(retention) days, and would delete what's imported here the next \
          time it starts. Run this again with --keep-forever to set "Keep recordings for" to Forever \
          (Settings › Storage), or import somewhere else with --to <folder>.
          """)
        exit(2)
      }
      defaults?.set(0, forKey: "retentionDays")
      say("Keep recordings for: Forever (was \(retention) days).")
    }

    // Ctrl-C (or `kill`) stops after the video in hand, so the index is left whole and the decrypted
    // copy of Rewind's database is removed; running it again carries on.
    let stopping = StopFlag()
    let signals = [SIGINT, SIGTERM].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        if !stopping.isSet { say("Stopping: finishing off what's been imported…") }
        stopping.set()
      }
      source.resume()
      return source
    }
    defer { signals.forEach { $0.cancel() } }

    say("Importing \(options.rewind.path)\n       into \(storage.path)")
    do {
      var last = Date.distantPast
      var lastFrames = 0
      let s = try RewindImporter(options).run(progress: { p in
        let now = Date()
        guard now.timeIntervalSince(last) >= 5 || p.videos == p.totalVideos else { return }
        // (The rate over the last few seconds, not since the start: whether it's keeping up shows.)
        let rate = last == .distantPast ? 0 : Double(p.frames - lastFrames) / now.timeIntervalSince(last)
        last = now
        lastFrames = p.frames
        say(String(format: "%6d / %d videos · %@ · %d frames · %.1fM pieces of text · %.0f frames/s",
                   p.videos, p.totalVideos, p.day, p.frames, Double(p.boxes) / 1e6, rate))
      }, stop: { stopping.isSet })
      let f = DateFormatter()
      f.dateFormat = "yyyy-MM-dd"
      let span = [s.oldest, s.newest].compactMap { $0 }.map { f.string(from: Date(timeIntervalSince1970: $0)) }.joined(separator: " to ")
      print("""
        Imported \(s.videos) videos, \(s.frames) frames\(span.isEmpty ? "" : " (\(span))"), \(s.boxes) pieces of text, \
        \(s.bookmarks) bookmarks, in \(Int(s.seconds)) s.
        Left for Opticon to read: \(s.unreadFrames) frames Rewind had no text for.
        Already here: \(s.alreadyImported). From times there were recordings of already: \(s.overlapping) left out, \
        \(s.trimmed) brought in in part (without \(s.framesOverlapping) frames). Video file missing: \(s.missingFiles). \
        Failed: \(s.failed.count). Frames listed beyond the end of their video: \(s.framesBeyondVideo).
        """)
      for failure in s.failed.prefix(20) { print("  \(failure.path): \(failure.reason)") }
      if s.stopped { print("Stopped before the end: run it again to import the rest.") }
      exit(s.failed.isEmpty && !s.stopped ? 0 : 1)
    } catch {
      say("Import failed: \(error)")
      exit(1)
    }
  }
}

/// Set from elsewhere (a signal handler's queue, the app's Stop button), read by the import.
final class StopFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  func set() { lock.withLock { value = true } }
  var isSet: Bool { lock.withLock { value } }
}
