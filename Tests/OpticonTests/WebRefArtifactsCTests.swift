import XCTest
import SwiftUI
import AppKit
@testable import Opticon

/// Pictures of the two views of the history that aren't artifacts (the early Earth's weather card and the
/// young Earth), for checking web/prologue/js/artifacts-c.js against: build/web-ref/views/….
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefArtifactsCTests
final class WebRefArtifactsCTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref/views").standardizedFileURL

  private func shoot<V: View>(_ view: V, size: CGSize, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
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

  @MainActor
  func testRenderViews() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    for event in [-3, -2, -1, 0, 4, 11, 13, 14, 15] {
      for lu in [0.3, 0.9] {
        try shoot(EarlyWeatherView(event: event, lu: lu).frame(width: 360, height: 440), size: CGSize(width: 360, height: 440),
                  to: Self.build.appendingPathComponent(String(format: "earlyWeather@%d@%.2f.png", event, lu)))
      }
    }
    // (The young Earth turns with the clock; here the clock is stopped at 1234.5 s.)
    let us: [Double] = [0.05, 0.12, 0.2, 0.25, 0.3, 0.33, 0.37, 0.42, 0.48, 0.55, 0.66, 0.72, 0.8, 0.9, 1]
    for (size, list) in [(CGSize(width: 720, height: 560), us), (CGSize(width: 300, height: 300), us.filter { $0 > 0.45 })] {
      for u in list {
        let view = Canvas { ctx, size in EarthBirthView.paint(ctx, size, u: u, time: 1234.5) }
          .background(Color(red: 0.03, green: 0.05, blue: 0.12)).frame(width: size.width, height: size.height)
        try shoot(view, size: size, to: Self.build.appendingPathComponent(String(format: "earthBirth-%d@%.2f.png", Int(size.width), u)))
      }
    }
  }
}
