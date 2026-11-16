import AVFoundation
import Foundation
import SoundAnalysis

/// A stretch of one kind of sound one source was hearing (`sounds` in the database): music, speech,
/// laughter, typing, a dog barking… (the names are SoundAnalysis's: "music", "speech", "laughter", "typing",
/// "dog_bark", …).
struct SoundSpan: Sendable, Equatable {
  var start: TimeInterval
  var end: TimeInterval
  var source: Caption.Source
  var label: String
  /// The most sure the classifier was of it, over the stretch (0–1).
  var confidence: Double
}

/// Works out what one source is hearing as its audio comes in, with SoundAnalysis's built-in classifier (on
/// the device, about 300 kinds of sound), and joins its readings into stretches: `onSpans` gets each stretch
/// once it's over. A reading is every ~3 seconds (the classifier's own window, no overlap): about 10 seconds
/// of CPU per hour of audio.
///
/// Every kind of sound heard with at least `threshold` confidence counts, so one stretch can be music and
/// speech at once (a song with singing, talk over a soundtrack). Silence isn't kept: it's what's left.
final class SoundClassifier: @unchecked Sendable {
  let source: Caption.Source
  /// Called on the classifier's own queue with stretches that have ended.
  var onSpans: (@Sendable ([SoundSpan]) -> Void)?

  static let threshold = 0.5
  /// The most kinds of sound kept from one reading.
  static let perReading = 3
  static let ignored: Set<String> = ["silence"]
  /// Readings of the same kind this close together are one stretch (one missed reading is bridged).
  static let joinGap: TimeInterval = 4
  /// A stretch this long is stored and a new one started, so a long one (an album) doesn't wait to the end.
  static let maxSpan: TimeInterval = 300
  /// The stream's clock and the samples analyzed can differ by this much before a new stream starts.
  static let maxDrift: TimeInterval = 0.25

  private let queue: DispatchQueue
  private var analyzer: SNAudioStreamAnalyzer?
  private var format: AVAudioFormat?
  /// The wall-clock time of the current stream's first sample, and how many samples it's had.
  private var origin: TimeInterval = 0
  private var frames: AVAudioFramePosition = 0
  private let readings = Readings()
  /// Each kind of sound's stretch so far.
  private var open: [String: SoundSpan] = [:]

  init(source: Caption.Source) {
    self.source = source
    queue = DispatchQueue(label: "opticon.sounds.\(source.rawValue)", qos: .utility)
  }

  func append(_ buffer: AVAudioPCMBuffer, at time: Date) {
    let t = time.timeIntervalSince1970
    queue.async { [self] in
      if let format, analyzer != nil {
        let expected = origin + Double(frames) / format.sampleRate
        if format != buffer.format || abs(t - expected) > Self.maxDrift { endStream() }
      }
      if analyzer == nil, !startStream(format: buffer.format, at: t) { return }
      analyzer?.analyze(buffer, atAudioFramePosition: frames)
      frames += AVAudioFramePosition(buffer.frameLength)
      take(readings.drain())
    }
  }

  /// Finishes the last reading and stores every stretch (the capture stopped, or went quiet).
  func flush() {
    queue.async { [self] in endStream() }
  }

  /// Drops what hasn't been stored (a private window, a pause).
  func discard() {
    queue.async { [self] in
      analyzer = nil
      _ = readings.drain()
      open.removeAll()
    }
  }

  /// Blocks until everything appended so far is analyzed (tests).
  func waitUntilDone() { queue.sync {} }

  private func startStream(format: AVAudioFormat, at t: TimeInterval) -> Bool {
    do {
      let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
      request.overlapFactor = 0
      let a = SNAudioStreamAnalyzer(format: format)
      try a.add(request, withObserver: readings)
      analyzer = a
      self.format = format
      origin = t
      frames = 0
      return true
    } catch {
      NSLog("Opticon: couldn't classify \(source.rawValue) sound (\(error))")
      return false
    }
  }

  private func endStream() {
    analyzer?.completeAnalysis()
    analyzer = nil
    take(readings.drain())
    close(open.keys.sorted())
  }

  /// Adds readings (times are from the stream's start) to the stretches, storing the ones that ended.
  private func take(_ new: [Readings.Reading]) {
    for r in new {
      let start = origin + r.start, end = origin + r.end
      let heard = r.labels.filter { $0.confidence >= Self.threshold && !Self.ignored.contains($0.label) }
        .sorted { $0.confidence > $1.confidence }.prefix(Self.perReading)
      // Kinds not heard for a while are over.
      close(open.values.filter { span in start - span.end > Self.joinGap && !heard.contains { $0.label == span.label } }.map(\.label))
      for h in heard {
        if var s = open[h.label], start - s.end <= Self.joinGap {
          s.end = end
          s.confidence = max(s.confidence, h.confidence)
          open[h.label] = s
          if s.end - s.start >= Self.maxSpan { close([h.label]) }
        } else {
          close([h.label])
          open[h.label] = SoundSpan(start: start, end: end, source: source, label: h.label, confidence: h.confidence)
        }
      }
    }
  }

  private func close(_ labels: [String]) {
    let done = labels.compactMap { open.removeValue(forKey: $0) }
    if !done.isEmpty { onSpans?(done.sorted { $0.start < $1.start }) }
  }

  /// Collects the classifier's readings as it makes them (on whatever thread it calls back on).
  private final class Readings: NSObject, SNResultsObserving, @unchecked Sendable {
    struct Reading { var start: Double; var end: Double; var labels: [(label: String, confidence: Double)] }
    private let lock = NSLock()
    private var pending: [Reading] = []

    func request(_ request: SNRequest, didProduce result: SNResult) {
      guard let r = result as? SNClassificationResult else { return }
      let reading = Reading(start: r.timeRange.start.seconds, end: r.timeRange.end.seconds,
                            labels: r.classifications.prefix(10).map { ($0.identifier, $0.confidence) })
      lock.withLock { pending.append(reading) }
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
      NSLog("Opticon: sound classification failed (\(error))")
    }

    func drain() -> [Reading] { lock.withLock { defer { pending.removeAll() }; return pending } }
  }
}
