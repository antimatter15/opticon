import AVFoundation
import CoreGraphics
import Foundation
import VideoToolbox

/// Rewrites of segment videos (range deletion, idle compaction, crash repair) happen one at a
/// time, and anything that decodes frames by number holds the same lock, so a segment is never
/// rewritten twice at once or read halfway through a rewrite.
enum SegmentRewrites {
  static let lock = NSRecursiveLock()
  private static var _generation = 0
  /// Bumped after every rewrite: decoders opened before it may be reading a replaced file.
  static var generation: Int { lock.withLock { _generation } }

  static func withLock<T>(_ body: () throws -> T) rethrows -> T { try lock.withLock(body) }

  fileprivate static func bump() { lock.withLock { _generation += 1 } }
}

/// Rewrites segment files: deleting time ranges and repairing crash-truncated segments.
enum RecordingEditor {
  /// What the index has to do after a segment's video is replaced or removed. Written to
  /// `<storage>/.rewrites/` before the file changes and removed once the index matches, so a
  /// crash in between is finished (or rolled back) at the next launch.
  struct Rewrite: Codable {
    enum Change: Codable {
      case deleteFrames(from: TimeInterval, to: TimeInterval)
      /// Several stretches at once (each [from, to]), removed from the video in one pass.
      case deleteStretches(stretches: [[TimeInterval]])
      case collapseIdle(stretches: [[TimeInterval]])
      case removeSegment
    }
    let segment: String        // relative path
    let replacement: String?   // relative path of the new video, if any
    let change: Change
  }

  static func journalFolder(_ folder: URL) -> URL { folder.appendingPathComponent(".rewrites", isDirectory: true) }

  /// Replaces (or removes) a segment's video and updates the index, crash-safely.
  static func apply(_ rewrite: Rewrite, folder: URL, db: TextDatabase?) throws {
    try SegmentRewrites.withLock {
      let fm = FileManager.default
      let journal = journalFolder(folder).appendingPathComponent(UUID().uuidString + ".json")
      try fm.createDirectory(at: journalFolder(folder), withIntermediateDirectories: true)
      try JSONEncoder().encode(rewrite).write(to: journal, options: .atomic)
      let url = folder.appendingPathComponent(rewrite.segment)
      if let r = rewrite.replacement {
        _ = try fm.replaceItemAt(url, withItemAt: folder.appendingPathComponent(r))
      } else {
        try removeIfPresent(url)
      }
      SegmentRewrites.bump()
      if let db { updateIndex(rewrite, db: db) }
      try? fm.removeItem(at: journal)
    }
  }

  /// Missing files are already deleted; permission and I/O failures must remain retryable.
  static func removeIfPresent(_ url: URL) throws {
    do { try FileManager.default.removeItem(at: url) }
    catch CocoaError.fileNoSuchFile { return }
  }

  /// Called with capture stopped. Includes orphaned videos and audio-only libraries.
  static func deleteAll(folder: URL, db: TextDatabase?) throws {
    try SegmentRewrites.withLock {
      for path in db?.segmentPaths() ?? [] {
        try apply(Rewrite(segment: path, replacement: nil, change: .removeSegment), folder: folder, db: db)
      }
      try RecordingsLibrary.removeAllVideos(in: folder)
      for directory in [AudioArchive.folder(in: folder), folder.appendingPathComponent(".ocr-pending"),
                        AgentPrompt.agentsFolder(storage: folder)] {
        try removeIfPresent(directory)
      }
      db?.deleteCaptions(from: -.greatestFiniteMagnitude, to: .greatestFiniteMagnitude)
      db?.deleteAppSwitches(from: -.greatestFiniteMagnitude, to: .greatestFiniteMagnitude)
      for task in db?.agentTasks() ?? [] { db?.deleteAgentTask(id: task.id) }
      db?.purgeDeleted(vacuum: true)
    }
  }

  private static func updateIndex(_ r: Rewrite, db: TextDatabase) {
    switch r.change {
    case .deleteFrames(let from, let to): db.deleteFrames(segmentPath: r.segment, from: from, to: to)
    case .deleteStretches(let s): for r2 in s { db.deleteFrames(segmentPath: r.segment, from: r2[0], to: r2[1]) }
    case .collapseIdle(let s): db.collapseIdle(segmentPath: r.segment, stretches: s.map { ($0[0], $0[1]) })
    case .removeSegment: db.deleteSegments(pathPrefix: r.segment)
    }
  }

  /// Finishes or rolls back rewrites interrupted by a crash, then removes stray temporary files.
  /// If the new video is still there, the swap never happened: the original and the index are
  /// unchanged, so the new video is dropped. Otherwise the index update is (re)applied; each
  /// update is safe to repeat.
  static func recoverInterruptedRewrites(folder: URL, db: TextDatabase) {
    SegmentRewrites.withLock {
      let fm = FileManager.default
      let dir = journalFolder(folder)
      for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "json" {
        if let data = try? Data(contentsOf: file), let r = try? JSONDecoder().decode(Rewrite.self, from: data) {
          let replacement = r.replacement.map { folder.appendingPathComponent($0) }
          if let replacement, fm.fileExists(atPath: replacement.path) {
            try? fm.removeItem(at: replacement)
          } else {
            if r.replacement == nil {
              do { try removeIfPresent(folder.appendingPathComponent(r.segment)) }
              catch { continue } // Keep both the journal and the index for the next attempt.
            }
            updateIndex(r, db: db)
            NSLog("Opticon: finished an interrupted edit of \(r.segment)")
          }
        }
        try? fm.removeItem(at: file)
      }
      // Temporary videos from a rewrite that crashed before writing its journal.
      for day in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
      where SegmentFormat.dayFormatter.date(from: day.lastPathComponent) != nil {
        for f in (try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil)) ?? []
        where f.lastPathComponent.hasSuffix(".rewrite.mp4") || f.lastPathComponent.hasSuffix(".compact.mp4") {
          try? fm.removeItem(at: f)
        }
      }
    }
  }

  enum EditError: Error, LocalizedError {
    case cannotRead(String)
    case cannotWrite(String)
    var errorDescription: String? {
      switch self {
      case .cannotRead(let s): return "Couldn't read \(s)"
      case .cannotWrite(let s): return "Couldn't write \(s)"
      }
    }
  }

  // MARK: - Deleting ranges

  struct DeleteResult {
    var segmentsDeleted = 0
    var segmentsTrimmed = 0
    var framesDeleted = 0
  }

  /// Removes every frame captured in `range` from disk and from the text index.
  /// Segments entirely inside the range are deleted; others are re-encoded without those frames.
  /// `progress` is told how far along it is (0…1) as each video is done.
  /// How many frames a range has, and roughly how much video they take up (each video's size shared
  /// out among its frames).
  static func measure(_ range: ClosedRange<Date>, folder: URL, db: TextDatabase?) -> (frames: Int, bytes: Int64) {
    guard let db else { return (0, 0) }
    var frames = 0
    var bytes: Double = 0
    for seg in db.segmentFrameCounts(from: range.lowerBound.timeIntervalSince1970, to: range.upperBound.timeIntervalSince1970) {
      let url = folder.appendingPathComponent(seg.path)
      guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, seg.total > 0 else { continue }
      frames += seg.inRange
      bytes += Double(size) * Double(seg.inRange) / Double(seg.total)
    }
    return (frames, Int64(bytes))
  }

  static func deleteRange(_ range: ClosedRange<Date>, folder: URL, db: TextDatabase?,
                          progress: (Double) -> Void = { _ in }) throws -> DeleteResult {
    try SegmentRewrites.withLock { try deleteRangeLocked(range, folder: folder, db: db, progress: progress) }
  }

  private static func deleteRangeLocked(_ range: ClosedRange<Date>, folder: URL, db: TextDatabase?,
                                        progress: (Double) -> Void) throws -> DeleteResult {
    var result = DeleteResult()
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    db?.deleteCaptions(from: lo, to: hi)
    db?.deleteAppSwitches(from: lo, to: hi)
    try AudioArchive.delete(from: lo, to: hi, in: folder)
    let fm = FileManager.default
    // The videos that lose frames (known first, so progress can be told as each is done).
    let affected = RecordingsLibrary.loadSegments(in: folder, db: db).filter { seg in
      seg.end.timeIntervalSince1970 >= lo && seg.start.timeIntervalSince1970 <= hi
        && seg.frameTimes.contains { $0 >= lo && $0 <= hi }
    }
    for (n, seg) in affected.enumerated() {
      defer { progress(Double(n + 1) / Double(affected.count)) }
      let keep = seg.frameTimes.indices.filter { seg.frameTimes[$0] < lo || seg.frameTimes[$0] > hi }
      let removed = seg.frameTimes.count - keep.count
      let rel = relativePath(seg.url, in: folder)

      if keep.isEmpty {
        try apply(Rewrite(segment: rel, replacement: nil, change: .removeSegment), folder: folder, db: db)
        result.segmentsDeleted += 1
      } else {
        let tmp = seg.url.deletingPathExtension().appendingPathExtension("rewrite.mp4")
        defer { try? fm.removeItem(at: tmp) }
        try reencode(source: seg.url, keep: Set(keep), to: tmp)
        try apply(Rewrite(segment: rel, replacement: relativePath(tmp, in: folder), change: .deleteFrames(from: lo, to: hi)),
                  folder: folder, db: db)
        result.segmentsTrimmed += 1
      }
      result.framesDeleted += removed
    }
    // Remove now-empty day folders.
    if let days = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
      for d in days where SegmentFormat.dayFormatter.date(from: d.lastPathComponent) != nil {
        if (try? fm.contentsOfDirectory(atPath: d.path))?.filter({ !$0.hasPrefix(".") }).isEmpty == true {
          try? fm.removeItem(at: d)
        }
      }
    }
    return result
  }

  /// The stretches of time covered by `times` (frames to remove), given every frame there is: frames
  /// next to each other are one stretch, unless more than a minute apart (nothing was recorded between
  /// them, but something may have been said).
  static func stretches(of times: Set<TimeInterval>, among all: [TimeInterval]) -> [ClosedRange<TimeInterval>] {
    var out: [ClosedRange<TimeInterval>] = []
    var open: (lo: TimeInterval, hi: TimeInterval)?
    for t in all.sorted() {
      if times.contains(t) {
        if let o = open, t - o.hi <= 60 {
          open = (o.lo, t)
        } else {
          if let o = open { out.append(o.lo...o.hi) }
          open = (t, t)
        }
      } else if let o = open {
        out.append(o.lo...o.hi)
        open = nil
      }
    }
    if let o = open { out.append(o.lo...o.hi) }
    return out
  }

  /// Removes the frames captured at `times` (and what was said and heard during those stretches) from
  /// disk and from the index. Each video is re-encoded once, however many stretches it loses.
  /// `progress` is told how far along it is (0…1) as each video is done.
  static func deleteFrames(at times: Set<TimeInterval>, folder: URL, db: TextDatabase?,
                           progress: (Double) -> Void = { _ in }) throws -> (result: DeleteResult, stretches: [ClosedRange<TimeInterval>]) {
    try SegmentRewrites.withLock {
      var result = DeleteResult()
      let segments = RecordingsLibrary.loadSegments(in: folder, db: db)
      let stretches = stretches(of: times, among: segments.flatMap(\.frameTimes))
      func removed(_ t: TimeInterval) -> Bool {
        // The last stretch starting at or before t.
        var lo = 0, hi = stretches.count
        while lo < hi {
          let mid = (lo + hi) / 2
          if stretches[mid].lowerBound <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 && stretches[lo - 1].contains(t)
      }
      for s in stretches {
        db?.deleteCaptions(from: s.lowerBound, to: s.upperBound)
        db?.deleteAppSwitches(from: s.lowerBound, to: s.upperBound)
        try AudioArchive.delete(from: s.lowerBound, to: s.upperBound, in: folder)
      }
      let fm = FileManager.default
      let affected = segments.filter { $0.frameTimes.contains(where: removed) }
      for (n, seg) in affected.enumerated() {
        let keep = seg.frameTimes.indices.filter { !removed(seg.frameTimes[$0]) }
        let rel = relativePath(seg.url, in: folder)
        if keep.isEmpty {
          try apply(Rewrite(segment: rel, replacement: nil, change: .removeSegment), folder: folder, db: db)
          result.segmentsDeleted += 1
        } else {
          let first = seg.frameTimes[0], last = seg.frameTimes[seg.frameTimes.count - 1]
          let inside = stretches.filter { $0.upperBound >= first && $0.lowerBound <= last }
          let tmp = seg.url.deletingPathExtension().appendingPathExtension("rewrite.mp4")
          defer { try? fm.removeItem(at: tmp) }
          try reencode(source: seg.url, keep: Set(keep), to: tmp)
          try apply(Rewrite(segment: rel, replacement: relativePath(tmp, in: folder),
                            change: .deleteStretches(stretches: inside.map { [$0.lowerBound, $0.upperBound] })),
                    folder: folder, db: db)
          result.segmentsTrimmed += 1
        }
        result.framesDeleted += seg.frameTimes.count - keep.count
        progress(Double(n + 1) / Double(affected.count))
      }
      removeEmptyDayFolders(in: folder)
      return (result, stretches)
    }
  }

  private static func removeEmptyDayFolders(in folder: URL) {
    let fm = FileManager.default
    for d in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    where SegmentFormat.dayFormatter.date(from: d.lastPathComponent) != nil {
      if (try? fm.contentsOfDirectory(atPath: d.path))?.filter({ !$0.hasPrefix(".") }).isEmpty == true {
        try? fm.removeItem(at: d)
      }
    }
  }

  /// Decodes `source` and writes the frames in `keep` (by index) to a new segment at `dest`.
  /// The caller updates the index to match (frames are renumbered there).
  static func reencode(source: URL, keep: Set<Int>, to dest: URL) throws {
    let asset = AVURLAsset(url: source)
    guard let track = asset.tracks(withMediaType: .video).first,
      let reader = try? AVAssetReader(asset: asset)
    else { throw EditError.cannotRead(source.lastPathComponent) }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ])
    reader.add(output)
    guard reader.startReading() else { throw EditError.cannotRead(source.lastPathComponent) }

    var writer: SegmentWriter?
    var index = 0
    while let sample = output.copyNextSampleBuffer() {
      defer { index += 1 }
      guard keep.contains(index), let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
      if writer == nil {
        writer = SegmentWriter(url: dest, width: CVPixelBufferGetWidth(pb) & ~1, height: CVPixelBufferGetHeight(pb) & ~1)
        if writer == nil { throw EditError.cannotWrite(dest.lastPathComponent) }
      }
      try appendBlocking(writer!, pb)
    }
    guard reader.status != .failed, let writer else { throw EditError.cannotRead(source.lastPathComponent) }
    // A video that didn't finalize must never replace the original.
    guard writer.finish() else { throw EditError.cannotWrite(dest.lastPathComponent) }
  }

  /// SegmentWriter is tuned for live capture; offline we wait for the encoder instead of dropping.
  private static func appendBlocking(_ w: SegmentWriter, _ pb: CVPixelBuffer) throws {
    for _ in 0..<500 {
      if w.append(pixelBuffer: pb) { return }
      if w.hasFailed { break }
      Thread.sleep(forTimeInterval: 0.005)
    }
    throw EditError.cannotWrite(w.url.lastPathComponent)
  }

  /// After a crash, the index can list frames of the last segment that never made it into a
  /// video fragment. Trims them to what decodes, or removes the segment if nothing does.
  /// Returns the number of frames dropped.
  @discardableResult
  static func repair(segment: Segment, folder: URL, db: TextDatabase?) -> Int {
    SegmentRewrites.withLock { repairLocked(segment: segment, folder: folder, db: db) }
  }

  private static func repairLocked(segment: Segment, folder: URL, db: TextDatabase?) -> Int {
    let asset = AVURLAsset(url: segment.url)
    var decodable = 0
    if let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) {
      let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
      out.alwaysCopiesSampleData = false
      reader.add(out)
      if reader.startReading() {
        while let s = out.copyNextSampleBuffer() { if CMSampleBufferGetNumSamples(s) > 0 { decodable += 1 } }
      }
    }
    let extra = segment.frameTimes.count - decodable
    guard extra > 0 else { return 0 }
    let rel = relativePath(segment.url, in: folder)
    if decodable == 0 {
      try? apply(Rewrite(segment: rel, replacement: nil, change: .removeSegment), folder: folder, db: db)
    } else if let last = segment.frameTimes.prefix(decodable).last {
      db?.deleteFrames(segmentPath: rel, from: last + 0.0005, to: .greatestFiniteMagnitude)
    }
    NSLog("Opticon: repaired \(segment.url.lastPathComponent), dropped \(extra) undecodable frames")
    return extra
  }

  static func relativePath(_ url: URL, in folder: URL) -> String {
    let base = folder.standardizedFileURL.path + "/"
    let p = url.standardizedFileURL.path
    return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
  }
}

/// What "delete everything of…" removes: an app or a website picked from a frame it's on (which is also
/// excluded from then on), or every frame with the searched words on screen (which only deletes).
enum ExclusionTarget: Sendable, Equatable {
  case app(bundleID: String, name: String?)
  case site(String)
  /// Frames whose screen text has every word of this search.
  case text(String)

  /// Whether it's also added to what's never recorded.
  var excludes: Bool {
    if case .text = self { return false }
    return true
  }

  /// What the frame with this context is of: the site for a page in a browser, otherwise the app.
  /// nil when neither is known, or it's Opticon itself (never recorded anyway).
  init?(_ context: AppContext?) {
    guard let context else { return nil }
    if let url = context.url, let site = ExcludedSites.normalize(url) {
      self = .site(site)
    } else if let id = context.bundleID, !id.isEmpty, id != Bundle.main.bundleIdentifier {
      self = .app(bundleID: id, name: context.app)
    } else {
      return nil
    }
  }

  /// Whether a frame recorded with this context has it in front. (An app in a window behind another
  /// doesn't count: those frames are of something else.)
  func isShown(in c: AppContext) -> Bool {
    switch self {
    case .site(let site):
      return ExcludedSites.matches(c.url, sites: [site])
    case .app(let id, _):
      return Settings.isExcluded(c.bundleID, in: [id])
    case .text:
      return false  // (not a matter of what's in front: found through the text index)
    }
  }
}
