import AVFoundation
import XCTest
@testable import Opticon

/// Opt-in: the words of archived microphone audio with their times, for working out where a line should be split
/// at what the pointer did. OPTICON_WORDS_FILES=<audio paths, colon separated; named <unix ms>-microphone.*>,
/// OPTICON_WORDS_OUT=<json path>: [[text, start, duration], …], times on the wall clock.
final class PointedWordsProbe: XCTestCase {
  func testWordsOfArchivedAudio() throws {
    let env = ProcessInfo.processInfo.environment
    guard let files = env["OPTICON_WORDS_FILES"], let out = env["OPTICON_WORDS_OUT"] else { throw XCTSkip("set OPTICON_WORDS_FILES, OPTICON_WORDS_OUT") }
    guard #available(macOS 26, *) else { throw XCTSkip("needs SpeechTranscriber") }
    let locale = Locale(identifier: "en_US")
    var all: [[Any]] = []
    for path in files.split(separator: ":").map(String.init) {
      let url = URL(fileURLWithPath: path)
      let file = try AVAudioFile(forReading: url)
      let origin = Double(url.lastPathComponent.split(separator: "-")[0])! / 1000
      var buffers: [AVAudioPCMBuffer] = []
      while file.framePosition < file.length {
        let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1600)!
        try file.read(into: b)
        if b.frameLength == 0 { break }
        buffers.append(b)
      }
      var words: [CaptionTranscriber.Word]?
      let t = Date()
      while words == nil, Date().timeIntervalSince(t) < 90 {
        words = ModernSpeech.shared.words(buffers, locale: locale)
        if words == nil { usleep(200_000) }
      }
      print("\(url.lastPathComponent): \(words?.count ?? -1) words")
      for w in words ?? [] { all.append([w.text, origin + w.start, w.duration]) }
    }
    try JSONSerialization.data(withJSONObject: all).write(to: URL(fileURLWithPath: out))
  }
}

/// Opt-in: the lines those words make, with and without where the pointer was (OPTICON_WORDS_OUT's file, and
/// OPTICON_POINTER=<json: [[time, x, y], …]>): the lines that come out differently.
final class PointedLinesProbe: XCTestCase {
  func testLinesWithThePointer() throws {
    let env = ProcessInfo.processInfo.environment
    guard let wordsPath = env["OPTICON_WORDS_OUT"], let pointerPath = env["OPTICON_POINTER"] else { throw XCTSkip("set OPTICON_WORDS_OUT, OPTICON_POINTER") }
    let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: wordsPath))) as? [[Any]] ?? []
    let words: [CaptionTranscriber.Word] = rows.compactMap { r in
      guard let t = r[0] as? String, let s = r[1] as? Double, let d = r[2] as? Double else { return nil }
      return (text: t, start: s, duration: d)
    }.sorted { $0.start < $1.start }
    let moves = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: pointerPath))) as? [[Double]] ?? []
    let pointer = moves.map { PointedSplit.Sample(time: $0[0], x: $0[1], y: $0[2]) }
    let t = Date()
    let gestures = PointedSplit.gestures(in: pointer)
    print(String(format: "%d samples, %d gestures in %.3f s", pointer.count, gestures.count, Date().timeIntervalSince(t)))
    let plain = CaptionTranscriber.lines(from: words, startingAt: 0), pointed = CaptionTranscriber.lines(from: words, startingAt: 0, pointer: pointer)
    print("\(plain.count) lines without the pointer, \(pointed.count) with")
    let before = Set(plain.map(\.text))
    for (i, c) in pointed.enumerated() where !before.contains(c.text) {
      let here = gestures.filter { min($0.end, c.end) - max($0.start, c.start) >= 0.4 }
        .map { String(format: "(%.0f, %.0f) r%.0f %.1f s", $0.x, $0.y, $0.radius, $0.end - $0.start) }.joined(separator: " ")
      print(String(format: "%3d  %.1f s  %@   %@", i, c.end - c.start, c.text, here))
    }
  }
}

/// Opt-in: lines already stored (OPTICON_LINES=<json: [[id, start, end, text], …]>), with the words of their audio
/// (OPTICON_WORDS_OUT) and the pointer (OPTICON_POINTER): where `PointedSplit` would have cut each, written to
/// OPTICON_CUTS as [{id, before: [words], after: [words], end: <first part's end>, start: <second part's start>}].
final class PointedStoredLinesProbe: XCTestCase {
  func testCutsOfStoredLines() throws {
    let env = ProcessInfo.processInfo.environment
    guard let linesPath = env["OPTICON_LINES"], let wordsPath = env["OPTICON_WORDS_OUT"], let pointerPath = env["OPTICON_POINTER"],
      let outPath = env["OPTICON_CUTS"]
    else { throw XCTSkip("set OPTICON_LINES, OPTICON_WORDS_OUT, OPTICON_POINTER, OPTICON_CUTS") }
    func read(_ path: String) throws -> [[Any]] { try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? [[Any]] ?? [] }
    let words: [PointedSplit.Word] = try read(wordsPath).compactMap { r in
      guard let t = r[0] as? String, let s = r[1] as? Double, let d = r[2] as? Double else { return nil }
      return (text: t, start: s, duration: d)
    }.sorted { $0.start < $1.start }
    let pointer = try read(pointerPath).compactMap { r -> PointedSplit.Sample? in
      guard let t = r[0] as? Double, let x = (r[1] as? NSNumber)?.doubleValue, let y = (r[2] as? NSNumber)?.doubleValue else { return nil }
      return .init(time: t, x: x, y: y)
    }
    let gestures = PointedSplit.gestures(in: pointer)
    var out: [[String: Any]] = []
    var lines = 0
    for row in try read(linesPath) {
      guard let id = (row[0] as? NSNumber)?.intValue, let start = row[1] as? Double, let end = row[2] as? Double else { continue }
      lines += 1
      let said = words.filter { $0.start + $0.duration / 2 >= start - 0.3 && $0.start + $0.duration / 2 <= end + 0.3 }
      var from = 0
      for k in PointedSplit.cuts(said, gestures: gestures) {
        out.append(["id": id, "before": said[from...k].map(\.text), "after": said[(k + 1)...].map(\.text),
                    "end": said[k].start + said[k].duration, "start": said[k + 1].start])
        from = k + 1
      }
    }
    print("\(lines) lines, \(gestures.count) gestures, \(out.count) cuts")
    try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted]).write(to: URL(fileURLWithPath: outPath))
  }
}

/// Opt-in: a stretch of the real library's transcript (OPTICON_TRANSCRIPT_FROM, _TO: Unix seconds; only read), as
/// it's joined into lines with what the pointer circled, and without.
final class PointedTranscriptProbe: XCTestCase {
  func testJoinedLines() throws {
    let env = ProcessInfo.processInfo.environment
    guard let from = env["OPTICON_TRANSCRIPT_FROM"].flatMap(Double.init), let to = env["OPTICON_TRANSCRIPT_TO"].flatMap(Double.init)
    else { throw XCTSkip("set OPTICON_TRANSCRIPT_FROM, OPTICON_TRANSCRIPT_TO") }
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: MCPServer.storageFolder()))
    let lines = db.captions(from: from, to: to)
    let path = db.pointerPath(from: from - 2, to: to + 1)
    let gestures = PointedSplit.gestures(in: path)
    print("\(lines.count) lines, \(path.count) pointer samples, \(gestures.count) gestures")
    for g in gestures { print(String(format: "  gesture %.1f-%.1f at (%.0f, %.0f) r%.0f", g.start - from, g.end - from, g.x, g.y, g.radius)) }
    print("without: \(Caption.mergedBySpeaker(lines).count) lines")
    for c in Caption.mergedBySpeaker(lines, gestures: gestures) {
      print(String(format: "%5.1f-%5.1f  %@", c.start - from, c.end - from, c.text))
    }
  }
}
