import AppKit
import JavaScriptCore
import SwiftUI
import WebKit

// The history before your recordings is written once, in HTML and JavaScript (web/prologue: the same files
// the website is made of), and the app shows it in a web view. What the app draws itself (the timeline, the
// search bar, the welcome card) asks that code for what it needs: the chapters and the text of a moment
// from `CosmicPrologue` (PrologueModel.swift), search results and where the matches are from the page.

enum PrologueWeb {
  /// web/prologue: in the app (Contents/Resources/PrologueWeb, put there by scripts/build.sh) or, run from
  /// the package (tests, `swift run`), in the repository.
  static let folder: URL? = {
    if let u = Bundle.main.url(forResource: "PrologueWeb", withExtension: nil) { return u }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("web/prologue")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }()

  /// What the page may read: its own folder and the pictures its `img` points at (Resources/Prologue, beside
  /// it in the app; two folders up in the repository).
  static var readable: URL? {
    guard let folder else { return nil }
    let pictures = folder.appendingPathComponent("img").resolvingSymlinksInPath()
    var a = folder.resolvingSymlinksInPath().pathComponents, b = pictures.pathComponents
    var shared: [String] = []
    while let x = a.first, let y = b.first, x == y { shared.append(x); a.removeFirst(); b.removeFirst() }
    return shared.count > 1 ? URL(fileURLWithPath: NSString.path(withComponents: shared), isDirectory: true) : folder
  }

  /// The pictures' folder (Resources/Prologue), which also has their credits.
  static var pictures: URL? {
    if let u = Bundle.main.url(forResource: "Prologue", withExtension: nil) { return u }
    return folder?.appendingPathComponent("img").resolvingSymlinksInPath()
  }
}

/// The pictures in the history: who made each one (Resources/Prologue/credits.json), for the acknowledgements.
enum ProloguePhotos {
  struct Credit: Decodable { let title: String; let author: String; let license: String; let url: String }
  static let credits: [String: Credit] = {
    guard let u = PrologueWeb.pictures?.appendingPathComponent("credits.json"), let d = try? Data(contentsOf: u) else { return [:] }
    return (try? JSONDecoder().decode([String: Credit].self, from: d)) ?? [:]
  }()
}

/// A web view that's only looked at: clicks, drags and scrolling go to what's around it (Playback's own
/// selection layer and timeline).
private final class PassiveWebView: WKWebView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override var acceptsFirstResponder: Bool { false }
  override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}

/// The history's page (web/prologue/index.html?embed=1) in a web view: the desktop at a position.
@MainActor
final class PrologueWebPage: NSObject, WKNavigationDelegate {
  /// The one Playback shows.
  static let shared = PrologueWebPage()
  /// One that's never on screen, for pictures at any size (a video of the history).
  private static var offscreen: PrologueWebPage?

  let view: WKWebView
  private var window: NSWindow?
  private var loading = false
  private var ready = false
  private var waiting: [CheckedContinuation<Void, Never>] = []
  /// The position the page was last asked to show, and the one it should show once that's done.
  private var showing: Double?
  private var wanted: Double?
  private var busy = false

  init(offscreenSize: CGSize? = nil) {
    let config = WKWebViewConfiguration()
    config.suppressesIncrementalRendering = true
    // The page is files on disk, and to a web view every file is a site of its own: without this its symbols
    // (pictures used as masks) and the pictures its canvases draw count as another site's, and aren't drawn.
    config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
    let frame = CGRect(origin: .zero, size: offscreenSize ?? CGSize(width: 1440, height: 900))
    view = PassiveWebView(frame: frame, configuration: config)
    view.setValue(false, forKey: "drawsBackground")  // (nothing white before the page is up: what's behind is black)
    view.appearance = NSAppearance(named: .darkAqua)
    view.allowsMagnification = false
    super.init()
    view.navigationDelegate = self
    if let size = offscreenSize {
      // (In a window, though one nobody sees: a view outside any window isn't kept drawn.)
      let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.appearance = NSAppearance(named: .darkAqua)
      w.contentView = view
      w.orderBack(nil)
      window = w
    }
  }

  /// Starts loading the page (once), opening at `p`.
  func load(at p: Double? = nil) {
    guard !loading, let folder = PrologueWeb.folder, let readable = PrologueWeb.readable else { return }
    loading = true
    var parts = URLComponents(url: folder.appendingPathComponent("index.html"), resolvingAgainstBaseURL: false)!
    parts.queryItems = [URLQueryItem(name: "embed", value: "1"), URLQueryItem(name: "scheme", value: "dark")]
      + ((p ?? wanted).map { [URLQueryItem(name: "p", value: String($0))] } ?? [])
    showing = p ?? wanted
    view.loadFileURL(parts.url!, allowingReadAccessTo: readable)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { pollReady(until: Date().addingTimeInterval(20)) }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
  /// The page's process went away (the system does that to save memory): load it again when next needed.
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    loading = false; ready = false; busy = false; showing = nil
    if view.window != nil, window == nil { load() }
  }

  private func failed(_ error: Error) {
    NSLog("Opticon: the history's page didn't load: \(error.localizedDescription)")
    loading = false
    release()
  }

  /// The page says it's up by defining `OpticonEmbed` (after every script and the first drawing).
  private func pollReady(until deadline: Date) {
    view.evaluateJavaScript("typeof window.OpticonEmbed === 'object'") { [weak self] value, _ in
      Task { @MainActor in
        guard let self, self.loading, !self.ready else { return }
        if value as? Bool == true {
          self.ready = true
          self.release()
          self.flush()
        } else if Date() < deadline {
          try? await Task.sleep(nanoseconds: 30_000_000)
          self.pollReady(until: deadline)
        } else {
          self.failed(NSError(domain: "Opticon", code: 1, userInfo: [NSLocalizedDescriptionKey: "it never finished starting"]))
        }
      }
    }
  }

  private func release() {
    let w = waiting
    waiting = []
    w.forEach { $0.resume() }
  }

  /// Waits for the page to be up. False if it can't be (the files aren't there, or it failed).
  @discardableResult
  func whenReady() async -> Bool {
    if ready { return true }
    load()
    guard loading else { return false }
    await withCheckedContinuation { waiting.append($0) }
    return ready
  }

  /// Shows the history at `p`. While the page is still drawing the last position asked for, only the newest
  /// is kept: scrolling never queues up drawings.
  func show(_ p: Double) {
    wanted = p
    if !loading { load(at: p) }
    flush()
  }

  private func flush() {
    guard ready, !busy, let p = wanted, p != showing else { return }
    busy = true
    showing = p
    view.evaluateJavaScript("OpticonEmbed.show(\(p))") { [weak self] _, _ in
      Task { @MainActor in
        self?.busy = false
        self?.flush()
      }
    }
  }

  /// Calls `OpticonEmbed.<method>(args…)` in the page and waits for what it returns (a promise's value, if
  /// it returns one). Nil if the page isn't up or the call failed.
  func call(_ method: String, _ args: [Any] = []) async -> Any? {
    guard await whenReady() else { return nil }
    var named: [String: Any] = [:]
    for (i, a) in args.enumerated() { named["a\(i)"] = a }
    let list = args.indices.map { "a\($0)" }.joined(separator: ", ")
    return try? await view.callAsyncJavaScript("return await OpticonEmbed.\(method)(\(list));", arguments: named, in: nil, contentWorld: .page)
  }

  // MARK: Search (the page's own: the same results as on the website)

  /// What the history has for `query`, newest first.
  func search(_ query: String) async -> [TextDatabase.SearchHit] {
    guard let rows = await call("search", [query]) as? [[String: Any]] else { return [] }
    return rows.compactMap { r in
      guard let p = (r["prologue"] as? NSNumber)?.doubleValue else { return nil }
      return TextDatabase.SearchHit(
        segmentPath: "prologue", frameIndex: (r["frameIndex"] as? NSNumber)?.intValue ?? 0, start: 0, time: 0,
        app: r["app"] as? String, window: nil, url: nil, snippet: r["snippet"] as? String ?? "", matchedContext: false,
        prologue: p, when: r["when"] as? String)
    }
  }

  /// Where the words of `query` are on the desktop as it's showing (normalized, from the top left).
  func highlights(_ query: String) async -> [CGRect] {
    guard let rows = await call("highlights", [query]) as? [[NSNumber]] else { return [] }
    return rows.compactMap { r in
      r.count == 4 ? CGRect(x: r[0].doubleValue, y: r[1].doubleValue, width: r[2].doubleValue, height: r[3].doubleValue) : nil
    }
  }

  // MARK: Pictures

  /// A picture of the page as it is now, `scale` pixels per point.
  func snapshot(scale: CGFloat) async -> CGImage? {
    guard await whenReady(), view.bounds.width > 0, view.bounds.height > 0 else { return nil }
    let config = WKSnapshotConfiguration()
    config.rect = view.bounds
    config.snapshotWidth = NSNumber(value: Double(view.bounds.width))
    guard let shot = try? await view.takeSnapshot(configuration: config),
      let image = shot.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return nil }
    // (At exactly the size asked for, whatever the screen the view is on.)
    let w = Int((view.bounds.width * scale).rounded()), h = Int((view.bounds.height * scale).rounded())
    if image.width == w, image.height == h { return image }
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return image }
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()
  }

  /// The history at `p` drawn at `size` points and `scale` pixels per point, with every picture in it loaded:
  /// on a page of its own, so what Playback is showing isn't disturbed.
  static func image(at p: Double, size: CGSize, scale: CGFloat) async -> CGImage? {
    let page = offscreen ?? PrologueWebPage(offscreenSize: size)
    offscreen = page
    if page.view.frame.size != size {
      page.window?.setContentSize(size)
      page.view.frame = CGRect(origin: .zero, size: size)
    }
    if !page.loading { page.load(at: p) }
    guard await page.call("settle", [p]) as? Bool == true else { return nil }
    return await page.snapshot(scale: scale)
  }

  /// Lets the off-screen page go (it's only needed while a video is being made).
  static func releaseOffscreen() {
    offscreen?.window?.close()
    offscreen = nil
  }
}

/// The history's desktop at a position: Playback's picture before the first recording.
struct CosmicScene: NSViewRepresentable {
  let position: Double

  func makeNSView(context: Context) -> NSView {
    let host = NSView()
    host.wantsLayer = true
    host.layer?.backgroundColor = NSColor.black.cgColor
    let web = PrologueWebPage.shared.view
    web.removeFromSuperview()
    web.frame = host.bounds
    web.autoresizingMask = [.width, .height]
    host.addSubview(web)
    PrologueWebPage.shared.show(position)
    return host
  }

  func updateNSView(_ host: NSView, context: Context) {
    PrologueWebPage.shared.show(position)
  }
}
