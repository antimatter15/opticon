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
                    onTitle: { title = $0 }, onLink: follow)
        .background(Color(nsColor: .textBackgroundColor))
      Divider()
      if let author {
        ReportReplyBar(task: author, url: url)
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
  private var folder: URL {
    let storage = runner.database?.url.deletingLastPathComponent() ?? Settings.shared.storageFolder
    guard let name = AgentRunner.agentFolderName(of: url, storage: storage) else { return url.deletingLastPathComponent() }
    return AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(name)
  }

  /// A link clicked in the page: a moment in the recordings opens Playback there; another report's page is shown
  /// here in its place (so a report's links to the one before and the one after lead through them); anything else, its
  /// app.
  private func follow(_ link: URL) {
    if let moment = OpticonLink.parse(link) {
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
  @State private var asked = false
  @FocusState private var typing: Bool

  private var busy: Bool { task.state == .running || task.state == .queued }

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
      } else if asked, let said, !said.isEmpty {
        ScrollView {
          Text(AgentAnswerView.markdown(said)).font(.system(size: 12.5)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 96).fixedSize(horizontal: false, vertical: true)
      }
      HStack(alignment: .bottom, spacing: 8) {
        Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 20)
        TextField(busy ? "\(task.agent.name) is working on it…" : unavailable ? "\(task.agent.name) isn't available"
                  : "Ask \(task.agent.name) about this report, or say what to change…", text: $text, axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 13))
          .lineLimit(1...5)
          // (One line sits level with the icon and the button beside it; more lines grow up from there.)
          .frame(minHeight: 20)
          .focused($typing)
          .disabled(busy || unavailable)
          .onSubmit(send)
        Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).frame(height: 20) }
          .buttonStyle(.plain)
          .foregroundStyle(empty || busy ? Color.secondary : Color.accentColor)
          .disabled(empty || busy || unavailable)
          .help("Send to \(task.agent.name)")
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

/// A report's page in a web view. Scripts run (a report can be interactive); what it loads from the internet is
/// blocked unless agents may use the internet themselves (as when its PDF is made). Links don't navigate it: they're
/// handed to `onLink` (a moment in the recordings, another page, a site).
struct ReportWebView: NSViewRepresentable {
  let url: URL
  /// The folder the page may read from.
  let folder: URL
  let version: Int
  let online: Bool
  let onTitle: (String) -> Void
  let onLink: (URL) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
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
      web.reload()
    }
  }

  @MainActor
  final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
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
