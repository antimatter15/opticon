import XCTest
import SwiftUI
@testable import Opticon

/// Pictures of the Black Death's extra popups (`Artifact.plagueMini`), which aren't in the table of
/// windows, for checking web/prologue/js/parody-3.js: build/web-ref/views/plagueMini-<n>.png.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefParody3Tests
final class WebRefParody3Tests: XCTestCase {
  private static let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref/views").standardizedFileURL

  @MainActor
  func testRenderPlagueMinis() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    try FileManager.default.createDirectory(at: Self.out, withIntermediateDirectories: true)
    for n in 0..<PlagueMini.all.count {
      let artifact = Artifact.plagueMini(n), size = artifact.size
      let view = ArtifactView(artifact: artifact, t: 0.6).frame(width: size.width, height: size.height).environment(\.colorScheme, .dark)
      let host = NSHostingView(rootView: view)
      let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
      win.appearance = NSAppearance(named: .darkAqua)
      win.contentView = host
      host.frame = NSRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.25))
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: Self.out.appendingPathComponent("plagueMini-\(n).png"))
    }
  }
}
