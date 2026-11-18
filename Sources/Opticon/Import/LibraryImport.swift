import AVFoundation
import AppKit
import Foundation
import SQLite3

/// A video in another app's library.
struct ForeignVideo {
  var id: Int64
  var file: URL
  /// How it's named when it can't be imported (its path in the library).
  var label: String
}

/// A frame of a `ForeignVideo`: when it was captured, which of the video's frames it is, and what
/// was in front.
struct ForeignFrame {
  var id: Int64
  /// Which frame of the video file it is (0 is the first).
  var index: Int
  var time: TimeInterval
  var starred = false
  var bundleID: String?
  /// The app's name, when the library keeps it (else it's found from `bundleID`).
  var app: String?
  var window: String?
  var url: String?
}

/// Another app's recordings, read only: its videos, oldest first, each video's frames, and the text
/// on them where it kept it.
protocol ForeignLibrary: AnyObject {
  func videos() -> [ForeignVideo]
  /// A video's frames in the order they're in it.
  func frames(of video: ForeignVideo) -> [ForeignFrame]
  /// The text on each of `frames`, as boxes; nil for a frame it kept no text for (Opticon reads it itself in time).
  func text(of frames: [ForeignFrame]) -> [[TextDatabase.TextBox]?]
}

extension ForeignLibrary {
  func text(of frames: [ForeignFrame]) -> [[TextDatabase.TextBox]?] { Array(repeating: nil, count: frames.count) }
}

/// Brings another app's library into Opticon's storage folder, without reading a frame again: each
/// of its videos becomes a recording here (`<yyyy-MM-dd>/<HH-mm-ss>.mp4` by its first frame's time),
/// a copy-on-write clone with its header's timing changed so frame N is at N/15 s (`MP4Timing`), and
/// its frames, text and context go into the index as a captured frame's would.
///
/// Only what Opticon has nothing of is brought in: a frame from a time there's a recording here
/// already (Opticon's own, or one imported before) is left out, and a video with some such frames,
/// or with frames the library doesn't list, is made again without them. So running it again
/// carries on where it stopped, and adds nothing twice.
enum LibraryImport {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  /// Recordings no more than this many seconds apart are one stretch of time Opticon has
  /// recordings of (one recording ends and the next begins a moment later; a frame from between
  /// them isn't something Opticon missed).
  static let joining: TimeInterval = 60

  struct Progress {
    /// How far reading the library's database has got (0…1), before any video; nil once it's read.
    var reading: Double?
    /// Videos passed over: here already, or all from times Opticon has recordings of.
    var skipped = 0
    var videos = 0
    var totalVideos = 0
    var frames = 0
    var boxes = 0
    /// The day being imported ("2024-03-05").
    var day = ""
  }

  struct Summary {
    var videos = 0
    var frames = 0
    /// Pieces of text placed on frames.
    var boxes = 0
    /// Frames the library had no text for: left for Opticon to read.
    var unreadFrames = 0
    var bookmarks = 0
    /// Videos that were here already (an earlier run).
    var alreadyImported = 0
    /// Videos all of whose frames are from times Opticon has recordings of: left out.
    var overlapping = 0
    /// Videos some of whose frames are: brought in without those (`framesOverlapping` of them).
    var trimmed = 0
    var framesOverlapping = 0
    /// Videos in the library's database whose file is gone.
    var missingFiles = 0
    /// Videos that couldn't be brought in, and why.
    var failed: [(path: String, reason: String)] = []
    /// Frames the library lists that their video doesn't have (left out).
    var framesBeyondVideo = 0
    /// Stopped before the end (asked to): another run carries on from here.
    var stopped = false
    var seconds: TimeInterval = 0
    var oldest: TimeInterval?
    var newest: TimeInterval?
  }

  /// Imports `library`'s videos into `storage`. `database`: the index to write to when it's open
  /// already (each video goes in as a piece of work of its own); nil: the storage folder's is
  /// opened, and everything goes in together. `mark`: the extension that marks a video being made
  /// again, so that what an interruption leaves is known for what it is. `stop`: asked before each
  /// video; once true, what's been imported is finished off and the rest left for another run.
  static func run(_ library: ForeignLibrary, storage: URL, database: TextDatabase?, limit: Int? = nil, mark: String,
                  progress: (Progress) -> Void = { _ in }, stop: () -> Bool = { false }) throws -> Summary {
    let started = Date()
    let fm = FileManager.default
    guard let db = database ?? TextDatabase(folder: storage) else {
      throw Failure(description: "can't open Opticon's index in \(storage.path)")
    }
    let alone = database == nil
    if alone { db.bulkLoading(true) }
    defer { if alone { db.bulkLoading(false) } }
    // When there are recordings here already, as it is before anything is brought in.
    let recorded = Stretches(db.recordedStretches(joining: joining))

    var state = Progress()
    var summary = Summary()
    var committed = 0
    let videos = library.videos()
    state.totalVideos = videos.count
    var names = AppNames()
    let dayFormatter = SegmentFormat.dayFormatter, timeFormatter = SegmentFormat.timeFormatter
    func name(_ start: Date, _ n: Int) -> String {
      "\(dayFormatter.string(from: start))/\(timeFormatter.string(from: start))\(n == 0 ? "" : "-\(n)").\(SegmentFormat.videoExtension)"
    }

    for video in videos {
      if let limit, summary.videos >= limit { break }
      if stop() {
        summary.stopped = true
        break
      }
      state.videos += 1
      try autoreleasepool {
        // In the order they're in the video, each frame of it once.
        var frames: [ForeignFrame] = []
        for f in library.frames(of: video).sorted(by: { $0.index < $1.index }) where f.index >= 0 && f.index != frames.last?.index {
          frames.append(f)
        }
        guard let whole = frames.first else { return }
        // Capture times go up through the video (the index counts on it); a clock set back mid-video
        // would break that, so such a frame comes a moment after the one before.
        for i in frames.indices.dropFirst() where frames[i].time <= frames[i - 1].time {
          frames[i].time = frames[i - 1].time + 0.001
        }
        state.day = dayFormatter.string(from: Date(timeIntervalSince1970: whole.time))
        // The frames from times there's no recording of here: those are what's brought in.
        var kept = frames.filter { !recorded.contains($0.time) }
        guard let first = kept.first else {
          // (All of it is here: as this very video, from an earlier run, or as recordings of the same time.)
          var n = 0
          var same = false
          while let known = db.segmentStart(path: name(Date(timeIntervalSince1970: whole.time), n)), !same {
            same = abs(known - whole.time) < 0.0015
            n += 1
          }
          if same { summary.alreadyImported += 1 } else { summary.overlapping += 1 }
          state.skipped += 1
          return
        }
        let file = video.file
        guard fm.fileExists(atPath: file.path) else {
          summary.missingFiles += 1
          return
        }

        // Where it goes: named for the time of its first frame brought in, like a recording made
        // here. A name that's taken is either this video (an earlier run: done) or another that
        // began in the same second.
        let start = Date(timeIntervalSince1970: first.time)
        var relative = ""
        var n = 0
        while true {
          relative = name(start, n)
          if let known = db.segmentStart(path: relative) {
            if abs(known - first.time) < 0.0015 {
              summary.alreadyImported += 1
              state.skipped += 1
              return
            }
          } else {
            let existing = storage.appendingPathComponent(relative)
            // A file the index doesn't know: what an interrupted run left (made again), or
            // something else's (left alone). One an interrupted run left is the video's size, or
            // has the mark beside it (a video being made again without some of its frames).
            guard fm.fileExists(atPath: existing.path) else { break }
            let marker = existing.appendingPathExtension(mark)
            if size(existing) == size(file) || fm.fileExists(atPath: marker.path) {
              try? fm.removeItem(at: existing)
              try? fm.removeItem(at: marker)
              break
            }
          }
          n += 1
        }
        let destination = storage.appendingPathComponent(relative)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

        let frameCount: Int
        do {
          try clone(file, to: destination)
          do {
            frameCount = try MP4Timing.setFrameRate(of: destination, to: Int(SegmentFormat.playbackFPS))
          } catch {
            // (Screenpipe's are fragmented, written a piece at a time: its frames are put in a plain
            // file as they are, not encoded again, and that one's timing set.)
            try? fm.removeItem(at: destination)
            try remux(file, to: destination)
            frameCount = try MP4Timing.setFrameRate(of: destination, to: Int(SegmentFormat.playbackFPS))
          }
        } catch {
          try? fm.removeItem(at: destination)
          summary.failed.append((video.label, "\(error)"))
          return
        }
        // The frames listed that the video has.
        let listed = frames.prefix { $0.index < frameCount }.count
        if frames.count > listed {
          summary.framesBeyondVideo += frames.count - listed
          kept.removeAll { $0.index >= frameCount }
        }
        guard !kept.isEmpty else {
          try? fm.removeItem(at: destination)
          summary.failed.append((video.label, "no frames"))
          return
        }
        // As it is, the video's frame N is the Nth brought in only if those are its first frames, all listed.
        if kept.count < listed || kept.last?.index != kept.count - 1 {
          // Some of its frames are from times there are recordings of, or aren't listed: the video
          // is made again with only the others (the one thing here that's encoded anew), marked
          // while that's being done.
          let marker = destination.appendingPathExtension(mark), made = destination.deletingPathExtension().appendingPathExtension("\(mark).mp4")
          fm.createFile(atPath: marker.path, contents: nil)
          defer {
            try? fm.removeItem(at: made)
            try? fm.removeItem(at: marker)
          }
          do {
            try RecordingEditor.reencode(source: destination, keep: Set(kept.map(\.index)), to: made)
            _ = try fm.replaceItemAt(destination, withItemAt: made)
          } catch {
            try? fm.removeItem(at: destination)
            summary.failed.append((video.label, "\(error)"))
            return
          }
          if kept.count < listed {
            summary.trimmed += 1
            summary.framesOverlapping += listed - kept.count
          }
        }
        frames = kept

        let text = library.text(of: frames)
        var imported: [TextDatabase.ImportedFrame] = []
        imported.reserveCapacity(frames.count)
        for (i, f) in frames.enumerated() {
          var context: AppContext?
          if f.bundleID != nil || f.app != nil || f.window != nil || f.url != nil {
            context = AppContext(app: f.app ?? f.bundleID.map { names.name(for: $0) }, bundleID: f.bundleID, window: f.window, url: f.url)
          }
          let boxes = i < text.count ? text[i] : nil
          imported.append(TextDatabase.ImportedFrame(time: f.time, context: context, boxes: boxes))
          if let boxes { summary.boxes += boxes.count } else { summary.unreadFrames += 1 }
        }
        guard db.importSegment(path: relative, frames: imported) else {
          try? fm.removeItem(at: destination)
          summary.failed.append((video.label, "couldn't be written to the index"))
          return
        }
        for f in frames where f.starred {
          if db.addBookmark(segmentPath: relative, time: f.time, region: CGRect(x: 0, y: 0, width: 1, height: 1), kind: .bookmark) != nil {
            summary.bookmarks += 1
          }
        }
        summary.videos += 1
        summary.frames += frames.count
        summary.oldest = min(summary.oldest ?? first.time, first.time)
        summary.newest = max(summary.newest ?? 0, frames[frames.count - 1].time)
      }
      state.frames = summary.frames
      state.boxes = summary.boxes
      progress(state)
      // (What's been added becomes permanent every so often: a run that's cut short loses only the rest.)
      if alone, summary.videos > committed, summary.videos % 250 == 0 {
        db.bulkCommit()
        committed = summary.videos
      }
    }
    summary.seconds = Date().timeIntervalSince(started)
    return summary
  }

  /// Stretches of time, in order and apart, and whether a moment is in one.
  struct Stretches {
    let ranges: [ClosedRange<TimeInterval>]

    init(_ ranges: [ClosedRange<TimeInterval>]) { self.ranges = ranges }

    func contains(_ time: TimeInterval) -> Bool {
      // The last stretch that begins by then.
      var low = 0, high = ranges.count
      while low < high {
        let mid = (low + high) / 2
        if ranges[mid].lowerBound <= time { low = mid + 1 } else { high = mid }
      }
      return low > 0 && ranges[low - 1].upperBound >= time
    }

    /// Whether any of them has a moment between two times.
    func touches(from: TimeInterval, to: TimeInterval) -> Bool {
      // The last stretch that begins by `to`: it's the one that could reach back to `from`.
      var low = 0, high = ranges.count
      while low < high {
        let mid = (low + high) / 2
        if ranges[mid].lowerBound <= to { low = mid + 1 } else { high = mid }
      }
      return low > 0 && ranges[low - 1].upperBound >= from
    }
  }

  /// A library found on this Mac: how many videos, their size, and when they're from.
  struct Found {
    var folder: URL
    var videos = 0
    /// What the videos take on disk.
    var bytes: Int64 = 0
    var oldest: Date?
    var newest: Date?
    /// When each video's frames are from (or, for Rewind, when its file was being made), and its
    /// size: for a guess at how much of it Opticon has nothing of. Nil if not known.
    var spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)]?
    /// How long before its span a video can have frames from (Rewind's are begun some while after
    /// their first frame was captured; others' spans are their frames' times).
    var lead: TimeInterval = 0

    /// A guess at the videos from times there are no recordings of: how many, and their size.
    func notRecorded(_ recorded: Stretches) -> (videos: Int, bytes: Int64)? {
      guard let spans else { return nil }
      var videos = 0
      var bytes: Int64 = 0
      for span in spans where !recorded.touches(from: span.start - lead, to: span.end) {
        videos += 1
        bytes += span.bytes
      }
      return (videos, bytes)
    }

    /// From each video's span, when it was already read from the database.
    init(folder: URL, spans: [(start: TimeInterval, end: TimeInterval, bytes: Int64)]) {
      self.folder = folder
      videos = spans.count
      bytes = spans.reduce(0) { $0 + $1.bytes }
      self.spans = spans
      oldest = spans.map(\.start).min().map { Date(timeIntervalSince1970: $0) }
      newest = spans.map(\.end).max().map { Date(timeIntervalSince1970: $0) }
    }

    init(folder: URL) { self.folder = folder }
  }

  /// A copy that shares the original's data on disk where the volume can (APFS), else an ordinary one.
  static func clone(_ source: URL, to destination: URL) throws {
    if clonefile(source.path, destination.path, 0) == 0 { return }
    try FileManager.default.copyItem(at: source, to: destination)
  }

  /// The video track of `source` in a plain MP4 at `destination`: the same frames, not encoded
  /// again, at the same times.
  static func remux(_ source: URL, to destination: URL) throws {
    let asset = AVURLAsset(url: source)
    guard let track = asset.tracks(withMediaType: .video).first,
      let format = track.formatDescriptions.first.map({ $0 as! CMFormatDescription }) else {
      throw Failure(description: "\(source.lastPathComponent) has no video")
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
    input.expectsMediaDataInRealTime = false
    writer.add(input)
    guard reader.startReading(), writer.startWriting() else {
      throw Failure(description: "\(source.lastPathComponent) can't be read: \(reader.error ?? writer.error.map { $0 as Error } ?? Failure(description: "unknown"))")
    }
    var started = false
    while let sample = output.copyNextSampleBuffer() {
      if !started {
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sample))
        started = true
      }
      while !input.isReadyForMoreMediaData { usleep(1000) }
      guard input.append(sample) else { break }
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard started, reader.status != .failed, writer.status == .completed else {
      try? FileManager.default.removeItem(at: destination)
      throw Failure(description: "\(source.lastPathComponent) couldn't be copied: \(writer.error.map { "\($0)" } ?? reader.error.map { "\($0)" } ?? "no frames")")
    }
  }

  static func size(_ url: URL) -> Int {
    (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
  }

  /// "2024-09-16T05:22:32.022" (UTC unless it says otherwise: "Z", "+00:00", "-0700") as seconds
  /// since 1970; a space for the "T" will do.
  static func time(_ stamp: UnsafePointer<UInt8>) -> TimeInterval? {
    func number(_ at: Int, _ digits: Int) -> Int? {
      var v = 0
      for i in 0..<digits {
        let c = stamp[at + i]
        guard c >= 48, c <= 57 else { return nil }
        v = v * 10 + Int(c - 48)
      }
      return v
    }
    guard strlen(UnsafeRawPointer(stamp).assumingMemoryBound(to: CChar.self)) >= 19,
      let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
      let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2)
    else { return nil }
    var fraction = 0.0
    var i = 19
    if stamp[i] == 46 {  // "."
      var scale = 0.1
      i += 1
      while stamp[i] >= 48, stamp[i] <= 57 {
        fraction += Double(stamp[i] - 48) * scale
        scale /= 10
        i += 1
      }
    }
    // A time zone after it: what's to be taken away to have UTC.
    var offset = 0
    if stamp[i] == 43 || stamp[i] == 45, let h = number(i + 1, 2) {  // "+", "-"
      let m = stamp[i + 3] == 58 ? number(i + 4, 2) : number(i + 3, 2)
      offset = (h * 60 + (m ?? 0)) * 60 * (stamp[i] == 45 ? -1 : 1)
    }
    // Days since 1970-01-01 for a date in the Gregorian calendar.
    let y = month <= 2 ? year - 1 : year
    let era = (y >= 0 ? y : y - 399) / 400
    let yearOfEra = y - era * 400
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    let days = era * 146097 + dayOfEra - 719468
    return Double(days * 86400 + hour * 3600 + minute * 60 + second - offset) + fraction
  }
}

/// App names for bundle IDs (some apps keep only the ID): the app's name if it's on this Mac, else
/// the ID's last part.
struct AppNames {
  private var known: [String: String] = [:]
  /// Apps often gone by now whose ID doesn't say their name.
  private static let wellKnown = [
    "com.tinyspeck.slackmacgap": "Slack", "com.microsoft.VSCode": "Code", "us.zoom.xos": "zoom.us",
    "com.todesktop.230313mzl4w4u92": "Cursor", "com.googlecode.iterm2": "iTerm2", "com.hnc.Discord": "Discord",
    "com.apple.MobileSMS": "Messages", "com.apple.iCal": "Calendar", "com.apple.AddressBook": "Contacts",
    "com.apple.systempreferences": "System Settings", "com.apple.dt.Xcode": "Xcode", "org.videolan.vlc": "VLC",
    "com.sublimetext.4": "Sublime Text", "com.openai.chat": "ChatGPT", "com.apple.QuickTimePlayerX": "QuickTime Player",
  ]

  mutating func name(for bundleID: String) -> String {
    if let name = known[bundleID] { return name }
    var name = Self.wellKnown[bundleID]
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
      let shown = FileManager.default.displayName(atPath: url.path)
      name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }
    if name == nil {
      let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
      name = last.prefix(1).uppercased() + last.dropFirst()
    }
    known[bundleID] = name
    return name ?? bundleID
  }
}

/// Another app's SQLite database, read only: opened where it is (the app may be writing it), or, if
/// that can't be done, from a snapshot in a temporary folder of its own (removed when it's closed).
final class ForeignDatabase {
  private var db: OpaquePointer?
  private var statements: [String: OpaquePointer] = [:]
  private var scratch: URL?

  init(_ url: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { throw LibraryImport.Failure(description: "no database at \(url.path)") }
    if !open("file:\(Self.escaped(url.path))?mode=ro") {
      // (A database in a folder that can't be written, its log without the index beside it: read a snapshot.)
      let folder = fm.temporaryDirectory.appendingPathComponent("opticon-import-\(UUID().uuidString)", isDirectory: true)
      try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      scratch = folder
      let copy = folder.appendingPathComponent(url.lastPathComponent)
      try LibraryImport.clone(url, to: copy)
      let log = URL(fileURLWithPath: url.path + "-wal")
      if fm.fileExists(atPath: log.path) { try LibraryImport.clone(log, to: URL(fileURLWithPath: copy.path + "-wal")) }
      guard open("file:\(Self.escaped(copy.path))") else {
        throw LibraryImport.Failure(description: "can't open \(url.lastPathComponent)")
      }
    }
    sqlite3_busy_timeout(db, 5000)
  }

  private func open(_ uri: String) -> Bool {
    sqlite3_close_v2(db)
    db = nil
    guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return false }
    var s: OpaquePointer?
    defer { sqlite3_finalize(s) }
    return sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_master", -1, &s, nil) == SQLITE_OK && sqlite3_step(s) == SQLITE_ROW
  }

  private static func escaped(_ path: String) -> String {
    path.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "?", with: "%3f").replacingOccurrences(of: "#", with: "%23")
  }

  deinit {
    for (_, s) in statements { sqlite3_finalize(s) }
    sqlite3_close_v2(db)
    if let scratch { try? FileManager.default.removeItem(at: scratch) }
  }

  /// Whether it has a table (or view) of that name.
  func has(_ table: String) -> Bool {
    var found = false
    each("SELECT 1 FROM sqlite_master WHERE name = ?", [table]) { _ in found = true }
    return found
  }

  /// Whether a table has a column of that name.
  func has(_ column: String, in table: String) -> Bool {
    var found = false
    each("SELECT 1 FROM pragma_table_info(?) WHERE name = ?", [table, column]) { _ in found = true }
    return found
  }

  /// Runs a query, calling `row` for each row. Arguments: Int, Int64, Double or String.
  func each(_ sql: String, _ args: [Any] = [], _ row: (Row) -> Void) {
    let s: OpaquePointer
    if let known = statements[sql] {
      sqlite3_reset(known)
      sqlite3_clear_bindings(known)
      s = known
    } else {
      var made: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &made, nil) == SQLITE_OK, let made else {
        NSLog("Opticon: import query failed: \(String(cString: sqlite3_errmsg(db))): \(sql)")
        return
      }
      statements[sql] = made
      s = made
    }
    for (i, arg) in args.enumerated() {
      let at = Int32(i + 1)
      switch arg {
      case let v as Int: sqlite3_bind_int64(s, at, Int64(v))
      case let v as Int64: sqlite3_bind_int64(s, at, v)
      case let v as Double: sqlite3_bind_double(s, at, v)
      case let v as String: sqlite3_bind_text(s, at, v, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      default: sqlite3_bind_null(s, at)
      }
    }
    while sqlite3_step(s) == SQLITE_ROW { row(Row(s: s)) }
    sqlite3_reset(s)
  }

  struct Row {
    let s: OpaquePointer
    func int(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(s, i) }
    func isNull(_ i: Int32) -> Bool { sqlite3_column_type(s, i) == SQLITE_NULL }
    /// The column's text; nil if it's empty or NULL.
    func string(_ i: Int32) -> String? {
      guard let text = sqlite3_column_text(s, i) else { return nil }
      let value = String(cString: text)
      return value.isEmpty ? nil : value
    }
    /// The column's text as UTF-16 (what offsets into it are often counted in).
    func utf16(_ i: Int32) -> [UInt16] {
      guard let p = sqlite3_column_text16(s, i) else { return [] }
      let count = Int(sqlite3_column_bytes16(s, i)) / 2
      return Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt16.self), count: count))
    }
    /// The column as a time: seconds (or milliseconds, if `milliseconds`) since 1970, or an ISO 8601 string.
    func time(_ i: Int32, milliseconds: Bool = false) -> TimeInterval? {
      switch sqlite3_column_type(s, i) {
      case SQLITE_INTEGER, SQLITE_FLOAT:
        let v = sqlite3_column_double(s, i)
        return milliseconds ? v / 1000 : v
      case SQLITE_TEXT:
        return sqlite3_column_text(s, i).flatMap(LibraryImport.time)
      default:
        return nil
      }
    }
  }
}
