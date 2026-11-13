import XCTest
import SwiftUI
@testable import Opticon

/// Pictures of the windows the scene builds on the fly (so `WebExportTests` has none of them), for checking
/// web/prologue/js/artifacts-a.js: the asteroid's DM, and xtinction.com at the Ice Age cull.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefArtifactsATests
///
/// Writes build/web-ref/artA/<name>@<t>.png (dark, 2 pixels per point).
final class WebRefArtifactsATests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref/artA").standardizedFileURL

  @MainActor
  func testRenderOnTheFlyArtifacts() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    try FileManager.default.createDirectory(at: Self.build, withIntermediateDirectories: true)
    let shots: [(String, Artifact, [Double])] = [
      ("xtinctionDM", .xtinctionDM, [0.06, 0.2, 0.32, 0.6]),
      ("xtinction-iceage", .xtinction(XtinctionApp.iceAge), [0.15, 0.4, 0.6, 0.9]),
    ]
    for (name, artifact, moments) in shots {
      for t in moments {
        let view = ArtifactView(artifact: artifact, t: t).frame(width: artifact.size.width, height: artifact.size.height).environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: artifact.size), styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .darkAqua)
        win.contentView = host
        host.frame = NSRect(origin: .zero, size: artifact.size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: Self.build.appendingPathComponent(String(format: "%@@%.2f.png", name, t)))
      }
    }
  }
}
