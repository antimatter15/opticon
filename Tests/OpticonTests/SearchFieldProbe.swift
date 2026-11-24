import XCTest
import SwiftUI
@testable import Opticon

/// Opt-in (OPTICON_SEARCH_PROBE=1): the search bar with a question long enough to wrap, typed, pasted and set
/// directly: whether the field grows to show every line (its text not scrolled out of sight).
final class SearchFieldProbe: XCTestCase {
  static let question = "make a guide for how to create a bust, process it and then print it on form studio and then postprocess"

  @MainActor func testLongQuestionShowsEveryLine() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_SEARCH_PROBE"] == "1")
    _ = NSApplication.shared
    var failures: [String] = []
    for way in ["typed", "pasted", "set"] {
      let model = PlaybackModel()
      let host = NSHostingView(rootView: SearchPanel(model: model, close: {}).frame(width: 600).environment(\.colorScheme, .dark))
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
      window.contentView = host
      window.makeKeyAndOrderFront(nil)
      try await Task.sleep(nanoseconds: 300_000_000)
      let field = try XCTUnwrap(Self.views(in: host).first { $0 is NSTextField || $0 is NSTextView })
      window.makeFirstResponder(field)
      try await Task.sleep(nanoseconds: 200_000_000)
      let editor = window.firstResponder as? NSTextView
      switch way {
      case "typed": for ch in Self.question { editor?.insertText(String(ch), replacementRange: editor?.selectedRange() ?? NSRange()) }
      case "pasted":
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.question, forType: .string)
        editor?.paste(nil)
      default: model.query = Self.question
      }
      try await Task.sleep(nanoseconds: 600_000_000)
      let tv = (window.firstResponder as? NSTextView) ?? editor
      let used = tv.flatMap { t in t.layoutManager.map { lm in lm.usedRect(for: t.textContainer!).height } } ?? -1
      let clip = tv?.enclosingScrollView?.contentView
      let shown = clip?.bounds.height ?? tv?.visibleRect.height ?? -1
      let scrolled = clip?.bounds.minY ?? 0
      let line = String(format: "%@: text %.0f tall, field shows %.0f, scrolled %.0f, field frame %@, query %d chars", way, used, shown, scrolled,
                        NSStringFromRect(field.frame), model.query.count)
      print("PROBE", line)
      if let out = ProcessInfo.processInfo.environment["OPTICON_SEARCH_OUT"], let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/search-\(way).png"))
      }
      if used > shown + 1 || scrolled > 1 { failures.append(line) }
      window.orderOut(nil)
    }
    XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
  }

  static func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap { views(in: $0) } }
}
