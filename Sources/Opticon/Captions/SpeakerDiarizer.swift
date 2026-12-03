import Accelerate
import AVFoundation
import CoreML
import Foundation

/// Who spoke when, in a chunk of captioned audio: pyannote's speaker-diarization-community-1 pipeline,
/// as converted to Core ML by Fluid Inference (`Resources/Diarization`).
///
/// 1. **Segmentation.** 10 s windows (half overlapping when the chunk is longer) go through a small
///    model that says, every ~17 ms, which of up to 3 speakers *local to that window* is talking (two
///    at once included).
/// 2. **Embeddings.** Each local speaker with enough speech of their own (not overlapped) gets a voice
///    embedding from WeSpeaker ResNet34 (on the Neural Engine), over just those frames, mapped through
///    the pipeline's x-vector and PLDA transforms, where same and different voices separate well.
/// 3. **Within the chunk.** Local speakers from overlapping windows whose voices match are joined
///    (two speakers of one window never are), which gives the chunk's speakers and their activity.
///
/// Matching the chunk's speakers to the voices heard before is `SpeakerTracker`'s job.
final class SpeakerDiarizer: @unchecked Sendable {
  static let shared = SpeakerDiarizer()

  /// Where the models are (the app's, or another set for tests).
  private let folder: URL?
  init(folder: URL? = SpeakerDiarizer.folderURL) { self.folder = folder }

  static let sampleRate: Double = 16000
  static let windowSamples = 160_000
  static let stepSamples = 80_000
  static let frames = 589
  /// Segmentation frames: 991-sample receptive field every 270 samples.
  static let frameStep = 270.0 / 16000, frameCenter = 991.0 / 2 / 16000
  /// A local speaker needs this many frames alone (~0.5 s) for an embedding.
  static let minFrames = 30
  /// A local speaker's speech is split at pauses this long (frames), each part embedded on its own:
  /// segmentation keeps one local speaker across a pause even when the voice after it is someone else
  /// (a video switching, a quick reply). 0 = never split. Tuned on 44 min of labeled audio (8 voices
  /// across 7 videos switching back and forth): splitting at 0.2 s halved the words given to the wrong
  /// speaker (1.0% → 0.4%) for ~25% more embeddings.
  static let splitAtPause = 12
  /// A voice needs this much speech alone in a chunk (frames, ~2 s) to get a new speaker number; with
  /// less it joins the closest known voice if that's at least `weakMatch` alike, else it takes its
  /// neighbors' number. Keeps short stretches from making stray speakers.
  static let newVoiceFrames = 120
  static let weakMatch: Float = 0.7
  /// Parts of one local speaker's speech (split at pauses) are joined first, at this lower bar: kept
  /// apart only when their voices clearly differ. Short parts of one voice are noisy, and joining them
  /// at `sameSpeaker` made several speakers out of one in quick conversations.
  static let samePartSpeaker: Float = 0.7
  /// PLDA-space cosine at which two voices count as the same speaker. In real audio (videos, calls)
  /// different voices are much closer than in clean speech: on a labeled stretch of YouTube audio the
  /// same voice scored a median 0.93 (min 0.72) and different voices a median 0.55 (max 0.75), so 0.5
  /// merged everyone; replaying the day at 0.8 gave every voice one number and every number one voice.
  static let sameSpeaker: Float = 0.8
  static let dimensions = 128

  /// The chunk's speakers: each one's voice and when they spoke.
  struct Result {
    /// Unit-length PLDA-space voice embeddings (128 numbers), one per speaker.
    var voices: [[Float]]
    /// Per segmentation frame across the chunk (`frameStep` apart, from the chunk's start): how
    /// strongly each speaker was heard (0…1: the share of windows over that moment hearing them).
    var activity: [[Float]]
    /// How much each speaker spoke alone (frames, summed over windows): how sure their voice is.
    var evidence: [Int] = []

    /// The speaker heard most between two offsets into the chunk (seconds), if any.
    func speaker(from start: TimeInterval, to end: TimeInterval) -> Int? {
      guard !voices.isEmpty, !activity.isEmpty, start.isFinite, end.isFinite else { return nil }
      let lo = (start / frameStep).rounded(.down), hi = (end / frameStep).rounded(.up)
      guard lo.isFinite, hi.isFinite else { return nil }
      let a = max(0, min(Int(max(0, min(lo, Double(activity.count - 1)))), activity.count - 1))
      let b = max(a + 1, min(Int(max(0, min(hi, Double(activity.count)))), activity.count))
      var total = [Float](repeating: 0, count: voices.count)
      for f in a..<b { for s in voices.indices { total[s] += activity[f][s] } }
      guard let best = total.indices.max(by: { total[$0] < total[$1] }), total[best] > 0 else { return nil }
      return best
    }
  }

  private let lock = NSLock()
  private var loaded = false
  private var models: (segmentation: MLModel, fbank: MLModel, embedding: MLModel, transform: Transform)?
  /// Runs one chunk at a time (the models aren't shared across threads).
  private let work = NSLock()

  static var folderURL: URL? {
    if let u = Bundle.main.url(forResource: "Diarization", withExtension: nil) { return u }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/Diarization")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }

  private func loadedModels() -> (segmentation: MLModel, fbank: MLModel, embedding: MLModel, transform: Transform)? {
    lock.withLock {
      if !loaded {
        loaded = true
        do {
          guard let folder else { throw CocoaError(.fileNoSuchFile) }
          func model(_ name: String, _ units: MLComputeUnits) throws -> MLModel {
            let config = MLModelConfiguration()
            config.computeUnits = units
            return try MLModel(contentsOf: folder.appendingPathComponent(name + ".mlmodelc"), configuration: config)
          }
          // The embedding model (weights palettized to 8 bits by Opticon) runs on the Neural Engine (one at a time: batches fall back
          // to the CPU); the other two are small and cheapest on the CPU.
          models = (try model("Segmentation", .cpuOnly), try model("FBank", .cpuOnly),
                    try model("Embedding", .cpuAndNeuralEngine), try Transform(folder: folder))
        } catch {
          NSLog("Opticon: couldn't load the speaker diarization models (\(error))")
        }
      }
      return models
    }
  }

  var isAvailable: Bool { loadedModels() != nil }

  /// What the models found in a chunk, before its speakers are joined (`combine`).
  struct Analysis {
    /// Samples in the chunk, and where each 10 s window starts.
    var samples: Int
    var starts: [Int]
    var locals: [Local]
    /// Speech of a local speaker too short for an embedding of its own (between pauses): it goes with
    /// the nearest embedded part of the same local speaker.
    var fragments: [Local]
  }

  /// A local speaker of one window (or a part of their speech between pauses), with its embedding.
  struct Local {
    var window: Int
    var speaker: Int
    /// Frames where they talk (alone or not), and how many of those were alone.
    var frames: [Bool]
    var alone: Int
    /// Unit-length PLDA-space embedding (empty for fragments).
    var voice: [Float]
  }

  /// Segmentation and embeddings for a chunk of 16 kHz mono audio (the costly part), or nil if the
  /// models aren't available. Local speakers need `minFrames` frames alone for an embedding.
  func analyze(_ samples: [Float]) -> Analysis? {
    let minFrames = Self.minFrames, splitAtPause = Self.splitAtPause
    guard let m = loadedModels() else { return nil }
    return work.withLock { () -> Analysis? in
      // About one bit of noise: runs of exact digital silence (common in system audio) would break the
      // features' normalization, which divides by their spread.
      var rng = SystemRandomNumberGenerator()
      let audio = samples.map { $0 + Float(Int16(truncatingIfNeeded: rng.next() as UInt64)) / (32768 * 32768) }
      guard !audio.isEmpty else { return Analysis(samples: 0, starts: [], locals: [], fragments: []) }
      var starts = [0]
      while starts.last! + Self.windowSamples < audio.count {
        starts.append(min(starts.last! + Self.stepSamples, audio.count - Self.windowSamples))
      }
      var locals: [Local] = [], fragments: [Local] = []
      do {
        for (w, start) in starts.enumerated() {
          // Core ML's outputs are autoreleased: free each window's now (the caller's queue may not drain).
          try autoreleasepool {
            let act = try segment(m.segmentation, audio, at: start)
            let fbank = LazyFeatures { try self.features(m.fbank, audio, at: start) }
            for k in 0..<3 {
              let talking = act.map { $0.contains(k) }
              var parts = Self.parts(of: talking, splitAtPause: splitAtPause)
              // No part long enough on its own: all of their speech as one (as without splitting).
              let aloneIn = { (r: Range<Int>) in r.filter { act[$0] == [k] }.count }
              if parts.count > 1, !parts.contains(where: { aloneIn($0) >= minFrames }) {
                parts = Self.parts(of: talking, splitAtPause: 0)
              }
              for part in parts {
                // Frames where they speak alone (overlap would mix voices), inside the real audio.
                let alone = act.indices.map { f in
                  part.contains(f) && act[f] == [k]
                    && start + Int((Double(f) * Self.frameStep + Self.frameCenter) * Self.sampleRate) < audio.count
                }
                let count = alone.filter { $0 }.count
                let frames = talking.indices.map { part.contains($0) && talking[$0] }
                guard count >= minFrames else {
                  if frames.contains(true) { fragments.append(Local(window: w, speaker: k, frames: frames, alone: count, voice: [])) }
                  continue
                }
                let raw = try embed(m.embedding, features: try fbank.get(), frames: alone)
                locals.append(Local(window: w, speaker: k, frames: frames, alone: count, voice: m.transform.apply(raw)))
              }
            }
          }
        }
      } catch {
        NSLog("Opticon: speaker diarization failed (\(error))")
        return nil
      }
      return Analysis(samples: audio.count, starts: starts, locals: locals, fragments: fragments)
    }
  }

  /// A local speaker's talking frames split into parts at pauses of `splitAtPause` frames or more
  /// (one part, all the frames, when 0).
  static func parts(of talking: [Bool], splitAtPause: Int) -> [Range<Int>] {
    guard splitAtPause > 0 else { return [0..<talking.count] }
    var out: [Range<Int>] = []
    var start: Int?, lastOn = -1
    for (f, on) in talking.enumerated() where on {
      if let s = start, f - lastOn - 1 >= splitAtPause {
        out.append(s..<(lastOn + 1))
        start = f
      }
      if start == nil { start = f }
      lastOn = f
    }
    if let s = start { out.append(s..<(lastOn + 1)) }
    return out
  }

  /// The chunk's speakers: local speakers joined across windows when their voices are alike (average
  /// linkage at `threshold`; never two of the same window), and when each was heard.
  static func combine(_ a: Analysis) -> Result {
    let partThreshold: Float = SpeakerDiarizer.samePartSpeaker
    let threshold: Float = SpeakerDiarizer.sameSpeaker
    // First, each local speaker's parts whose voices are alike (`partThreshold`) become one.
    var locals: [Local] = []
    for key in Set(a.locals.map { [$0.window, $0.speaker] }).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
      let mine = a.locals.filter { [$0.window, $0.speaker] == key }
      for g in cluster(mine.map(\.voice), cannotLink: { _, _ in false }, threshold: partThreshold) {
        var frames = [Bool](repeating: false, count: Self.frames)
        var sum = [Float](repeating: 0, count: dimensions)
        for i in g {
          for f in 0..<frames.count where mine[i].frames[f] { frames[f] = true }
          for d in 0..<dimensions { sum[d] += mine[i].voice[d] }
        }
        locals.append(Local(window: key[0], speaker: key[1], frames: frames, alone: g.reduce(0) { $0 + mine[$1].alone },
                            voice: normalized(sum)))
      }
    }
    let groups = cluster(locals.map(\.voice), cannotLink: { locals[$0].window == locals[$1].window }, threshold: threshold)
    let voices = groups.map { g in normalized(g.reduce(into: [Float](repeating: 0, count: dimensions)) { s, i in
      for d in 0..<dimensions { s[d] += locals[i].voice[d] }
    }) }
    var groupOf = [Int](repeating: 0, count: locals.count)
    for (g, members) in groups.enumerated() { for i in members { groupOf[i] = g } }
    // Activity on one grid across the chunk: each window votes for its speakers at each frame.
    let total = Int((Double(a.samples) / sampleRate / frameStep).rounded(.up))
    var votes = [[Float]](repeating: [Float](repeating: 0, count: voices.count), count: total)
    var covered = [Float](repeating: 0, count: total)
    // Fragments go with the nearest embedded part of the same local speaker.
    var parts = locals.indices.map { (frames: locals[$0].frames, group: groupOf[$0], window: locals[$0].window) }
    for fragment in a.fragments {
      let first = fragment.frames.firstIndex(of: true) ?? 0
      let near = locals.indices.filter { locals[$0].window == fragment.window && locals[$0].speaker == fragment.speaker }
        .min { distance(locals[$0].frames, first) < distance(locals[$1].frames, first) }
      if let near { parts.append((fragment.frames, groupOf[near], fragment.window)) }
    }
    for (w, start) in a.starts.enumerated() {
      let offset = Double(start) / sampleRate
      let mine = parts.indices.filter { parts[$0].window == w }
      for f in 0..<frames {
        let g = Int(((offset + Double(f) * frameStep) / frameStep).rounded())
        guard g < total else { break }
        covered[g] += 1
        for i in mine where parts[i].frames[f] { votes[g][parts[i].group] += 1 }
      }
    }
    let activity = votes.indices.map { g in votes[g].map { covered[g] > 0 ? $0 / covered[g] : 0 } }
    return Result(voices: voices, activity: activity, evidence: groups.map { $0.reduce(0) { $0 + locals[$1].alone } })
  }

  // MARK: Models

  private static let powerset: [[Int]] = [[], [0], [1], [2], [0, 1], [0, 2], [1, 2]]

  /// A 10 s window from `start` (zero-padded past the end), as the model's input.
  private func window(_ audio: [Float], at start: Int, repeating: Bool) throws -> MLMultiArray {
    let a = try MLMultiArray(shape: [1, 1, NSNumber(value: Self.windowSamples)], dataType: .float32)
    let p = a.dataPointer.bindMemory(to: Float.self, capacity: Self.windowSamples)
    let n = min(Self.windowSamples, audio.count - start)
    audio.withUnsafeBufferPointer { src in
      if repeating {
        // Short audio repeated to fill the window, for the embedding's features (normalized over the whole
        // window, so padding would skew them); frames past the real audio are left out of its mask anyway.
        var filled = 0
        while filled < Self.windowSamples {
          let k = min(n, Self.windowSamples - filled)
          (p + filled).update(from: src.baseAddress! + start, count: k)
          filled += k
        }
      } else {
        p.update(from: src.baseAddress! + start, count: n)
        if n < Self.windowSamples {
          // Past the end: faint noise rather than exact zeros (see `analyze`).
          for i in n..<Self.windowSamples { p[i] = Float.random(in: -1...1) / 32768 }
        }
      }
    }
    return a
  }

  /// Which local speakers talk in each frame of the window.
  private func segment(_ model: MLModel, _ audio: [Float], at start: Int) throws -> [[Int]] {
    let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": try window(audio, at: start, repeating: false)]))
    guard let lp = out.featureValue(for: "log_probs")?.multiArrayValue, lp.shape.count == 3,
      lp.shape[1].intValue == Self.frames, lp.shape[2].intValue == Self.powerset.count
    else { throw CocoaError(.coderInvalidValue) }
    if lp.dataType == .float32 {
      let fs = lp.strides[1].intValue, ks = lp.strides[2].intValue
      let p = lp.dataPointer.bindMemory(to: Float.self, capacity: lp.count)
      return (0..<Self.frames).map { f in
        var best = 0
        for k in 1..<Self.powerset.count where p[f * fs + k * ks] > p[f * fs + best * ks] { best = k }
        return Self.powerset[best]
      }
    }
    return (0..<Self.frames).map { f in
      var best = 0
      var bestValue = lp[[0, NSNumber(value: f), 0]].floatValue
      for k in 1..<Self.powerset.count {
        let v = lp[[0, NSNumber(value: f), NSNumber(value: k)]].floatValue
        if v > bestValue { best = k; bestValue = v }
      }
      return Self.powerset[best]
    }
  }

  private func features(_ model: MLModel, _ audio: [Float], at start: Int) throws -> MLMultiArray {
    let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": try window(audio, at: start, repeating: true)]))
    guard let f = out.featureValue(for: "fbank_features")?.multiArrayValue else { throw CocoaError(.coderInvalidValue) }
    return f
  }

  private func embed(_ model: MLModel, features: MLMultiArray, frames: [Bool]) throws -> [Float] {
    let w = try MLMultiArray(shape: [1, NSNumber(value: Self.frames)], dataType: .float32)
    let p = w.dataPointer.bindMemory(to: Float.self, capacity: Self.frames)
    for f in 0..<Self.frames { p[f] = frames[f] ? 1 : 0 }
    let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["fbank_features": features, "weights": w]))
    guard let e = out.featureValue(for: "embedding")?.multiArrayValue, e.count == 256 else { throw CocoaError(.coderInvalidValue) }
    return (0..<256).map { e[$0].floatValue }
  }

  /// How far a frame is from the nearest frame that's on.
  private static func distance(_ frames: [Bool], _ f: Int) -> Int {
    frames.indices.filter { frames[$0] }.map { abs($0 - f) }.min() ?? .max
  }

  private static func floats(from data: Data) -> [Float] {
    let n = data.count / MemoryLayout<Float>.size
    var out = [Float](repeating: 0, count: n)
    _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0, count: n * MemoryLayout<Float>.size) }
    return out
  }

  private final class LazyFeatures {
    private let make: () throws -> MLMultiArray
    private var value: MLMultiArray?
    init(_ make: @escaping () throws -> MLMultiArray) { self.make = make }
    func get() throws -> MLMultiArray {
      if let value { return value }
      let v = try make()
      value = v
      return v
    }
  }

  // MARK: Voices

  /// pyannote community-1's x-vector transform, then PLDA's (as before its VBx clustering):
  /// x = √128 · l2(LDAᵀ(√256 · l2(e − mean1)) − mean2); then tr · (x − mu), at unit length.
  struct Transform {
    let mean1, mean2, lda, mu, tr: [Float]

    init(folder: URL) throws {
      func tensors(_ file: String) throws -> [String: [Float]] {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file)))
        guard let all = (json as? [String: Any])?["tensors"] as? [String: [String: Any]] else { throw CocoaError(.coderReadCorrupt) }
        return try all.mapValues { t in
          guard let b64 = t["data_base64"] as? String, let d = Data(base64Encoded: b64) else { throw CocoaError(.coderReadCorrupt) }
          return SpeakerDiarizer.floats(from: d)
        }
      }
      let x = try tensors("xvector-transform.json"), p = try tensors("plda-parameters.json")
      guard let mean1 = x["mean1"], mean1.count == 256, let mean2 = x["mean2"], mean2.count == 128,
        let lda = x["lda"], lda.count == 256 * 128, let mu = p["mu"], mu.count == 128, let tr = p["tr"], tr.count == 128 * 128
      else { throw CocoaError(.coderReadCorrupt) }
      (self.mean1, self.mean2, self.lda, self.mu, self.tr) = (mean1, mean2, lda, mu, tr)
    }

    func apply(_ e: [Float]) -> [Float] {
      let a = SpeakerDiarizer.normalized(zip(e, mean1).map(-)).map { $0 * Float(256).squareRoot() }
      var b = [Float](repeating: 0, count: 128)
      for i in 0..<256 where a[i] != 0 {
        let ai = a[i], row = i * 128
        for j in 0..<128 { b[j] += lda[row + j] * ai }
      }
      let x = SpeakerDiarizer.normalized(zip(b, mean2).map(-)).map { $0 * Float(128).squareRoot() }
      let c = zip(x, mu).map(-)
      var out = [Float](repeating: 0, count: 128)
      for i in 0..<128 {
        var s: Float = 0
        let row = i * 128
        for j in 0..<128 { s += tr[row + j] * c[j] }
        out[i] = s
      }
      return SpeakerDiarizer.normalized(out)
    }
  }

  static func normalized(_ v: [Float]) -> [Float] {
    let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
    return n > 0 && n.isFinite ? v.map { $0 / n } : v
  }

  /// (Of unit-length voices: their dot product. With Accelerate: a day's lines are each compared with every named voice.)
  static func cosine(_ a: [Float], _ b: [Float]) -> Float {
    var out: Float = 0
    vDSP_dotpr(a, 1, b, 1, &out, vDSP_Length(min(a.count, b.count)))
    return out
  }

  /// Buffers (any format) as one stream of 16 kHz mono samples.
  static func mono16k(_ buffers: [AVAudioPCMBuffer]) -> [Float] {
    guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)
    else { return [] }
    var out: [Float] = []
    for buf in convert(buffers, to: target) {
      if let p = buf.floatChannelData?[0] { out.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(buf.frameLength))) }
    }
    return out
  }

  /// Buffers (any format) converted to `format`.
  static func convert(_ buffers: [AVAudioPCMBuffer], to format: AVAudioFormat) -> [AVAudioPCMBuffer] {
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

  // MARK: Storing

  /// Little-endian Float32 bytes, as stored in `captions.embedding` (128 × 4; lines from before 0.4.4
  /// have 256 × 4, from the per-line WeSpeaker model Opticon used then).
  static func data(_ v: [Float]) -> Data { v.withUnsafeBufferPointer { Data(buffer: $0) } }

  static func vector(_ d: Data) -> [Float]? {
    guard d.count == dimensions * 4 || d.count == 256 * 4 else { return nil }
    return floats(from: d)
  }

  /// Agglomerative clustering, average linkage, until no two groups are more alike than `threshold`;
  /// groups containing a cannot-link pair are never joined. Groups in order of their first member.
  static func cluster(_ vs: [[Float]], cannotLink: (Int, Int) -> Bool, threshold: Float) -> [[Int]] {
    var groups = vs.indices.map { [$0] }
    let sim = vs.indices.map { i in vs.indices.map { j in cosine(vs[i], vs[j]) } }
    while groups.count > 1 {
      var best: (s: Float, i: Int, j: Int) = (-2, 0, 0)
      for i in groups.indices {
        for j in groups.indices where j > i {
          if groups[i].contains(where: { a in groups[j].contains { b in cannotLink(a, b) } }) { continue }
          var s: Float = 0
          for a in groups[i] { for b in groups[j] { s += sim[a][b] } }
          s /= Float(groups[i].count * groups[j].count)
          if s > best.s { best = (s, i, j) }
        }
      }
      guard best.s >= threshold else { break }
      groups[best.i] += groups[best.j]
      groups.remove(at: best.j)
    }
    return groups.map { $0.sorted() }.sorted { $0[0] < $1[0] }
  }
}

/// The voices one caption source has heard lately: matches each chunk's speakers to them (or adds new
/// ones), so a speaker keeps one number from line to line, across meetings, videos and relaunches.
/// A voice heard in the last `recent` matches at `SpeakerDiarizer.sameSpeaker`; one not heard since
/// needs the stricter `staleMatch` (every remembered voice is another chance for a newcomer to land on
/// an old number), and after `forgetAfter` it's dropped. Numbers are unique across sources and launches.
/// Not thread-safe: use from one queue.
final class SpeakerTracker {
  struct Voice { var id: Int; var sum: [Float]; var lastHeard: Date }
  private(set) var voices: [Voice] = []
  static let forgetAfter: TimeInterval = 24 * 3600
  /// Shorter than this lost returning videos' numbers (10 min: 91% of words on their speaker's number,
  /// against 99.6% from 30 min on, in a day of labeled audio).
  static let recent: TimeInterval = 30 * 60
  static let staleMatch: Float = 0.85
  static let maxVoices = 200
  /// When only one voice has been heard in the last `conversation` (the other side of a one-to-one call,
  /// the user at their microphone), a voice that doesn't quite reach `sameSpeaker` but is at least
  /// `soleMatch` alike is that same person: short turns over a call's audio often score 0.73 to 0.8
  /// against their own voice, and each used to get a stray number. With two or more voices about, the
  /// usual bar holds (lowering it for everyone merged different people: replaying 9,300 named lines,
  /// lines on a number mostly someone else's went from 51 to over 300 at 0.7; with this rule, 53, and
  /// a third fewer numbers).
  static let conversation: TimeInterval = 60
  static let soleMatch: Float = 0.72
  /// While there's one voice in the conversation, a different-sounding stretch needs this much speech
  /// alone (frames, ~4 s) to count as a newcomer. A shorter one is too uncertain to call: it's that
  /// voice if it's at least `weakMatch` alike, and otherwise nobody's (shown gray), rather than a
  /// speaker of its own or an old one's (a call's first seconds, a mumbled aside: these scored as low
  /// as 0.45 against the same person).
  static let soleNewVoiceFrames = 240

  /// The one voice heard in the last `conversation` before `time`, if there's exactly one.
  func soleVoice(at time: Date) -> Int? {
    let active = voices.filter { abs(time.timeIntervalSince($0.lastHeard)) <= Self.conversation }
    return active.count == 1 ? active[0].id : nil
  }

  /// Picks up the voices of recent captions (from before a relaunch), so a voice heard again keeps its
  /// number: each speaker's voice is the sum of their lines' 128-number embeddings. Speakers already known,
  /// or last heard more than `forgetAfter` before `now`, are skipped.
  func seed(from captions: [Caption], now: Date) {
    var sums: [Int: [Float]] = [:], last: [Int: TimeInterval] = [:]
    for c in captions {
      guard let s = c.speaker, let e = c.embedding, e.count == SpeakerDiarizer.dimensions else { continue }
      sums[s] = sums[s].map { zip($0, e).map(+) } ?? e
      last[s] = max(last[s] ?? c.end, c.end)
    }
    for (id, sum) in sums where !voices.contains(where: { $0.id == id }) {
      let heard = Date(timeIntervalSince1970: last[id]!)
      guard now.timeIntervalSince(heard) <= Self.forgetAfter else { continue }
      voices.append(Voice(id: id, sum: SpeakerDiarizer.normalized(sum), lastHeard: heard))
    }
  }

  /// Speaker numbers for a chunk's voices (in order), heard at `time`. A voice with less than
  /// `SpeakerDiarizer.newVoiceFrames` of `evidence` gets no new number: it goes with the closest known
  /// voice if that's at least `weakMatch` alike (without changing it), else nil.
  func identify(_ chunkVoices: [[Float]], evidence: [Int]? = nil, at time: Date) -> [Int?] {
    voices.removeAll { time.timeIntervalSince($0.lastHeard) > Self.forgetAfter }
    // Each voice goes to the known voice it's closest to, if close enough. Two of a chunk's voices may go
    // to the same one: the chunk keeps one person apart when their voice varies across it, and forcing
    // those onto different numbers split people.
    var ids = [Int?](repeating: nil, count: chunkVoices.count)
    /// The most alike known voice among those alike enough: `bar` for voices heard recently, at least
    /// `staleMatch` for the others.
    func closest(_ v: [Float], bar: Float) -> Int? {
      voices.indices.map { j in (s: SpeakerDiarizer.cosine(v, SpeakerDiarizer.normalized(voices[j].sum)), j: j) }
        .filter { $0.s >= (time.timeIntervalSince(voices[$0.j].lastHeard) <= Self.recent ? bar : max(bar, Self.staleMatch)) }
        .max { $0.s < $1.s }?.j
    }
    func alike(_ v: [Float], _ j: Int) -> Float { SpeakerDiarizer.cosine(v, SpeakerDiarizer.normalized(voices[j].sum)) }
    /// The conversation's one voice (its index), if there's exactly one.
    func sole() -> Int? { soleVoice(at: time).flatMap { id in voices.firstIndex { $0.id == id } } }
    var weak = Set(chunkVoices.indices.filter { i in evidence.map { $0[i] < SpeakerDiarizer.newVoiceFrames } ?? false })
    // Voices with enough speech first: a known voice, or a new one.
    for (i, v) in chunkVoices.enumerated() where !weak.contains(i) {
      let only = sole()
      // (The only voice in the conversation, at the lower bar.)
      if let j = closest(v, bar: SpeakerDiarizer.sameSpeaker) ?? only.flatMap({ alike(v, $0) >= Self.soleMatch ? $0 : nil }) {
        ids[i] = voices[j].id
        voices[j].sum = zip(voices[j].sum, v).map(+)
        voices[j].lastHeard = time
      } else if only != nil, let evidence, evidence[i] < Self.soleNewVoiceFrames {
        // Not enough of it to be a newcomer in a one-voice conversation: see below.
        weak.insert(i)
      } else {
        let id = Self.nextID()
        ids[i] = id
        voices.append(Voice(id: id, sum: v, lastHeard: time))
      }
    }
    // Then the short ones, against those (including any just added), without changing them. In a
    // one-voice conversation only that voice is a candidate (not one from earlier that happens to be
    // a little closer); without a good enough match they stay unknown.
    for i in weak.sorted() {
      if let j = sole() {
        if alike(chunkVoices[i], j) >= SpeakerDiarizer.weakMatch { ids[i] = voices[j].id }
      } else if let j = closest(chunkVoices[i], bar: SpeakerDiarizer.weakMatch) {
        ids[i] = voices[j].id
      }
    }
    if voices.count > Self.maxVoices {
      voices = Array(voices.sorted { $0.lastHeard > $1.lastHeard }.prefix(Self.maxVoices))
    }
    return ids
  }

  private static let idLock = NSLock()
  static let idKey = "nextSpeakerID"
  /// A new speaker number (kept in user defaults, so numbers aren't reused after a relaunch).
  static func nextID() -> Int {
    idLock.withLock {
      let id = max(1, UserDefaults.standard.integer(forKey: idKey))
      UserDefaults.standard.set(id + 1, forKey: idKey)
      return id
    }
  }
}
