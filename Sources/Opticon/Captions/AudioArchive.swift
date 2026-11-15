import AVFoundation
import Foundation

/// Keeps the raw audio that captions are made from (Settings › "Keep raw audio", off by default;
/// for testing, e.g. working on the echo filter). Lossless (ALAC) files, one stream per source:
///
///   <storage>/Audio/<yyyy-MM-dd>/<unix ms of first sample>-<system|microphone>.caf
///
/// The name is the wall-clock time of the file's first sample, the same clock captions use, so a
/// microphone file and a system file can be lined up sample for sample. A new file starts every
/// two minutes and whenever the stream jumps in time (a gap), so each file is continuous. A file
/// can't be read until it's closed, so a crash loses at most the last two minutes.
final class AudioArchive: @unchecked Sendable {
  let source: Caption.Source
  private let folder: () -> URL?
  private let queue: DispatchQueue
  private let acceptingLock = NSLock()
  private var accepting = false
  private var file: AVAudioFile?
  private var fileStart: TimeInterval = 0
  private var framesWritten: AVAudioFramePosition = 0
  /// Audio is held back this long before it's written, so when recording stops being allowed (a
  /// private window, a pause; noticed within a couple of seconds) just that audio can be dropped.
  private var held: [(buffer: AVAudioPCMBuffer, time: TimeInterval)] = []
  static let holdBack: TimeInterval = 4

  static let maxFileLength: TimeInterval = 120
  /// The stream's clock and the samples written can differ by this much before a new file starts.
  static let maxDrift: TimeInterval = 0.25

  /// `folder` is the Audio folder, or nil while keeping audio is off.
  init(source: Caption.Source, folder: @escaping () -> URL?) {
    self.source = source
    self.folder = folder
    queue = DispatchQueue(label: "opticon.audio.archive.\(source.rawValue)", qos: .utility)
  }

  static func folder(in storage: URL) -> URL { storage.appendingPathComponent("Audio", isDirectory: true) }

  func append(_ buffer: AVAudioPCMBuffer, at time: Date) {
    // The common disabled case must not queue or retain a buffer. On the transition to disabled,
    // clear anything held from the previous setting and close its file exactly once.
    guard folder() != nil else {
      let wasAccepting = acceptingLock.withLock { () -> Bool in
        let previous = accepting
        accepting = false
        return previous
      }
      if wasAccepting { discard() }
      return
    }
    acceptingLock.withLock { accepting = true }
    queue.async { [self] in
      guard folder() != nil else { held.removeAll(); closeFile(); return }
      held.append((buffer, time.timeIntervalSince1970))
      let cutoff = Date().timeIntervalSince1970 - Self.holdBack
      while let first = held.first, first.time < cutoff {
        held.removeFirst()
        write(first.buffer, at: first.time)
      }
    }
  }

  /// Blocks until everything appended so far is written (tests).
  func waitUntilWritten() { queue.sync {} }

  /// Writes what's held back and closes the file (the capture stopped).
  func close() {
    queue.async { [self] in
      for h in held { write(h.buffer, at: h.time) }
      held.removeAll()
      closeFile()
    }
  }

  /// Drops the audio held back (it fell in a stretch that mustn't be kept) and closes the file;
  /// what was written before stays.
  func discard() {
    queue.async { [self] in
      if !held.isEmpty { NSLog("Opticon: dropped \(held.count) held-back \(source.rawValue) audio buffers (recording not allowed)") }
      held.removeAll()
      closeFile()
    }
  }

  private func write(_ buffer: AVAudioPCMBuffer, at t: TimeInterval) {
    guard let base = folder() else {
      closeFile()
      return
    }
    let rate = buffer.format.sampleRate
    if let f = file {
      let expected = fileStart + Double(framesWritten) / rate
      if abs(t - expected) > Self.maxDrift || t - fileStart >= Self.maxFileLength || f.processingFormat != buffer.format {
        closeFile()
      }
    }
    if file == nil { open(in: base, format: buffer.format, start: t) }
    guard let file else { return }
    do {
      try file.write(from: buffer)
      framesWritten += AVAudioFramePosition(buffer.frameLength)
    } catch {
      NSLog("Opticon: couldn't write audio (\(error))")
      closeFile()
    }
  }

  private func open(in base: URL, format: AVAudioFormat, start: TimeInterval) {
    let day = base.appendingPathComponent(SegmentFormat.dayFormatter.string(from: Date(timeIntervalSince1970: start)))
    try? FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let url = day.appendingPathComponent("\(Int64((start * 1000).rounded()))-\(source.rawValue).caf")
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatAppleLossless,
      AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount,
      AVEncoderBitDepthHintKey: 16,
    ]
    do {
      file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: format.commonFormat,
                             interleaved: format.isInterleaved)
      fileStart = start
      framesWritten = 0
    } catch {
      NSLog("Opticon: couldn't create \(url.lastPathComponent) (\(error))")
    }
  }

  private func closeFile() {
    file = nil  // AVAudioFile finishes the file when released
    framesWritten = 0
  }

  // MARK: Deleting

  /// Start time and source from a file name, e.g. "1762375471123-system.caf".
  static func parse(_ name: String) -> (start: TimeInterval, source: Caption.Source)? {
    guard name.hasSuffix(".caf") else { return nil }
    let parts = name.dropLast(4).split(separator: "-", maxSplits: 1)
    guard parts.count == 2, let ms = Int64(parts[0]), let src = Caption.Source(rawValue: String(parts[1])) else { return nil }
    return (Double(ms) / 1000, src)
  }

  /// Deletes every kept audio file that overlaps `lo...hi` (whole files: audio isn't trimmed).
  static func delete(from lo: TimeInterval, to hi: TimeInterval, in storage: URL) throws {
    let fm = FileManager.default
    let base = folder(in: storage)
    guard fm.fileExists(atPath: base.path) else { return }
    for day in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
      for f in try fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil) {
        guard let (start, _) = parse(f.lastPathComponent), start <= hi else { continue }
        // Upper bound on the length without opening it: files are at most maxFileLength long.
        let length = (try? AVAudioFile(forReading: f)).map { Double($0.length) / $0.fileFormat.sampleRate }
          ?? maxFileLength
        if start + length >= lo { try fm.removeItem(at: f) }
      }
      if (try? fm.contentsOfDirectory(atPath: day.path))?.isEmpty == true { try? fm.removeItem(at: day) }
    }
  }
}
