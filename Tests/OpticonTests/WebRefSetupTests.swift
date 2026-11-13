import XCTest
import SwiftUI
@testable import Opticon

/// More pictures of the Setup Assistant's window for checking web/prologue/js/setup.js against, at the
/// moments WebExportTests.testRenderSetup doesn't take (pages sliding in, buttons held down, fades):
///
///     OPTICON_WEB_EXPORT=1 OPTICON_SETUP_ONLY="1:1:0.93,3:0:0.34" swift test --filter WebRefSetupTests
///
/// writes build/web-ref/setup/<chapter>-<event>@<fraction>.png for each "chapter:event:fraction".
final class WebRefSetupTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref").standardizedFileURL

  @MainActor
  func testRenderSetupMoments() throws {
    let env = ProcessInfo.processInfo.environment
    guard env["OPTICON_WEB_EXPORT"] == "1", let spec = env["OPTICON_SETUP_ONLY"] else { throw XCTSkip("set OPTICON_WEB_EXPORT=1 and OPTICON_SETUP_ONLY") }
    _ = NSApplication.shared
    let size = SetupAssistant.size
    for item in spec.split(separator: ",") {
      let f = item.split(separator: ":").compactMap { Double($0) }
      guard f.count == 3 else { continue }
      let url = Self.build.appendingPathComponent(String(format: "setup/%02d-%02d@%.2f.png", Int(f[0]), Int(f[1]), f[2]))
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let view = SetupAssistantView(chapter: Int(f[0]), event: Int(f[1]), lu: f[2]).frame(width: size.width, height: size.height)
      let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
      let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
      win.appearance = NSAppearance(named: .darkAqua)
      win.contentView = host
      host.frame = NSRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.3))
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }
  }
}
