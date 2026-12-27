import AppKit
import SwiftUI
import WebKit

/// What the report viewer shows.
enum ReportShown {
  /// Whether the viewer shows it: a web page in a file that's there. (Anything else a report points at opens in its
  /// app.)
  nonisolated static func views(_ url: URL) -> Bool {
    url.isFileURL && ["html", "htm"].contains(url.pathExtension.lowercased()) && FileManager.default.fileExists(atPath: url.path)
  }
}

/// A report's files: the page, and the PDF made of it (beside it, under the same name).
@MainActor
enum ReportFiles {
  static func pdf(of page: URL) -> URL { page.deletingPathExtension().appendingPathExtension("pdf") }

  private static func modified(_ url: URL) -> Date? {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
  }

  /// When the page last changed (the viewer shows it again then).
  nonisolated static func changed(_ page: URL) -> Date? {
    (try? page.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
  }

  /// The page's PDF, made (again) first if there's none or the page has changed since it was.
  static func pdf(for page: URL, completion: @escaping (URL?) -> Void) {
    let pdf = pdf(of: page)
    let exists = FileManager.default.fileExists(atPath: pdf.path)
    if exists, let made = modified(pdf), let changed = modified(page), made >= changed { return completion(pdf) }
    ReportPDF.render(page: page, to: pdf, internet: Settings.shared.agentSandbox != .full) { ok in
      completion(ok || FileManager.default.fileExists(atPath: pdf.path) ? pdf : nil)
    }
  }

  static func copy(_ file: URL) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([file as NSURL])
  }
}

/// The report viewer: windows of Opticon's own, one for each report open (Playback, which covers the screen, gets out
/// of the way first, as when a report opened in the browser).
@MainActor
final class ReportWindowController: NSObject, NSWindowDelegate {
  static let shared = ReportWindowController()
  private var windows: [URL: NSWindow] = [:]
  /// Opens Playback at a moment (a link to one in a report was clicked), and on a daemon's record.
  var openMoment: ((TimeInterval, CGRect?) -> Void)?
  var openMonitor: ((AgentTask) -> Void)?

  var isOpen: Bool { windows.values.contains { $0.isVisible } }

  /// The screen at a moment a link in a report leads to, while the pointer is over the link: in a panel by the link,
  /// as beside a transcript's line (the frame, with the mouse's trail before it).
  private var preview: NSPanel?
  private var previewModel: PlaybackModel?
  private var previewing: DispatchWorkItem?

  /// Where a preview of `size` goes for a link (all in the screen's coordinates, y up): on the side of the link
  /// that's towards the nearer edge of its window when the link is in the outer third of it (so it's over the
  /// window's edge and what's outside, not the report), else under the link; whichever of those doesn't fit on the
  /// screen gives way to the next (under, over, the other side), and the place taken is kept on the screen.
  nonisolated static func place(_ size: CGSize, by link: CGRect, in window: CGRect, on screen: CGRect) -> CGPoint {
    let gap: CGFloat = 8
    let room = screen.insetBy(dx: gap, dy: gap)
    let beside = { (x: CGFloat) in CGRect(x: x, y: link.midY - size.height / 2, width: size.width, height: size.height) }
    let across = { (y: CGFloat) in CGRect(x: link.midX - size.width / 2, y: y, width: size.width, height: size.height) }
    let right = beside(link.maxX + gap), left = beside(link.minX - gap - size.width)
    let under = across(link.minY - gap - size.height), over = across(link.maxY + gap)
    let third = window.width / 3
    var order = [under, over]
    if link.midX > window.maxX - third { order = [right, under, over, left] }
    else if link.midX < window.minX + third { order = [left, under, over, right] }
    // (Along the link, it can slide to stay on the screen; away from it, it has to fit.)
    func fits(_ r: CGRect) -> Bool {
      r.minX == right.minX || r.minX == left.minX ? r.minX >= room.minX && r.maxX <= room.maxX : r.minY >= room.minY && r.maxY <= room.maxY
    }
    let chosen = order.first(where: fits) ?? under
    return CGPoint(x: min(max(chosen.minX, room.minX), max(room.minX, room.maxX - size.width)),
                   y: min(max(chosen.minY, room.minY), max(room.minY, room.maxY - size.height)))
  }

  /// `link`: where the link is on the screen. Nil: the pointer has left it.
  func preview(moment: TimeInterval?, link: CGRect, in window: NSWindow?) {
    previewing?.cancel()
    guard let moment, let window, let database = AgentRunner.shared.database else {
      preview?.orderOut(nil)
      return
    }
    // (Not for a pointer only passing over on its way somewhere.)
    let work = DispatchWorkItem { [weak self, weak window] in
      guard let self, let window, window.isVisible else { return }
      let model = self.previewModel ?? {
        let m = PlaybackModel()
        m.openMoment = { [weak self] time, region in self?.openMoment?(time, region) }
        self.previewModel = m
        return m
      }()
      model.database = database
      let panel = self.preview ?? {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        self.preview = p
        return p
      }()
      // (A moment's link is to an instant: the view shows the frame half a second into a line that long.)
      let view = LinePreviewView(model: model, time: moment - 0.5, end: moment - 0.5, apps: nil)
      if let host = panel.contentView as? NSHostingView<LinePreviewView> { host.rootView = view } else { panel.contentView = NSHostingView(rootView: view) }
      let size = LinePreviewView.size
      let visible = window.screen?.visibleFrame ?? .infinite
      let origin = Self.place(size, by: link, in: window.frame, on: window.screen?.visibleFrame ?? .infinite)
      let (x, y) = (origin.x, origin.y)
      panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
      if panel.parent !== window {
        panel.parent?.removeChildWindow(panel)
        window.addChildWindow(panel, ordered: .above)
      }
      panel.orderFront(nil)
    }
    previewing = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (preview?.isVisible == true ? 0.05 : 0.3), execute: work)
  }

  func show(_ url: URL) {
    let url = url.standardizedFileURL
    let window = windows[url] ?? make(url)
    // (A menu bar app's windows can't take the keyboard: while one is open Opticon is an ordinary app, as with Settings.)
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak window] in
      guard let window, window.isVisible else { return }
      NSApp.activate(ignoringOtherApps: true)
      window.makeKeyAndOrderFront(nil)
    }
  }

  private func make(_ url: URL) -> NSWindow {
    let host = NSHostingController(rootView: ReportViewerCard(first: url, controller: self))
    let window = NSWindow(contentViewController: host)
    window.title = url.deletingPathExtension().lastPathComponent
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.contentMinSize = CGSize(width: 520, height: 360)
    window.isReleasedWhenClosed = false
    window.delegate = self
    let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
    window.setContentSize(CGSize(width: min(1000, screen.width - 120), height: min(1100, screen.height - 100)))
    window.center()
    // (Each a little off the last, so one doesn't hide another.)
    if !windows.isEmpty { window.setFrameOrigin(CGPoint(x: window.frame.minX + CGFloat(windows.count) * 24, y: window.frame.minY - CGFloat(windows.count) * 24)) }
    window.setFrameAutosaveName("OpticonReportViewer")
    windows[url] = window
    return window
  }

  func setTitle(_ title: String, of url: URL) { windows[url]?.title = title }

  func close(_ url: URL) { windows[url]?.close() }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    previewing?.cancel()
    if let preview, preview.parent === window { window.removeChildWindow(preview); preview.orderOut(nil) }
    windows = windows.filter { $0.value !== window }
    window.contentViewController = nil
    // Back to a menu bar app, unless another window is still open.
    (NSApp.delegate as? AppDelegate)?.windowsChanged()
  }
}

/// A report, in a window: its page in a web view, buttons for its files (the Finder, the PDF, a browser, copying),
/// and under it a field to ask whoever made it (a task's agent, or a daemon's) about it or for a change. The page is
/// shown again whenever its file changes.
struct ReportViewerCard: View {
  /// The report the window was opened on.
  let first: URL
  let controller: ReportWindowController
  /// Another report's page, gone to by a link in the one shown (a daemon's reports link to the day before and after):
  /// shown here, in the same window.
  @State private var linked: URL?
  /// The page shown.
  private var url: URL { linked ?? first }
  @ObservedObject private var runner = AgentRunner.shared
  @State private var title = ""
  /// Counts the page's changes: the web view loads it again at each.
  @State private var version = 0
  @State private var makingPDF = false
  /// Something was asked of its author from here, in this viewing (typed under it, or by the page): what comes of it
  /// is shown under the page.
  @State private var asked = false

  /// The report's name: its task's (as listed), else the page's own title, else the file's.
  private var name: String {
    if let task = runner.tasks.first(where: { $0.report == url }) { return task.prompt }
    return title.isEmpty ? url.deletingPathExtension().lastPathComponent : title
  }

  var body: some View {
    let author = runner.author(ofReport: url)
    VStack(alignment: .leading, spacing: 0) {
      header(author: author)
      Divider()
      ReportWebView(url: url, folder: folder, version: version, online: Settings.shared.agentSandbox != .full,
                    onTitle: { title = $0 }, onLink: follow,
                    onMoment: { moment, link, window in controller.preview(moment: moment, link: link, in: window) },
                    home: home,
                    // What the page asks its author (its `opticon.ask`): as if typed under it.
                    onAsk: { [url] prompt in
                      guard runner.revise(report: url, prompt) else { return false }
                      asked = true
                      return true
                    })
        .background(Color(nsColor: .textBackgroundColor))
      Divider()
      if let author {
        ReportReplyBar(task: author, url: url, asked: $asked)
      } else {
        Text("The task that made this report is no longer listed, so it can't be asked for changes.")
          .font(.system(size: 12)).foregroundStyle(.secondary)
          .padding(.horizontal, 16).padding(.vertical, 10)
      }
    }
    .frame(minWidth: 520, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
    // (Light or dark with the system, as the page is: its own styles choose by `prefers-color-scheme`.)
    .background(Color(nsColor: .windowBackgroundColor))
    .onChange(of: name, initial: true) { _, name in controller.setTitle(name, of: first) }
    // Shown again when its file changes (an agent asked for a change has made it).
    // (The page watched is the one this began with: when a link leads to another, this is cancelled, which ends its
    // wait at once, and comparing the new page's date with the old one's showed the old page again over the new.)
    .task(id: url) { [url] in
      var seen = ReportFiles.changed(url)
      while true {
        try? await Task.sleep(nanoseconds: 700_000_000)
        if Task.isCancelled { return }
        let now = ReportFiles.changed(url)
        if now != seen, now != nil {
          seen = now
          version += 1
        }
      }
    }
  }

  private func header(author: AgentTask?) -> some View {
    HStack(alignment: .center, spacing: 8) {
      Image(systemName: "doc.text.fill").foregroundStyle(Color.accentColor)
      VStack(alignment: .leading, spacing: 1) {
        Text(name).font(.headline).lineLimit(1)
        Text(subtitle(author: author)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 12)
      // The two things most wanted, by name; the rest under "more".
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        .help("Show the report's file in the Finder")
      Button { withPDF { NSWorkspace.shared.open($0) } } label: {
        if makingPDF { ProgressView().controlSize(.small) } else { Text("Open PDF") }
      }
      .disabled(makingPDF)
      .help("Open the PDF version (made first if the page has changed since it was)")
      Menu {
        Button("Copy File") { ReportFiles.copy(url) }
        Button("Copy PDF") { withPDF { ReportFiles.copy($0) } }
        Button("Copy Path") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(url.path, forType: .string)
        }
        Divider()
        Button("Open in Browser") { NSWorkspace.shared.open(url) }
        // A daemon's report: to the daemon that made it.
        if let author, author.monitor != nil {
          Button("Show the Daemon That Made It") { controller.openMonitor?(author) }
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuIndicator(.hidden).fixedSize()
      .help("Copy the report, open it in the browser, and more")
    }
    .controlSize(.small)
    .padding(.horizontal, 16).padding(.vertical, 10)
  }

  private func subtitle(author: AgentTask?) -> String {
    var parts = [url.lastPathComponent]
    if let changed = ReportFiles.changed(url) {
      let f = DateFormatter()
      f.dateFormat = Calendar.current.isDateInToday(changed) ? "h:mm a" : "MMM d, h:mm a"
      parts.append(f.string(from: changed))
    }
    if let author, author.monitor != nil { parts.append(author.monitor?.title ?? author.prompt) }
    return parts.joined(separator: " · ")
  }

  private func withPDF(_ then: @escaping (URL) -> Void) {
    guard !makingPDF else { return }
    makingPDF = true
    ReportFiles.pdf(for: url) { pdf in
      makingPDF = false
      if let pdf { then(pdf) } else { NSSound.beep() }
    }
  }

  /// What the page may read: its task's whole folder (a page in a folder of its own can use what's beside that
  /// folder), else the folder it's in.
  private var folder: URL { home ?? url.deletingLastPathComponent() }

  /// The page's task's folder, if it's in one: where what the page runs is run, and its state kept.
  private var home: URL? {
    let storage = runner.database?.url.deletingLastPathComponent() ?? Settings.shared.storageFolder
    guard let name = AgentRunner.agentFolderName(of: url, storage: storage) else { return nil }
    return AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(name)
  }

  /// A link clicked in the page: a moment in the recordings opens Playback there; another report's page is shown
  /// here in its place (so a report's links to the one before and the one after lead through them); anything else, its
  /// app.
  private func follow(_ link: URL) {
    if let moment = OpticonLink.parse(link) {
      controller.preview(moment: nil, link: .zero, in: nil)
      controller.openMoment?(moment.time, moment.region)
    } else if ReportShown.views(link) {
      title = ""
      linked = link.standardizedFileURL
    } else {
      NSWorkspace.shared.open(link)
    }
  }
}

/// Under a report: what its author is doing about the last thing asked, or said about it, and a field to ask.
private struct ReportReplyBar: View {
  @ObservedObject var task: AgentTask
  let url: URL
  @ObservedObject private var runner = AgentRunner.shared
  @State private var text = ""
  /// Asked from here, in this viewing: what comes of it is shown.
  @Binding var asked: Bool
  @FocusState private var typing: Bool

  private var busy: Bool { task.state == .running || task.state == .queued }
  private var waiting: [AgentRunner.WaitingRequest] { runner.waitingRequests[task.id.string] ?? [] }

  /// What its agent said to the last thing asked.
  private var said: String? {
    if task.monitor != nil { return task.wakeAnswer?.plainText }
    guard let last = task.followUps.indices.last else { return nil }
    return task.followUpAnswer(last)?.plainText ?? task.followUps[last].failure
  }

  var body: some View {
    let unavailable = runner.available[task.agent] == nil
    let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    VStack(alignment: .leading, spacing: 8) {
      if busy {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text(task.steps.last.map { $0.text.replacingOccurrences(of: "\n", with: " ") } ?? "\(task.agent.name) is working on it…")
            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
          Spacer(minLength: 0)
          if task.monitor == nil, task.isFollowUp {
            Button("Stop") { runner.stopFollowUp(task) }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
          }
        }
      }
      if !busy, asked, let said, !said.isEmpty {
        HStack(alignment: .top, spacing: 8) {
          ScrollView {
            Text(AgentAnswerView.markdown(said)).font(.system(size: 12.5)).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(maxHeight: 96).fixedSize(horizontal: false, vertical: true)
          // Put away once read (the next thing asked brings the next answer).
          Button { asked = false } label: {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
              .frame(width: 18, height: 18).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help("Hide this reply")
        }
      }
      // What's been asked meanwhile, sent one after another as it finishes (each can be taken back until then).
      ForEach(waiting) { request in
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(.tertiary).frame(height: 16)
          Text(request.text).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button { runner.withdraw(request, from: task) } label: {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
              .frame(width: 18, height: 16).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help("Don't send this")
        }
      }
      HStack(alignment: .bottom, spacing: 8) {
        Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 20)
        TextField(busy ? "Ask something else: it's sent when \(task.agent.name) is done with this…" : unavailable ? "\(task.agent.name) isn't available"
                  : "Ask \(task.agent.name) about this report, or say what to change…", text: $text, axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 13))
          .lineLimit(1...5)
          // (One line sits level with the icon and the button beside it; more lines grow up from there.)
          .frame(minHeight: 20)
          .focused($typing)
          .disabled(unavailable)
          .onSubmit(send)
        Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).frame(height: 20) }
          .buttonStyle(.plain)
          .foregroundStyle(empty ? Color.secondary : Color.accentColor)
          .disabled(empty || unavailable)
          .help(busy ? "Send when \(task.agent.name) is done with this" : "Send to \(task.agent.name)")
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 10)
  }

  private func send() {
    guard runner.revise(report: url, text) else { return }
    text = ""
    asked = true
  }
}

/// A report's page in a web view. Scripts run (a report can be interactive), and have `window.opticon` to ask the
/// page's author, run scripts in its folder and keep state there (see ReportBridge); what it loads from the internet
/// is blocked unless agents may use the internet themselves (as when its PDF is made). Links don't navigate it:
/// they're handed to `onLink` (a moment in the recordings, another page, a site).
struct ReportWebView: NSViewRepresentable {
  let url: URL
  /// The folder the page may read from.
  let folder: URL
  let version: Int
  let online: Bool
  let onTitle: (String) -> Void
  let onLink: (URL) -> Void
  /// The pointer is over a link to a moment in the recordings (where the link is on the screen), or has left it (nil).
  var onMoment: (TimeInterval?, CGRect, NSWindow?) -> Void = { _, _, _ in }
  /// The page's task's folder (nil: it isn't in one, and its `opticon.run` and `opticon.state` are refused).
  var home: URL? = nil
  /// The page asks its author something (false: it can't be asked).
  var onAsk: @MainActor (String) -> Bool = { _ in false }

  /// Tells of the pointer coming over a link to a moment, and leaving it (or the page scrolling under it).
  private static let hover = #"""
    (() => {
      let over = null
      const tell = a => {
        const r = a ? a.getBoundingClientRect() : null
        webkit.messageHandlers.opticonMoment.postMessage(a ? { href: a.href, x: r.left, y: r.top, w: r.width, h: r.height } : null)
      }
      document.addEventListener('mouseover', e => {
        const a = e.target && e.target.closest ? e.target.closest('a[href^="opticon:"]') : null
        if (a !== over) { over = a; tell(a) }
      }, true)
      const gone = () => { if (over) { over = null; tell(null) } }
      document.addEventListener('mouseleave', gone)
      window.addEventListener('scroll', gone, true)
      window.addEventListener('pagehide', gone)
    })()
    """#

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.addUserScript(WKUserScript(source: Self.hover, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    config.userContentController.add(context.coordinator, name: "opticonMoment")
    config.userContentController.addUserScript(WKUserScript(source: ReportBridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "opticon")
    let web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = context.coordinator
    web.uiDelegate = context.coordinator
    web.allowsMagnification = true
    context.coordinator.watchTitle(of: web)
    context.coordinator.load(in: web)
    return web
  }

  func updateNSView(_ web: WKWebView, context: Context) {
    let c = context.coordinator
    let before = c.view
    c.view = self
    if before.url != url || before.online != online {
      c.load(in: web)
    } else if before.version != version {
      c.reload(web)
    }
  }

  @MainActor
  final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    /// A call from the page's `opticon` (the page itself only, not a frame of something else in it).
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
      guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true else {
        return replyHandler(nil, "opticon: only the report's own page can call this")
      }
      let runner = AgentRunner.shared
      let setting = ReportBridge.Setting(
        home: view.home, storage: runner.database?.url.deletingLastPathComponent() ?? Settings.shared.storageFolder,
        path: runner.scriptPath, sandbox: Settings.shared.agentSandbox.forChecks, ask: view.onAsk)
      ReportBridge.answer(message.body, setting: setting) { result in
        switch result {
        case .success(let json): replyHandler(json, nil)
        case .failure(let why): replyHandler(nil, why.message)
        }
      }
    }

    /// Where the page was scrolled to when it was loaded again (its file changed): put back there once it's loaded.
    private var scrolled: [Double]?

    /// The page again, where it was: what a button in it did (or its author) has changed its file.
    func reload(_ web: WKWebView) {
      web.evaluateJavaScript("[window.scrollX, window.scrollY]") { [weak self, weak web] value, _ in
        MainActor.assumeIsolated {
          self?.scrolled = value as? [Double]
          web?.reload()
        }
      }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      guard let at = scrolled, at.count == 2 else { return }
      scrolled = nil
      webView.evaluateJavaScript("window.scrollTo(\(at[0]), \(at[1]))")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
      guard let web = message.webView else { return }
      guard let over = message.body as? [String: Any], let href = over["href"] as? String, let link = URL(string: href),
        let moment = OpticonLink.parse(link), let window = web.window,
        let x = over["x"] as? Double, let y = over["y"] as? Double, let w = over["w"] as? Double, let h = over["h"] as? Double
      else { return view.onMoment(nil, .zero, web.window) }
      // The link's box in the page (from its top left, in the page's points) to the screen's.
      let zoom = web.magnification
      var box = CGRect(x: x * zoom, y: y * zoom, width: w * zoom, height: h * zoom)
      if !web.isFlipped { box.origin.y = web.bounds.height - box.maxY }
      view.onMoment(moment.time, window.convertToScreen(web.convert(box, to: nil)), window)
    }

    var view: ReportWebView
    private var titleWatch: NSKeyValueObservation?
    init(_ view: ReportWebView) { self.view = view }

    /// The page's title, whenever it's known or changes.
    func watchTitle(of web: WKWebView) {
      titleWatch = web.observe(\.title, options: [.new]) { [weak self] web, _ in
        MainActor.assumeIsolated {
          guard let self, let title = web.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return }
          DispatchQueue.main.async { self.view.onTitle(title) }
        }
      }
    }

    func load(in web: WKWebView) {
      let page = view.url, folder = view.folder
      scrolled = nil
      let open = { [weak web] in _ = web?.loadFileURL(page, allowingReadAccessTo: folder) }
      let rules = web.configuration.userContentController
      rules.removeAllContentRuleLists()
      guard !view.online else { return open() }
      WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "opticon-offline-report",
        encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#) { list, _ in
        MainActor.assumeIsolated {
          // (Without the rule, it isn't shown rather than shown with the internet open to it.)
          guard let list else { return }
          rules.add(list)
          open()
        }
      }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
      guard let target = action.request.url else { return decisionHandler(.cancel) }
      let page = view.url.standardizedFileURL
      // The page itself (loaded, reloaded, a place in it), and what its frames load.
      if target.isFileURL, target.standardizedFileURL.path == page.path { return decisionHandler(.allow) }
      if action.targetFrame?.isMainFrame == false { return decisionHandler(.allow) }
      if target.scheme == "about" || target.scheme == "data" || target.scheme == "blob" { return decisionHandler(.allow) }
      decisionHandler(.cancel)
      // (Only what the user clicked goes anywhere: a page can't send them off by itself.)
      if action.navigationType == .linkActivated { view.onLink(target) }
    }


    /// A link that asks for a new window.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
      if action.navigationType == .linkActivated, let target = action.request.url { view.onLink(target) }
      return nil
    }
  }
}
