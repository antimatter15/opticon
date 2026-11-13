import XCTest
import SwiftUI
@testable import Opticon

/// Pictures of the globe (and its gadgets) alone, for checking web/prologue/js/diorama.js against:
/// build/web-ref/views/diorama-<chapter>-<event>@<lu>.png and gadget-<chapter>-<event>@<lu>.png.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefDioramaTests
///
/// OPTICON_DIORAMA_ONLY="14:16:0.5,20:8:0.6" picks the globe's moments.
final class WebRefDioramaTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref/views").standardizedFileURL
  private var on: Bool { ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" }

  /// The content of the globe's window when the history is 1440 x 900 (`Stage.map`, less the title bar):
  /// 996 x 674 of scene, 33% by 44% of it.
  static let mapSize = CGSize(width: 996 * 0.33, height: 674 * 0.44 - 22)
  /// … and of its gadget's (`Stage.gadget`).
  static let gadgetSize = CGSize(width: 996 * 0.33, height: 674 * 0.26 - 22)

  /// The view at its own (fractional) size in the top left corner of a picture of whole points.
  private func shoot<V: View>(_ view: V, size: CGSize, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let whole = CGSize(width: ceil(size.width), height: ceil(size.height))
    let framed = view.frame(width: size.width, height: size.height).frame(width: whole.width, height: whole.height, alignment: .topLeading)
      .background(Desk.gray(0.12))
    let host = NSHostingView(rootView: framed.environment(\.colorScheme, .dark))
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: whole), styleMask: [.titled], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: .darkAqua)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: whole)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
  }

  @MainActor
  func testRenderGlobe() throws {
    guard on else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    var stops: [(Int, Int, Double)] = [
      (11, 0, 0.5), (11, 3, 0.6), (11, 4, 0.5), (11, 10, 0.6), (11, 14, 0.5), (11, 15, 0.6),
      (12, 0, 0.5), (12, 3, 0.6), (12, 7, 0.5), (12, 10, 0.6),
      (13, 0, 0.6), (13, 8, 0.2), (13, 15, 0.6), (13, 20, 0.6),
      (14, 4, 0.6), (14, 6, 0.5), (14, 16, 0.3), (14, 16, 0.44), (14, 16, 0.5), (14, 16, 0.75),
      (15, 0, 0.5), (15, 4, 0.6), (15, 6, 0.5), (15, 13, 0.6),
      (16, 5, 0.6), (16, 8, 0.35), (16, 8, 0.9), (16, 11, 0.6), (16, 12, 0.5),
      (17, 0, 0.6), (17, 4, 0.6), (17, 6, 0.5), (17, 13, 0.6), (17, 16, 0.5), (17, 19, 0.6),
      (18, 2, 0.6), (18, 5, 0.6), (18, 12, 0.6),
      (19, 0, 0.6), (19, 4, 0.5), (19, 7, 0.6), (19, 13, 0.6),
      (20, 6, 0.35), (20, 8, 0.6), (20, 11, 0.6), (20, 13, 0.6), (20, 15, 0.6),
      (21, 1, 0.6), (21, 6, 0.6), (21, 8, 0.6), (21, 11, 0.5), (21, 16, 0.5), (21, 19, 0.6),
      (22, 1, 0.6), (22, 9, 0.6), (23, 4, 0.5), (23, 8, 0.6), (24, 3, 0.6), (24, 8, 0.6),
    ]
    if let spec = ProcessInfo.processInfo.environment["OPTICON_DIORAMA_ONLY"] {
      stops = spec.split(separator: ",").compactMap { item in
        let f = item.split(separator: ":").compactMap { Double($0) }
        return f.count == 3 ? (Int(f[0]), Int(f[1]), f[2]) : nil
      }
    }
    var facing: [String] = []
    for (i, k, lu) in stops where Diorama.hasMap(i) && CosmicPrologue.chapters[i].events.indices.contains(k) {
      try shoot(DioramaMap(chapter: i, event: k, lu: lu), size: Self.mapSize,
                to: Self.build.appendingPathComponent(String(format: "diorama-%02d-%02d@%.2f.png", i, k, lu)))
      let f = DioramaMap.facing(chapter: i, event: k, lu: lu)
      facing.append(String(format: "%d %d %.2f %.9f %.9f %.9f", i, k, lu, f.0, f.1, CosmicPrologue.yearsAgo(at: CosmicPrologue.position(chapter: i, event: k, lu: lu)) / 1e6))
    }
    // Where the globe faced in each (longitude, latitude) and how many million years ago it was: numbers to check the port's against.
    try facing.joined(separator: "\n").write(to: Self.build.appendingPathComponent("diorama-facing.txt"), atomically: true, encoding: .utf8)
  }

  @MainActor
  func testRenderGadget() throws {
    guard on else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    // The family tree (chapter 15) and the brain-size gauge (the others).
    for (i, k, lu) in [(15, 0, 0.3), (15, 7, 0.6), (15, 13, 0.6), (16, 0, 0.6), (16, 7, 0.4), (17, 0, 0.9)] {
      try shoot(DioramaGadget(chapter: i, event: k, lu: lu), size: Self.gadgetSize,
                to: Self.build.appendingPathComponent(String(format: "gadget-%02d-%02d@%.2f.png", i, k, lu)))
    }
  }
}
