import AVFoundation
import CoreML
import Foundation

/// Speaker embeddings for caption lines: WeSpeaker ResNet34-LM (VoxCeleb), as converted to Core ML
/// by Fluid Inference (`wespeaker_v2`: 8-bit palettized weights, fbank front end built in). Each line's
/// audio gives a 256-number voice fingerprint, stored with the line; lines whose embeddings point the
/// same way (high cosine similarity) are probably the same speaker.
///
/// The model takes 10 s of 16 kHz mono audio (only the first of its 3 waveform rows is read) and
/// masks over its 589 frames saying which frames to pool over (one embedding per mask row). Each line
/// is one call; shorter lines are repeated to fill the 10 s.
final class SpeakerEmbedder: @unchecked Sendable {
  static let shared = SpeakerEmbedder()

  static let sampleRate: Double = 16000
  static let clipSamples = 160_000
  static let maskFrames = 589
  static let dimensions = 256
  /// Lines shorter than this don't carry enough voice to say much about who spoke.
  static let minDuration: TimeInterval = 0.5

  private let lock = NSLock()
  private var model: MLModel?
  private var loaded = false

  /// The compiled model: in the app's Resources, or the repo's (tests and `swift run`).
  static var modelURL: URL? {
    if let u = Bundle.main.url(forResource: "WeSpeaker", withExtension: "mlmodelc") { return u }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/WeSpeaker.mlmodelc")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }

  private func loadedModel() -> MLModel? {
    lock.withLock {
      if !loaded {
        loaded = true
        if let url = Self.modelURL {
          let config = MLModelConfiguration()
          // fp32, so it can't use the Neural Engine; the GPU costs more CPU and memory than it saves.
          config.computeUnits = .cpuOnly
          do { model = try MLModel(contentsOf: url, configuration: config) } catch {
            NSLog("Opticon: couldn't load the speaker model (\(error))")
          }
        }
      }
      return model
    }
  }

  var isAvailable: Bool { loadedModel() != nil }

  /// Unit-length embeddings for clips of 16 kHz mono audio (nil for clips too short to use).
  /// Clips longer than 10 s use their first 10 s.
  func embed(_ clips: [[Float]]) -> [[Float]?] {
    guard let model = loadedModel() else { return clips.map { _ in nil } }
    var out = [[Float]?](repeating: nil, count: clips.count)
    let usable = clips.indices.filter { Double(clips[$0].count) / Self.sampleRate >= Self.minDuration }
    guard let wave = try? MLMultiArray(shape: [3, NSNumber(value: Self.clipSamples)], dataType: .float32),
      let mask = try? MLMultiArray(shape: [3, NSNumber(value: Self.maskFrames)], dataType: .float32)
    else { return out }
    let w = wave.dataPointer.bindMemory(to: Float.self, capacity: 3 * Self.clipSamples)
    let m = mask.dataPointer.bindMemory(to: Float.self, capacity: 3 * Self.maskFrames)
    w.update(repeating: 0, count: 3 * Self.clipSamples)
    m.update(repeating: 0, count: 3 * Self.maskFrames)
    // Only the first row's audio is used; its mask selects the frames to pool over.
    m.update(repeating: 1, count: Self.maskFrames)
    for i in usable {
      // Short lines are repeated to fill the 10 s window (as WeSpeaker does): silence padding would
      // skew the features' normalization, which runs over the whole window.
      let clip = clips[i]
      var filled = 0
      clip.withUnsafeBufferPointer { src in
        while filled < Self.clipSamples {
          let n = min(clip.count, Self.clipSamples - filled)
          (w + filled).update(from: src.baseAddress!, count: n)
          filled += n
        }
      }
      guard let input = try? MLDictionaryFeatureProvider(dictionary: ["waveform": wave, "mask": mask]),
        let result = try? model.prediction(from: input),
        let emb = result.featureValue(for: "embedding")?.multiArrayValue
      else { continue }
      var v = (0..<Self.dimensions).map { emb[$0].floatValue }
      let norm = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
      guard norm > 0, norm.isFinite else { continue }
      v = v.map { $0 / norm }
      out[i] = v
    }
    return out
  }

  /// Embeddings for caption lines cut out of a chunk of audio that started at `origin`.
  func embed(lines: [Caption], audio: [Float], origin: TimeInterval) -> [Caption] {
    let clips: [[Float]] = lines.map { c in
      let a = max(0, Int(((c.start - origin) * Self.sampleRate).rounded()))
      let b = min(audio.count, Int(((c.end - origin) * Self.sampleRate).rounded()))
      return a < b ? Array(audio[a..<b]) : []
    }
    let embeddings = embed(clips)
    return zip(lines, embeddings).map { c, e in
      var c = c
      c.embedding = e
      return c
    }
  }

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

  /// Little-endian Float32 bytes (256 × 4 = 1 KB, or 128 × 4 from `SpeakerDiarizer`), as stored in `captions.embedding`.
  static func data(_ v: [Float]) -> Data { v.withUnsafeBufferPointer { Data(buffer: $0) } }

  static func vector(_ d: Data) -> [Float]? {
    guard d.count == dimensions * 4 || d.count == SpeakerDiarizer.dimensions * 4 else { return nil }
    return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
  }

  static func cosine(_ a: [Float], _ b: [Float]) -> Float {
    zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
  }
}
