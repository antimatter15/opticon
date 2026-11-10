import AVFoundation
import XCTest
@testable import Opticon

/// Old vs new speech engine on recorded audio. Opt in: OPTICON_BENCH_ENGINE=old|new,
/// OPTICON_BENCH_FILES=<.caf paths, colon separated>, OPTICON_BENCH_OUT=<json path>; OPTICON_BENCH_EMBED=1
/// to include speakers: OPTICON_BENCH_SPEAKERS=changes (SpeakerDiarizer) or lines (an embedding per line,
/// the default).
final class CaptionBenchmark: XCTestCase {
  func testTranscribeRecordedAudio() throws {
    let env = ProcessInfo.processInfo.environment
    guard let engineName = env["OPTICON_BENCH_ENGINE"], let files = env["OPTICON_BENCH_FILES"],
      let outPath = env["OPTICON_BENCH_OUT"]
    else { throw XCTSkip("set OPTICON_BENCH_ENGINE, OPTICON_BENCH_FILES, OPTICON_BENCH_OUT") }
    let engine: Caption.Engine = engineName == "new" ? .speechTranscriber : .sfSpeechRecognizer
    let locale = Locale(identifier: "en_US")

    // The new engine's model is set up on first use: do that first, so it isn't timed.
    if engine == .speechTranscriber, #available(macOS 26, *) {
      let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
      let silence = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 4800)!
      silence.frameLength = 4800
      let t = Date()
      while ModernSpeech.shared.words([silence], locale: locale) == nil, Date().timeIntervalSince(t) < 60 { usleep(100_000) }
    }

    // Load all audio up front (decoding isn't what's measured).
    var inputs: [(start: Double, buffers: [AVAudioPCMBuffer])] = []
    var audioSeconds = 0.0
    for path in files.split(separator: ":").map(String.init) {
      let url = URL(fileURLWithPath: path)
      let file = try AVAudioFile(forReading: url)
      let ms = Double(url.lastPathComponent.split(separator: "-")[0])! / 1000
      var buffers: [AVAudioPCMBuffer] = []
      while file.framePosition < file.length {
        let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4800)!  // 100 ms
        try file.read(into: b)
        if b.frameLength == 0 { break }
        buffers.append(b)
      }
      audioSeconds += Double(file.length) / file.processingFormat.sampleRate
      inputs.append((ms, buffers))
    }

    let transcriber = CaptionTranscriber(source: .system, locale: locale)
    transcriber.onlyEngine = engine
    transcriber.embedSpeakers = env["OPTICON_BENCH_EMBED"] == "1"
    transcriber.speakerChanges = env["OPTICON_BENCH_SPEAKERS"] == "changes"
    // Load the models before timing.
    if transcriber.embedSpeakers { _ = transcriber.speakerChanges! ? SpeakerDiarizer.shared.isAvailable : SpeakerEmbedder.shared.isAvailable }
    let lock = NSLock()
    var lines: [Caption] = []
    transcriber.onCaptions = { new in lock.withLock { lines += new } }

    // Peak memory of this process while it runs.
    let peak = PeakFootprint()
    peak.start()
    let cpu0 = Self.cpuSeconds(), t0 = Date()
    for input in inputs {
      for (i, b) in input.buffers.enumerated() {
        transcriber.append(b, at: Date(timeIntervalSince1970: input.start + Double(i) * 0.1))
      }
      transcriber.flush()
    }
    transcriber.waitUntilDone()
    let wall = Date().timeIntervalSince(t0), cpu = Self.cpuSeconds() - cpu0
    peak.stop()

    let stats = transcriber.readStats()
    let all = lock.withLock { lines }.sorted { $0.start < $1.start }
    let result: [String: Any] = [
      "engine": engine.rawValue, "audio_seconds": audioSeconds, "wall_seconds": wall,
      "process_cpu_seconds": cpu, "peak_footprint_mb": peak.peakMB, "chunks": stats.chunks,
      "chunks_with_text": stats.recognized, "lines": all.count,
      "words": all.reduce(0) { $0 + $1.text.split(separator: " ").count },
      "engines_used": Dictionary(grouping: all, by: { $0.engine?.rawValue ?? "?" }).mapValues(\.count),
      "embedded_lines": all.filter { $0.embedding != nil }.count,
      "speakers": Set(all.compactMap(\.speaker)).count,
      "captions": all.map { c -> [String: Any] in
        var d: [String: Any] = ["start": c.start, "end": c.end, "text": c.text]
        if let s = c.speaker { d["speaker"] = s }
        if let e = c.embedding { d["embedding"] = e }
        return d
      },
    ]
    try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
      .write(to: URL(fileURLWithPath: outPath))
  }

  private static func cpuSeconds() -> Double {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
  }
}

private final class PeakFootprint: @unchecked Sendable {
  private var peak: UInt64 = 0
  private var running = true
  private let lock = NSLock()
  private var thread: Thread?
  var peakMB: Double { lock.withLock { Double(peak) / 1_048_576 } }

  func start() {
    let t = Thread { [self] in
      while lock.withLock({ running }) {
        let now = Self.footprint()
        lock.withLock { peak = max(peak, now) }
        usleep(50_000)
      }
    }
    thread = t
    t.start()
  }
  func stop() {
    lock.withLock { running = false }
    let now = Self.footprint()
    lock.withLock { peak = max(peak, now) }
  }
  static func footprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? info.phys_footprint : 0
  }
}
