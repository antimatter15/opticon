import AppKit
import CoreServices
import WebKit

/// Prints an HTML page to PDF with WebKit (`WKWebView.createPDF`): one tall page, laid out as a browser
/// would at `width` points. For reports: agents and check scripts ask for it with the `opticon-pdf`
/// command (`PDFRequests`), since a browser engine can't run inside their sandboxes.
@MainActor
final class ReportPDF: NSObject, WKNavigationDelegate {
  static let width: CGFloat = 900
  private static var working: [URL: ReportPDF] = [:]

  /// Renders `page` to `pdf` (replacing it); `completion` gets whether it was written.
  static func render(page: URL, to pdf: URL, internet: Bool = false, completion: @escaping (Bool) -> Void) {
    guard FileManager.default.fileExists(atPath: page.path), working[pdf] == nil else { completion(false); return }
    let renderer = ReportPDF(page: page, pdf: pdf, internet: internet, completion: completion)
    working[pdf] = renderer
    renderer.load(internet: internet)
  }

  static func cancelAll() { for renderer in Array(working.values) { renderer.finish(false) } }

  private let page: URL, pdf: URL
  private let completion: (Bool) -> Void
  private let web: WKWebView
  private var done = false

  private init(page: URL, pdf: URL, internet: Bool, completion: @escaping (Bool) -> Void) {
    self.page = page
    self.pdf = pdf
    self.completion = completion
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = internet
    web = WKWebView(frame: CGRect(x: 0, y: 0, width: Self.width, height: 1200), configuration: config)
    super.init()
    web.navigationDelegate = self
    // (A page that never finishes loading doesn't keep this around for ever.)
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.finish(false) }
  }

  private func load(internet: Bool) {
    if internet { web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent()); return }
    // Printing happens in Opticon, outside the command sandbox. Block remote subresources too,
    // so a report's images/fonts cannot become an alternate route to the internet.
    WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "opticon-offline-report",
      encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#) { [weak self] rules, _ in
      MainActor.assumeIsolated {
        guard let self, !self.done else { return }
        guard let rules else { self.finish(false); return }
        self.web.configuration.userContentController.add(rules)
        self.web.loadFileURL(self.page, allowingReadAccessTo: self.page.deletingLastPathComponent())
      }
    }
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    // Reports don't navigate away while being printed, including redirects and custom app URLs.
    decisionHandler(navigationAction.request.url?.standardizedFileURL == page.standardizedFileURL ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    // As tall as the whole page, so nothing is cut off.
    webView.evaluateJavaScript("Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0)") { [weak self] height, _ in
      MainActor.assumeIsolated {
        guard let self, !self.done else { return }
        let h = max(400, min(CGFloat((height as? NSNumber)?.doubleValue ?? 1200), 100_000))
        let config = WKPDFConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: Self.width, height: h)
        self.web.frame = config.rect ?? self.web.frame
        self.web.createPDF(configuration: config) { [weak self] result in
          MainActor.assumeIsolated {
            guard let self, !self.done else { return }
            if case .success(let data) = result, (try? data.write(to: self.pdf, options: .atomic)) != nil {
              self.finish(true)
            } else {
              self.finish(false)
            }
          }
        }
      }
    }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }

  private func finish(_ ok: Bool) {
    guard !done else { return }
    done = true
    web.stopLoading()
    Self.working[pdf] = nil
    completion(ok)
  }
}

/// `opticon-pdf page.html [out.pdf]`: a command agents and their monitors' check scripts can run to have
/// Opticon print a page to PDF. They're sandboxed (no browser engine starts in there), so the command
/// only leaves a request file next to the page, in their own folder, and waits; Opticon, watching the
/// Agents folder, renders the PDF and answers with a `.done` (or `.failed`) file.
@MainActor
final class PDFRequests {
  static let shared = PDFRequests()

  /// Where the command lives: `<storage>/Agents/bin/opticon-pdf` (on the PATH of agents and check scripts).
  nonisolated static func bin(storage: URL) -> URL { AgentPrompt.agentsFolder(storage: storage).appendingPathComponent("bin", isDirectory: true) }
  nonisolated static func command(storage: URL) -> URL { bin(storage: storage).appendingPathComponent("opticon-pdf") }

  nonisolated static let script = #"""
    #!/bin/sh
    # opticon-pdf PAGE.html [OUT.pdf]
    # Has Opticon print an HTML page to PDF (default: the page's name with .pdf). Prints the PDF's path.
    # (A browser engine can't run in the sandbox this is called from: the request goes to Opticon as a file.)
    [ $# -ge 1 ] || { echo "usage: opticon-pdf page.html [out.pdf]" >&2; exit 2; }
    abs() { case "$1" in /*) printf '%s\n' "$1" ;; *) printf '%s\n' "$PWD/$1" ;; esac; }
    in=$(abs "$1")
    [ -f "$in" ] || { echo "opticon-pdf: no such file: $1" >&2; exit 1; }
    out=$(abs "${2:-${1%.*}.pdf}")
    req="$in.$$.pdf-request"
    rm -f "$out" "$req.done" "$req.failed"
    printf '%s\n%s\n' "$in" "$out" > "$req" || { echo "opticon-pdf: can't write next to the page" >&2; exit 1; }
    i=0
    while [ $i -lt 200 ]; do
      if [ -f "$req.done" ]; then rm -f "$req.done"; printf '%s\n' "$out"; exit 0; fi
      if [ -f "$req.failed" ]; then cat "$req.failed" >&2; rm -f "$req.failed"; exit 1; fi
      sleep 0.2
      i=$((i + 1))
    done
    rm -f "$req"
    echo "opticon-pdf: Opticon didn't answer (is it running?)" >&2
    exit 1

    """#

  /// `opticon-refine START [END]`: starts Refine Transcript (as a task of its own) on the captions from START
  /// to END, or with no END the whole transcript around START. Same route as `opticon-pdf`.
  nonisolated static func refineCommand(storage: URL) -> URL { bin(storage: storage).appendingPathComponent("opticon-refine") }

  nonisolated static let refineScript = #"""
    #!/bin/sh
    # opticon-refine START [END]
    # Has Opticon start Refine Transcript on the captions from START to END (Unix seconds, or a local time like
    # 2026-11-15T14:00:00). With no END, the whole transcript around START: its meeting, or its stretch of
    # speech (for a meeting still going on, as far as it has got). It runs as a task of its own, later; this
    # prints what was started and returns at once.
    [ $# -ge 1 ] || { echo "usage: opticon-refine START [END]" >&2; exit 2; }
    req="$PWD/.opticon-refine.$$.refine-request"
    rm -f "$req.done" "$req.failed"
    printf '%s\n%s\n' "$1" "${2:-}" > "$req" || { echo "opticon-refine: can't write in this folder" >&2; exit 1; }
    i=0
    while [ $i -lt 100 ]; do
      if [ -f "$req.done" ]; then cat "$req.done"; rm -f "$req.done"; exit 0; fi
      if [ -f "$req.failed" ]; then cat "$req.failed" >&2; rm -f "$req.failed"; exit 1; fi
      sleep 0.2
      i=$((i + 1))
    done
    rm -f "$req"
    echo "opticon-refine: Opticon didn't answer (is it running?)" >&2
    exit 1

    """#

  /// Puts the commands in place (again if missing or out of date).
  nonisolated static func install(storage: URL) {
    try? FileManager.default.createDirectory(at: bin(storage: storage), withIntermediateDirectories: true)
    for (file, text) in [(command(storage: storage), script), (refineCommand(storage: storage), refineScript),
                         (FrameCommand.command(storage: storage), FrameCommand.script)] {
      if (try? String(contentsOf: file, encoding: .utf8)) == text { continue }
      try? text.write(to: file, atomically: true, encoding: .utf8)
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
  }

  private var stream: FSEventStreamRef?
  private var agents: URL?
  private var storage: URL?
  private var handling: Set<String> = []

  /// Watches `<storage>/Agents` for requests (and answers any already waiting).
  func watch(storage: URL) {
    let folder = AgentPrompt.agentsFolder(storage: storage)
    Self.install(storage: storage)
    guard agents != folder else { return }
    stop()
    agents = folder
    self.storage = storage
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
    // Only the requests among the files that changed are looked at (an agent pulling frames out of a
    // video changes many files a second: not a walk of the whole folder for each).
    let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
      guard let info, let changed = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray) as? [String] else { return }
      let requests = changed.filter { $0.hasSuffix(".pdf-request") || $0.hasSuffix(".refine-request") || $0.hasSuffix(".frame-request") }
      guard !requests.isEmpty else { return }
      let me = Unmanaged<PDFRequests>.fromOpaque(info).takeUnretainedValue()
      DispatchQueue.main.async { MainActor.assumeIsolated { requests.forEach { me.handle(URL(fileURLWithPath: $0)) } } }
    }
    guard let s = FSEventStreamCreate(nil, callback, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1,
                                      FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes))
    else { return }
    FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
    FSEventStreamStart(s)
    stream = s
    scan()
  }

  func stop() {
    ReportPDF.cancelAll()
    if let s = stream {
      FSEventStreamStop(s)
      FSEventStreamInvalidate(s)
      FSEventStreamRelease(s)
    }
    stream = nil
    agents = nil
  }

  /// Answers the requests waiting in the task folders.
  func scan() {
    guard let agents, let walker = FileManager.default.enumerator(at: agents, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants]) else { return }
    for case let file as URL in walker where ["pdf-request", "refine-request", "frame-request"].contains(file.pathExtension) { handle(file) }
  }

  private func handle(_ request: URL) {
    guard let agents, !handling.contains(request.path), let text = try? String(contentsOf: request, encoding: .utf8) else { return }
    guard let task = Self.taskFolder(of: request, agents: agents) else { return }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    // Still being written (made, its two lines not in it yet): it's looked at again when they are.
    guard lines.count >= 3, text.hasSuffix("\n") else { return }
    func answer(_ failure: String?, ok: String = "ok") {
      try? FileManager.default.removeItem(at: request)
      let name = request.path + (failure == nil ? ".done" : ".failed")
      try? (failure ?? ok).appending("\n").write(toFile: name, atomically: true, encoding: .utf8)
      handling.remove(request.path)
    }
    if request.pathExtension == "frame-request" {
      // (Six lines: TIME, OUT, TRAIL, CROP, MAX, OVERLAY.)
      guard lines.count >= 7 else { return }
      let req: FrameCommand.Request
      switch FrameCommand.parse(lines) {
      case .ok(let r): req = r
      case .failed(let why): return answer(why)
      }
      if let out = req.out, Self.taskFolder(of: out, agents: agents) != task {
        return answer("opticon-frame: the image must go in your own folder")
      }
      if let overlay = req.overlay, Self.taskFolder(of: overlay, agents: agents) != task {
        return answer("opticon-frame: the overlay must be in your own folder")
      }
      guard let storage, let db = AgentRunner.shared.database else { return answer("opticon-frame: Opticon isn't ready") }
      handling.insert(request.path)
      Task {
        switch await FrameCommand.run(req, folder: request.deletingLastPathComponent(), storage: storage, db: db) {
        case .ok(let text): answer(nil, ok: text)
        case .failed(let why): answer(why)
        }
      }
      return
    }
    if request.pathExtension == "refine-request" {
      guard let start = AgentAnswer.time(lines[0].trimmingCharacters(in: .whitespaces)) else {
        return answer("opticon-refine: START must be Unix seconds or a local time like 2026-11-15T14:00:00")
      }
      let rawEnd = lines[1].trimmingCharacters(in: .whitespaces)
      let end = rawEnd.isEmpty ? nil : AgentAnswer.time(rawEnd)
      if !rawEnd.isEmpty, end.map({ $0 <= start }) ?? true { return answer("opticon-refine: END must be a time after START") }
      guard let storage else { return answer("opticon-refine: Opticon isn't ready") }
      switch TranscriptRefinements.shared.refine(from: start, to: end, storage: storage, database: AgentRunner.shared.database) {
      case .success(let task): return answer(nil, ok: "Started Refine Transcript: \(task.prompt) (task \(task.id.string))")
      case .failure(.message(let why)): return answer("opticon-refine: " + why)
      }
    }
    let page = URL(fileURLWithPath: lines[0]), pdf = URL(fileURLWithPath: lines[1])
    guard Self.taskFolder(of: page, agents: agents) == task, Self.taskFolder(of: pdf, agents: agents) == task else {
      return answer("opticon-pdf: the page and the PDF must be in your own folder")
    }
    guard ["html", "htm"].contains(page.pathExtension.lowercased()), pdf.pathExtension.lowercased() == "pdf" else {
      return answer("opticon-pdf: expected an .html page and a .pdf to write")
    }
    handling.insert(request.path)
    ReportPDF.render(page: page, to: pdf, internet: Settings.shared.agentSandbox != .full) { ok in
      answer(ok ? nil : "opticon-pdf: the page couldn't be printed")
    }
  }

  nonisolated static func taskFolder(of file: URL, agents: URL) -> URL? {
    let root = agents.resolvingSymlinksInPath().standardizedFileURL
    // Resolve the existing parent when the output doesn't exist yet (e.g. /var → /private/var).
    let resolved = FileManager.default.fileExists(atPath: file.path) ? file.resolvingSymlinksInPath()
      : file.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(file.lastPathComponent)
    let path = resolved.standardizedFileURL.path
    guard path.hasPrefix(root.path + "/") else { return nil }
    let parts = path.dropFirst(root.path.count + 1).split(separator: "/")
    guard parts.count >= 2, let name = parts.first, AgentTaskID.isOne(String(name)) else { return nil }
    return root.appendingPathComponent(String(name), isDirectory: true)
  }
}
