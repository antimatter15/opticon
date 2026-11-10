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
  /// PLDA-space cosine at which two voices count as the same speaker (same voice ≈ 0.7–0.9,
  /// different ≈ 0.2–0.45).
  static let sameSpeaker: Float = 0.5
  static let dimensions = 128

  /// The chunk's speakers: each one's voice and when they spoke.
  struct Result {
    /// Unit-length PLDA-space voice embeddings (128 numbers), one per speaker.
    var voices: [[Float]]
    /// Per segmentation frame across the chunk (`frameStep` apart, from the chunk's start): how
    /// strongly each speaker was heard (0…1: the share of windows over that moment hearing them).
    var activity: [[Float]]

    /// The speaker heard most between two offsets into the chunk (seconds), if any.
    func speaker(from start: TimeInterval, to end: TimeInterval) -> Int? {
      guard !voices.isEmpty, !activity.isEmpty else { return nil }
      var a = Int((start / frameStep).rounded(.down)), b = Int((end / frameStep).rounded(.up))
      a = max(0, min(a, activity.count - 1))
      b = max(a + 1, min(b, activity.count))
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

  /// The speakers in a chunk of 16 kHz mono audio, or nil if the models aren't available.
  func diarize(_ samples: [Float]) -> Result? {
    guard let m = loadedModels() else { return nil }
    return work.withLock { () -> Result? in
      guard !samples.isEmpty else { return Result(voices: [], activity: []) }
      // About one bit of noise: runs of exact digital silence (common in system audio) would break the
      // features' normalization, which divides by their spread.
      var rng = SystemRandomNumberGenerator()
      let audio = samples.map { $0 + Float(Int16(truncatingIfNeeded: rng.next() as UInt64)) / (32768 * 32768) }
      var starts = [0]
      while starts.last! + Self.windowSamples < audio.count {
        starts.append(min(starts.last! + Self.stepSamples, audio.count - Self.windowSamples))
      }
      // Each window's local speakers that have an embedding.
      struct Local { var window: Int; var frames: [Bool]; var voice: [Float] }
      var locals: [Local] = []
      do {
        for (w, start) in starts.enumerated() {
          // Core ML's outputs are autoreleased: free each window's now (the caller's queue may not drain).
          try autoreleasepool {
            let act = try segment(m.segmentation, audio, at: start)
            let fbank = LazyFeatures { try self.features(m.fbank, audio, at: start) }
            for k in 0..<3 {
              // Frames where they speak alone (overlap would mix voices), inside the real audio.
              let alone = act.indices.map { f in act[f] == [k] && start + Int((Double(f) * Self.frameStep + Self.frameCenter) * Self.sampleRate) < audio.count }
              guard alone.filter({ $0 }).count >= Self.minFrames else { continue }
              let raw = try embed(m.embedding, features: try fbank.get(), frames: alone)
              locals.append(Local(window: w, frames: act.map { $0.contains(k) }, voice: m.transform.apply(raw)))
            }
          }
        }
      } catch {
        NSLog("Opticon: speaker diarization failed (\(error))")
        return nil
      }
      // Join local speakers across windows (average linkage; never two of the same window).
      let groups = Self.cluster(locals.map(\.voice), cannotLink: { locals[$0].window == locals[$1].window },
                                threshold: Self.sameSpeaker)
      let voices = groups.map { g in Self.normalized(g.reduce(into: [Float](repeating: 0, count: Self.dimensions)) { s, i in
        for d in 0..<Self.dimensions { s[d] += locals[i].voice[d] }
      }) }
      var groupOf = [Int](repeating: 0, count: locals.count)
      for (g, members) in groups.enumerated() { for i in members { groupOf[i] = g } }
      // Activity on one grid across the chunk: each window votes for its speakers at each frame.
      let total = Int((Double(audio.count) / Self.sampleRate / Self.frameStep).rounded(.up))
      var votes = [[Float]](repeating: [Float](repeating: 0, count: voices.count), count: total)
      var covered = [Float](repeating: 0, count: total)
      for (w, start) in starts.enumerated() {
        let offset = Double(start) / Self.sampleRate
        let mine = locals.indices.filter { locals[$0].window == w }
        for f in 0..<Self.frames {
          let g = Int(((offset + Double(f) * Self.frameStep) / Self.frameStep).rounded())
          guard g < total else { break }
          covered[g] += 1
          for i in mine where locals[i].frames[f] { votes[g][groupOf[i]] += 1 }
        }
      }
      let activity = votes.indices.map { g in votes[g].map { covered[g] > 0 ? $0 / covered[g] : 0 } }
      return Result(voices: voices, activity: activity)
    }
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
          // Past the end: faint noise rather than exact zeros (see `diarize`).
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
    let fs = lp.strides[1].intValue, ks = lp.strides[2].intValue
    return try withFloats(lp) { p in
      (0..<Self.frames).map { f in
        var best = 0
        for k in 1..<Self.powerset.count where p[f * fs + k * ks] > p[f * fs + best * ks] { best = k }
        return Self.powerset[best]
      }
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

  /// Reads a multiarray's values as Float32 (converting fp16 output if need be).
  private func withFloats<T>(_ a: MLMultiArray, _ body: (UnsafePointer<Float>) throws -> T) throws -> T {
    if a.dataType == .float32 {
      return try body(a.dataPointer.bindMemory(to: Float.self, capacity: a.count))
    }
    let count = a.strides[0].intValue * a.shape[0].intValue
    let copy = (0..<count).map { a[$0].floatValue }
    return try copy.withUnsafeBufferPointer { try body($0.baseAddress!) }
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
          return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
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

  static func cosine(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

  /// Buffers (any format) as one stream of 16 kHz mono samples.
  static func mono16k(_ buffers: [AVAudioPCMBuffer]) -> [Float] {
    guard let first = buffers.first,
      let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
      let converter = AVAudioConverter(from: first.format, to: target)
    else { return [] }
    converter.downmix = true
    var out: [Float] = []
    var queue = buffers[...]
    let ratio = sampleRate / first.format.sampleRate
    while true {
      let capacity = AVAudioFrameCount(Double(queue.first?.frameLength ?? 4096) * ratio) + 1024
      guard let buf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { break }
      var err: NSError?
      let status = converter.convert(to: buf, error: &err) { _, inputStatus in
        guard let next = queue.popFirst() else {
          inputStatus.pointee = .endOfStream
          return nil
        }
        inputStatus.pointee = .haveData
        return next
      }
      if let p = buf.floatChannelData?[0], buf.frameLength > 0 {
        out.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(buf.frameLength)))
      }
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
    return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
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
/// ones), so a speaker keeps one number from line to line. Voices not heard for `forgetAfter` are
/// dropped (another meeting or video is probably someone else). Numbers are unique across sources and
/// launches. Not thread-safe: use from one queue.
final class SpeakerTracker {
  struct Voice { var id: Int; var sum: [Float]; var lastHeard: Date }
  private(set) var voices: [Voice] = []
  static let forgetAfter: TimeInterval = 30 * 60
  static let maxVoices = 50

  /// Speaker numbers for a chunk's voices (one each, in order), heard at `time`.
  func identify(_ chunkVoices: [[Float]], at time: Date) -> [Int] {
    voices.removeAll { time.timeIntervalSince($0.lastHeard) > Self.forgetAfter }
    // Best matches first, each known voice taken at most once (two speakers of a chunk are two people).
    var pairs: [(s: Float, i: Int, j: Int)] = []
    for (i, v) in chunkVoices.enumerated() {
      for (j, known) in voices.enumerated() {
        let s = SpeakerDiarizer.cosine(v, SpeakerDiarizer.normalized(known.sum))
        if s >= SpeakerDiarizer.sameSpeaker { pairs.append((s, i, j)) }
      }
    }
    var ids = [Int?](repeating: nil, count: chunkVoices.count)
    var taken = Set<Int>()
    for p in pairs.sorted(by: { $0.s > $1.s }) where ids[p.i] == nil && !taken.contains(p.j) {
      ids[p.i] = voices[p.j].id
      taken.insert(p.j)
      voices[p.j].sum = zip(voices[p.j].sum, chunkVoices[p.i]).map(+)
      voices[p.j].lastHeard = time
    }
    for i in chunkVoices.indices where ids[i] == nil {
      let id = Self.nextID()
      ids[i] = id
      voices.append(Voice(id: id, sum: chunkVoices[i], lastHeard: time))
    }
    if voices.count > Self.maxVoices {
      voices = Array(voices.sorted { $0.lastHeard > $1.lastHeard }.prefix(Self.maxVoices))
    }
    return ids.map { $0! }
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
