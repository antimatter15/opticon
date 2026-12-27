import XCTest
import SwiftUI
import WebKit
@testable import Opticon

/// Opt-in (OPTICON_REPORT_PROBE=<a report's .html>, OPTICON_REPORT_OUT=<folder>): the report viewer's card drawn with
/// that page (copied into a made-up task's folder), as a PNG, and whether the page loaded in its web view.
final class ReportViewerProbe: XCTestCase {
  @MainActor func testDrawsTheViewer() async throws {
    let env = ProcessInfo.processInfo.environment
    try XCTSkipUnless(env["OPTICON_REPORT_PROBE"] != nil)
    let source = URL(fileURLWithPath: env["OPTICON_REPORT_PROBE"]!)
    _ = NSApplication.shared
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("report-probe-\(UUID().uuidString)").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    let task = AgentTask(prompt: "a report of my week", agent: .claudeCode, executable: URL(fileURLWithPath: "/usr/bin/true"), storage: dir, viewing: nil, path: "/usr/bin:/bin")
    try FileManager.default.createDirectory(at: task.folder, withIntermediateDirectories: true)
    let page = task.folder.appendingPathComponent("report.html")
    try FileManager.default.copyItem(at: source, to: page)
    db.saveAgentTask(task.record)
    AgentRunner.shared.attachForTesting(db)
    defer { AgentRunner.shared.attachForTesting(nil) }
    XCTAssertNotNil(AgentRunner.shared.author(ofReport: page))

    let host = NSHostingView(rootView: ReportViewerCard(first: page, controller: .shared))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
    if let look = env["OPTICON_REPORT_LOOK"] { window.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
    window.contentView = host
    window.orderFrontRegardless()
    try await Task.sleep(nanoseconds: 2_500_000_000)
    func webs(_ v: NSView) -> [WKWebView] { (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(webs) }
    let web = try XCTUnwrap(webs(host).first)
    print("PROBE web frame", web.frame, "title", web.title ?? "-", "url", web.url?.lastPathComponent ?? "-")
    XCTAssertEqual(web.url?.lastPathComponent, "report.html")
    // The page's `opticon` reaches the viewer: state kept in the task's folder.
    let kept = try await web.callAsyncJavaScript("await opticon.state.set('probe', [1, 2]); return JSON.stringify(await opticon.state.all())", contentWorld: .page) as? String
    print("PROBE state", kept ?? "-")
    XCTAssertEqual(kept, #"{"probe":[1,2]}"#)
    XCTAssertEqual(ReportBridge.stateValue("probe", in: task.folder), "[1,2]")
    // The pointer over a link to a moment: the screen then, in a panel by the link.
    let hovered = try await web.evaluateJavaScript("(() => { const a = document.querySelector('a[href^=\"opticon:\"]'); if (!a) return null; a.dispatchEvent(new MouseEvent('mouseover', {bubbles: true})); return a.href })()") as? String
    if let hovered {
      try await Task.sleep(nanoseconds: 1_200_000_000)
      let panel = window.childWindows?.first
      print("PROBE hovered", hovered, "panel", panel?.frame ?? .zero, "window", window.frame)
      XCTAssertEqual(panel?.isVisible, true)
      if let out = env["OPTICON_REPORT_OUT"], let view = panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/moment.png"))
      }
      _ = try? await web.evaluateJavaScript("document.dispatchEvent(new MouseEvent('mouseleave'))")
      try await Task.sleep(nanoseconds: 300_000_000)
      XCTAssertNotEqual(panel?.isVisible, true)
    }
    if let out = env["OPTICON_REPORT_OUT"] {
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/viewer.png"))
      let shot = try await web.takeSnapshot(configuration: nil)
      try shot.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }?
        .write(to: URL(fileURLWithPath: "\(out)/page.png"))
    }
  }

  /// Opt-in (OPTICON_REPORT_LINKS=<a folder of a daemon's reports>, OPTICON_REPORT_FROM=<one's file name>): the links
  /// from each report to the one before are clicked in turn, and the page shown checked to have followed each.
  @MainActor func testFollowsLinksBetweenReports() async throws {
    let env = ProcessInfo.processInfo.environment
    try XCTSkipUnless(env["OPTICON_REPORT_LINKS"] != nil)
    let source = URL(fileURLWithPath: env["OPTICON_REPORT_LINKS"]!)
    _ = NSApplication.shared
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("report-probe-\(UUID().uuidString)").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try XCTUnwrap(TextDatabase(folder: dir))
    let task = AgentTask(prompt: "a report of my day", agent: .claudeCode, executable: URL(fileURLWithPath: "/usr/bin/true"), storage: dir, viewing: nil, path: "/usr/bin:/bin")
    try FileManager.default.createDirectory(at: task.folder, withIntermediateDirectories: true)
    for file in try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) where file.pathExtension == "html" {
      try FileManager.default.copyItem(at: file, to: task.folder.appendingPathComponent(file.lastPathComponent))
    }
    db.saveAgentTask(task.record)
    AgentRunner.shared.attachForTesting(db)
    defer { AgentRunner.shared.attachForTesting(nil) }
    let page = task.folder.appendingPathComponent(env["OPTICON_REPORT_FROM"]!)

    let host = NSHostingView(rootView: ReportViewerCard(first: page, controller: .shared))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    window.orderFrontRegardless()
    try await Task.sleep(nanoseconds: 2_500_000_000)
    func webs(_ v: NSView) -> [WKWebView] { (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(webs) }
    let wait = UInt64(env["OPTICON_REPORT_WAIT"].flatMap(Double.init) ?? 1.5)
    var missed = 0
    for step in 0..<12 {
      let web = try XCTUnwrap(webs(host).first)
      let now = web.url?.lastPathComponent ?? "-"
      let js = "(() => { const a = [...document.querySelectorAll('a[href$=\".html\"]')].find(a => a.getAttribute('href') < location.pathname.split('/').pop()); if (!a) return null; a.click(); return a.getAttribute('href') })()"
      guard let want = try await web.evaluateJavaScript(js) as? String else { print("PROBE no earlier link on", now); break }
      try await Task.sleep(nanoseconds: wait * 1_000_000_000 + 400_000_000)
      let got = webs(host).first?.url?.lastPathComponent ?? "-"
      print("PROBE step", step, now, "->", want, got == want ? "ok" : "MISSED (shows \(got), title \(webs(host).first?.title ?? "-"))")
      if got != want { missed += 1 }
    }
    XCTAssertEqual(missed, 0)
  }
}
