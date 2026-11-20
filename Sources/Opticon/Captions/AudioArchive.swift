import AVFoundation
import Foundation

/// Keeps the raw audio that captions are made from (Settings › "Keep raw audio", off by default;
/// for testing, e.g. working on the echo filter). AAC at 16 kHz mono, 32 kbit/s (about 14 MB an
/// hour, the rate captions and the echo filter work at), one stream per source:
///
///   <storage>/Audio/<yyyy-MM-dd>/<unix ms of first sample>-<system|microphone>.aac
///
/// The name is the wall-clock time of the file's first sample (as decoded: see encoderDelay), the same clock captions use, so a
/// microphone file and a system file can be lined up sample for sample. A new file starts every
/// two minutes and whenever the stream jumps in time (a gap), so each file is continuous.
///
/// The files are ADTS (each AAC packet with a small header of its own), so one that wasn't closed
/// (a crash) can still be read up to where it was cut off: a CAF or M4A can't be read at all until
/// it's closed, as its packet table is written last. A crash loses what AVAudioFile hadn't written
/// yet (it writes about 32 KB, 8 s, at a time) and what's held back below. Older libraries also have
/// lossless .caf files (ALAC, at the capture's rate); they're read and deleted the same way.
final class AudioArchive: @unchecked Sendable {
  let source: Caption.Source
  private let folder: () -> URL?
  private let queue: DispatchQueue
  private let acceptingLock = NSLock()
  private var accepting = false
  private var file: AVAudioFile?
  private var fileStart: TimeInterval = 0
  /// Frames at `sampleRate` written to the open file.
  private var framesWritten: AVAudioFramePosition = 0
  private var inputFormat: AVAudioFormat?
  private var resampler: AVAudioConverter?
  /// Audio is held back this long before it's written, so when recording stops being allowed (a
  /// private window, a pause; noticed within a couple of seconds) just that audio can be dropped.
  private var held: [(buffer: AVAudioPCMBuffer, time: TimeInterval)] = []
  static let holdBack: TimeInterval = 4

  static let maxFileLength: TimeInterval = 120
  /// The stream's clock and the samples written can differ by this much before a new file starts.
  static let maxDrift: TimeInterval = 0.25

  static let sampleRate: Double = 16000
  static let bitRate = 32000
  static let fileExtension = "aac"
  /// The AAC encoder's delay (its priming): a file decodes to this many samples of silence before the
  /// first one given to it, and ADTS has nowhere to say so. A file's name is the time of its first
  /// decoded sample, this much before the first one captured, so it still lines up sample for sample.
  static let encoderDelay: TimeInterval = 2112 / 16000
  private static let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                               channels: 1, interleaved: false)!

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
    if file != nil {
      let expected = fileStart + Double(framesWritten) / Self.sampleRate
      if abs(t - expected) > Self.maxDrift || t - fileStart >= Self.maxFileLength || inputFormat != buffer.format {
        closeFile()
      }
    }
    if file == nil { open(in: base, format: buffer.format, start: t) }
    guard file != nil, let pcm = resample(buffer, end: false) else { return }
    append(pcm)
  }

  private func append(_ pcm: AVAudioPCMBuffer) {
    guard let file else { return }
    do {
      try file.write(from: pcm)
      framesWritten += AVAudioFramePosition(pcm.frameLength)
    } catch {
      NSLog("Opticon: couldn't write audio (\(error))")
      self.file = nil
      resampler = nil
      inputFormat = nil
      framesWritten = 0
    }
  }

  private func open(in base: URL, format: AVAudioFormat, start: TimeInterval) {
    let day = base.appendingPathComponent(SegmentFormat.dayFormatter.string(from: Date(timeIntervalSince1970: start)))
    try? FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let url = day.appendingPathComponent(
      "\(Int64(((start - Self.encoderDelay) * 1000).rounded()))-\(source.rawValue).\(Self.fileExtension)")
    guard let resampler = AVAudioConverter(from: format, to: Self.pcmFormat) else {
      NSLog("Opticon: can't convert \(format) audio to 16 kHz")
      return
    }
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: Self.sampleRate,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: Self.bitRate,
    ]
    do {
      // The extension makes it ADTS.
      file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    } catch {
      NSLog("Opticon: couldn't create \(url.lastPathComponent) (\(error))")
      return
    }
    self.resampler = resampler
    inputFormat = format
    fileStart = start
    framesWritten = 0
  }

  /// The buffer at 16 kHz mono (nil if nothing came out yet). `end` drains what the resampler holds.
  private func resample(_ buffer: AVAudioPCMBuffer?, end: Bool) -> AVAudioPCMBuffer? {
    guard let resampler else { return nil }
    let frames = buffer.map { Double($0.frameLength) * Self.sampleRate / $0.format.sampleRate } ?? 0
    guard let out = AVAudioPCMBuffer(pcmFormat: Self.pcmFormat, frameCapacity: AVAudioFrameCount(frames) + 1024) else { return nil }
    var given = false
    var error: NSError?
    _ = resampler.convert(to: out, error: &error) { _, status in
      if !given, let buffer { given = true; status.pointee = .haveData; return buffer }
      status.pointee = end ? .endOfStream : .noDataNow
      return nil
    }
    if let error { NSLog("Opticon: couldn't resample audio (\(error))") }
    return out.frameLength > 0 ? out : nil
  }

  private func closeFile() {
    // What the resampler still holds goes in before the file ends.
    if file != nil, let tail = resample(nil, end: true) { append(tail) }
    file = nil  // AVAudioFile finishes the file when released
    resampler = nil
    inputFormat = nil
    framesWritten = 0
  }

  // MARK: Deleting

  /// Start time and source from a file name, e.g. "1762375471123-system.aac" (or an older ".caf").
  static func parse(_ name: String) -> (start: TimeInterval, source: Caption.Source)? {
    guard name.hasSuffix(".aac") || name.hasSuffix(".caf") else { return nil }
    let parts = name.dropLast(4).split(separator: "-", maxSplits: 1)
    guard parts.count == 2, let ms = Int64(parts[0]), let src = Caption.Source(rawValue: String(parts[1])) else { return nil }
    return (Double(ms) / 1000, src)
  }

  /// Deletes every kept audio file that overlaps `lo...hi` (whole files: audio isn't trimmed).
  static func delete(from lo: TimeInterval, to hi: TimeInterval, in storage: URL) throws {
    let fm = FileManager.default
    let base = folder(in: storage)
    guard fm.fileExists(atPath: base.path) else { return }
    // (Only the day folders: anything else there, like the .DS_Store Finder leaves, isn't a folder to look in.)
    for day in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
    where SegmentFormat.dayFormatter.date(from: day.lastPathComponent) != nil {
      for f in try fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil) {
        // (Files at most maxFileLength long that start before that ended before the range: not opened to see.)
        guard let (start, _) = parse(f.lastPathComponent), start <= hi, start + maxFileLength >= lo else { continue }
        // Upper bound on the length without opening it: files are at most maxFileLength long.
        let length = (try? AVAudioFile(forReading: f)).map { Double($0.length) / $0.fileFormat.sampleRate }
          ?? maxFileLength
        if start + length >= lo { try fm.removeItem(at: f) }
      }
      if (try? fm.contentsOfDirectory(atPath: day.path))?.isEmpty == true { try? fm.removeItem(at: day) }
    }
  }
}
