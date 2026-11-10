import AVFoundation
import CoreMedia
import Foundation
import Speech

/// Apple's newer on-device speech model (SpeechAnalyzer with SpeechTranscriber, macOS 26 and later):
/// built for long-form, conversational and far-field speech (meetings, videos), and much better at it
/// than `SFSpeechRecognizer`'s on-device dictation model. Used for captions whenever it supports the
/// language: its model is downloaded automatically the first time it's needed (in the background;
/// Settings › Speech recognition shows the progress). Until then, and where it isn't available,
/// captions use `SFSpeechRecognizer` as before.
@available(macOS 26, *)
final class ModernSpeech: @unchecked Sendable {
  static let shared = ModernSpeech()

  private enum State {
    case unknown
    /// Checking whether the model is on this Mac, or downloading it.
    case preparing
    case ready(Locale)
    /// Not for this language or Mac, or the download failed: check again after this.
    case unavailable(retryAfter: Date)
  }

  /// Whether the newer model can be used for a language, for Settings.
  enum Availability: Equatable {
    case unsupported             // not for this language (or this Mac)
    case notDownloaded(Locale)   // supported; its model can be downloaded
    case downloading(Locale)     // being downloaded (from here or by another app)
    case installed(Locale)
  }

  private let lock = NSLock()
  private var states: [String: State] = [:]
  /// Downloads under way, by supported locale identifier, and how far along each is (0…1).
  private var downloads: [String: Task<Void, Error>] = [:]
  private var progress: [String: Double] = [:]

  /// The words in `buffers` (times from the start of the first buffer), or nil when the new model
  /// can't be used for `locale` (yet): the caller falls back to the older recognizer. Blocks until
  /// done; call it off the main thread.
  func words(_ buffers: [AVAudioPCMBuffer], locale: Locale) -> [CaptionTranscriber.Word]? {
    guard !buffers.isEmpty, let ready = readyLocale(for: locale) else { return nil }
    let box = ResultBox()
    let done = DispatchSemaphore(value: 0)
    let input = UncheckedBuffers(buffers: buffers)
    let task = Task.detached(priority: .utility) {
      do {
        box.set(try await Self.transcribe(input.buffers, locale: ready))
      } catch {
        NSLog("Opticon: SpeechAnalyzer failed: \(error)")
      }
      done.signal()
    }
    if done.wait(timeout: .now() + 120) == .timedOut {
      task.cancel()
      NSLog("Opticon: SpeechAnalyzer timed out")
      return nil
    }
    return box.get()
  }

  /// The supported locale to transcribe `locale` with, if its model is ready. Otherwise starts
  /// getting it ready (once) and returns nil for now.
  private func readyLocale(for locale: Locale) -> Locale? {
    let key = locale.identifier
    let start: Bool = lock.withLock {
      switch states[key] ?? .unknown {
      case .ready: return false
      case .preparing: return false
      case .unavailable(let after) where after > Date(): return false
      default:
        states[key] = .preparing
        return true
      }
    }
    if start { Task.detached(priority: .utility) { await self.prepare(locale) } }
    return lock.withLock {
      if case .ready(let l) = states[key] { return l }
      return nil
    }
  }

  /// Uses the model, downloading it first if it isn't on this Mac.
  private func prepare(_ locale: Locale) async {
    let key = locale.identifier
    switch await availability(for: locale) {
    case .installed(let supported):
      NSLog("Opticon: captions use SpeechTranscriber (\(supported.identifier))")
      lock.withLock { states[key] = .ready(supported) }
    case .unsupported:
      lock.withLock { states[key] = .unavailable(retryAfter: Date().addingTimeInterval(24 * 3600)) }
    case .notDownloaded, .downloading:
      do {
        try await download(for: locale)
      } catch {
        NSLog("Opticon: couldn't download the SpeechTranscriber model: \(error)")
        lock.withLock { states[key] = .unavailable(retryAfter: Date().addingTimeInterval(3600)) }
      }
    }
  }

  /// Whether the newer model can be used for `locale`, and whether it's on this Mac.
  func availability(for locale: Locale) async -> Availability {
    guard SpeechTranscriber.isAvailable,
      let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
    else { return .unsupported }
    switch await AssetInventory.status(forModules: [Self.module(supported)]) {
    case .installed: return .installed(supported)
    case .downloading: return .downloading(supported)
    case .supported: return .notDownloaded(supported)
    default: return .unsupported
    }
  }

  /// How far along this app's download of `locale`'s model is (0…1), or nil if it isn't downloading it.
  func downloadProgress(for locale: Locale) -> Double? {
    lock.withLock { progress[locale.identifier] }
  }

  /// Downloads the model for `locale` (once: callers while it's under way wait for the same download);
  /// captions use it from the next chunk on.
  func download(for locale: Locale) async throws {
    let key = locale.identifier
    let task: Task<Void, Error> = lock.withLock {
      if let running = downloads[key] { return running }
      progress[key] = 0
      let t = Task.detached(priority: .utility) { [self] in
        defer { lock.withLock { downloads[key] = nil; progress[key] = nil } }
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return }
        NSLog("Opticon: downloading the SpeechTranscriber model for \(supported.identifier)")
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [Self.module(supported)]) {
          let p = request.progress
          let watcher = Task {
            while !Task.isCancelled {
              lock.withLock { progress[key] = p.fractionCompleted }
              try? await Task.sleep(for: .milliseconds(200))
            }
          }
          defer { watcher.cancel() }
          try await request.downloadAndInstall()
        }
        NSLog("Opticon: downloaded the SpeechTranscriber model; captions use it (\(supported.identifier))")
        lock.withLock { states[key] = .ready(supported) }
      }
      downloads[key] = t
      return t
    }
    try await task.value
  }

  private static func module(_ locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
  }

  /// Runs one chunk of audio through a fresh analyzer and collects its final results as words.
  private static func transcribe(_ buffers: [AVAudioPCMBuffer], locale: Locale) async throws -> [CaptionTranscriber.Word] {
    let module = module(locale)
    // Keep the model loaded between chunks (captions come a chunk at a time).
    let analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .utility, modelRetention: .processLifetime))
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: buffers[0].format)
    else { return [] }
    let audio = convert(buffers, to: format)
    let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
    for b in audio { input.yield(AnalyzerInput(buffer: b)) }
    input.finish()
    let collector = Task {
      var results: [SpeechTranscriber.Result] = []
      for try await r in module.results where r.isFinal { results.append(r) }
      return results
    }
    if let end = try await analyzer.analyzeSequence(stream) {
      try await analyzer.finalizeAndFinish(through: end)
    } else {
      await analyzer.cancelAndFinishNow()
    }
    return words(in: try await collector.value)
  }

  /// Words from results' text: a new word starts at whitespace; a piece without it (punctuation, or
  /// the rest of a word) joins the word before. Each word spans its pieces' audio time ranges.
  static func words(in results: [SpeechTranscriber.Result]) -> [CaptionTranscriber.Word] {
    var out: [CaptionTranscriber.Word] = []
    for r in results {
      var startsWord = true
      for run in r.text.runs {
        let piece = String(r.text[run.range].characters)
        if piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          startsWord = true
          continue
        }
        let newWord = startsWord || piece.first?.isWhitespace == true || out.isEmpty
        let text = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = run.audioTimeRange
        if newWord {
          let start = range.map { $0.start.seconds } ?? (out.last.map { $0.start + $0.duration } ?? 0)
          let duration = range.map { $0.duration.seconds } ?? 0
          out.append((text: text, start: start, duration: duration))
        } else {
          let last = out[out.count - 1]
          let end = range.map { ($0.start + $0.duration).seconds } ?? last.start + last.duration
          out[out.count - 1] = (text: last.text + text, start: last.start, duration: max(last.duration, end - last.start))
        }
        startsWord = piece.last?.isWhitespace == true
      }
    }
    return out
  }

  /// Buffers (any format) in `format`, the analyzer's.
  private static func convert(_ buffers: [AVAudioPCMBuffer], to format: AVAudioFormat) -> [AVAudioPCMBuffer] {
    guard let first = buffers.first else { return [] }
    if first.format == format { return buffers }
    guard let converter = AVAudioConverter(from: first.format, to: format) else { return [] }
    converter.downmix = true
    var out: [AVAudioPCMBuffer] = []
    var queue = buffers[...]
    let ratio = format.sampleRate / first.format.sampleRate
    while true {
      let capacity = AVAudioFrameCount(Double(queue.first?.frameLength ?? 4096) * ratio) + 1024
      guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { break }
      var err: NSError?
      let status = converter.convert(to: buf, error: &err) { _, inputStatus in
        guard let next = queue.popFirst() else {
          inputStatus.pointee = .endOfStream
          return nil
        }
        inputStatus.pointee = .haveData
        return next
      }
      if buf.frameLength > 0 { out.append(buf) }
      if status == .endOfStream || status == .error || (status == .inputRanDry && queue.isEmpty) { break }
    }
    return out
  }

  private final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [CaptionTranscriber.Word]?
    func set(_ v: [CaptionTranscriber.Word]) { lock.withLock { value = v } }
    func get() -> [CaptionTranscriber.Word]? { lock.withLock { value } }
  }

  /// The chunk's buffers, handed to the analysis task (they aren't touched anywhere else meanwhile).
  private struct UncheckedBuffers: @unchecked Sendable { let buffers: [AVAudioPCMBuffer] }
}
