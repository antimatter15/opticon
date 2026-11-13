import XCTest
import SwiftUI
@testable import Opticon

/// References for the web history's shell (web/prologue/js/timeline.js): what the history's search finds,
/// and pictures of Playback in the history with the timeline settled, at the end of history, with a
/// search, a picked range, a selection and the click hint.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefTimelineTests
final class WebRefTimelineTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref").standardizedFileURL
  private var on: Bool { ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" }

  /// build/web-ref/search.json: for every query in build/web-ref/search-queries.json (or a short list),
  /// what `CosmicPrologue.search` gives, in order.
  func testDumpSearch() throws {
    guard on else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    var queries = ["copper", "Chicxulub", "What hath God wrought", "the", "moon", "big bang", "galileo", "zzzz", "é", "cafe", "of the", "1969"]
    if let data = try? Data(contentsOf: Self.build.appendingPathComponent("search-queries.json")),
      let list = try? JSONSerialization.jsonObject(with: data) as? [String] { queries = list }
    var out: [String: Any] = [:]
    for q in queries {
      out[q] = CosmicPrologue.search(q).map { h in
        ["frameIndex": h.frameIndex, "prologue": h.prologue ?? -1, "snippet": h.snippet, "app": h.app ?? "", "id": h.id] as [String: Any]
      }
    }
    // (The dates on their own: they don't depend on the query.)
    var when: [String: String] = [:]
    for h in CosmicPrologue.search("a") + CosmicPrologue.search("e") + CosmicPrologue.search("i") + CosmicPrologue.search("o") {
      when["\(h.frameIndex)"] = CosmicPrologue.yearText(at: h.prologue ?? 0, epochDate: Date(timeIntervalSince1970: 0))
    }
    let all: [String: Any] = [
      "results": out, "when": when,
      "terms": Dictionary(uniqueKeysWithValues: Array(Set(queries.prefix(400))).map { ($0, TextDatabase.queryTerms($0)) }),
    ]
    try FileManager.default.createDirectory(at: Self.build, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .withoutEscapingSlashes])
      .write(to: Self.build.appendingPathComponent("search.json"))
  }

  private func shoot<V: View>(_ view: V, to name: String, settle: TimeInterval = 1.6) throws {
    let size = CGSize(width: 1440, height: 900)
    let url = Self.build.appendingPathComponent("tl/\(name).png")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: .darkAqua)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    // (Long enough for the timeline to have slid up into place.)
    RunLoop.main.run(until: Date().addingTimeInterval(settle))
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
  }

  /// build/web-ref/tl/<name>.png (1440 x 900, dark) and build/web-ref/tl/index.json (what each one shows).
  /// OPTICON_TL_ONLY="end,clip" keeps the ones whose name contains one of these.
  @MainActor
  func testRenderTimeline() async throws {
    guard on else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    let only = ProcessInfo.processInfo.environment["OPTICON_TL_ONLY"]?.split(separator: ",").map(String.init)
    func wanted(_ name: String) -> Bool { only.map { $0.contains { name.contains($0) } } ?? true }
    var index: [String: Any] = [:]
    let CP = CosmicPrologue.self

    // Plain moments, the end of history among them.
    var moments: [(String, Double)] = [
      ("at-00", CP.position(chapter: 0, event: 0, lu: 0.3)),
      ("at-05", CP.position(chapter: 5, event: 0, lu: 0.5)),
      ("at-13", CP.position(chapter: 13, event: 0, lu: 0.5)),
      ("at-19", CP.position(chapter: 19, event: 11, lu: 0.5)),
      ("at-22", CP.position(chapter: 22, event: 3, lu: 0.2)),
      ("at-24", CP.position(chapter: 24, event: 2, lu: 0.5)),
      ("end-gap", CP.starts[CP.chapters.count - 2] + CP.chapters[CP.chapters.count - 2].length * 0.5),
      ("end-before", CP.epochStart - 0.3),
      ("end-start", CP.epochStart + 0.2),
      ("end-epoch", CP.epoch),
      ("end-end", CP.end),
    ]
    moments = moments.filter { wanted($0.0) }
    for (name, p) in moments {
      let model = PlaybackModel()
      model.setPrologue(p)
      try await Task.sleep(nanoseconds: 200_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: name)
      index[name] = ["p": p]
    }

    // A search: the list alone, then the first result picked (with the matches found on the desktop).
    for (n, q) in ["copper", "Chicxulub", "moon landing", "zzzz", "telegraph"].enumerated() where wanted("search-\(n)") {
      let model = PlaybackModel()
      model.prologueSceneSize = CGSize(width: 1440, height: 900)
      model.setPrologue(CP.position(chapter: 13, event: 0, lu: 0.5))
      model.query = q
      try await Task.sleep(nanoseconds: 400_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "search-\(n)-list")
      index["search-\(n)-list"] = ["p": model.prologue ?? -1, "q": q, "hits": model.hits.count]
      guard !model.hits.isEmpty else { continue }
      model.selectHit(0)
      try await Task.sleep(nanoseconds: 3_000_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "search-\(n)-picked")
      index["search-\(n)-picked"] = [
        "p": model.prologue ?? -1, "q": q, "selected": 0,
        "highlights": model.prologueHighlights.map { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] },
      ]
    }

    // A range picked on the timeline (shift-drag).
    if wanted("clip") {
      let model = PlaybackModel()
      let p = CP.position(chapter: 22, event: 3, lu: 0.2)
      model.setPrologue(p)
      model.prologueClip = (p - 12)...(p + 20)
      try await Task.sleep(nanoseconds: 200_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "clip")
      index["clip"] = ["p": p, "clip": [p - 12, p + 20], "summary": model.clipSummary]
    }
    // A region selected on the desktop.
    if wanted("selection") {
      let model = PlaybackModel()
      let p = CP.position(chapter: 22, event: 3, lu: 0.2)
      model.setPrologue(p)
      model.dragSelection(from: CGPoint(x: 0.2, y: 0.2), to: CGPoint(x: 0.5, y: 0.5), bottom: 450, viewHeight: 900)
      try await Task.sleep(nanoseconds: 200_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "selection")
      index["selection"] = ["p": p, "selection": [0.2, 0.2, 0.3, 0.3]]
      // One that reaches under the search bar: it and the timeline tuck away into a nub.
      model.dragSelection(from: CGPoint(x: 0.6, y: 0.8), to: CGPoint(x: 0.3, y: 0.5), bottom: 720, viewHeight: 900)
      try await Task.sleep(nanoseconds: 600_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "selection-low")
      index["selection-low"] = ["p": p, "selection": [0.3, 0.5, 0.3, 0.3]]
    }
    // A click on the desktop: the hint beside the pointer.
    if wanted("click") {
      let model = PlaybackModel()
      let p = CP.position(chapter: 22, event: 3, lu: 0.2)
      model.setPrologue(p)
      model.clickedScreen(at: CGPoint(x: 500, y: 300))
      try await Task.sleep(nanoseconds: 300_000_000)
      try shoot(PlaybackView(model: model, close: {}), to: "click", settle: 1.0)
      index["click"] = ["p": p, "click": [500, 300]]
    }

    let url = Self.build.appendingPathComponent("tl/index.json")
    var merged = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]) ?? [:]
    for (k, v) in index { merged[k] = v }
    try JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys, .prettyPrinted]).write(to: url)
  }
}
