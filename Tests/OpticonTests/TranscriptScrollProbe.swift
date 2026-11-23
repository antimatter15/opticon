import XCTest
import SwiftUI
import Vision
@testable import Opticon

/// Opt-in (OPTICON_SCROLL_PROBE=1): the transcript card opened on lines across a long transcript (of lines of mixed
/// lengths), as from clicking a caption in Playback: whether lines are in sight, and the line opened on.
final class TranscriptScrollProbe: XCTestCase {
  @MainActor func testOpensOnTheLine() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_SCROLL_PROBE"] == "1")
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("scroll-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 + 9 * 3600
    let words = "the quick brown fox jumps over the lazy dog while everyone in the meeting keeps talking about plans".split(separator: " ")
    var lines: [Caption] = []
    var t = day
    for i in 0..<400 {
      let n = [3, 8, 40, 90, 15, 160][i % 6]
      let text = (0..<n).map { words[($0 + i) % words.count] }.joined(separator: " ")
      lines.append(Caption(start: t, end: t + 3, text: text, speaker: i % 3))
      t += 6
    }
    db.addCaptions(lines)
    var failures: [String] = []
    for pick in [0, 1, 50, 200, 350, 390, 397, 398, 399] {
      let model = PlaybackModel(); model.database = db
      model.openTranscript(at: lines[pick].start)
      for _ in 0..<300 where model.transcriptLines.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
      let focus = lines[pick].start
      let host = NSHostingView(rootView: TranscriptCard(model: model, lines: model.transcriptLines, focus: focus).environment(\.colorScheme, .dark))
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = host
      window.orderFrontRegardless()
      try await Task.sleep(nanoseconds: 600_000_000)
      let scroll = try XCTUnwrap(Self.scrollViews(in: host).first)
      let doc = scroll.documentView?.frame ?? .zero
      let visible = scroll.documentVisibleRect
      // The line's text on screen: one of the hosting view's accessibility children? Measured simply: what share of
      // the visible part is inside the content.
      let inside = visible.intersection(CGRect(origin: .zero, size: doc.size)).height / max(1, visible.height)
      // The picked line's time read off the card as drawn (with Vision).
      let label = TimeFormat.seconds.string(from: Date(timeIntervalSince1970: focus))
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      try VNImageRequestHandler(cgImage: try XCTUnwrap(rep.cgImage)).perform([request])
      let read = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
      let seen = read.contains { $0.replacingOccurrences(of: "\u{202F}", with: " ").contains(label.replacingOccurrences(of: "\u{202F}", with: " ")) }
      let times = read.filter { $0.hasSuffix("AM") || $0.hasSuffix("PM") }
      let line = String(format: "pick %3d: content %.0f tall, showing %.0f…%.0f (%.0f%% content), its line (%@) %@; times shown %@", pick, doc.height, visible.minY,
                        visible.maxY, inside * 100, label, seen ? "in sight" : "NOT in sight", times.prefix(3).joined(separator: ", "))
      print("PROBE", line)
      if inside < 0.5 || !seen { failures.append(line) }
      if let out = ProcessInfo.processInfo.environment["OPTICON_SCROLL_OUT"], let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/pick-\(pick).png"))
      }
      window.orderOut(nil)
    }
    XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
  }

  static func texts(in element: Any) -> [(text: String, frame: CGRect)] {
    guard let obj = element as? NSObject else { return [] }
    var out: [(String, CGRect)] = []
    func attr(_ name: NSAccessibility.Attribute) -> Any? { obj.accessibilityAttributeValue(name) }
    let value = (attr(.value) as? String) ?? (attr(.title) as? String) ?? (attr(.description) as? String) ?? ""
    if !value.isEmpty, let p = (attr(.position) as? NSValue)?.pointValue, let z = (attr(.size) as? NSValue)?.sizeValue {
      // (Accessibility's positions are from the top of the main screen; turned to the bottom-up kind.)
      let h = NSScreen.screens.first?.frame.height ?? 0
      out.append((value, CGRect(x: p.x, y: h - p.y - z.height, width: z.width, height: z.height)))
    }
    for child in (attr(.children) as? [Any]) ?? [] { out += texts(in: child) }
    return out
  }

  static func scrollViews(in view: NSView) -> [NSScrollView] {
    (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
  }
}
