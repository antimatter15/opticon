import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

// MARK: - Tile change detection

struct TileGridConfig {
  /// Tile size in pixels.
  var tileSize = 64
  /// Fraction of sampled pixels that must differ for a tile to count as changed.
  var changeThreshold = 0.02
  /// Per-channel difference (0–255) for a pixel to count as different. 13 ≈ 5%.
  var pixelDifferenceThreshold = 13
  /// Check every Nth pixel in each direction.
  var samplingStride = 2
}

/// A frame rendered to tightly packed RGBA8 so tiles can be compared.
struct PixelFrame {
  let width: Int
  let height: Int
  let bytesPerRow: Int
  let data: [UInt8]

  init?(_ image: CGImage) {
    let w = image.width, h = image.height, bpr = w * 4
    width = w
    height = h
    bytesPerRow = bpr
    var buf = [UInt8](repeating: 0, count: bpr * h)
    let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
      guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: bpr, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard ok else { return nil }
    data = buf
  }
}

struct Tile: Hashable {
  let col: Int
  let row: Int
}

struct TileChangeDetector {
  let config: TileGridConfig

  func columns(_ f: PixelFrame) -> Int { (f.width + config.tileSize - 1) / config.tileSize }
  func rows(_ f: PixelFrame) -> Int { (f.height + config.tileSize - 1) / config.tileSize }

  /// Changed tiles, or nil when the frames can't be compared (different sizes).
  func changedTiles(current: PixelFrame, previous: PixelFrame) -> (changed: [Tile], total: Int)? {
    guard current.width == previous.width, current.height == previous.height else { return nil }
    let ts = config.tileSize, stride = config.samplingStride, thr = config.pixelDifferenceThreshold
    let cols = columns(current), rws = rows(current)
    var changed: [Tile] = []
    current.data.withUnsafeBufferPointer { a in
      previous.data.withUnsafeBufferPointer { b in
        for row in 0..<rws {
          for col in 0..<cols {
            let x0 = col * ts, y0 = row * ts
            let x1 = min(x0 + ts, current.width), y1 = min(y0 + ts, current.height)
            var samples = 0, diffs = 0
            var y = y0
            while y < y1 {
              var i = y * current.bytesPerRow + x0 * 4
              let end = y * current.bytesPerRow + x1 * 4
              while i < end {
                let dr = abs(Int(a[i]) - Int(b[i]))
                let dg = abs(Int(a[i + 1]) - Int(b[i + 1]))
                let db = abs(Int(a[i + 2]) - Int(b[i + 2]))
                if max(dr, dg, db) > thr { diffs += 1 }
                samples += 1
                i += 4 * stride
              }
              y += stride
            }
            if samples > 0, Double(diffs) / Double(samples) > config.changeThreshold {
              changed.append(Tile(col: col, row: row))
            }
          }
        }
      }
    }
    return (changed, cols * rws)
  }
}

// MARK: - OCR with a region cache

/// Runs Vision OCR on a stream of frames. After the first full-frame pass, only regions whose
/// tiles changed are re-recognized; text from untouched regions is reused from the cache.
final class TileOCREngine {
  private let config = TileGridConfig()
  private lazy var detector = TileChangeDetector(config: config)
  private var previous: PixelFrame?
  private var cached: [TextDatabase.TextBox] = []
  private var cachedContext: String?
  private let languages = ["en-US"]
  private let minimumConfidence: Float = 0.3
  /// Above this fraction of changed tiles a single full-frame pass is cheaper.
  private let fullFrameRatio = 0.5
  /// Above this fraction of the screen (after growing/merging regions), read the full frame.
  private let maxRegionalArea: CGFloat = 0.45

  private(set) var stats = (full: 0, regional: 0, skipped: 0)

  func reset() {
    visionBufferIsCurrent = false
    previous = nil
    cached = []
    cachedContext = nil
  }

  /// Vision's `.fast` (on battery) or `.accurate` recognition.
  enum Level { case fast, accurate }
  /// Level of the next recognition; changing it drops the cache (fast and accurate text don't mix).
  var level: Level = .accurate {
    didSet { if level != oldValue { reset() } }
  }

  /// `context` invalidates the cache when it changes (the frontmost app).
  func recognize(_ image: CGImage, context: String?, level: Level = .accurate) throws -> [TextDatabase.TextBox] {
    self.level = level
    visionBufferIsCurrent = false
    guard let pixels = PixelFrame(image) else { return try fullFrame(image, pixels: nil, context: context) }
    guard let prev = previous, context == cachedContext,
      let diff = detector.changedTiles(current: pixels, previous: prev)
    else { return try fullFrame(image, pixels: pixels, context: context) }

    if diff.changed.isEmpty {
      stats.skipped += 1
      previous = pixels
      return cached
    }
    if Double(diff.changed.count) / Double(diff.total) > fullFrameRatio {
      return try fullFrame(image, pixels: pixels, context: context)
    }

    // Group changed tiles into regions, padded by a tile and grown to cover any cached line
    // they cut through, so lines are re-read whole.
    let w = CGFloat(pixels.width), h = CGFloat(pixels.height)
    var regions = Self.components(diff.changed).map { tiles -> CGRect in
      let minC = tiles.map(\.col).min()!, maxC = tiles.map(\.col).max()!
      let minR = tiles.map(\.row).min()!, maxR = tiles.map(\.row).max()!
      let ts = CGFloat(config.tileSize)
      return CGRect(x: CGFloat(minC - 1) * ts, y: CGFloat(minR - 1) * ts,
                    width: CGFloat(maxC - minC + 3) * ts, height: CGFloat(maxR - minR + 3) * ts)
        .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        .applying(CGAffineTransform(scaleX: 1 / w, y: 1 / h))  // normalized, top-left origin
    }
    // Vision boxes can poke fractionally outside the image; keep regions inside [0,1].
    regions = Self.grow(regions, toCover: cached.map(\.rect)).map(Self.clampToUnit).filter { $0.width > 0 && $0.height > 0 }

    // Combine nearby regions only when the extra pixels cost little. Distant clocks/cursors must
    // not turn a few small changes into a bounding box covering the whole screen.
    guard regions.count <= 32 else { return try fullFrame(image, pixels: pixels, context: context) }
    regions = Self.grow(Self.coalesce(regions), toCover: cached.map(\.rect))
      .map(Self.clampToUnit).filter { $0.width > 0 && $0.height > 0 }
    let area = regions.reduce(0) { $0 + $1.width * $1.height }
    if area > maxRegionalArea || regions.count > 6 {
      return try fullFrame(image, pixels: pixels, context: context)
    }

    var kept = cached.filter { box in !regions.contains { $0.intersects(box.rect) } }
    do {
      for r in regions {
        // Language correction roughly doubles the cost and barely helps on UI text.
        kept += try ocr(image, region: r)
      }
    } catch {
      return try fullFrame(image, pixels: pixels, context: context)
    }
    stats.regional += 1
    cached = Self.readingOrder(kept)
    previous = pixels
    return cached
  }

  private func fullFrame(_ image: CGImage, pixels: PixelFrame?, context: String?) throws -> [TextDatabase.TextBox] {
    let boxes = try ocr(image, region: nil)
    stats.full += 1
    cached = Self.readingOrder(boxes)
    previous = pixels
    cachedContext = context
    return cached
  }

  /// What Vision reads: the frame drawn into a buffer this engine keeps and reuses. Vision holds on
  /// to the pictures it was last given (a dozen or more, with everything decoded for them); handed
  /// the screenshots themselves, that was over 100 MB of frames already saved.
  private var buffer: CVPixelBuffer?
  private var visionBufferIsCurrent = false

  private func visionBuffer(for image: CGImage) -> CVPixelBuffer? {
    let w = image.width, h = image.height
    if let b = buffer, CVPixelBufferGetWidth(b) == w, CVPixelBufferGetHeight(b) == h {
      if visionBufferIsCurrent { return b }
    } else {
      buffer = nil
      let attrs = [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
      CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs, &buffer)
    }
    guard let b = buffer else { return nil }
    CVPixelBufferLockBaseAddress(b, [])
    defer { CVPixelBufferUnlockBaseAddress(b, []) }
    guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(b), width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    ctx.interpolationQuality = .none
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    visionBufferIsCurrent = true
    return b
  }

  /// `region` is normalized with a top-left origin. Returned rects are too, in full-frame space.
  private func ocr(_ image: CGImage, region: CGRect?) throws -> [TextDatabase.TextBox] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level == .fast ? .fast : .accurate
    request.recognitionLanguages = languages
    request.usesLanguageCorrection = false
    if let region {
      // Vision wants a bottom-left origin.
      request.regionOfInterest = CGRect(x: region.minX, y: 1 - region.maxY, width: region.width, height: region.height)
    }
    if let buffer = visionBuffer(for: image) {
      try VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
    } else {
      try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    }
    let roi = request.regionOfInterest
    return (request.results ?? []).compactMap { obs in
      guard obs.confidence >= minimumConfidence, let c = obs.topCandidates(1).first else { return nil }
      let text = c.string.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return nil }
      // Boxes are relative to the region of interest, bottom-left origin.
      let b = obs.boundingBox
      let full = CGRect(x: roi.minX + b.minX * roi.width, y: roi.minY + b.minY * roi.height,
                        width: b.width * roi.width, height: b.height * roi.height)
      let rect = Self.clampToUnit(CGRect(x: full.minX, y: 1 - full.maxY, width: full.width, height: full.height))
      // Boxes entirely outside the image clamp to nothing; drop them.
      guard rect.width > 0, rect.height > 0 else { return nil }
      return TextDatabase.TextBox(text: text, rect: rect)
    }
  }

  static func clampToUnit(_ r: CGRect) -> CGRect {
    let x0 = min(max(r.minX, 0), 1), y0 = min(max(r.minY, 0), 1)
    let x1 = min(max(r.maxX, 0), 1), y1 = min(max(r.maxY, 0), 1)
    return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
  }

  static func coalesce(_ regions: [CGRect]) -> [CGRect] {
    var result = regions
    while result.count > 2 {
      var best: (Int, Int, CGFloat)?
      for i in result.indices {
        for j in result.indices where j > i {
          let a = result[i], b = result[j], union = a.union(b)
          let ratio = union.width * union.height / (a.width * a.height + b.width * b.height)
          if ratio <= 1.25, ratio < (best?.2 ?? .infinity) { best = (i, j, ratio) }
        }
      }
      guard let (i, j, _) = best else { break }
      result[i] = result[i].union(result[j])
      result.remove(at: j)
    }
    return result
  }

  /// 4-connected groups of tiles.
  static func components(_ tiles: [Tile]) -> [[Tile]] {
    var remaining = Set(tiles)
    var groups: [[Tile]] = []
    while let seed = remaining.first {
      remaining.remove(seed)
      var group = [seed], stack = [seed]
      while let t = stack.popLast() {
        for n in [Tile(col: t.col + 1, row: t.row), Tile(col: t.col - 1, row: t.row),
                  Tile(col: t.col, row: t.row + 1), Tile(col: t.col, row: t.row - 1)] where remaining.contains(n) {
          remaining.remove(n)
          group.append(n)
          stack.append(n)
        }
      }
      groups.append(group)
    }
    return groups
  }

  /// Expands regions to fully contain any box they touch and merges overlapping regions.
  static func grow(_ regions: [CGRect], toCover allBoxes: [CGRect]) -> [CGRect] {
    // Empty rects are never "contained" (CGRect.contains is false for them), which would loop forever.
    let boxes = allBoxes.filter { $0.width > 0 && $0.height > 0 && !$0.isInfinite && !$0.isNull }
    var rs = regions
    var changed = true
    var passes = 0
    while changed && passes < 32 {  // backstop: a handful of passes always suffices
      passes += 1
      changed = false
      for i in rs.indices {
        for b in boxes where rs[i].intersects(b) && !rs[i].contains(b) {
          rs[i] = rs[i].union(b)
          changed = true
        }
      }
      var merged: [CGRect] = []
      for r in rs {
        if let j = merged.firstIndex(where: { $0.intersects(r) }) {
          merged[j] = merged[j].union(r)
          changed = true
        } else {
          merged.append(r)
        }
      }
      rs = merged
    }
    return rs
  }

  static func readingOrder(_ boxes: [TextDatabase.TextBox]) -> [TextDatabase.TextBox] {
    guard boxes.count > 1 else { return boxes }
    let byY = boxes.sorted {
      $0.rect.minY != $1.rect.minY ? $0.rect.minY < $1.rect.minY : $0.rect.minX < $1.rect.minX
    }
    var out: [TextDatabase.TextBox] = []
    out.reserveCapacity(byY.count)
    var rowStart = 0
    while rowStart < byY.count {
      let anchorY = byY[rowStart].rect.minY
      var rowEnd = rowStart + 1
      while rowEnd < byY.count, byY[rowEnd].rect.minY - anchorY <= 0.006 { rowEnd += 1 }
      if rowEnd - rowStart > 1 {
        out.append(contentsOf: byY[rowStart..<rowEnd].sorted { $0.rect.minX < $1.rect.minX })
      } else {
        out.append(byY[rowStart])
      }
      rowStart = rowEnd
    }
    return out
  }
}

// MARK: - Indexer

/// `waiting`: on battery with reading left for when there's power; frames are saved unread, as with
/// `off`, except that text read anyway (to hide secrets before saving) is kept.
enum OCRMode: Sendable { case off, waiting, fast, accurate }

/// Feeds frames to OCR as they're captured and backfills anything that was skipped
/// (busy, on battery, Low Power Mode, or recorded before indexing was on).
final class TextIndexer: @unchecked Sendable {
  let db: TextDatabase
  let folder: URL
  /// Paths (relative to `folder`) of the segments still being written (one per display captured
  /// lately); they can't be decoded yet.
  var activeSegmentPaths: () -> [String] = { [] }
  /// How to read text right now (decided by settings and power state).
  var mode: () -> OCRMode = { .accurate }
  /// True while heavy rewriting must wait (e.g. Playback is open and reading the files).
  var holdRewrites: () -> Bool = { false }
  /// Live/new frames are read in the `fast` and `accurate` modes; the backlog only at full quality.
  private func readsNewFrames() -> Bool { !lock.withLock { stopped } && (mode() == .fast || mode() == .accurate) }
  private func backlogAllowed() -> Bool { !lock.withLock { stopped } && mode() == .accurate }

  private let liveQueue = DispatchQueue(label: "opticon.ocr.live", qos: .utility, autoreleaseFrequency: .workItem)
  private let liveCache = DisplayTextCache()
  private let backfillQueue = DispatchQueue(label: "opticon.ocr.backfill", qos: .utility, autoreleaseFrequency: .workItem)
  private let lock = NSLock()
  private var stopped = false
  private var liveBacklog = 0
  private var backfillRunning = false
  private var timer: DispatchSourceTimer?

  /// Live frames beyond this many waiting are left for the backfill.
  private let maxLiveBacklog = 3

  init?(folder: URL) {
    guard let db = TextDatabase(folder: folder) else { return nil }
    self.db = db
    self.folder = folder
    self.spillFiles = OCRSpillFiles(folder: folder.appendingPathComponent(".ocr-pending", isDirectory: true))
  }

  func start() {
    lock.withLock { stopped = false }
    spillBudget.resume()
    let t = DispatchSource.makeTimerSource(queue: backfillQueue)
    t.schedule(deadline: .now() + 5, repeating: 60, leeway: .seconds(10))
    t.setEventHandler { [weak self] in self?.runBackfill() }
    t.resume()
    timer = t
    backfillQueue.async { [weak self] in
      guard let self, !self.lock.withLock({ self.stopped }) else { return }
      RecordingEditor.recoverInterruptedRewrites(folder: self.folder, db: self.db)
      self.forgetMissingSegments()
      self.repairRecentSegments()
      self.discardStaleSpills()
      self.db.retryFailed()
    }
  }

  func stop() {
    lock.withLock { stopped = true }
    spillBudget.cancel()
    timer?.cancel()
    timer = nil
  }

  /// After stopping, wait off the main thread before removing the library's files.
  func waitUntilStopped() {
    backfillQueue.sync {}
    spillQueue.sync {} // finished writes can enqueue one last OCR drain
    liveQueue.sync {}
  }

  func relativePath(_ url: URL) -> String { RecordingEditor.relativePath(url, in: folder) }

  /// Called on the encode queue right after a frame was written.
  func frameCaptured(_ image: CGImage, segment: URL, segmentStart: Date, index: Int, time: Date,
                     context: AppContext?, axText: [AXTextItem] = [], input: String? = nil,
                     display: DisplayInfo? = nil, precomputedOCR: [TextDatabase.TextBox]? = nil) {
    let path = relativePath(segment)
    let app = context?.bundleID ?? context?.app
    let cacheKey = DisplayTextCache.Key(displayID: display?.uuid, width: image.width, height: image.height)
    guard let frameID = db.insertFrame(segmentPath: path, segmentStart: segmentStart.timeIntervalSince1970,
                                       index: index, time: time.timeIntervalSince1970, context: context, input: input,
                                       display: display)
    else { return }
    // Not read in full now (on battery, read fast or left for later; or too busy): what Accessibility gave is kept
    // for when it is, from the video, where there's no asking it. (Not while reading text is off.)
    let keepAX = { [db] in
      guard !axText.isEmpty, self.mode() != .off else { return }
      db.keepAXText(frameID: frameID, Self.scrubbed(axText))
    }
    if let ocr = precomputedOCR, mode() != .off, !lock.withLock({ stopped }) {
      // Already read before saving (redaction); just store it.
      let fast = mode() != .accurate
      if fast { keepAX() }
      liveQueue.async { [self] in db.setText(frameID: frameID, boxes: Self.merged(ocr, axText, cache: liveCache.state(for: cacheKey).merge), fast: fast) }
      return
    }
    guard readsNewFrames() else { keepAX(); return }
    let accept = lock.withLock { () -> Bool in
      guard liveBacklog < maxLiveBacklog else { return false }
      liveBacklog += 1
      return true
    }
    guard accept else {
      // Busy: save the screenshot and OCR it as soon as there's room, rather than waiting
      // (up to 30 min) for this segment to close so the backfill can decode it.
      keepAX()
      spill(image, frameID: frameID, time: time.timeIntervalSince1970, axText: axText)
      return
    }
    let m = mode()
    if m == .fast { keepAX() }
    liveQueue.async { [self] in
      autoreleasepool {
        do {
          let ocr = try liveCache.state(for: cacheKey).engine.recognize(image, context: app, level: m == .fast ? .fast : .accurate)
          db.setText(frameID: frameID, boxes: Self.merged(ocr, axText, cache: liveCache.state(for: cacheKey).merge), fast: m == .fast)
        } catch {
          NSLog("Opticon: OCR failed: \(error)")
          db.markFailed(frameID: frameID)
        }
      }
      let idle = lock.withLock { () -> Bool in
        liveBacklog -= 1
        return liveBacklog == 0
      }
      if idle { drainSpilled(limit: 2) }
    }
  }

  /// Accessibility text with what's scrubbed from everything stored scrubbed from it too, before it's kept.
  static func scrubbed(_ items: [AXTextItem]) -> [AXTextItem] {
    let kinds = scrubKinds
    guard !kinds.isEmpty else { return items }
    return items.map { AXTextItem(text: SecretPatterns.scrub($0.text, kinds: kinds), rect: $0.rect, isLabel: $0.isLabel) }
  }

  /// Kinds of sensitive text (API keys, personal information) scrubbed from everything stored.
  static var scrubKinds: SecretPatterns.Kinds {
    get { scrubLock.withLock { _scrubKinds } }
    set { scrubLock.withLock { _scrubKinds = newValue } }
  }
  private static let scrubLock = NSLock()
  nonisolated(unsafe) private static var _scrubKinds: SecretPatterns.Kinds = []

  /// Reads a frame right away (used before saving it, for redaction). Runs on the live OCR
  /// queue so it shares the tile cache with normal indexing.
  func recognizeNow(_ image: CGImage, app: String?, display: DisplayInfo? = nil) -> [TextDatabase.TextBox] {
    let level: TileOCREngine.Level = mode() == .accurate ? .accurate : .fast
    let key = DisplayTextCache.Key(displayID: display?.uuid, width: image.width, height: image.height)
    return liveQueue.sync { (try? liveCache.state(for: key).engine.recognize(image, context: app, level: level)) ?? [] }
  }

  /// OCR lines corrected with (and completed by) the Accessibility text read at capture time.
  static func merged(_ ocr: [TextDatabase.TextBox], _ ax: [AXTextItem], cache: TextMergeCache? = nil) -> [TextDatabase.TextBox] {
    let boxes = cache?.merge(ocr, ax) ?? mergedUnscrubbed(ocr, ax)
    let kinds = scrubKinds
    guard !kinds.isEmpty else { return boxes }
    return boxes.map { TextDatabase.TextBox(text: SecretPatterns.scrub($0.text, kinds: kinds), rect: $0.rect) }
  }

  private static func mergedUnscrubbed(_ ocr: [TextDatabase.TextBox], _ ax: [AXTextItem]) -> [TextDatabase.TextBox] {
    guard !ax.isEmpty else { return ocr }
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    return r.boxes
  }

  // MARK: Spilled frames

  /// `<storage>/.ocr-pending/<frameID>-<capture ms>.heic`: screenshots waiting for OCR, deleted once
  /// read. Capture times also identify spill files written by older versions that reused frame IDs.
  var spillFolder: URL { folder.appendingPathComponent(".ocr-pending", isDirectory: true) }
  private let spillQueue = DispatchQueue(label: "opticon.ocr.spill", qos: .utility, autoreleaseFrequency: .workItem)
  private let spillEngine = TileOCREngine()
  private let spillFiles: OCRSpillFiles
  private let spillBudget = PendingImageBudget()

  private static func spillName(frameID: Int64, time: TimeInterval) -> String {
    "\(frameID)-\(Int64((time * 1000).rounded()))"
  }

  /// (frame ID, capture time) from a spill file name; nil for anything else.
  private static func parseSpillName(_ name: String) -> (id: Int64, time: TimeInterval)? {
    let parts = name.split(separator: "-")
    guard parts.count == 2, let id = Int64(parts[0]), let ms = Int64(parts[1]) else { return nil }
    return (id, Double(ms) / 1000)
  }

  private func spill(_ image: CGImage, frameID: Int64, time: TimeInterval, axText: [AXTextItem] = []) {
    let cost = image.bytesPerRow * image.height
    guard spillBudget.acquire(cost) else { return }
    let name = Self.spillName(frameID: frameID, time: time)
    spillQueue.async { [self] in
      defer { spillBudget.release(cost) }
      guard !lock.withLock({ stopped }), db.isPending(frameID: frameID, time: time) else { return }
      let temporary = spillFolder.appendingPathComponent("\(UUID().uuidString).tmp")
      let sidecar = spillFolder.appendingPathComponent("\(name).axtext.json")
      var published = false
      defer {
        try? FileManager.default.removeItem(at: temporary)
        if !published { try? FileManager.default.removeItem(at: sidecar) }
      }
      do {
        try FileManager.default.createDirectory(at: spillFolder, withIntermediateDirectories: true)
        if !axText.isEmpty { try JSONEncoder().encode(axText).write(to: sidecar, options: .atomic) }
        guard let dest = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.heic.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return }
        try spillFiles.publish(temporary, as: "\(name).heic")
        published = true
        // The last live frame may have finished before this write. Wake OCR after publication too.
        liveQueue.async { [self] in
          if lock.withLock({ liveBacklog == 0 }) { drainSpilled(limit: 2) }
        }
      } catch {
        NSLog("Opticon: spilling OCR frame failed: \(error)")
        // Its video and pending database row remain available for backfill after segment closure.
      }
    }
  }

  /// OCRs up to `limit` completed spills, oldest first. Runs on the live queue.
  private func drainSpilled(limit: Int) {
    guard FileManager.default.fileExists(atPath: folder.path) else { return }
    for _ in 0..<limit {
      guard readsNewFrames(), let entry = spillFiles.take() else { return }
      autoreleasepool {
        defer { spillFiles.remove(entry) }
        let axURL = spillFolder.appendingPathComponent(entry.sidecar)
        let sidecar = (try? Data(contentsOf: axURL)).flatMap { try? JSONDecoder().decode([AXTextItem].self, from: $0) } ?? []
        guard let (frameID, time) = entry.frame,
          db.isPending(frameID: frameID, time: time),
          let src = CGImageSourceCreateWithURL(spillFolder.appendingPathComponent(entry.name) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { return }
        let fast = mode() == .fast
        let axText = sidecar.isEmpty ? db.keptAXText(frameID: frameID) : sidecar
        do {
          let ocr = try spillEngine.recognize(image, context: "spill", level: fast ? .fast : .accurate)
          db.setText(frameID: frameID, boxes: Self.merged(ocr, axText), fast: fast)
        } catch {
          db.markFailed(frameID: frameID)
        }
      }
    }
  }

  /// Deletes waiting screenshots whose frame is gone (deleted) or already read. Call after deleting
  /// recordings, so deleted screens don't linger on disk.
  func discardStaleSpills() {
    spillQueue.sync {
      let fm = FileManager.default
      for f in (try? fm.contentsOfDirectory(at: spillFolder, includingPropertiesForKeys: nil)) ?? [] {
        let base = f.lastPathComponent.components(separatedBy: ".").first ?? ""
        if let (id, time) = Self.parseSpillName(base), db.isPending(frameID: id, time: time) { continue }
        try? fm.removeItem(at: f)
      }
      spillFiles.reload()
    }
  }

  /// Number of spilled screenshots waiting for OCR.
  var spilledCount: Int {
    spillFiles.count
  }

  /// Only the last segments written can have been cut off by a crash or force-quit: make the
  /// index match what their video files actually hold.
  private func repairRecentSegments() {
    // (A few more than the open ones: with several displays, as many segments can be recent.)
    let active = Set(activeSegmentPaths())
    for seg in RecordingsLibrary.loadRecentSegments(in: folder, db: db, limit: 3 + active.count) where !active.contains(relativePath(seg.url)) {
      RecordingEditor.repair(segment: seg, folder: folder, db: db)
    }
  }

  func runBackfillSoon() {
    backfillQueue.async { [weak self] in self?.runBackfill() }
  }

  /// A segment just closed: its skipped frames can be decoded now.
  func segmentFinished() {
    // A segment whose encoder failed is kept up to its last playable fragment; trim the index to it.
    backfillQueue.async { [weak self] in self?.repairRecentSegments() }
    runBackfillSoon()
  }

  /// Drops index rows for segments whose video is gone (deleted outside Opticon, or a crash
  /// between removing a file and updating the index). Skipped if the storage folder itself is
  /// missing, e.g. an external drive that isn't connected.
  private func forgetMissingSegments() {
    guard FileManager.default.fileExists(atPath: folder.path) else { return }
    let active = Set(activeSegmentPaths())
    for path in db.segmentPaths() where !active.contains(path) {
      if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path) {
        db.deleteSegments(pathPrefix: path)
      }
    }
  }

  /// Decodes pending frames from finished segments and OCRs them, newest first.
  private func runBackfill() {
    guard !backfillRunning, !lock.withLock({ stopped }) else { return }
    backfillRunning = true
    defer { backfillRunning = false }
    db.maintainIfDue()
    let engine = TileOCREngine()
    let decoder = BackfillFrameDecoder()

    // The backlog (and redoing fast-read text) waits for full power.
    while backlogAllowed() {
      // Cached spill entries survive an unavailable volume; wait for the next scheduled retry.
      guard FileManager.default.fileExists(atPath: folder.path) else { return }
      // Back off only when live OCR is falling behind; otherwise both run side by side.
      if lock.withLock({ liveBacklog }) >= 2 {
        Thread.sleep(forTimeInterval: 0.5)
        continue
      }
      inferMissingContexts()
      if spilledCount > 0 {
        liveQueue.sync { drainSpilled(limit: 10) }
        continue
      }
      let batch = db.pendingFrames(limit: 20, excludingSegments: activeSegmentPaths())
      if batch.isEmpty {
        // Backlog done: re-read one segment of battery-time (fast) text at full quality.
        if db.requeueFastSegment(excluding: activeSegmentPaths()) { continue }
        // Then collapse long stretches where the screen didn't change (one segment at a time).
        if !holdRewrites(), let seg = db.nextSegmentToCompact(excluding: activeSegmentPaths()) {
          do {
            let removed = try IdleCompactor.compact(segmentPath: seg, folder: folder, db: db)
            if removed > 0 { NSLog("Opticon: compacted \(seg), removed \(removed) unchanged frames") }
          } catch {
            NSLog("Opticon: compacting \(seg) failed: \(error)")
            db.markCompacted(segmentPath: seg)  // don't retry forever
          }
          continue
        }
        // Then seal one that's settled into the text store (one at a time: a library that was
        // here before this moves over in the background).
        if db.sealNext(excluding: activeSegmentPaths()) { continue }
        // Then one that was sealed in an older version of the format is sealed again.
        if db.resealNext() { continue }
        // (All sealed: the index moves over to having its text only in packs, unless it's been
        // told to keep the old tables.)
        db.enterPacksIfReady()
        inferMissingContexts()
        return
      }
      for f in batch {
        guard backlogAllowed() else { return }
        indexPendingFrame(id: f.id, decoder: decoder) { image, context in
          try engine.recognize(image, context: context)
        }
      }
    }
  }

  /// Decode and commit under the rewrite lock, with recognition between them. Any rewrite during
  /// recognition invalidates the result; leave the frame pending so the next pass reads it afresh.
  func indexPendingFrame(id: Int64, decoder: BackfillFrameDecoder,
                         recognize: (CGImage, String) throws -> [TextDatabase.TextBox]) {
    autoreleasepool {
      guard backlogAllowed() else { return }
      let decoded = SegmentRewrites.withLock { () -> (TextDatabase.PendingFrame, Int, CGImage)? in
        guard let frame = db.pendingFrame(id: id) else { return nil }
        guard let image = decoder.image(for: frame, in: folder) else {
          db.markFailed(frameID: id, ifPending: frame)
          return nil
        }
        return (frame, SegmentRewrites.generation, image)
      }
      guard let (frame, generation, image) = decoded else { return }
      // (What Accessibility gave at capture, kept for this: the video has only the pixels.)
      let kept = db.keptAXText(frameID: id)
      let result = Result { Self.merged(try recognize(image, frame.segmentPath), kept) }
      SegmentRewrites.withLock {
        guard backlogAllowed(), SegmentRewrites.generation == generation else { return }
        switch result {
        case .success(let boxes): db.setText(frameID: id, boxes: boxes, ifPending: frame)
        case .failure: db.markFailed(frameID: id, ifPending: frame)
        }
      }
    }
  }

  /// Fills in app/URL for frames recorded without it (e.g. the app info read timed out) from their OCR'd
  /// menu bar and address bar. Cheap: no image work, and frames sharing text share the result.
  func inferMissingContexts() {
    var last: Int64?
    while true {
      let batch = db.framesNeedingInference(limit: 2000)
      // (The same frames again: they couldn't be written, and asking again would never end.)
      if batch.isEmpty || batch.first?.frameID == last { return }
      last = batch.first?.frameID
      // Group frames by what was inferred so each context is written once.
      var byContext: [AppContext?: [Int64]] = [:]
      for f in batch {
        byContext[ContextInference.infer(from: db.boxes(segmentID: f.segmentID, time: f.time)), default: []].append(f.frameID)
      }
      for (ctx, ids) in byContext { db.setContext(frameIDs: ids, ctx) }
    }
  }

}

extension AVAssetImageGenerator {
  /// The frame at `time`, waited for on this thread (nil if it can't be decoded, or isn't by `deadline`).
  func imageNow(at time: CMTime, deadline: DispatchTime = .distantFuture) -> CGImage? {
    final class Box: @unchecked Sendable {
      private let lock = NSLock()
      private var image: CGImage?
      func set(_ img: CGImage?) { lock.withLock { image = img } }
      func get() -> CGImage? { lock.withLock { image } }
    }
    let done = DispatchSemaphore(value: 0), box = Box()
    generateCGImageAsynchronously(for: time) { image, _, _ in
      box.set(image)
      done.signal()
    }
    if done.wait(timeout: deadline) == .timedOut {
      cancelAllCGImageGeneration()
      return nil
    }
    return box.get()
  }
}

// MARK: - Exact highlight boxes

/// Finds exactly where query words sit in a frame. The index only stores whole-line boxes, so
/// this re-reads just the lines that contain a match (tiny Vision passes) and asks Vision for each
/// word's own box, instead of guessing from character counts (wrong for proportional fonts).
enum HighlightLocator {
  /// `lines` are the frame's stored line boxes; returns normalized top-left rects. With `frame` (which
  /// frame `image` is, e.g. "segment#index"), what Vision reads of each line is kept and reused, so
  /// typing more of a query, or the results coming in, marks the same words in the same places
  /// instead of reading the lines again (and the boxes jumping as they're read a little differently).
  static func locate(in image: CGImage, lines: [TextDatabase.TextBox], terms: [String], frame: String? = nil) -> [CGRect] {
    let near = MatchWords.near(for: lines.map(\.text), terms: terms)
    let candidates = lines.filter { !MatchWords.ranges(in: $0.text, terms: terms, near: near).isEmpty }
    var out: [CGRect] = []
    for line in candidates.prefix(24) {
      // Pad the line a little so edge characters aren't clipped, staying inside the image.
      let padded = TileOCREngine.clampToUnit(line.rect.insetBy(dx: -0.01, dy: -line.rect.height * 0.6))
      let read = frame.map { cache.read(frame: $0, region: padded) { (try? self.read(image, region: padded)) ?? [] } }
        ?? (try? self.read(image, region: padded)) ?? []
      let found = words(read, region: padded, terms: terms, near: near)
      // Fall back to the estimate if Vision reads the line differently this time.
      out += found.isEmpty ? PlaybackModel.matchRects([line], terms: terms, near: near) : found
    }
    // The rest keep their estimates (they'd vanish otherwise, once these replace the rough boxes).
    out += PlaybackModel.matchRects(Array(candidates.dropFirst(24)), terms: terms, near: near)
    return out
  }

  /// The exact boxes straight away if every line to read has been read for this frame already (nil if not).
  static func locateIfRead(lines: [TextDatabase.TextBox], terms: [String], frame: String) -> [CGRect]? {
    let near = MatchWords.near(for: lines.map(\.text), terms: terms)
    let candidates = lines.filter { !MatchWords.ranges(in: $0.text, terms: terms, near: near).isEmpty }
    var out: [CGRect] = []
    for line in candidates.prefix(24) {
      let padded = TileOCREngine.clampToUnit(line.rect.insetBy(dx: -0.01, dy: -line.rect.height * 0.6))
      guard let read = cache.cached(frame: frame, region: padded) else { return nil }
      let found = words(read, region: padded, terms: terms, near: near)
      out += found.isEmpty ? PlaybackModel.matchRects([line], terms: terms, near: near) : found
    }
    out += PlaybackModel.matchRects(Array(candidates.dropFirst(24)), terms: terms, near: near)
    return out
  }

  /// What Vision read of lines, by frame and region; only the last few frames.
  private final class Cache: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [(frame: String, lines: [String: [VNRecognizedText]])] = []
    static let keep = 4

    /// (CGRect is only Hashable from macOS 15.)
    private func key(_ r: CGRect) -> String { "\(r.minX),\(r.minY),\(r.width),\(r.height)" }

    func cached(frame: String, region: CGRect) -> [VNRecognizedText]? {
      lock.withLock { frames.first { $0.frame == frame }?.lines[key(region)] }
    }

    func read(frame: String, region: CGRect, _ make: () -> [VNRecognizedText]) -> [VNRecognizedText] {
      if let hit = cached(frame: frame, region: region) { return hit }
      let read = make()
      lock.withLock {
        if let i = frames.firstIndex(where: { $0.frame == frame }) {
          frames[i].lines[key(region)] = read
        } else {
          frames.append((frame, [key(region): read]))
          if frames.count > Self.keep { frames.removeFirst() }
        }
      }
      return read
    }
  }
  private static let cache = Cache()

  /// Every match of `terms` anywhere in `image` (normalized, top-left origin), read fresh: for scenes
  /// with no stored text, like the history before the recordings.
  static func locate(in image: CGImage, terms: [String]) -> [CGRect] {
    (try? words(in: image, region: CGRect(x: 0, y: 0, width: 1, height: 1), terms: terms)) ?? []
  }

  private static func words(in image: CGImage, region: CGRect, terms: [String]) throws -> [CGRect] {
    words(try read(image, region: region), region: region, terms: terms, near: nil)
  }

  /// The text Vision reads in `region` (normalized, top-left origin).
  private static func read(_ image: CGImage, region: CGRect) throws -> [VNRecognizedText] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.regionOfInterest = CGRect(x: region.minX, y: 1 - region.maxY, width: region.width, height: region.height)
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first }
  }

  /// The boxes of the words `terms` pick out of what was read in `region`. `near` nil: decided from what's
  /// read here (see `MatchWords.near`).
  private static func words(_ read: [VNRecognizedText], region: CGRect, terms: [String], near: Int?) -> [CGRect] {
    let roi = CGRect(x: region.minX, y: 1 - region.maxY, width: region.width, height: region.height)
    let near = near ?? MatchWords.near(for: read.map(\.string), terms: terms)
    var out: [CGRect] = []
    for c in read {
      for range in MatchWords.ranges(in: c.string, terms: terms, near: near) {
        guard let box = try? c.boundingBox(for: range)?.boundingBox else { continue }
        // Relative to the region of interest, bottom-left origin → full image, top-left.
        let full = CGRect(x: roi.minX + box.minX * roi.width, y: roi.minY + box.minY * roi.height,
                          width: box.width * roi.width, height: box.height * roi.height)
        out.append(CGRect(x: full.minX, y: 1 - full.maxY, width: full.width, height: full.height))
      }
    }
    return out
  }
}

/// Which words of a line of text a search's words pick out, for the yellow boxes on a frame.
enum MatchWords {
  /// Words that are everywhere on a page and say nothing alone (short "nob" or "api" isn't one): see `ranges`.
  static let small: Set<String> = [
    "a", "an", "the", "to", "of", "in", "on", "at", "by", "as", "is", "it", "be", "or", "and", "not", "no", "for", "but",
    "if", "so", "do", "we", "he", "she", "me", "my", "us", "am", "are", "was", "has", "had", "his", "her", "its", "our",
    "you", "all", "any", "can", "did", "get", "him", "how", "may", "new", "now", "one", "out", "see", "two", "who", "up",
    "that", "this", "with", "from", "have", "what", "when", "will", "your", "they", "them", "then", "than", "been", "were",
  ]

  /// The words of `text` to mark (each whole word, as a range of `text`). A word matches a query word
  /// that it starts with, as in the index ("or" finds "order", not "for" or "Color").
  ///
  /// In a query of several words the small ones (`small`) are held to more, since every "the" and "to" on a page
  /// says nothing: a small word must be that very word (not "today" for "to"), and with `near` it's only marked where at least that many different
  /// words of the query are close by, itself included (the phrase, or most of it, in whatever order and
  /// with a word or two between). `near` 0: wherever it is.
  static func ranges(in text: String, terms: [String], near: Int) -> [Range<String.Index>] {
    let words = words(of: text, terms: terms)
    let close = closeBy(words, terms: terms)
    return words.indices.compactMap { n in
      let marked = words[n].terms.contains { p in !isSmall(p, of: terms) || near <= 1 || close[n] >= near }
      return marked ? words[n].range : nil
    }
  }

  /// The `near` to mark these lines with: two thirds of the most of the query's words found close
  /// together anywhere in them (so the phrase itself is marked where it's there, and not every pair of
  /// its words elsewhere). 0 if its small words are never near another: then every match is marked, so
  /// something always is.
  static func near(for texts: [String], terms: [String]) -> Int {
    var most = 0
    for text in texts {
      let words = words(of: text, terms: terms)
      for (n, count) in closeBy(words, terms: terms).enumerated()
      where words[n].terms.contains(where: { isSmall($0, of: terms) }) { most = max(most, count) }
    }
    return most < 2 ? 0 : max(2, (most * 2 + 2) / 3)
  }

  /// The most different query words found close together in `text` (0 if none of them is there).
  static func gathered(in text: String, terms: [String]) -> Int {
    closeBy(words(of: text, terms: terms), terms: terms).max() ?? 0
  }

  private static func isSmall(_ p: Int, of terms: [String]) -> Bool {
    small.contains(terms[p]) && Set(terms).count > 1
  }

  /// The words, and which of the query's words (by place in it) each one matches.
  private static func words(of text: String, terms: [String]) -> [(range: Range<String.Index>, terms: [Int])] {
    let wanted = terms.map(folded)
    var out: [(range: Range<String.Index>, terms: [Int])] = []
    var i = text.startIndex
    while i < text.endIndex {
      guard text[i].isLetter || text[i].isNumber else { i = text.index(after: i); continue }
      var end = i
      while end < text.endIndex, text[end].isLetter || text[end].isNumber { end = text.index(after: end) }
      let word = folded(String(text[i..<end]))
      out.append((i..<end, wanted.indices.filter { p in
        isSmall(p, of: terms) ? word == wanted[p] : word.hasPrefix(wanted[p])
      }))
      i = end
    }
    return out
  }

  /// For each word: how many different words of the query are within reach of it in the line (as many
  /// words either side as the query has different words, and one more), itself included.
  private static func closeBy(_ words: [(range: Range<String.Index>, terms: [Int])], terms: [String]) -> [Int] {
    let reach = Set(terms).count + 1
    return words.indices.map { n in
      guard !words[n].terms.isEmpty else { return 0 }
      var found = Set<String>()
      for m in max(0, n - reach)...min(words.count - 1, n + reach) { for p in words[m].terms { found.insert(terms[p]) } }
      return found.count
    }
  }

  private static func folded(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
  }
}

// MARK: - Text from a selected region

enum SelectionText {
  /// OCRs `region` (normalized, top-left) of `image` and returns its text in reading order,
  /// one line per row of text.
  ///
  /// Vision's accurate reader sometimes drops a whole line, depending on the exact crop: a box drawn tight around a
  /// long line with no spaces (a recovery code: words joined by hyphens) read as nothing at all, and the same box a
  /// few pixels different read it whole. So it's read twice, as selected and enlarged 2×, keeping the one with more
  /// lines; if neither finds anything, again with a margin around the box (keeping only the text centred inside it).
  static func read(_ image: CGImage, region: CGRect) -> String {
    let r = TileOCREngine.clampToUnit(region)
    let W = CGFloat(image.width), H = CGFloat(image.height)
    let box = CGRect(x: r.minX * W, y: r.minY * H, width: r.width * W, height: r.height * H)
    guard box.width >= 1, box.height >= 1 else { return "" }
    // (Enlarging a big region adds time and nothing else.)
    let zoom: CGFloat = max(box.width, box.height) <= 2000 ? 2 : 1
    let tries: [(margin: CGFloat, zoom: CGFloat)] = (zoom == 1 ? [(0, 1)] : [(0, 1), (0, zoom)]) + [(0.25, zoom), (0.5, zoom)]
    var best = ""
    for (margin, zoom) in tries {
      if margin > 0, !best.isEmpty { break }
      let text = read(image, box: box, margin: margin * box.height, zoom: zoom)
      // (More lines read wins; otherwise the first: the enlarged reading sometimes adds a stray letter at the end.)
      if lines(text) > lines(best) { best = text }
    }
    return best
  }

  private static func lines(_ text: String) -> Int { text.isEmpty ? 0 : text.split(separator: "\n").count }

  /// One reading of `box` (pixels, top-left) of `image`, cropped with `margin` pixels around it and scaled by `zoom`.
  private static func read(_ image: CGImage, box: CGRect, margin: CGFloat, zoom: CGFloat) -> String {
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let area = box.insetBy(dx: -margin, dy: -margin).intersection(bounds).integral
    guard var crop = image.cropping(to: area) else { return "" }
    if zoom != 1 {
      let w = Int(CGFloat(crop.width) * zoom), h = Int(CGFloat(crop.height) * zoom)
      guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return "" }
      ctx.interpolationQuality = .high
      ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
      guard let scaled = ctx.makeImage() else { return "" }
      crop = scaled
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true  // it's going on the clipboard: favor clean text over speed
    guard (try? VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])) != nil else { return "" }
    // The selection within the crop, normalized, top-left.
    let inside = CGRect(x: (box.minX - area.minX) / area.width, y: (box.minY - area.minY) / area.height,
                        width: box.width / area.width, height: box.height / area.height)
    let items = (request.results ?? []).compactMap { obs -> (text: String, box: CGRect)? in
      guard let t = obs.topCandidates(1).first?.string else { return nil }
      // Bottom-left origin → top-left.
      let b = obs.boundingBox
      let r = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
      // (With a margin, only what's centred in the selection.)
      guard margin == 0 || inside.contains(CGPoint(x: r.midX, y: r.midY)) else { return nil }
      return (t, r)
    }
    // Group observations into rows (overlapping vertically), then left to right.
    var rows: [[(text: String, box: CGRect)]] = []
    for item in items.sorted(by: { $0.box.midY < $1.box.midY }) {
      if let i = rows.firstIndex(where: { row in
        let ref = row[0].box
        return abs(ref.midY - item.box.midY) < min(ref.height, item.box.height) * 0.5
      }) {
        rows[i].append(item)
      } else {
        rows.append([item])
      }
    }
    return rows
      .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
      .joined(separator: "\n")
  }
}

// MARK: - On-demand Vision work for the UI

/// Runs UI-triggered Vision work (highlight boxes, Copy Text) one at a time on its own queue,
/// never on Swift's shared cooperative pool: Vision calls block, and a burst of them (one per
/// frame while scrubbing) used to fill that pool and stall everything else in the app.
/// A newer request with the same key makes queued older ones skip.
final class VisionWorker: @unchecked Sendable {
  static let shared = VisionWorker()
  private let queue = DispatchQueue(label: "opticon.vision.ui", qos: .userInitiated, autoreleaseFrequency: .workItem)
  private let lock = NSLock()
  private var latest: [String: Int] = [:]

  /// Returns nil if superseded before it started, or if it took longer than `timeout`.
  func run<T: Sendable>(key: String, timeout: TimeInterval = 8, _ work: @escaping @Sendable () -> T) async -> T? {
    let generation = lock.withLock { () -> Int in
      latest[key, default: 0] += 1
      return latest[key]!
    }
    return await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        guard lock.withLock({ latest[key] == generation }) else {
          if once.claim() { c.resume(returning: nil) }
          return
        }
        let value = work()
        if once.claim() { c.resume(returning: value) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }
}
