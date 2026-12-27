import AppKit
import Foundation
import os
import SwiftUI
import UserNotifications

/// Runs questions typed into Playback's search bar through a local coding agent (Claude Code or Codex)
/// in its non-interactive JSON mode, with the Opticon skill as instructions. One task runs at a time;
/// the rest wait their turn. Shared, so tasks keep going (and answers stay) when Playback closes.
@MainActor
final class AgentRunner: ObservableObject {
  static let shared = AgentRunner()

  /// The agents whose command-line tool was found on this Mac, with where.
  @Published private(set) var available: [AgentSkill.Agent: URL] = [:]
  @Published private(set) var tasks: [AgentTask] = []
  @Published var selectedAgent: AgentSkill.Agent {
    didSet { UserDefaults.standard.set(selectedAgent.rawValue, forKey: "playbackAgent") }
  }

  /// The user's shell PATH (apps launched from the Dock get a minimal one), as last found.
  private var shellPath: String?
  /// The PATH scripts run with (a daemon's checks, and what a report's page runs).
  var scriptPath: String { shellPath ?? Self.loginShellPath() }
  private var detecting = false

  var availableAgents: [AgentSkill.Agent] { AgentSkill.Agent.allCases.filter { available[$0] != nil } }

  /// The agent Enter runs: the one picked, or the other if the picked one isn't installed.
  var activeAgent: AgentSkill.Agent? {
    available[selectedAgent] != nil ? selectedAgent : availableAgents.first
  }

  /// For tasks only a coding agent can do (Refine Transcript, daemons: they write files and run scripts):
  /// the active agent, or with the local model picked, the first coding agent found.
  var commandLineAgent: AgentSkill.Agent? {
    activeAgent?.isCommandLine == true ? activeAgent : availableAgents.first(where: \.isCommandLine)
  }

  private init() {
    selectedAgent = UserDefaults.standard.string(forKey: "playbackAgent").flatMap(AgentSkill.Agent.init) ?? .claudeCode
    NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated {
        // Nothing waiting starts as the running one is stopped (each would be launched just to be stopped).
        AgentRunner.shared.quitting = true
        AgentRunner.shared.tasks.forEach { $0.terminate(quitting: true) }
      }
    }
  }

  /// Opticon is quitting: no more tasks start.
  private var quitting = false

  /// Looks for `claude` and `codex` (again, and with the PATH read again, in case one was installed or
  /// removed since): `codex` inside the ChatGPT or Codex app first, then on the PATH; `claude` on the
  /// PATH first, then the copy the Claude desktop app downloaded.
  func detect() {
    guard !detecting else { return }
    detecting = true
    Task.detached(priority: .utility) {
      let path = Self.loginShellPath()
      var found: [AgentSkill.Agent: URL] = [:]
      for agent in AgentSkill.Agent.commandLine {
        let url = agent == .codex
          ? Self.bundled(agent) ?? Self.locate(agent.executableName, path: path)
          : Self.locate(agent.executableName, path: path) ?? Self.bundled(agent)
        if let url { found[agent] = url }
      }
      if LocalAgent.isAvailable { found[.appleLocal] = LocalAgent.marker }
      let result = found
      await MainActor.run {
        self.shellPath = path
        self.available = result
        self.detecting = false
      }
    }
  }

  /// The PATH the user's terminal has. Read from an interactive login shell, so `.zshrc` (where nvm,
  /// fnm, asdf, npm prefixes and the like usually set it up) counts, not just `.zprofile`; a plain
  /// login shell if that one doesn't answer. Plus the usual places these tools get installed.
  nonisolated static func loginShellPath() -> String {
    let path = shellPath(interactive: true) ?? shellPath(interactive: false) ?? ""
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var extra = ["\(home)/.local/bin", "\(home)/.claude/local", "\(home)/.opencode/bin", "/opt/homebrew/bin", "/usr/local/bin",
                 "\(home)/.npm-global/bin", "\(home)/.npm/bin", "\(home)/.bun/bin", "\(home)/.volta/bin",
                 "\(home)/.cargo/bin", "\(home)/Library/pnpm", "\(home)/.yarn/bin",
                 "\(home)/.asdf/shims", "\(home)/.local/share/mise/shims"]
    // Node version managers keep a bin folder per version: the newest first.
    extra += versionedBins("\(home)/.nvm/versions/node", sub: "bin")
    extra += versionedBins("\(home)/Library/Application Support/fnm/node-versions", sub: "installation/bin")
    extra += versionedBins("\(home)/.local/share/fnm/node-versions", sub: "installation/bin")
    extra += versionedBins("\(home)/.fnm/node-versions", sub: "installation/bin")
    extra += ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    var parts: [String] = []
    for dir in path.split(separator: ":").map(String.init) + extra where !dir.isEmpty && !parts.contains(dir) {
      parts.append(dir)
    }
    return parts.joined(separator: ":")
  }

  /// `$PATH` as the user's shell sets it up, or nil if it didn't answer in time.
  nonisolated private static func shellPath(interactive: Bool) -> String? {
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: shell)
    // Between markers: an interactive shell's startup files may print things of their own.
    p.arguments = [interactive ? "-ilc" : "-lc", "printf '\\n__OPTICON_PATH__%s__OPTICON_END__\\n' \"$PATH\""]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    // Read as it comes (a chatty profile could fill the pipe), and don't hang on one that waits.
    let data = OSAllocatedUnfairLock(initialState: Data())
    out.fileHandleForReading.readabilityHandler = { h in
      let chunk = h.availableData
      data.withLock { $0.append(chunk) }
    }
    let deadline = Date().addingTimeInterval(4)
    while p.isRunning && Date() < deadline { usleep(20_000) }
    if p.isRunning { p.terminate() }
    usleep(50_000)
    out.fileHandleForReading.readabilityHandler = nil
    let text = data.withLock { String(decoding: $0, as: UTF8.self) }
    guard let a = text.range(of: "__OPTICON_PATH__"),
          let b = text.range(of: "__OPTICON_END__", range: a.upperBound..<text.endIndex) else { return nil }
    let path = String(text[a.upperBound..<b.lowerBound])
    return path.isEmpty ? nil : path
  }

  /// `<root>/<version>/<sub>` for each version installed under `root`, newest first.
  nonisolated private static func versionedBins(_ root: String, sub: String) -> [String] {
    let versions = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
    return versions.filter { !$0.hasPrefix(".") }
      .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
      .map { "\(root)/\($0)/\(sub)" }
  }

  /// The command an installed app ships with. The ChatGPT (or Codex) app keeps `codex` up to date
  /// inside itself, and it's there even when nothing is on the PATH. The Claude desktop app downloads
  /// Claude Code into its own folder (once its Code tab has been used).
  nonisolated static func bundled(_ agent: AgentSkill.Agent) -> URL? {
    if agent == .claudeCode { return claudeDesktopCopy() }
    guard agent == .codex else { return nil }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var apps = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: "com.openai.codex")
    for dir in ["/Applications", "\(home)/Applications"] {
      for name in ["ChatGPT.app", "Codex.app"] { apps.append(URL(fileURLWithPath: "\(dir)/\(name)")) }
    }
    for app in apps {
      let cli = app.appendingPathComponent("Contents/Resources/codex-cli", isDirectory: true)
      // Its package.json names the command ("entrypoint"); bin/codex if it can't be read.
      var entry = "bin/codex"
      if let data = try? Data(contentsOf: cli.appendingPathComponent("codex-package.json")),
         let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
         let e = json["entrypoint"] as? String, !e.isEmpty { entry = e }
      let candidate = cli.appendingPathComponent(entry)
      if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
    }
    return nil
  }

  /// The newest Claude Code the Claude desktop app has downloaded and checked:
  /// `~/Library/Application Support/Claude/claude-code/<version>/<build>/claude.app/Contents/MacOS/claude`.
  nonisolated private static func claudeDesktopCopy() -> URL? {
    let fm = FileManager.default
    let root = ClaudeDesktopConnector.supportFolder.appendingPathComponent("claude-code", isDirectory: true)
    let versions = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
      .filter { $0.first?.isNumber == true }
      .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    for version in versions {
      let dir = root.appendingPathComponent(version, isDirectory: true)
      for build in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !build.hasPrefix(".") {
        let b = dir.appendingPathComponent(build, isDirectory: true)
        let exe = b.appendingPathComponent("claude.app/Contents/MacOS/claude")
        if fm.fileExists(atPath: b.appendingPathComponent(".verified").path), fm.isExecutableFile(atPath: exe.path) {
          return exe
        }
      }
    }
    return nil
  }

  nonisolated static func locate(_ name: String, path: String) -> URL? {
    for dir in path.split(separator: ":") {
      let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent(name)
      if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
    }
    return nil
  }

  /// Where tasks are saved (opticon.sqlite), set when Playback first opens.
  private(set) var database: TextDatabase?
  private var restoreTask: Task<Void, Never>?
  private var removedWhileRestoring = Set<String>()
  private var libraryCancellation = SearchCancellation()

  /// Uses `db` for saving and loads the tasks saved there (once).
  func attach(_ db: TextDatabase?) {
    guard database !== db else { return }
    libraryCancellation.cancel()
    libraryCancellation = SearchCancellation()
    restoreTask?.cancel()
    restoreTask = nil
    monitorTimer?.invalidate()
    monitorTimer = nil
    PDFRequests.shared.stop()
    checking.removeAll()
    for task in tasks {
      task.onChange = nil
      task.onFinish = nil
      task.terminate(quitting: true)
      database?.saveAgentTask(task.record)
    }
    tasks.removeAll()
    activeTasks.removeAll()
    database = db
    guard let db else { return }
    removedWhileRestoring.removeAll()
    restoreTask = Task { [weak self] in
      let records = await Task.detached(priority: .utility) { db.agentTasks() }.value
      guard let self, !Task.isCancelled, self.database === db else { return }
      self.installSavedTasks(records, db: db)
      self.restoreTask = nil
    }
  }

  private func installSavedTasks(_ records: [TextDatabase.AgentTaskRecord], db: TextDatabase) {
    // Tasks can be submitted while the read is in flight; keep those live objects.
    let known = Set(tasks.map { $0.id.string }).union(removedWhileRestoring)
    var changes = tasks.map(\.record)
    var saved: [AgentTask] = []
    for record in records {
      guard !known.contains(record.id), let task = AgentTask(restoring: record) else { continue }
      saved.append(task)
      // Only interrupted tasks change on restoration. Avoid serializing and rewriting completed
      // answers/steps merely because the app opened (JSON key order is not a meaningful change).
      if !["done", "failed", "cancelled"].contains(record.state) { changes.append(task.record) }
    }
    // (Where they are: a follow-up's answer can name a page in a task's folder, which is in the storage folder.)
    let storage = db.url.deletingLastPathComponent()
    for task in saved { task.place(storage: storage) }
    saved.forEach(wire)
    tasks.insert(contentsOf: saved, at: 0)
    db.saveAgentTasks(changes)
    removedWhileRestoring.removeAll()
    // (Only the app itself tidies the real storage folder, and answers requests there: never a test run.)
    if Bundle.main.bundleURL.pathExtension == "app" {
      removeStrayFolders(storage: Settings.shared.storageFolder)
      PDFRequests.shared.watch(storage: Settings.shared.storageFolder)
    }
    startMonitoring()
  }

  /// Task folders nothing owns any more (a monitor removed after a relaunch, a task cut short by a
  /// crash): at launch nothing is running, so only the monitors' folders have a reason to be there.
  func removeStrayFolders(storage: URL) {
    let agents = AgentPrompt.agentsFolder(storage: storage)
    // (Monitors' scripts, the pages of tasks that became reports, and pages follow-ups' answers link to.)
    let kept = Set(tasks.filter { $0.monitor != nil || $0.report != nil || $0.keepsFolder }.map { $0.id.string })
      .union(reportFolders(storage: storage))
    let busy = Set(tasks.filter { !$0.state.isFinished }.map { $0.id.string })
    for name in (try? FileManager.default.contentsOfDirectory(atPath: agents.path)) ?? []
    where AgentTaskID.isOne(name) && !kept.contains(name) && !busy.contains(name) {
      try? FileManager.default.removeItem(at: agents.appendingPathComponent(name))
    }
  }

  /// The task folder (its name) a report's page is in, if it's a file in one.
  nonisolated static func agentFolderName(of report: URL?, storage: URL) -> String? {
    guard let report, report.isFileURL else { return nil }
    let base = AgentPrompt.agentsFolder(storage: storage).standardizedFileURL.path + "/"
    let path = report.standardizedFileURL.path
    guard path.hasPrefix(base), let name = path.dropFirst(base.count).split(separator: "/").first.map(String.init),
      AgentTaskID.isOne(name)
    else { return nil }
    return name
  }

  /// The task folders that hold the page of a report still listed (a monitor's reports are in its folder).
  private func reportFolders(storage: URL) -> Set<String> {
    Set(tasks.compactMap { Self.agentFolderName(of: $0.report, storage: storage) })
  }

  /// Tests: forget the tasks shown and save to `db` instead (never the real database).
  func attachForTesting(_ db: TextDatabase?) {
    restoreTask?.cancel()
    restoreTask = nil
    removedWhileRestoring.removeAll()
    tasks.forEach { $0.onChange = nil; $0.terminate() }
    tasks.removeAll()
    waitingRequests.removeAll()
    database = db
    if let db { installSavedTasks(db.agentTasks(), db: db) }
  }

  /// A task made by a test, listed as one asked here would be.
  func adoptForTesting(_ task: AgentTask) {
    wire(task)
    tasks.append(task)
  }

  private func save(_ task: AgentTask) { database?.saveAgentTask(task.record) }

  private func wire(_ task: AgentTask) {
    task.onPermissionRequest = { [weak self] task in self?.notifications.permission(task) }
    task.onChange = { [weak self, weak task] in
      if let task { self?.save(task) }
      self?.objectWillChange.send()  // (a task may have become a monitor, or stopped being one)
    }
    task.onFinish = { [weak self, weak task] in
      if let task {
        self?.ended(task)
        self?.sendWaiting(to: task)
      }
      self?.startNext()
    }
  }

  /// A task's run ended: the usual "answered" notification, or for a monitor that was woken, the
  /// notification it asked for (if any: mostly it has nothing to tell the user).
  private func ended(_ task: AgentTask) {
    // A monitor notifies only when its check has woken it, never from the answer that sets it up: if
    // what it watches for already holds, the first check reports it, and the whole path gets used.
    if task.isWake {
      for block in task.wakeAnswer?.blocks ?? [] {
        switch block {
        case .notify(let title, let text, let url): notifications.monitor(task, title: title, text: text, url: url)
        case .report(let title, let text, let url): post(report: MonitorScript.Message(title: title, text: text ?? "", url: url), from: task, at: Date())
        default: break
        }
      }
    } else {
      notifications.finished(task)
    }
  }

  // MARK: Monitors

  /// Tasks that keep watching for something: each has a check script (written by the agent) that runs
  /// every minute or so. When it prints something or fails, the task's session is resumed with that,
  /// and the agent decides what to do (notify the user, or nothing).
  var monitors: [AgentTask] { tasks.filter { $0.monitor != nil } }
  private var monitorTimer: Timer?
  private var checking: Set<AgentTaskID> = []
  /// More wakes than this in an hour pauses a monitor (a script that never goes quiet would run the
  /// agent, and its cost, without end).
  nonisolated static let maxWakesPerHour = 20

  private func startMonitoring() {
    guard monitorTimer == nil else { return }
    let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.checkMonitors() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    monitorTimer = t
  }

  /// Runs the check of every monitor that's due (off the main thread), and wakes the ones that report.
  func checkMonitors(now: Date = Date(), storage given: URL? = nil) {
    guard !quitting else { return }
    let storage = given ?? Settings.shared.storageFolder
    let sandbox = Settings.shared.agentSandbox.forChecks
    for task in monitors {
      guard let m = task.monitor, !m.paused, task.state.isFinished, !checking.contains(task.id),
        now.timeIntervalSince1970 - (m.lastCheck ?? 0) >= m.interval,
        let exe = available[task.agent] ?? task.knownExecutable
      else { continue }
      let path = shellPath ?? Self.loginShellPath()
      task.equip(executable: exe, storage: storage, path: path)
      // Opticon's instructions have changed since the daemon last saw them (a new version of Opticon, another sandbox
      // level): it's told what changed and upgrades itself first. Its check runs at the next interval.
      if task.upgradeIfInstructionsChanged(at: now) {
        startNext()
        continue
      }
      let folder = task.folder, script = folder.appendingPathComponent(m.script)
      checking.insert(task.id)
      let cancellation = libraryCancellation
      DispatchQueue.global(qos: .utility).async {
        guard !cancellation.isCancelled else { return }
        let result = MonitorScript.run(script: script, folder: folder, storage: storage, path: path, sandbox: sandbox,
                                       cancelled: { cancellation.isCancelled })
        guard !cancellation.isCancelled else { return }
        // Every check and what came of it is kept, for the monitor's record.
        let notes = result.notifications, reports = result.reports
        MonitorLog.append(MonitorLog.Entry(time: now.timeIntervalSince1970, status: result.timedOut ? -2 : result.status,
                                           report: result.report, notified: notes.isEmpty ? nil : notes.map(\.text),
                                           reports: reports.isEmpty ? nil : reports.map { $0.title ?? $0.url?.lastPathComponent ?? "Report" }), folder: folder)
        DispatchQueue.main.async {
          MainActor.assumeIsolated { [weak self] in
            guard let self else { return }
            self.checking.remove(task.id)
            guard self.tasks.contains(where: { $0 === task }), task.state.isFinished, task.monitor?.paused == false else { return }
            task.checked(at: now)
            // What the check says to tell the user goes out as it is: no agent needed.
            if !notes.isEmpty || !reports.isEmpty {
              // (However many: how often to tell the user is the script's business.)
              for note in notes { self.notifications.monitor(task, title: note.title, text: note.text, url: note.url) }
              for report in reports { self.post(report: report, from: task, at: now) }
              task.notified(notes.map(\.text), reports: reports.map { $0.title ?? $0.url?.lastPathComponent ?? "Report" }, at: now)
            }
            guard let report = result.report else { return }
            if task.wokeRecently(since: now.addingTimeInterval(-3600)) >= Self.maxWakesPerHour {
              task.pauseMonitor(because: "Paused: it woke \(task.agent.name) \(Self.maxWakesPerHour) times in an hour.")
              return
            }
            task.wake(with: report, at: now)
            self.startNext()
          }
        }
      }
    }
  }

  /// The user's guidance for a monitor (typed under its record): its agent is resumed with it, to change
  /// the check or how it behaves. False if its agent isn't available.
  @discardableResult
  func instruct(_ task: AgentTask, _ guidance: String, storage given: URL? = nil) -> Bool {
    let text = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, task.monitor != nil, task.state.isFinished, let exe = available[task.agent] ?? task.knownExecutable else { return false }
    task.equip(executable: exe, storage: given ?? Settings.shared.storageFolder, path: shellPath ?? Self.loginShellPath())
    task.instruct(text, at: Date())
    startNext()
    return true
  }

  /// A follow-up question to an answer (typed under it): the agent's session is resumed with it, and its answer goes
  /// under the question, in the same card.
  func followUp(_ task: AgentTask, _ question: String, storage given: URL? = nil) -> Bool {
    let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, task.canFollowUp, let exe = available[task.agent] ?? task.knownExecutable else { return false }
    task.equip(executable: exe, storage: given ?? Settings.shared.storageFolder, path: shellPath ?? Self.loginShellPath())
    task.followUp(text, at: Date())
    startNext()
    return true
  }

  /// The task to ask about a report's page (to change it, or about what's in it): the one whose folder it's in (the
  /// daemon that posted it, or the task that wrote it), if it's still listed.
  func author(ofReport url: URL, storage given: URL? = nil) -> AgentTask? {
    let storage = given ?? database?.url.deletingLastPathComponent() ?? Settings.shared.storageFolder
    guard let name = Self.agentFolderName(of: url, storage: storage) else { return nil }
    return tasks.first { $0.id.string == name }
  }

  /// Something asked under a report while its author was busy: sent when it's done with what it's doing.
  struct WaitingRequest: Identifiable, Equatable {
    let id = UUID()
    let report: URL
    let text: String
    var storage: URL?
  }

  /// What's waiting to be asked of each task (by its id), in the order asked. (Not kept over a relaunch.)
  @Published private(set) var waitingRequests: [String: [WaitingRequest]] = [:]

  /// Takes back something asked that hasn't been sent yet.
  func withdraw(_ request: WaitingRequest, from task: AgentTask) {
    waitingRequests[task.id.string]?.removeAll { $0.id == request.id }
  }

  /// What the user typed under a report in the report viewer: its author's session is resumed with it (a daemon's, or
  /// as a follow-up to the task that wrote it), now, or if it's busy, after what it's doing and what's waiting before
  /// this. False if it can't be asked (no author, its agent gone).
  @discardableResult
  func revise(report url: URL, _ request: String, storage given: URL? = nil) -> Bool {
    let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, let task = author(ofReport: url, storage: given), available[task.agent] ?? task.knownExecutable != nil
    else { return false }
    let asked = WaitingRequest(report: url, text: text, storage: given)
    if !task.state.isFinished || waitingRequests[task.id.string]?.isEmpty == false {
      waitingRequests[task.id.string, default: []].append(asked)
      return true
    }
    return send(asked, to: task)
  }

  private func send(_ asked: WaitingRequest, to task: AgentTask) -> Bool {
    let storage = asked.storage ?? Settings.shared.storageFolder
    guard task.state.isFinished, let exe = available[task.agent] ?? task.knownExecutable else { return false }
    task.equip(executable: exe, storage: storage, path: shellPath ?? Self.loginShellPath())
    if task.monitor != nil {
      task.revise(report: asked.report, asked.text, at: Date())
    } else {
      guard task.canFollowUp else { return false }
      task.followUp(asked.text, about: asked.report, at: Date())
    }
    startNext()
    return true
  }

  /// The next thing waiting to be asked of a task that has just finished (one that can't be asked is let go, and
  /// the one after it tried).
  private func sendWaiting(to task: AgentTask) {
    while task.state.isFinished, var waiting = waitingRequests[task.id.string], !waiting.isEmpty {
      let next = waiting.removeFirst()
      waitingRequests[task.id.string] = waiting.isEmpty ? nil : waiting
      if send(next, to: task) { return }
    }
  }

  /// A report from a monitor: something to open (an HTML file it wrote, a web page, a moment in Playback).
  /// It's listed among the tasks in Playback on its day, until dismissed; and announced by a notification
  /// if Playback is closed right now (not later).
  func post(report message: MonitorScript.Message, from monitor: AgentTask, at time: Date) {
    guard let url = message.url else { return }
    let title = message.title?.isEmpty == false ? message.title! : (monitor.monitor?.title ?? "Report")
    let task = AgentTask(report: title, text: message.text, url: url, agent: monitor.agent, time: time, source: monitor.id.string)
    wire(task)
    tasks.append(task)
    save(task)
    notifications.report(task, from: monitor)
  }

  /// The daemon that posted a report, if it's still there: the one it names, or (a report from before they were
  /// named) the one whose folder its page is in.
  func daemon(of report: AgentTask) -> AgentTask? {
    guard report.report != nil else { return nil }
    let daemons = tasks.filter { $0.monitor != nil }
    if let source = report.source { return daemons.first { $0.id.string == source } }
    guard let url = report.report, url.isFileURL else { return nil }
    let parts = Set(url.standardizedFileURL.pathComponents)
    return daemons.first { parts.contains($0.id.string) }
  }

  /// Agents pause and resume daemons with `OpticonQuery --daemon pause|resume <id>`, which asks this, the running
  /// app (`AgentCommand.daemonNotification`). Listened for from when the app starts.
  func listenForDaemonCommands() {
    DistributedNotificationCenter.default().addObserver(forName: .init(AgentCommand.daemonNotification), object: nil, queue: .main) { [weak self] note in
      guard let command = note.object as? String else { return }
      MainActor.assumeIsolated { _ = self?.daemonCommand(command) }
    }
  }

  /// "pause:<id>" or "resume:<id>": does it, and notes it in the daemon's record. False: no such daemon, or not
  /// a command.
  @discardableResult
  func daemonCommand(_ command: String) -> Bool {
    let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, ["pause", "resume"].contains(parts[0]),
      let task = tasks.first(where: { $0.id.string == parts[1] && $0.monitor != nil })
    else { return false }
    let pausing = parts[0] == "pause"
    if task.monitor?.paused != pausing || (!pausing && task.monitor?.problem != nil) {
      task.note(pausing ? "Paused by an agent's command" : "Resumed by an agent's command")
      setPaused(pausing, monitor: task)
    }
    return true
  }

  /// Opens a monitor's record in Playback (set by the app delegate): one of its notifications was clicked.
  var openMonitor: ((AgentTask) -> Void)?
  /// Opens Playback with a report's page in the report viewer (a notification about it was clicked).
  var openReport: ((URL) -> Void)?

  func setPaused(_ paused: Bool, monitor task: AgentTask) {
    if paused { task.pauseMonitor(because: nil) } else { task.resumeMonitor() }
    objectWillChange.send()
  }

  /// Playback closed: notifications held while it was open are sent.
  func playbackClosed() { notifications.playbackClosed() }

  /// At launch: clicks on Opticon's notifications and their buttons come to it from now on (not only once a task has
  /// been asked for this time: a daemon woken after a relaunch can ask permission with none asked).
  func setUpNotifications() { notifications.setUp() }

  /// Opens Playback (set by the app delegate); a notification about a finished task was clicked.
  var openPlayback: (() -> Void)?
  private let notifications = AgentNotifications()

  /// Queues `prompt` for `agent` (the active one by default); it starts when nothing else is running.
  /// `history`: asked while looking at the history before the recordings (where, and what's there).
  /// A task Opticon asks for itself (not a question typed by the user) can show a short `title` in place
  /// of its long prompt, describe itself to the agent (`purpose`), and collect a file the agent writes in
  /// its scratch folder (`resultFile`): `onResult` gets its contents (nil if it's missing, or the task
  /// didn't finish) when the task ends. Returns the task, or nil if no agent is available.
  @discardableResult
  func submit(_ prompt: String, agent: AgentSkill.Agent? = nil, storage: URL, viewing: Date?,
              selected: AgentPrompt.Selected = .init(),
              history: (position: Double, description: String)? = nil, title: String? = nil, purpose: String? = nil,
              transcript: TimeInterval? = nil, resultFile: String? = nil, onResult: ((Data?) -> Void)? = nil) -> AgentTask? {
    let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    // (A task Opticon asks for itself has a coding agent's tools to work with: not the local model.)
    let opticons = purpose != nil || resultFile != nil
    guard !prompt.isEmpty, let agent = agent ?? (opticons ? commandLineAgent : activeAgent), let exe = available[agent] else { return nil }
    let task = AgentTask(prompt: prompt, agent: agent, executable: exe, storage: storage, viewing: viewing,
                         selected: selected, path: shellPath ?? Self.loginShellPath(), history: history, title: title, purpose: purpose,
                         transcript: transcript)
    task.resultFile = resultFile
    task.onResult = onResult
    notifications.requestPermission()
    wire(task)
    tasks.append(task)
    save(task)
    startNext()
    return task
  }

  /// Recordings in `lo...hi` were deleted: removes tasks asked then, or whose answers point at moments
  /// then (they summarize and show that content), whether loaded or only saved in `db`.
  func purge(from lo: TimeInterval, to hi: TimeInterval, db: TextDatabase?) {
    if database === db { for t in tasks where t.touches(from: lo, to: hi) { remove(t) } }
    guard let db else { return }
    for r in db.agentTasks() where AgentTask(restoring: r)?.touches(from: lo, to: hi) ?? false {
      if restoreTask != nil { removedWhileRestoring.insert(r.id) }
      db.deleteAgentTask(id: r.id)
    }
  }

  /// The same, for several stretches at once.
  func purge(stretches: [ClosedRange<TimeInterval>], db: TextDatabase?) {
    func touched(_ t: AgentTask) -> Bool { stretches.contains { t.touches(from: $0.lowerBound, to: $0.upperBound) } }
    if database === db { for t in tasks where touched(t) { remove(t) } }
    guard let db else { return }
    for r in db.agentTasks() where AgentTask(restoring: r).map(touched) ?? false {
      if restoreTask != nil { removedWhileRestoring.insert(r.id) }
      db.deleteAgentTask(id: r.id)
    }
  }

  /// Stops a running or waiting task, or dismisses a finished one.
  func remove(_ task: AgentTask) {
    if restoreTask != nil { removedWhileRestoring.insert(task.id.string) }
    task.onChange = nil  // stopping it shouldn't save it again
    task.terminate()
    // (A monitor's script and state live on in its folder until now. One restored after a relaunch is
    // told where that is first.)
    let storage = database?.url.deletingLastPathComponent() ?? Settings.shared.storageFolder
    tasks.removeAll { $0 === task }
    waitingRequests[task.id.string] = nil
    // (Not while reports it posted are still listed: their pages are in its folder. It goes with the last of them.)
    if !reportFolders(storage: storage).contains(task.id.string) { task.removeFolder(storage: storage) }
    if let home = Self.agentFolderName(of: task.report, storage: storage), home != task.id.string,
      !tasks.contains(where: { $0.id.string == home }), !reportFolders(storage: storage).contains(home)
    {
      try? FileManager.default.removeItem(at: AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(home, isDirectory: true))
    }
    database?.deleteAgentTask(id: task.id.string)
    startNext()
  }

  /// Stops a follow-up that's running or waiting (the answers before it stay).
  func stopFollowUp(_ task: AgentTask) {
    guard task.isFollowUp else { return }
    task.terminate()
    startNext()
  }

  /// Questions running or waiting their turn (the menu bar shows them).
  @Published private(set) var activeTasks: [AgentTask] = []

  private func startNext() {
    defer { activeTasks = tasks.filter { $0.state == .running || $0.state == .queued } }
    guard !quitting, starting == nil, !tasks.contains(where: { $0.state == .running }),
      let next = tasks.first(where: { $0.state == .queued })
    else { return }
    // Earlier answers fold away so the new one has room (not for a monitor waking in the background).
    if !next.isWake {
      withAnimation(AgentTaskCard.spring) {
        for t in tasks where t !== next && t.state.isFinished { t.collapsed = true }
      }
    }
    // What OCR hasn't read yet, for the agent to know (off the main thread: the database's queue can be busy).
    let db = database
    starting = next
    Task { [weak self] in
      let unread = await Task.detached(priority: .userInitiated) { db?.unreadText() }.value
      guard let self else { return }
      self.starting = nil
      guard !self.quitting, next.state == .queued, self.tasks.contains(where: { $0 === next }) else {
        self.startNext()
        return
      }
      next.unread = unread.map { var u = $0; u.reading = .current; return u }
      next.start()
      self.activeTasks = self.tasks.filter { $0.state == .running || $0.state == .queued }
    }
  }

  /// The task about to start, while what OCR hasn't read yet is looked up for it.
  private var starting: AgentTask?

  /// A refinement divided its transcript into several meetings: `task` becomes the first (its title, opening it)
  /// and each of the others gets a card of its own beside it, in order, rather than one card named for them all.
  func split(_ task: AgentTask, into meetings: [(start: TimeInterval, title: String)]) {
    let sorted = meetings.sorted { $0.start < $1.start }
    guard let first = sorted.first else { return }
    task.standFor(transcript: first.start, title: first.title)
    guard sorted.count > 1, let at = tasks.firstIndex(where: { $0 === task }) else { return }
    let more = sorted.dropFirst().map { AgentTask(transcript: $0.start, title: $0.title, from: task) }
    for t in more { wire(t) }
    tasks.insert(contentsOf: more, at: at + 1)
    for t in more { save(t) }
  }

  /// Adds a finished task (for screenshots and tests).
  func addForPreview(_ task: AgentTask) { tasks.append(task) }
}

// MARK: - A task

@MainActor
final class AgentTask: ObservableObject, Identifiable {
  enum State: Equatable {
    case queued, running, done, failed(String), cancelled
    var isFinished: Bool { self != .queued && self != .running }
  }

  struct Step: Identifiable {
    enum Kind: String { case thinking, tool, text, info }
    let id = UUID()
    let kind: Kind
    let text: String
    /// When it happened (nil for steps saved before times were kept).
    var time: Date? = nil
  }

  let id: AgentTaskID
  /// What the user asked (or the task's title): shown and saved.
  @Published private(set) var prompt: String
  /// A Refine Transcript task: when its transcript starts. Clicking the task opens that transcript.
  private(set) var transcript: TimeInterval?
  /// When it belongs to, on the timeline: a refined transcript's card is with its transcript (which may be days
  /// before it was refined); anything else, when it was asked.
  var placed: Date { transcript.map { Date(timeIntervalSince1970: $0) } ?? asked }
  /// What's sent to the agent: the prompt, or for a task Opticon asked for, its full instructions.
  private let request: String
  /// Instead of "the user typed this question into Playback's search bar": what this task is.
  private let purpose: String?
  /// A file the agent writes in its scratch folder, read when it ends and handed to `onResult`.
  var resultFile: String?
  /// Frames whose text isn't read yet as it starts (told to the agent: a search can come up short there).
  var unread: AgentPrompt.Unread?
  var onResult: ((Data?) -> Void)?
  let agent: AgentSkill.Agent
  /// When it was asked; collapsed, it only shows in Playback on that day.
  let asked: Date
  /// Asked in the history before the recordings (where in it): collapsed, it stays with the history
  /// instead of a day of recordings.
  let prologue: Double?
  private let historyContext: String?
  @Published private(set) var state: State = .queued
  @Published private(set) var steps: [Step] = []
  @Published private(set) var started: Date?
  @Published private(set) var finished: Date?
  @Published private(set) var answer: AgentAnswer?
  @Published var collapsed = false {
    didSet { if collapsed != oldValue { onChange?() } }
  }
  /// The step log is open (running tasks show only the latest step otherwise).
  @Published var showsSteps = false

  var onFinish: (() -> Void)?
  /// Something worth saving changed (started, finished, collapsed).
  var onChange: (() -> Void)?

  private var executable: URL
  private var storage: URL
  private let viewing: Date?
  /// What was selected in Playback as it was asked (a box on the frame, a range on the timeline).
  private var selected = AgentPrompt.Selected()
  private var path: String
  /// A task restored after a relaunch has no agent to run with until it's given one again (a monitor
  /// that needs waking).
  private var equipped = true
  var knownExecutable: URL? { equipped ? executable : nil }
  /// A task restored after a relaunch: where the recordings are (its folder is in there), before it's given an agent
  /// to run with again. Follow-ups' answers are read again from there (the pages they link to are in its folder).
  func place(storage: URL) {
    guard !equipped else { return }
    self.storage = storage
    parsedFollowUps = [:]
  }
  func equip(executable: URL, storage: URL, path: String) {
    self.executable = executable
    self.storage = storage
    self.path = path
    equipped = true
  }

  // MARK: Report

  /// A report: what the task opens when clicked (a file, a web page, an opticon:// moment), with `prompt`
  /// its title. Posted by a monitor, or what an ordinary task's answer turned into (it wrote a page in its
  /// folder and named it in a report block: the folder then stays until the task is dismissed). Listed
  /// among the tasks on its day.
  private(set) var report: URL?
  /// A report a daemon posted: that daemon's task ID (`AgentRunner.daemon(of:)`).
  private(set) var source: String?

  /// The answer named a report: the task becomes one. (A monitor's reports are tasks of their own.)
  private func adoptReport() {
    guard monitor == nil, !isWake, report == nil,
      case .report(let title, _, let url)? = answer?.blocks.first(where: { if case .report = $0 { return true } else { return false } })
    else { return }
    report = url
    collapsed = true
    if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { prompt = title }
  }

  /// Whether its folder holds something to keep: a monitor's script, or the page a report opens (the task's own, or
  /// one a follow-up's answer links to).
  var keepsFolder: Bool {
    if monitor != nil { return true }
    let base = folder.standardizedFileURL.path + "/"
    func inFolder(_ url: URL) -> Bool { url.isFileURL && url.standardizedFileURL.path.hasPrefix(base) }
    if let report, inFolder(report) { return true }
    return followUps.indices.contains { i in
      followUpAnswer(i)?.blocks.contains { if case .report(_, _, let url) = $0 { return inFolder(url) } else { return false } } ?? false
    }
  }

  init(report title: String, text: String, url: URL, agent: AgentSkill.Agent, time: Date, source: String? = nil) {
    id = AgentTaskID()
    prompt = title
    request = title
    purpose = nil
    transcript = nil
    report = url
    self.source = source
    self.agent = agent
    asked = time
    prologue = nil
    historyContext = nil
    executable = URL(fileURLWithPath: "/usr/bin/true")
    storage = URL(fileURLWithPath: "/tmp")
    viewing = nil
    path = ""
    equipped = false
    started = time
    finished = time
    state = .done
    collapsed = true
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
      answer = AgentAnswer(blocks: [.text(trimmed)])
      rawAnswer = (try? JSONSerialization.data(withJSONObject: ["blocks": [["type": "text", "text": trimmed]]])).flatMap { String(data: $0, encoding: .utf8) }
    }
  }

  /// Another of the meetings a refinement found (see `AgentRunner.split`): a finished card on the same day as the
  /// task, opening that meeting's transcript.
  init(transcript start: TimeInterval, title: String, from task: AgentTask) {
    id = AgentTaskID()
    prompt = title
    request = title
    purpose = nil
    transcript = start
    report = nil
    agent = task.agent
    asked = task.asked
    prologue = task.prologue
    historyContext = nil
    executable = URL(fileURLWithPath: "/usr/bin/true")
    storage = URL(fileURLWithPath: "/tmp")
    viewing = nil
    path = ""
    equipped = false
    started = task.started
    finished = task.finished ?? Date()
    state = .done
    collapsed = true
  }

  // MARK: Follow-ups

  /// A question the user asked about the answer (typed under it), and what the agent said to it.
  struct FollowUp: Codable, Equatable {
    var question: String
    var asked: TimeInterval
    /// The agent's answer (JSON blocks, like `answer`); nil while it's working on it, or when it couldn't (`failure`).
    var answer: String?
    var failure: String?
  }
  @Published private(set) var followUps: [FollowUp] = []
  /// The run under way answers the last follow-up.
  private(set) var isFollowUp = false
  /// A follow-up for an agent whose session can't be resumed: asked afresh, with the conversation so far.
  private var followUpRequest: String?
  private var parsedFollowUps: [Int: AgentAnswer] = [:]

  /// Whether a follow-up can be asked: an answered question (not a daemon, a report a daemon posted, a transcript or
  /// Opticon's own task). A task that became a report takes them from the report viewer.
  var canFollowUp: Bool {
    state == .done && answer != nil && monitor == nil && (report == nil || madeItsReport) && transcript == nil && purpose == nil
  }
  /// The report is this task's own doing: a page it wrote in its folder (not one a daemon posted).
  private var madeItsReport: Bool {
    guard source == nil, let report, report.isFileURL else { return false }
    return report.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
  }

  /// The answer to the follow-up at `i`, read once.
  func followUpAnswer(_ i: Int) -> AgentAnswer? {
    if let a = parsedFollowUps[i] { return a }
    guard followUps.indices.contains(i), let raw = followUps[i].answer else { return nil }
    let a = AgentAnswer.parse(raw, folder: folder)
    parsedFollowUps[i] = a
    return a
  }

  /// What the agent said last: the latest follow-up's answer, else the answer.
  var latestAnswer: AgentAnswer? {
    for i in followUps.indices.reversed() { if let a = followUpAnswer(i) { return a } }
    return answer
  }

  /// The user's follow-up: the session is resumed with it (or, for an agent that can't resume one, the question is
  /// asked again with the conversation so far), and the answer goes under it.
  /// `report`: a page of this task's that the user is looking at in the report viewer, and typed the question under.
  func followUp(_ question: String, about report: URL? = nil, at time: Date) {
    guard canFollowUp else { return }
    let earlier = conversation
    followUps.append(FollowUp(question: question, asked: time.timeIntervalSince1970))
    isFollowUp = true
    let viewing = report.map(Self.viewingNote) ?? ""
    if sessionID != nil, agent != .muse, agent != .appleLocal {
      wakeMessage = """
        [Opticon] The user has a follow-up about your answer, typed under \(report == nil ? "it in Playback" : "the report in Opticon's report viewer"):

        \(question)\(viewing)

        Answer it as before: in the JSON format, with the same kinds of blocks.
        """
      followUpRequest = nil
    } else {
      wakeMessage = nil
      followUpRequest = request + "\n\n# Earlier in this conversation\n\n" + earlier
        + "\n\n# The user's follow-up question (answer this)\n\n" + question + viewing
    }
    add(.text, "You: " + question)
    state = .queued
    onChange?()
  }

  /// The answer and the follow-ups so far, as text (for an agent that can't resume its session).
  private var conversation: String {
    var parts = ["Your answer:\n" + (answer?.plainText ?? "")]
    for (i, f) in followUps.enumerated() {
      parts.append("The user's follow-up: " + f.question)
      parts.append("Your answer:\n" + (followUpAnswer(i)?.plainText ?? f.failure.map { "(couldn't answer: \($0))" } ?? ""))
    }
    return parts.joined(separator: "\n\n")
  }

  // MARK: Monitor

  /// A task that keeps watching: it left a check script in its folder (`monitor.json` names it), which
  /// Opticon runs every `interval` seconds. When the script prints something or fails, this task's
  /// session is resumed with that output (`wake`).
  struct Monitor: Codable, Equatable {
    var title: String
    /// The script's file name, in the task's folder.
    var script: String
    var interval: TimeInterval
    var paused = false
    /// Why it's paused, when Opticon paused it (woke too often, kept failing).
    var problem: String?
    /// The agent's session (Claude Code) or thread (Codex), resumed on each wake.
    var session: String?
    var lastCheck: TimeInterval?
    /// When it woke the agent, lately (for the hourly limit), and how often in all.
    var wakeTimes: [TimeInterval] = []
    var wakes = 0
    var lastReport: String?
    /// Notifications its check sent by itself (no agent), lately and in all.
    var notifyTimes: [TimeInterval]? = nil
    var notified: Int? = nil
    /// Wakes that failed in a row (the agent couldn't run or errored).
    var failures = 0
    /// What the user allowed it for good (Ask me): `PermissionRequest.rule`s, answered without asking again.
    var allowed: [String]? = nil

    static let minimumInterval: TimeInterval = 60
  }
  @Published private(set) var monitor: Monitor?
  /// The agent's session or thread ID, noted from its output.
  private var sessionID: String?
  /// What its check script reported, for the run that's waiting or under way: the message it's resumed with.
  private var wakeMessage: String?
  /// The run under way (or the last one) was a wake by its monitor, and what the agent answered to it.
  private(set) var isWake = false
  private(set) var wakeAnswer: AgentAnswer?

  /// Its own folder in `<storage>/Agents`: scratch space while it runs, and a monitor's home after.
  var folder: URL { AgentPrompt.agentsFolder(storage: storage).appendingPathComponent(id.string, isDirectory: true) }

  /// `storage`: where the recordings are, for a task restored after a relaunch (it doesn't know yet).
  func removeFolder(storage given: URL? = nil) {
    guard equipped || given != nil else { return }
    let agents = AgentPrompt.agentsFolder(storage: equipped ? storage : given!)
    try? FileManager.default.removeItem(at: agents.appendingPathComponent(id.string, isDirectory: true))
  }

  func checked(at time: Date) { monitor?.lastCheck = time.timeIntervalSince1970 }

  func wokeRecently(since: Date) -> Int { monitor?.wakeTimes.filter { $0 >= since.timeIntervalSince1970 }.count ?? 0 }

  func notifiedRecently(since: Date) -> Int { monitor?.notifyTimes?.filter { $0 >= since.timeIntervalSince1970 }.count ?? 0 }

  /// Its check sent these notifications itself.
  func notified(_ texts: [String], reports: [String] = [], at time: Date) {
    monitor?.notified = (monitor?.notified ?? 0) + texts.count + reports.count
    monitor?.notifyTimes = ((monitor?.notifyTimes ?? []) + (texts + reports).map { _ in time.timeIntervalSince1970 }).suffix(60)
    for text in texts { add(.info, "Check notified: " + String(text.prefix(300))) }
    for title in reports { add(.info, "Check posted a report: " + String(title.prefix(300))) }
    onChange?()
  }

  /// The user's guidance: the session is resumed with it, like a wake, to change the check or its behavior.
  func instruct(_ guidance: String, at time: Date) {
    guard monitor != nil, state.isFinished else { return }
    wakeMessage = """
      [Opticon monitor] The user has sent you guidance about this monitor:

      \(guidance)

      Change the check script, `monitor.json` and anything else it needs accordingly, as the monitor instructions say. Run \
      the script once to check it, and undo anything that test run recorded. Answer in the JSON format with a text block \
      saying briefly what you changed and how the monitor behaves now. No notify block.
      """
    isWake = true
    wakeAnswer = nil
    add(.text, "You: " + guidance)
    state = .queued
    onChange?()
  }

  /// What an agent is told about the report the user is looking at (in the report viewer) when they ask for a change.
  nonisolated static func viewingNote(_ report: URL) -> String {
    """


    (They're looking at the report `\(report.lastPathComponent)`, at `\(report.path)`, in Opticon's report viewer, and \
    typed this under it. If it asks for a change to the report, change that page in place: the same file, under the \
    same name, so the viewer shows the change (it reloads the page when the file changes). Then make its PDF again \
    with `opticon-pdf`. Say briefly what you changed in a text block; a report block for a page that's already \
    listed isn't needed.)
    """
  }

  /// The user's request about a report this daemon made, typed under it in the report viewer: its agent is resumed
  /// with it, to change the page (and, if that's what's asked, how it makes them from now on).
  func revise(report: URL, _ request: String, at time: Date) {
    guard monitor != nil, state.isFinished else { return }
    wakeMessage = """
      [Opticon monitor] The user is looking at a report this daemon made, and has typed this under it:

      \(request)\(Self.viewingNote(report))

      If what they ask is about this one report, change only it. If it's about how the reports should be from now on \
      (what they cover, their layout), change this one and also the script or how you write them, as the monitor \
      instructions say (run the script once to check it, and undo anything that test run recorded). Answer in the JSON \
      format with a text block saying briefly what you changed. No notify block.
      """
    isWake = true
    wakeAnswer = nil
    add(.text, "You (about \(report.lastPathComponent)): " + request)
    state = .queued
    onChange?()
  }

  // MARK: Upgrades

  /// The instructions the daemon was set up under, or last upgraded to (without the clock), in its folder: compared
  /// with the current ones before its checks.
  var instructionsSeenFile: URL { folder.appendingPathComponent(".opticon-instructions-seen.md") }
  /// The current instructions in full, for the agent to read when it's asked to upgrade.
  var instructionsFile: URL { folder.appendingPathComponent("opticon-instructions.md") }
  /// What the upgrade under way is to: written as seen when it's done.
  private var upgradingTo: String?
  /// The instructions last found to match what the daemon has seen (not read from its file again until they change).
  private var instructionsChecked: String?

  /// Opticon's instructions to this task's agent as they stand, without the clock (only what changes with a new version
  /// of Opticon or its settings).
  func currentInstructions() -> String {
    AgentPrompt.instructions(storage: storage, workDir: folder, viewing: nil, purpose: purpose, sandbox: Settings.shared.agentSandbox,
                             asksUser: agent == .claudeCode || agent == .codex || agent == .antigravity, now: nil)
  }

  /// Notes the instructions as what the daemon has seen (set up under them, or upgraded to them).
  private func noteInstructionsSeen(_ text: String) {
    try? text.write(to: instructionsSeenFile, atomically: true, encoding: .utf8)
    try? FileManager.default.removeItem(at: instructionsFile)
    instructionsChecked = text
  }

  /// If Opticon's instructions changed since this daemon last saw them, resumes it with what changed, to upgrade
  /// itself for compatibility (its check script, monitor.json, its reports). True if it was asked to.
  @discardableResult
  func upgradeIfInstructionsChanged(at time: Date) -> Bool {
    guard monitor != nil, state.isFinished, equipped else { return false }
    let current = currentInstructions()
    guard current != instructionsChecked else { return false }
    let seen = try? String(contentsOf: instructionsSeenFile, encoding: .utf8)
    guard seen != current else {
      instructionsChecked = current
      return false
    }
    try? current.write(to: instructionsFile, atomically: true, encoding: .utf8)
    let changes: String
    if let seen {
      let diff = Self.diff(seen, current)
      changes = """
        What changed since this daemon was set up or last upgraded (a unified diff: lines starting with - were \
        removed, + added):

        ```diff
        \(diff.count > 40_000 ? String(diff.prefix(40_000)) + "\n… (cut short: read the whole of them in the file below)" : diff)
        ```
        """
    } else {
      changes = "This daemon was set up before Opticon kept a copy of the instructions it was given, so what changed can't "
        + "be shown: read them as they are now, and compare them with how this daemon works."
    }
    wakeMessage = """
      [Opticon] Opticon has been updated, and its instructions to you (the instructions this daemon was set up under) \
      have changed. \(changes)

      The current instructions, in full, are in `\(instructionsFile.lastPathComponent)` in your folder.

      Upgrade this daemon for compatibility with them: check its script, `monitor.json`, the reports or notifications it \
      makes (their layout, their PDFs) and anything else the changes touch, and update what they call for. Keep what \
      the user asked for, and change nothing the changes don't concern. If you change the script, run it once to check \
      it, and undo anything that test run recorded. Answer in the JSON format with a text block saying briefly what you \
      changed (or that nothing needed to change). No notify block.
      """
    isWake = true
    wakeAnswer = nil
    upgradingTo = current
    add(.info, "Opticon's instructions changed: asked \(agent.name) to upgrade this daemon")
    state = .queued
    onChange?()
    return true
  }

  /// `old` to `new` as a unified diff (two lines of context).
  nonisolated static func diff(_ old: String, _ new: String) -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-diff-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let a = dir.appendingPathComponent("before.md"), b = dir.appendingPathComponent("now.md")
    guard (try? old.write(to: a, atomically: true, encoding: .utf8)) != nil,
      (try? new.write(to: b, atomically: true, encoding: .utf8)) != nil
    else { return "" }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/diff")
    p.arguments = ["-U2", "--label", "before", "--label", "now", a.path, b.path]
    p.currentDirectoryURL = dir
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
  }

  /// A line in the record that isn't the agent's doing.
  func note(_ text: String) { add(.info, text) }

  func pauseMonitor(because problem: String?) {
    monitor?.paused = true
    monitor?.problem = problem
    if let problem { add(.info, problem) }
    onChange?()
  }

  func resumeMonitor() {
    monitor?.paused = false
    monitor?.problem = nil
    monitor?.failures = 0
    monitor?.wakeTimes = []
    onChange?()
  }

  /// Whether a step's text is a check's report (shown with a bell). ("Monitor reported" is what steps
  /// saved before these were called daemons say.)
  nonisolated static func isReportStep(_ text: String) -> Bool { text.hasPrefix("Daemon reported") || text.hasPrefix("Monitor reported") }

  /// Its check reported something: the task goes back in the queue, to be resumed with it.
  func wake(with report: String, at time: Date) {
    guard monitor != nil, state.isFinished else { return }
    let stamp = DateFormatter()
    stamp.dateFormat = "EEEE, yyyy-MM-dd HH:mm:ss"
    wakeMessage = """
      [Opticon monitor] Your check script reported this at \(stamp.string(from: time)) (local time; Unix \(Int(time.timeIntervalSince1970))):

      \(report)

      Decide what, if anything, to do about it, as the monitor instructions say. If this is a failure of the script, or a \
      report that shouldn't have woken you, fix the script first (and run it once to check). Answer in the JSON format: \
      include a {"type": "notify", "title": "…", "text": "…"} block to send the user a notification, or answer \
      {"blocks": []} if nothing needs their attention. Keep it quick: this is wake \(wokeRecently(since: time.addingTimeInterval(-3600)) + 1) \
      of the last hour, and at \(AgentRunner.maxWakesPerHour) in an hour the monitor is paused.
      """
    isWake = true
    wakeAnswer = nil
    monitor?.wakes += 1
    monitor?.wakeTimes = ((monitor?.wakeTimes ?? []) + [time.timeIntervalSince1970]).suffix(60)
    monitor?.lastReport = String(report.prefix(600))
    add(.info, "Daemon reported: " + String(report.prefix(300)))
    state = .queued
    onChange?()
  }

  /// After a run that ended well: a `monitor.json` in the folder makes (or keeps) this a monitor; a
  /// woken monitor that removed it, or wrote {"stop": true}, is done watching.
  private func adoptMonitor() {
    let file = folder.appendingPathComponent("monitor.json")
    let declared = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    guard let declared, declared["stop"] as? Bool != true, let script = declared["script"] as? String,
      !script.contains("/"), FileManager.default.fileExists(atPath: folder.appendingPathComponent(script).path)
    else {
      if monitor != nil {
        monitor = nil
        add(.info, "Stopped watching")
      }
      return
    }
    var m = monitor ?? Monitor(title: prompt, script: script, interval: Monitor.minimumInterval)
    m.script = script
    if let title = (declared["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { m.title = String(title.prefix(80)) }
    let interval = (declared["interval"] as? NSNumber)?.doubleValue ?? m.interval
    m.interval = max(Monitor.minimumInterval, min(interval, 86_400))
    m.session = sessionID ?? m.session
    m.failures = 0
    // (What the user allowed for the task that set it up, it keeps.)
    if !allowedRules.isEmpty { m.allowed = Array(Set(m.allowed ?? []).union(allowedRules)).sorted() }
    if monitor == nil {
      add(.info, "Watching: checks every \(Int(m.interval / 60)) min")
      // The instructions it was set up under: told what changes in them later (`upgradeIfInstructionsChanged`).
      monitor = m
      noteInstructionsSeen(currentInstructions())
    }
    monitor = m
  }

  private var process: Process?
  private var buffer = Data()
  private var stderrTail = Data()
  /// The last message the agent wrote (its answer, once it's done).
  private var lastMessage = ""
  /// The final message as the agent wrote it (what `answer` was parsed from), kept for saving.
  private var rawAnswer: String?
  private var workDir: URL?

  init(prompt: String, agent: AgentSkill.Agent, executable: URL, storage: URL, viewing: Date?,
       selected: AgentPrompt.Selected = .init(), path: String,
       history: (position: Double, description: String)? = nil, title: String? = nil, purpose: String? = nil,
       transcript: TimeInterval? = nil) {
    id = AgentTaskID()
    self.prompt = title ?? prompt
    self.transcript = transcript
    report = nil
    request = prompt
    self.purpose = purpose
    self.agent = agent
    asked = Date()
    prologue = history?.position
    historyContext = history?.description
    self.executable = executable
    self.storage = storage
    self.viewing = viewing
    self.selected = selected
    self.path = path
  }

  /// A finished task with a given answer (for screenshots and tests).
  init(preview prompt: String, agent: AgentSkill.Agent, answer: AgentAnswer?, steps: [String], running: Bool = false,
       asked: Date = Date()) {
    id = AgentTaskID()
    self.prompt = prompt
    request = prompt
    purpose = nil
    transcript = nil
    report = nil
    self.agent = agent
    self.asked = asked
    prologue = nil
    historyContext = nil
    executable = URL(fileURLWithPath: "/usr/bin/true")
    storage = URL(fileURLWithPath: "/tmp")
    viewing = nil
    path = ""
    self.steps = steps.map { Step(kind: $0.hasPrefix("$") ? .tool : .info, text: $0) }
    self.answer = answer
    started = Date().addingTimeInterval(-74)
    if running { state = .running } else {
      finished = Date()
      state = .done
    }
  }

  // MARK: Saving

  var record: TextDatabase.AgentTaskRecord {
    let stateName: String, saved: String?
    switch state {
    case .queued: (stateName, saved) = ("queued", nil)
    case .running: (stateName, saved) = ("running", nil)
    case .done: (stateName, saved) = ("done", rawAnswer)
    case .failed(let m): (stateName, saved) = ("failed", m)
    case .cancelled: (stateName, saved) = ("cancelled", nil)
    }
    let stepList: [[String: Any]] = steps.map { s in
      var d: [String: Any] = ["kind": s.kind.rawValue, "text": s.text]
      if let t = s.time { d["time"] = t.timeIntervalSince1970 }
      return d
    }
    let stepJSON = (try? JSONSerialization.data(withJSONObject: stepList)).flatMap { String(data: $0, encoding: .utf8) }
    return .init(id: id.string, prompt: prompt, agent: agent.rawValue, asked: asked.timeIntervalSince1970,
                 started: started?.timeIntervalSince1970, finished: finished?.timeIntervalSince1970,
                 state: stateName, answer: saved, steps: stepJSON, collapsed: collapsed, prologue: prologue, transcript: transcript,
                 monitor: monitor.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) },
                 report: report?.absoluteString, source: source, session: sessionID,
                 followUps: followUps.isEmpty ? nil : (try? JSONEncoder().encode(followUps)).flatMap { String(data: $0, encoding: .utf8) })
  }

  /// A task saved before; one that was still running or waiting when Opticon quit comes back stopped.
  init?(restoring r: TextDatabase.AgentTaskRecord) {
    guard AgentTaskID.isOne(r.id), let agent = AgentSkill.Agent(rawValue: r.agent) else { return nil }
    id = AgentTaskID(string: r.id)
    prompt = r.prompt
    request = r.prompt
    purpose = nil
    transcript = r.transcript
    self.agent = agent
    asked = Date(timeIntervalSince1970: r.asked)
    prologue = r.prologue
    historyContext = nil
    executable = URL(fileURLWithPath: "/usr/bin/true")
    storage = URL(fileURLWithPath: "/tmp")
    viewing = nil
    path = ""
    started = r.started.map(Date.init(timeIntervalSince1970:))
    collapsed = r.collapsed
    equipped = false
    report = r.report.flatMap(URL.init(string:))
    source = r.source
    monitor = r.monitor.flatMap { try? JSONDecoder().decode(Monitor.self, from: Data($0.utf8)) }
    sessionID = monitor?.session ?? r.session
    followUps = r.followUps.flatMap { try? JSONDecoder().decode([FollowUp].self, from: Data($0.utf8)) } ?? []
    let list = r.steps.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] } ?? []
    steps = list.compactMap { d in
      guard let text = d["text"] as? String else { return nil }
      return Step(kind: Step.Kind(rawValue: d["kind"] as? String ?? "") ?? .info, text: text,
                  time: (d["time"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
    }
    finished = r.finished.map(Date.init(timeIntervalSince1970:))
    switch r.state {
    case "done":
      rawAnswer = r.answer
      answer = AgentAnswer.parse(r.answer ?? "")
      state = .done
    case "failed":
      state = .failed(r.answer ?? "Failed")
    case "cancelled":
      state = .cancelled
    default:  // queued or running when Opticon quit
      state = .failed("Stopped when Opticon quit.")
      finished = finished ?? started ?? asked
    }
  }

  /// A Refine Transcript task that found its captions to be several meetings: it stands for the first, opening
  /// it, and `AgentRunner.split` adds a card for each of the others.
  func standFor(transcript start: TimeInterval, title: String) {
    transcript = start
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !t.isEmpty { prompt = t }
    onChange?()
  }

  /// Gives the task a new title (a refined transcript's name, once the agent has one).
  func rename(_ title: String) {
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t != prompt else { return }
    prompt = t
    onChange?()
  }

  /// Asked during `lo...hi`, or its answer shows a moment from then.
  func touches(from lo: TimeInterval, to hi: TimeInterval) -> Bool {
    let range = lo...hi
    // (A refined transcript's card goes with its transcript, whenever it was refined.)
    if range.contains(asked.timeIntervalSince1970) || transcript.map(range.contains) ?? false { return true }
    return answer?.blocks.contains {
      if case let .moment(t, _, _) = $0 { return range.contains(t) }
      return false
    } ?? false
  }

  var elapsed: TimeInterval {
    guard let started else { return 0 }
    return (finished ?? Date()).timeIntervalSince(started)
  }

  var latestStep: Step? { steps.last }

  func start() {
    guard state == .queued else { return }
    started = Date()
    finished = nil
    state = .running
    // Agents work in the storage folder's Agents/ (the only place Codex's sandbox lets them write);
    // each task gets its own scratch folder there, removed when it ends (unless it leaves a monitor).
    if agent == .appleLocal {
      runLocal()
      return
    }
    let dir = folder
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    workDir = dir
    launch(model: agent == .codex ? CodexModels.saved : nil)
  }

  /// The local model's run (no process: it runs in Opticon, with its tools reading the database).
  private var localRun: Task<Void, Never>?

  private func runLocal() {
    guard #available(macOS 26, *) else {
      finish(.failed("The local Apple model needs macOS 26 or newer."))
      return
    }
    #if canImport(FoundationModels)
    add(.info, "Started \(agent.name)")
    onChange?()
    let question = followUpRequest ?? request, storage = storage, viewing = viewing, selected = selected, history = historyContext, unread = unread
    localRun = Task { [weak self] in
      do {
        let json = try await LocalAgent.answer(question, storage: storage, viewing: viewing, selected: selected, history: history,
                                                unread: unread) { kind, text in
          guard let self, self.state == .running else { return }
          self.add(kind, text)
          self.activity += 1
        }
        guard let self, self.state == .running else { return }
        self.complete(with: json)
      } catch {
        guard let self, self.state == .running else { return }
        self.finish(.failed(LocalAgent.describe(error)))
      }
    }
    #else
    finish(.failed("This copy of Opticon was built without Apple's on-device model."))
    #endif
  }

  /// Bumped for each launch: output and exits from a process that was replaced are ignored.
  private var generation = 0
  /// Counts the output received: a run that says nothing for too long (the agent stuck on the network or
  /// in a tool) is given up on, or everything waiting behind it would wait for ever.
  private var activity = 0
  /// How long a run may say nothing: a question, and a monitor's wake (nobody is watching those).
  nonisolated static let quietLimit: TimeInterval = 30 * 60, wakeQuietLimit: TimeInterval = 15 * 60
  private static let watchEvery: TimeInterval = 30

  /// Looks every half minute whether the run started as `gen` has said anything since the last look.
  /// (Counted in looks, not by the clock: time the Mac spent asleep isn't silence.)
  private func watch(_ gen: Int, seen: Int, quiet: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.watchEvery) { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.generation == gen, self.state == .running else { return }
        // (Waiting for the user to answer a permission request isn't being stuck: a daemon's can wait all night.)
        let quiet = self.activity == seen && self.permissionRequests.isEmpty ? quiet + 1 : 0
        let limit = self.isWake ? Self.wakeQuietLimit : Self.quietLimit
        if Double(quiet) * Self.watchEvery >= limit {
          self.finish(.failed("\(self.agent.name) stopped responding (nothing from it for \(Int(limit / 60)) minutes)."))
        } else {
          self.watch(gen, seen: self.activity, quiet: quiet)
        }
      }
    }
  }
  /// Codex: the model asked for (nil: Codex's own choice), and ones that turned out to be unavailable.
  private var model: String?
  private var unavailableModels: Set<String> = []

  /// Starts the agent's process (again, with another model, if the first wasn't available).
  private func launch(model: String?) {
    guard let dir = workDir else { return }
    // (A follow-up to an agent that can't resume its session: the conversation so far, and the new question.)
    let request = followUpRequest ?? self.request
    generation += 1
    let gen = generation
    self.model = model
    buffer = Data()
    stderrTail = Data()
    lastMessage = ""
    museText = ""
    antigravityText = ""
    antigravityThought = ""
    let sandbox = Settings.shared.agentSandbox
    // (Grok Build, Muse and OpenCode run without anyone to ask: under Ask me, their own judgment decides what goes beyond the routine.)
    let instructions = AgentPrompt.instructions(storage: storage, workDir: dir, viewing: viewing, selected: selected, history: historyContext, purpose: purpose,
                                                sandbox: sandbox, asksUser: agent == .claudeCode || agent == .codex || agent == .antigravity, unread: unread)
    let p = Process()
    p.executableURL = executable
    p.currentDirectoryURL = dir
    var env = ProcessInfo.processInfo.environment
    // (With `opticon-pdf`, the command that has Opticon print a report's page to PDF.)
    PDFRequests.install(storage: storage)
    if Bundle.main.bundleURL.pathExtension == "app" { PDFRequests.shared.watch(storage: storage) }
    env["PATH"] = PDFRequests.bin(storage: storage).path + ":" + path
    env["OPTICON_PDF"] = PDFRequests.command(storage: storage).path
    env.removeValue(forKey: "CLAUDECODE")  // not a nested session
    // With MCP servers (Ask me, no sandbox): Claude Code waits for them to connect before it starts, rather than
    // connecting its claude.ai connectors in the background, which a quick question finishes before.
    if agent == .claudeCode, sandbox == .ask || sandbox == .none { env["MCP_CONNECTION_NONBLOCKING"] = "false" }
    p.environment = env
    var stdin: String
    let asks = sandbox == .ask && (agent == .claudeCode || agent == .codex || agent == .antigravity)
    codexServer = nil
    acpServer = nil
    // Grok Build and Muse read the prompt from a file (it can be more than an argument holds), removed once they've ended.
    var promptFile: URL?
    func writePrompt(_ text: String) -> String {
      let f = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-prompt-\(UUID().uuidString).txt")
      try? text.write(to: f, atomically: true, encoding: .utf8)
      promptFile = f
      return f.path
    }
    let task = instructions + (purpose == nil ? "\n\n# The user's question\n\n" : "\n\n# The task\n\n") + request
    switch agent {
    case .claudeCode:
      // (A woken monitor picks its session up where it left off.)
      p.arguments = (wakeMessage != nil ? sessionID.map { ["--resume", $0] } ?? [] : []) + [
        "-p", "--output-format", "stream-json", "--verbose",
        // The user's hooks are for their terminal sessions (some talk to the terminal app, which makes
        // macOS ask whether Opticon may control it); none of them apply here.
        "--settings", Self.claudeSettings(sandbox), "--setting-sources", "",
      ]
        // (Asking the user first, or with nothing held back, it may use their MCP servers: their claude.ai connectors,
        // their own servers.)
        + (asks || sandbox == .none ? [] : ["--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#])
        + ["--append-system-prompt", instructions] + Self.claudePermissions(sandbox)
      // (Asking: the question goes in as a message on a stream that stays open, for the answers to its requests.)
      // (Asking, its auto mode's classifier judges each command by what the user said, and doesn't see the instructions:
      // the question says where it was asked, so that looking through their screen history is plainly what they want.)
      let said = asks && purpose == nil && wakeMessage == nil ? Self.askedInPlayback + request : wakeMessage ?? request
      stdin = asks ? Self.jsonLine(["type": "user", "message": ["role": "user", "content": said]]) : wakeMessage ?? request
    case .codex where asks:
      // Codex's app server (JSON-RPC on stdin and stdout), which asks Opticon to approve what goes beyond its sandbox.
      p.arguments = ["app-server", "-c", "notify=[]"]
      codexServer = CodexServer(firstInput: wakeMessage ?? (instructions + (purpose == nil ? "\n\n# The user's question\n\n" : "\n\n# The task\n\n") + request),
                                resume: wakeMessage != nil ? sessionID : nil, cwd: dir.path)
      stdin = ""
    case .codex:
      // `notify = []`: no turn-ended hook (it's for the user's interactive sessions).
      if let wakeMessage, let sessionID {
        p.arguments = ["exec", "resume", sessionID, "--json", "--skip-git-repo-check", "-c", "notify=[]"]
          + Self.codexSandbox(sandbox, resuming: true) + (model.map { ["-m", $0] } ?? []) + ["-"]
        stdin = wakeMessage
      } else {
        p.arguments = ["exec", "--json", "--skip-git-repo-check", "-C", dir.path, "-c", "notify=[]"]
          + Self.codexSandbox(sandbox, resuming: false) + (model.map { ["-m", $0] } ?? []) + ["-"]
        stdin = instructions + (purpose == nil ? "\n\n# The user's question\n\n" : "\n\n# The task\n\n") + request
      }
    case .grok:
      // Headless, its output in Claude Code's stream-json shape (read as Claude Code's is). The instructions go in as
      // rules on its system prompt; a woken monitor resumes its session.
      let resume = wakeMessage != nil ? sessionID : nil
      p.arguments = ["--prompt-file", writePrompt(resume != nil ? wakeMessage ?? request : wakeMessage.map { task + "\n\n" + $0 } ?? request),
                     "--output-format", "streaming-messages-json", "--cwd", dir.path, "--no-auto-update"]
        + (resume.map { ["-r", $0] } ?? []) + (resume == nil ? ["--rules", instructions] : []) + Self.grokPermissions(sandbox)
      // The user's Claude Code hooks are for their own sessions (as for Claude Code itself).
      env["GROK_CLAUDE_HOOKS_ENABLED"] = "false"
      p.environment = env
      stdin = ""
    case .muse:
      // Headless (`exec`, its events as JSON lines). It can't resume a session without its terminal UI, so a woken
      // monitor starts again from its instructions, the task, and what its check reported.
      p.arguments = ["exec", "--json", "--workspace", dir.path, "--prompt-file", writePrompt(wakeMessage.map { task + "\n\n" + $0 } ?? task)]
        + Self.musePermissions(sandbox)
      stdin = ""
    case .opencode:
      // Headless (`run`, its events as JSON lines), the instructions and the task as its message, on its input (it can
      // be more than an argument holds). A woken monitor resumes its session. `--pure`: none of the user's plugins.
      let resume = wakeMessage != nil ? sessionID : nil
      p.arguments = ["run", "--format", "json", "--pure"] + (resume.map { ["-s", $0] } ?? [])
        + (sandbox == .none ? ["--auto"] : [])
      stdin = resume != nil ? wakeMessage ?? request : wakeMessage.map { task + "\n\n" + $0 } ?? task
      // Its permissions for the level; and, in a sandbox, a shell that runs its commands in Opticon's (it has none of
      // its own): OpenCode runs commands in the shell `$SHELL` names, taken by its name, so a `zsh` of Opticon's.
      env["OPENCODE_CONFIG_CONTENT"] = Self.openCodeConfig(sandbox)
      if sandbox != .none, let shell = Self.openCodeShell() {
        env["SHELL"] = shell.path
        env["OPTICON_SANDBOX"] = Self.openCodeSandbox(folder: dir, storage: storage, network: sandbox == .ask)
        env["OPENCODE_DISABLE_PROJECT_CONFIG"] = "1"
      }
      p.environment = env
    case .antigravity where asks:
      // Antigravity's ACP stdio server (JSON-RPC on stdin and stdout), which appends Opticon's instructions natively
      // and sends permission requests for Opticon to approve in Playback.
      p.arguments = ["acp"]
      acpServer = ACPServer(instructions: instructions, prompt: wakeMessage ?? request,
                            resume: wakeMessage != nil ? sessionID : nil, cwd: dir.path)
      stdin = ""
    case .antigravity:
      // Headless print mode (`--output-format stream-json`), with `-r` to resume a woken daemon's conversation.
      // Very large prompts (e.g. long transcripts) go via a file in the task's scratch folder so `-p` never hits argv limits.
      let resume = wakeMessage != nil ? sessionID : nil
      let fullPrompt = resume != nil ? wakeMessage ?? request : wakeMessage.map { task + "\n\n" + $0 } ?? task
      let promptArg: String
      if fullPrompt.utf8.count > 120_000 {
        let f = dir.appendingPathComponent("opticon-prompt-\(UUID().uuidString).txt")
        try? fullPrompt.write(to: f, atomically: true, encoding: .utf8)
        promptFile = f
        promptArg = "Read and follow all instructions in \(f.lastPathComponent)."
      } else {
        promptArg = fullPrompt
      }
      p.arguments = Self.antigravityArguments(sandbox, storage: storage, resume: resume, prompt: promptArg)
      stdin = ""
    case .appleLocal:
      return  // (runs in Opticon: runLocal)
    }
    let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
    p.standardInput = inPipe
    p.standardOutput = outPipe
    p.standardError = errPipe
    outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
      let data = h.availableData
      guard !data.isEmpty else { h.readabilityHandler = nil; return }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, self.generation == gen else { return }
          self.activity += 1
          self.received(data)
        }
      }
    }
    errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
      let data = h.availableData
      guard !data.isEmpty else { h.readabilityHandler = nil; return }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, self.generation == gen else { return }
          self.activity += 1
          self.stderrTail.append(data)
          if self.stderrTail.count > 8000 { self.stderrTail = self.stderrTail.suffix(4000) }
        }
      }
    }
    let cleanup = promptFile
    p.terminationHandler = { [weak self] proc in
      if let cleanup { try? FileManager.default.removeItem(at: cleanup) }
      let status = proc.terminationStatus
      // Let the last output land before wrapping up.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        MainActor.assumeIsolated {
          guard let self, self.generation == gen else { return }
          self.ended(status: status)
        }
      }
    }
    do {
      try p.run()
      process = p
      watch(gen, seen: activity)
      // Off the main thread: a long prompt (a whole transcript) is more than a pipe holds, and writing
      // it waits for the agent to read. An agent that quit at once just makes the write fail.
      let input = inPipe.fileHandleForWriting, bytes = Data(stdin.utf8)
      if asks {
        // (Kept open: answers to its permission requests go this way, and Codex's whole conversation.)
        self.input = input
        inputQueue.async { try? input.write(contentsOf: bytes) }
        if codexServer != nil { codexCall("initialize", ["clientInfo": ["name": "opticon", "title": "Opticon", "version": "1"]]) }
        if acpServer != nil {
          acpCall("initialize", ["protocolVersion": 1, "clientInfo": ["name": "opticon", "version": "1"], "clientCapabilities": [String: Any]()])
        }
      } else {
        self.input = nil
        DispatchQueue.global(qos: .userInitiated).async {
          try? input.write(contentsOf: bytes)
          try? input.close()
        }
      }
      if gen == 1 {
        add(.info, "Started \(agent.name)")
        onChange?()
      }
    } catch {
      finish(.failed("Couldn't start \(agent.name): \(error.localizedDescription)"))
    }
  }

  /// Shell commands (including Python and subprocesses) must use Claude's OS sandbox.
  /// File mutation tools are omitted: they run outside that sandbox. Reads stay available.
  nonisolated static func claudeSettings(_ sandbox: Settings.AgentSandbox) -> String {
    var settings: [String: Any] = ["disableAllHooks": true]
    if sandbox == .ask {
      // Its queries of the index go ahead without auto mode's classifier, which can't see from a bare question that
      // reading the user's screen history is what they asked for (it once refused both of a task's queries as
      // "Unauthorized Access"). OpticonQuery only reads: it opens the index read-only and refuses any statement that
      // would write. (Not opticon-frame or opticon-pdf: those write files wherever they're told.)
      settings["permissions"] = ["allow": ["Bash(\(AgentSkill.queryTool) *)"]]
    }
    if sandbox == .full {
      settings["sandbox"] = [
        "enabled": true, "failIfUnavailable": true, "autoAllowBashIfSandboxed": true,
        "allowUnsandboxedCommands": false, "excludedCommands": [],
        "network": ["allowedDomains": [], "deniedDomains": ["*"],
                    "allowAllUnixSockets": false, "allowLocalBinding": false],
      ] as [String: Any]
    }
    return String(decoding: try! JSONSerialization.data(withJSONObject: settings, options: .sortedKeys), as: UTF8.self)
  }

  /// Put before a question asked in Playback, to Claude Code under Ask me (see where it's used).
  nonisolated static let askedInPlayback = """
    (Asked in Opticon Playback. Answer from my Opticon screen history, the recordings and index Opticon keeps of my \
    screen, using its tools as the instructions describe.)


    """

  /// Claude Code's permission mode when asking the user (tests use `manual`, which asks about anything out of its folder).
  nonisolated(unsafe) static var askMode = "auto"

  nonisolated static func claudePermissions(_ sandbox: Settings.AgentSandbox) -> [String] {
    if sandbox == .none { return ["--dangerously-skip-permissions"] }
    // Auto mode: its classifier lets the routine through and passes what it won't allow by itself to Opticon (`stdio`:
    // as control requests on its output), which asks the user.
    if sandbox == .ask { return ["--permission-mode", askMode, "--permission-prompt-tool", "stdio", "--input-format", "stream-json"] }
    let tools = "Bash,Read,Glob,Grep"
    return ["--tools", tools, "--allowedTools", tools, "--permission-mode", "dontAsk"]
  }

  /// Grok Build at each level. Its `workspace` sandbox lets commands write only in the task's folder and the temp
  /// folders (and its own `~/.grok`); on macOS it can't keep them off the network, so in the full sandbox only its
  /// web tools are turned off. Under Ask me there's no one it can ask: its auto mode lets the routine through and refuses
  /// what its classifier won't allow.
  nonisolated static func grokPermissions(_ sandbox: Settings.AgentSandbox) -> [String] {
    switch sandbox {
    case .full: return ["--sandbox", "workspace", "--always-approve", "--disable-web-search"]
    case .ask: return ["--sandbox", "off", "--permission-mode", "auto"]
    case .none: return ["--sandbox", "off", "--always-approve"]
    }
  }

  /// OpenCode's permissions at each level (merged over the user's own configuration). It asks before going outside its
  /// folder, and with no one to ask that ends the run, so reading anywhere is allowed (the recordings are elsewhere).
  /// In a sandbox its own file tools (which run in it, not in the shell) are off, writes go through its commands, in
  /// Opticon's sandbox; in the full one, no web tools and none of the user's MCP servers. With nothing held back,
  /// `--auto` allows all it would ask about.
  nonisolated static func openCodeConfig(_ sandbox: Settings.AgentSandbox) -> String {
    var config: [String: Any] = [:]
    if sandbox != .none {
      let web = sandbox == .ask ? "allow" : "deny"
      config["permission"] = ["edit": "deny", "bash": "allow", "read": "allow", "glob": "allow", "grep": "allow", "list": "allow",
                              "external_directory": "allow", "webfetch": web, "websearch": web, "task": "allow", "todowrite": "allow",
                              "skill": "allow"]
    }
    if sandbox == .full {
      config["mcp"] = Dictionary(uniqueKeysWithValues: openCodeMCPServers().map { ($0, ["enabled": false]) })
    }
    return String(decoding: try! JSONSerialization.data(withJSONObject: config, options: .sortedKeys), as: UTF8.self)
  }

  /// The MCP servers in the user's OpenCode configuration (`~/.config/opencode/opencode.json` or `.jsonc`).
  nonisolated static func openCodeMCPServers() -> [String] {
    let dir = AgentSkill.Agent.opencode.home
    for name in ["opencode.json", "opencode.jsonc", "config.json"] {
      guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)),
            let json = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any]
      else { continue }
      return ((json["mcp"] as? [String: Any]) ?? [:]).keys.sorted()
    }
    return []
  }

  /// The shell OpenCode is given in a sandbox: `zsh` (by that name: OpenCode takes a shell it knows by its name),
  /// running the real one in the sandbox `$OPTICON_SANDBOX` describes. In Opticon's Application Support, where the
  /// sandbox doesn't let commands write (in the task's folder, one could rewrite it and run the next outside).
  nonisolated static func openCodeShell() -> URL? {
    guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
    let dir = support.appendingPathComponent("Opticon/OpenCode", isDirectory: true)
    let shell = dir.appendingPathComponent("zsh")
    let script = "#!/bin/sh\nexec /usr/bin/sandbox-exec -p \"$OPTICON_SANDBOX\" /bin/zsh \"$@\"\n"
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try script.write(to: shell, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)
      return shell
    } catch {
      return nil
    }
  }

  /// The sandbox OpenCode's commands run in: a check's (writes in the task's folder only, no network), and the temporary
  /// folders; under Ask me, with the network.
  nonisolated static func openCodeSandbox(folder: URL, storage: URL, network: Bool) -> String {
    var profile = MonitorScript.profile(folder: folder, storage: storage)
    let temp = [FileManager.default.temporaryDirectory.path, "/private/tmp", "/private/var/folders"]
      .map { "(subpath \"\($0)\")" }.joined(separator: " ")
    profile += "\n(allow file-write* \(temp))"
    if network { profile += "\n(allow network*)" }
    // Not OpenCode's own configuration in the task's folder: what's there is read when it starts, outside this
    // sandbox, as a woken monitor's is in the same folder, and a plugin, a tool or an MCP server there would run
    // outside it (`OPENCODE_DISABLE_PROJECT_CONFIG` keeps out the last two, not a plugin). In any case of letters:
    // the disk doesn't tell them apart.
    func anyCase(_ s: String) -> String {
      s.map { c in c.isLetter ? "[\(c.lowercased())\(c.uppercased())]" : NSRegularExpression.escapedPattern(for: String(c)) }.joined()
    }
    var roots = [folder.path]
    if let r = realpath(folder.path, nil) { roots.append(String(cString: r)); free(r) }
    for root in Set(roots) {
      let base = "^" + NSRegularExpression.escapedPattern(for: root) + "/"
      let names = [anyCase(".opencode") + "(/|$)", anyCase("opencode.json") + "[cC]?$"]
      profile += "\n(deny file-write* " + names.map { "(regex #\"" + base + $0 + "\")" }.joined(separator: " ") + ")"
    }
    return profile
  }

  /// Muse at each level: its sandbox (writes in the task's folder) with no network; under Ask me the same with the
  /// network and its approval judge deciding what goes beyond it (there's no one it can ask); or nothing held back.
  nonisolated static func musePermissions(_ sandbox: Settings.AgentSandbox) -> [String] {
    switch sandbox {
    case .full: return ["--approval-mode", "never", "--sandbox-network", "restricted", "--disable-web-tools", "--disable-request-user-input"]
    case .ask: return ["--sandbox-network", "enabled", "--disable-request-user-input"]
    case .none: return ["--yolo", "--disable-request-user-input"]
    }
  }

  /// Codex's sandbox at each level: its workspace (the individual task folder) writable and no network, or no
  /// sandbox at all. (`exec resume` takes the mode as configuration only.)
  nonisolated static func codexSandbox(_ sandbox: Settings.AgentSandbox, resuming: Bool) -> [String] {
    switch sandbox {
    case .full, .ask: return resuming ? ["-c", #"sandbox_mode="workspace-write""#] : ["-s", "workspace-write"]
    case .none: return resuming ? ["-c", #"sandbox_mode="danger-full-access""#] : ["-s", "danger-full-access"]
    }
  }

  /// Antigravity's ephemeral session settings in print mode (`--settings`, never saved).
  /// In the full sandbox, auto-proceeds inside the OS sandbox while denying MCP and URL/browser tools.
  nonisolated static func antigravitySettings(_ sandbox: Settings.AgentSandbox) -> String {
    let settings: [String: Any] = [
      "toolPermission": "proceed-in-sandbox",
      "permissions": [
        "deny": ["mcp(*)", "read_url(*)", "execute_url(*)", "download_url(*)"],
      ],
    ]
    return String(decoding: try! JSONSerialization.data(withJSONObject: settings, options: .sortedKeys), as: UTF8.self)
  }

  /// Antigravity's print-mode arguments for `full` and `none` (`ask` uses `agy acp`).
  /// `--add-dir <storage>` lets sandboxed commands read Opticon's database and recordings.
  nonisolated static func antigravityArguments(_ sandbox: Settings.AgentSandbox, storage: URL, resume: String?, prompt: String) -> [String] {
    var args = ["--output-format", "stream-json", "--disable-slash-commands"]
    if let resume { args += ["-r", resume] }
    switch sandbox {
    case .full:
      args += ["--sandbox", "--add-dir", storage.path, "--settings", antigravitySettings(sandbox)]
    case .ask:
      args += ["--mode", "auto"]
    case .none:
      args += ["--dangerously-skip-permissions"]
    }
    args += ["-p", prompt]
    return args
  }

  /// Stops it (interrupt); a waiting task just won't start.
  /// `quitting`: Opticon is about to exit, so there's no later moment to insist in: terminate it now.
  func terminate(quitting: Bool = false) {
    if state == .running || state == .queued { finish(.cancelled) }
    localRun?.cancel()
    localRun = nil
    if let p = process, p.isRunning {
      p.interrupt()
      if quitting {
        p.terminate()
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if p.isRunning { p.terminate() } }
      }
    }
  }

  private func finish(_ s: State) {
    guard !state.isFinished else { return }
    state = s
    // Claude Code that's never been signed in to (e.g. only the desktop app's copy): say how.
    if case .failed(let m) = s, Self.needsSignIn(m) {
      switch agent {
      case .claudeCode: state = .failed(m + "\n\nTo sign in to Claude Code, open Terminal and run `claude` once (or `claude auth login`).")
      case .grok: state = .failed(m + "\n\nTo sign in to Grok Build, open Terminal and run `grok login`.")
      case .muse: state = .failed(m + "\n\nTo sign in to Muse, open Terminal and run `muse login`.")
      case .opencode: state = .failed(m + "\n\nTo sign in to a model provider in OpenCode, open Terminal and run `opencode auth login`.")
      case .antigravity: state = .failed(m + "\n\nTo sign in to Antigravity, open Terminal and run `agy` once (or `agy acp --login`).")
      default: break
      }
    }
    finished = Date()
    AgentNotifications.settled(task: id, requests: permissionRequests.map(\.id))
    permissionRequests = []
    closeInput()
    // Its answer is in (or it's been given up on): a process that lingers after that is stopped.
    if let p = process, p.isRunning {
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if p.isRunning { p.terminate() } }
    }
    if let onResult {
      let file = resultFile.flatMap { name in workDir.map { $0.appendingPathComponent(name) } }
      onResult(s == .done ? file.flatMap { try? Data(contentsOf: $0) } : nil)
      self.onResult = nil
    }
    // A monitor: its folder (the check script and its state) stays, and so does the session to resume.
    if s == .done {
      adoptMonitor()
      adoptReport()
    } else if isWake, case .failed(let why) = state {
      // A wake that failed: the monitor stays, but not for ever.
      monitor?.failures += 1
      if (monitor?.failures ?? 0) >= 3 { pauseMonitor(because: "Paused: \(agent.name) failed three times in a row (\(why.prefix(120))).") }
    }
    // An upgrade that went through: the daemon has now seen these instructions. (One that didn't is asked again.)
    if let to = upgradingTo {
      if s == .done, monitor != nil { noteInstructionsSeen(to) }
      upgradingTo = nil
    }
    // A follow-up that failed or was stopped: said under its question, the answers before it still there.
    if isFollowUp {
      if let last = followUps.indices.last, followUps[last].answer == nil {
        if case .failed(let why) = state { followUps[last].failure = why } else if state == .cancelled { followUps[last].failure = "Stopped." }
      }
      state = .done
      isFollowUp = false
      followUpRequest = nil
    }
    wakeMessage = nil
    // (A report's page stays too, until the task is dismissed.)
    if !keepsFolder, let workDir { try? FileManager.default.removeItem(at: workDir) }
    onChange?()
    onFinish?()
  }

  nonisolated static func needsSignIn(_ message: String) -> Bool {
    let m = message.lowercased()
    return m.contains("/login") || m.contains("not logged in") || m.contains("invalid api key")
      || m.contains("please log in") || m.contains("oauth token") || m.contains("unauthenticated")
      || m.contains("not authenticated") || m.contains("agy acp --login")
  }

  private func add(_ kind: Step.Kind, _ text: String) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    steps.append(Step(kind: kind, text: t, time: Date()))
  }

  // MARK: Output

  private func received(_ data: Data) {
    buffer.append(data)
    while let nl = buffer.firstIndex(of: 0x0A) {
      let line = buffer[buffer.startIndex..<nl]
      buffer.removeSubrange(buffer.startIndex...nl)
      if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { handle(obj) }
    }
  }

  private func handle(_ e: [String: Any]) {
    guard state == .running else { return }
    switch agent {
    case .claudeCode, .grok: handleClaude(e)
    case .codex: codexServer != nil ? handleCodexServer(e) : handleCodex(e)
    case .muse: handleMuse(e)
    case .opencode: handleOpenCode(e)
    case .antigravity: acpServer != nil ? handleACPServer(e) : handleAntigravity(e)
    case .appleLocal: break
    }
  }

  private func handleClaude(_ e: [String: Any]) {
    if let session = e["session_id"] as? String, !session.isEmpty { sessionID = session }
    switch e["type"] as? String {
    case "control_request":
      let id = e["request_id"] as? String ?? "", r = e["request"] as? [String: Any] ?? [:]
      guard r["subtype"] as? String == "can_use_tool" else {
        send(["type": "control_response", "response": ["subtype": "error", "request_id": id, "error": "Opticon doesn't handle this request."]])
        return
      }
      let input = r["input"] as? [String: Any] ?? [:]
      let d = Self.describePermission(tool: r["tool_name"] as? String ?? "Tool", input: input)
      ask(key: id, title: d.title, detail: d.detail, reason: r["decision_reason"] as? String, rule: d.rule) { [weak self] allowed in
        let answer: [String: Any] = allowed ? ["behavior": "allow", "updatedInput": input]
          : ["behavior": "deny", "message": "The user denied this. Carry on without it, and say what you couldn't do."]
        self?.send(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": answer]])
      }
    case "control_cancel_request":
      withdraw(key: e["request_id"] as? String ?? "")
    case "assistant":
      let content = (e["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
      for c in content {
        switch c["type"] as? String {
        case "thinking":
          let t = (c["thinking"] as? String) ?? ""
          add(.thinking, t.isEmpty ? "Thinking…" : t)
        case "text":
          let t = c["text"] as? String ?? ""
          noteMessage(t)
        case "tool_use":
          add(.tool, Self.describeTool(c["name"] as? String ?? "Tool", c["input"] as? [String: Any] ?? [:]))
        default: break
        }
      }
    case "result":
      let result = e["result"] as? String ?? lastMessage
      closeInput()
      if (e["is_error"] as? Bool) == true || (e["subtype"] as? String).map({ $0 != "success" }) == true {
        finish(.failed(result.isEmpty ? "\(agent.name) stopped (\(e["subtype"] as? String ?? "error"))" : result))
      } else {
        complete(with: result)
      }
    default: break
    }
  }

  /// Something the agent said: kept as its answer so far, and shown as a step unless it's the final
  /// JSON answer.
  private func noteMessage(_ t: String) {
    lastMessage = t
    if !t.trimmingCharacters(in: .whitespaces).hasPrefix("{") && !t.contains("\"blocks\"") { add(.text, t) }
  }

  private func handleCodex(_ e: [String: Any]) {
    if e["type"] as? String == "thread.started", let thread = e["thread_id"] as? String, !thread.isEmpty { sessionID = thread }
    let item = e["item"] as? [String: Any] ?? [:]
    switch (e["type"] as? String, item["type"] as? String) {
    case ("item.started", "command_execution"):
      add(.tool, "$ " + Self.unwrapShell(item["command"] as? String ?? ""))
    case ("item.completed", "reasoning"):
      add(.thinking, item["text"] as? String ?? "Thinking…")
    case ("item.completed", "agent_message"):
      let t = item["text"] as? String ?? ""
      noteMessage(t)
    case ("item.started", "mcp_tool_call"), ("item.started", "web_search"):
      add(.tool, (item["tool"] as? String) ?? (item["query"] as? String) ?? "Tool call")
    case ("turn.completed", _):
      complete(with: lastMessage)
    case ("turn.failed", _), ("error", _):
      let err = (e["error"] as? [String: Any])?["message"] as? String ?? e["message"] as? String ?? "Codex failed"
      // Codex reports reconnects as errors too; only a failed turn ends the task.
      if e["type"] as? String == "turn.failed" {
        if !retryWithAnotherModel(error: err) { finish(.failed(err)) }
      } else if CodexModels.unavailableModel(in: err) == nil {
        add(.info, err)
      }
    default: break
    }
  }

  /// Muse's events: a tool's result (a command, with what it printed), the answer, and how the run ended.
  private func handleMuse(_ e: [String: Any]) {
    let payload = e["payload"] as? [String: Any] ?? [:]
    let type = e["payload_type"] as? String ?? ""
    switch type {
    case "tool.result":
      let text = payload["text"] as? String ?? ""
      let tool = (payload["correlation_facts"] as? [String: Any])?["tool_name"] as? String ?? "Tool"
      if let data = text.data(using: .utf8), let r = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
         let command = r["command"] as? String {
        add(.tool, "$ " + Self.unwrapShell(command))
      } else {
        add(.tool, tool)
      }
    case "run.output.delta":
      museText += payload["text"] as? String ?? ""
    default:
      guard type.hasPrefix("run.terminal.") else { return }
      let text = payload["text"] as? String ?? museText
      if payload["terminal"] as? String == "completed" {
        lastMessage = text
        complete(with: text)
      } else {
        let reason = (payload["reason"] as? String) ?? (payload["reason"] as? [String: Any]).flatMap { $0["message"] as? String }
        finish(.failed(reason ?? (text.isEmpty ? "Muse stopped (\(payload["terminal"] as? String ?? "failed"))" : text)))
      }
    }
  }
  /// OpenCode's events: a tool used (a command, shown as such), what it says, a step's end (the last one, `stop`, is the
  /// answer), and errors.
  private func handleOpenCode(_ e: [String: Any]) {
    if let session = e["sessionID"] as? String, !session.isEmpty { sessionID = session }
    let part = e["part"] as? [String: Any] ?? [:]
    switch e["type"] as? String {
    case "tool_use":
      let state = part["state"] as? [String: Any] ?? [:]
      let input = state["input"] as? [String: Any] ?? [:]
      if let command = input["command"] as? String {
        add(.tool, "$ " + Self.unwrapShell(command))
      } else {
        add(.tool, (state["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (part["tool"] as? String ?? "Tool"))
      }
    case "reasoning":
      add(.thinking, part["text"] as? String ?? "Thinking…")
    case "text":
      noteMessage(part["text"] as? String ?? "")
    case "step_finish":
      if part["reason"] as? String == "stop" { complete(with: lastMessage) }
    case "error":
      let error = e["error"] as? [String: Any] ?? [:]
      let message = ((error["data"] as? [String: Any])?["message"] as? String) ?? error["message"] as? String
        ?? e["message"] as? String ?? (error["name"] as? String) ?? "OpenCode failed"
      finish(.failed(message))
    default: break
    }
  }

  /// Muse's answer so far, as it streams in.
  private var museText = ""
  /// Antigravity print mode's streamed response and thinking text for the current step.
  private var antigravityText = ""
  private var antigravityThought = ""

  /// Antigravity's `--output-format stream-json` events: `init`, `step_update`, and `result`.
  private func handleAntigravity(_ e: [String: Any]) {
    if let cid = e["conversation_id"] as? String, !cid.isEmpty { sessionID = cid }
    switch e["event"] as? String {
    case "step_update":
      guard let su = e["step_update"] as? [String: Any] else { return }
      if let cid = su["conversation_id"] as? String, !cid.isEmpty { sessionID = cid }
      let stepType = su["step_type"] as? String ?? ""
      let stepState = su["state"] as? String ?? ""
      switch stepType {
      case "tool":
        guard stepState == "ACTIVE" else { return }
        if !antigravityThought.isEmpty {
          add(.thinking, antigravityThought)
          antigravityThought = ""
        }
        let info = su["tool_info"] as? [String: Any] ?? [:]
        let name = (info["name"] as? String) ?? (su["tool_name"] as? String) ?? "Tool"
        let params = (info["parameters"] as? [String: Any]) ?? (info["args"] as? [String: Any]) ?? [:]
        add(.tool, Self.describeTool(name, params))
      case "thinking", "thought":
        antigravityThought += (su["text_delta"] as? String) ?? (su["text"] as? String) ?? ""
        if stepState == "DONE", !antigravityThought.isEmpty {
          add(.thinking, antigravityThought)
          antigravityThought = ""
        }
      case "agent_response":
        if !antigravityThought.isEmpty {
          add(.thinking, antigravityThought)
          antigravityThought = ""
        }
        antigravityText += (su["text_delta"] as? String) ?? ""
        if stepState == "DONE" {
          let text = antigravityText
          antigravityText = ""
          if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { noteMessage(text) }
        }
      default: break
      }
    case "result":
      let r = e["result"] as? [String: Any] ?? [:]
      if let cid = r["conversation_id"] as? String, !cid.isEmpty { sessionID = cid }
      if !antigravityThought.isEmpty {
        add(.thinking, antigravityThought)
        antigravityThought = ""
      }
      if !antigravityText.isEmpty {
        lastMessage = antigravityText
        antigravityText = ""
      }
      let response = (r["response"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? lastMessage
      if (r["status"] as? String)?.uppercased() == "SUCCESS" {
        complete(with: response)
      } else {
        let err = (r["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
          ?? (response.isEmpty ? "Antigravity stopped (\(r["status"] as? String ?? "error"))" : response)
        finish(.failed(err))
      }
    default: break
    }
  }

  private func complete(with text: String) {
    // Codex answered with a model Opticon picked: use it from now on.
    if agent == .codex, let model, !unavailableModels.isEmpty { CodexModels.saved = model }
    // (A report named by file name is a file in the task's folder.)
    let parsed = AgentAnswer.parse(text, folder: folder)
    if isFollowUp {
      if let last = followUps.indices.last {
        followUps[last].answer = text
        parsedFollowUps[last] = parsed
      }
      finish(.done)
      return
    }
    if wakeMessage != nil {
      // A woken monitor mostly has nothing to show: what it said before stays, unless it says something now.
      wakeAnswer = parsed
      if !parsed.blocks.isEmpty {
        rawAnswer = text
        answer = parsed
      }
    } else {
      rawAnswer = text
      answer = parsed
    }
    finish(.done)
  }

  private func ended(status: Int32) {
    guard state == .running else { return }
    if status == 0, !lastMessage.isEmpty {
      complete(with: lastMessage)
    } else {
      // (Lossy: the tail is cut by bytes, which can land inside a character.)
      let err = String(decoding: stderrTail, as: UTF8.self)
        .split(separator: "\n").suffix(4).joined(separator: "\n")
      if retryWithAnotherModel(error: err + "\n" + lastMessage) { return }
      finish(.failed(err.isEmpty ? "\(agent.name) exited with status \(status)" : err))
    }
  }

  /// Codex said the model isn't available (e.g. "The 'gpt-6.1-sol' model is not supported when using
  /// Codex with a ChatGPT account"): try the next model in Codex's own catalog. True if it's retrying.
  private func retryWithAnotherModel(error: String) -> Bool {
    guard agent == .codex, state == .running, unavailableModels.count < CodexModels.maxTries,
      let named = CodexModels.unavailableModel(in: error)
    else { return false }
    let failed = named.isEmpty ? (model ?? "") : named
    if !failed.isEmpty { unavailableModels.insert(failed) }
    if let model { unavailableModels.insert(model) }
    if CodexModels.saved.map({ unavailableModels.contains($0) }) == true { CodexModels.saved = nil }
    generation += 1  // the failed process's remaining output and exit no longer count
    if let p = process, p.isRunning { p.terminate() }
    add(.info, "\(failed.isEmpty ? "The model" : failed) isn't available with this Codex account; trying another")
    let exe = executable, path = path, tried = unavailableModels, original = error
    Task.detached(priority: .userInitiated) {
      let next = CodexModels.listed(executable: exe, path: path).first { !tried.contains($0) }
      await MainActor.run {
        guard self.state == .running else { return }
        guard let next else {
          self.finish(.failed(original.trimmingCharacters(in: .whitespacesAndNewlines)))
          return
        }
        self.add(.info, "Trying \(next)")
        self.launch(model: next)
      }
    }
    return true
  }

  // MARK: Permission requests (Settings › Agents › Ask me)

  /// Something the agent wants to do that waits for the user's OK, shown on its card in Playback.
  struct PermissionRequest: Identifiable {
    let id = UUID()
    /// The agent's own ID for it (to withdraw it by).
    let key: String
    /// What it wants to do, in a few words ("Run a command", "Use Gmail: send_email").
    let title: String
    /// The command, the file, the call's input.
    let detail: String
    /// Why, when the agent or its safety check said.
    let reason: String?
    /// Allowing it for the task (or daemon) allows every later request with the same rule, without asking.
    let rule: String
    fileprivate let respond: (Bool) -> Void
  }
  enum PermissionAnswer { case once, always, deny }
  @Published private(set) var permissionRequests: [PermissionRequest] = []
  /// What the user allowed for this task (`PermissionRequest.rule`s; a daemon's are in `monitor.allowed` too).
  private var allowedRules: Set<String> = []
  /// A request came that waits for the user (a notification, if Playback isn't open).
  var onPermissionRequest: ((AgentTask) -> Void)?

  private func ask(key: String, title: String, detail: String, reason: String?, rule: String, respond: @escaping (Bool) -> Void) {
    activity += 1
    if allowedRules.contains(rule) || monitor?.allowed?.contains(rule) == true {
      add(.info, "Allowed (allowed before): " + title)
      respond(true)
      return
    }
    permissionRequests.append(PermissionRequest(key: key, title: title, detail: detail, reason: reason, rule: rule, respond: respond))
    add(.info, "Asking you: " + title + (detail.isEmpty ? "" : "\n" + String(detail.prefix(300))))
    onChange?()
    onPermissionRequest?(self)
  }

  /// The user's answer: once, for the rest of the task (a daemon: for good), or no.
  func answer(_ id: UUID, _ answer: PermissionAnswer) {
    guard let i = permissionRequests.firstIndex(where: { $0.id == id }) else { return }
    let r = permissionRequests.remove(at: i)
    AgentNotifications.settled(task: self.id, requests: [r.id])
    activity += 1
    switch answer {
    case .deny:
      add(.info, "You denied: " + r.title)
      r.respond(false)
    case .once:
      add(.info, "You allowed: " + r.title)
      r.respond(true)
    case .always:
      allowedRules.insert(r.rule)
      if monitor != nil { monitor?.allowed = Array(Set(monitor?.allowed ?? []).union([r.rule])).sorted() }
      add(.info, "You allowed \(monitor != nil ? "for this daemon" : "for this task"): " + r.title)
      r.respond(true)
      // (Others waiting under the same rule go ahead too.)
      for other in permissionRequests where other.rule == r.rule { other.respond(true) }
      AgentNotifications.settled(task: self.id, requests: permissionRequests.filter { $0.rule == r.rule }.map(\.id))
      permissionRequests.removeAll { $0.rule == r.rule }
    }
    onChange?()
  }

  /// The agent no longer needs the answer.
  private func withdraw(key: String) {
    guard permissionRequests.contains(where: { $0.key == key }) else { return }
    AgentNotifications.settled(task: id, requests: permissionRequests.filter { $0.key == key }.map(\.id))
    permissionRequests.removeAll { $0.key == key }
    onChange?()
  }

  /// A request in words, and the rule that allowing it for the task allows: a command by its program
  /// (`ffmpeg …`), any other tool by name (one MCP tool: Gmail's search, not its send).
  nonisolated static func describePermission(tool: String, input: [String: Any]) -> (title: String, detail: String, rule: String) {
    let text = { (key: String) in input[key] as? String ?? "" }
    switch tool {
    case "Bash":
      let command = text("command")
      return ("Run a command", command, "Bash:" + program(command))
    case "Write", "Edit", "MultiEdit", "NotebookEdit":
      return ("Change a file", text("file_path").isEmpty ? text("notebook_path") : text("file_path"), tool)
    case "Read": return ("Read a file", text("file_path"), tool)
    case "WebFetch": return ("Fetch a web page", text("url"), tool)
    case "WebSearch": return ("Search the web", text("query"), tool)
    default:
      let parts = tool.components(separatedBy: "__")
      let title = parts.count >= 3 && parts[0] == "mcp"
        ? "Use \(mcpServerName(parts[1])): \(parts[2...].joined(separator: "__"))" : tool
      return (title, json(input), tool)
    }
  }

  /// `claude_ai_Gmail` → "Gmail".
  nonisolated static func mcpServerName(_ s: String) -> String {
    (s.hasPrefix("claude_ai_") ? String(s.dropFirst("claude_ai_".count)) : s).replacingOccurrences(of: "_", with: " ")
  }

  /// The program a command runs: `ffmpeg` for `cd x && FOO=1 /usr/bin/ffmpeg -i …` (after a `cd`, settings and
  /// `env`/`sudo`-like prefixes).
  nonisolated static func program(_ command: String) -> String {
    var cmd = unwrapShell(command.trimmingCharacters(in: .whitespacesAndNewlines))
    // (`cd somewhere && the command`: the command.)
    if cmd.hasPrefix("cd "), let and = cmd.range(of: "&&") { cmd = String(cmd[and.upperBound...]) }
    for token in cmd.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }) {
      let t = token.trimmingCharacters(in: CharacterSet(charactersIn: "'\"("))
      if t.isEmpty || (t.contains("=") && !t.hasPrefix("-")) { continue }
      if ["sudo", "env", "command", "exec", "nohup", "time", "nice"].contains(t) { continue }
      return (t as NSString).lastPathComponent
    }
    return cmd
  }

  nonisolated static func json(_ o: Any, limit: Int = 800) -> String {
    guard JSONSerialization.isValidJSONObject(o),
      let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "" }
    let s = String(decoding: d, as: UTF8.self)
    return s.count > limit ? String(s.prefix(limit)) + "…" : s
  }

  nonisolated static func jsonLine(_ o: [String: Any]) -> String {
    String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes])) ?? Data(), as: UTF8.self) + "\n"
  }

  /// The agent's input, kept open while it may ask for permission (and for Codex's app server, the whole run).
  private var input: FileHandle?
  private let inputQueue = DispatchQueue(label: "opticon.agent.input")

  private func send(_ o: [String: Any]) {
    guard let input else { return }
    let bytes = Data(Self.jsonLine(o).utf8)
    inputQueue.async { try? input.write(contentsOf: bytes) }
  }

  private func closeInput() {
    guard let input else { return }
    self.input = nil
    inputQueue.async { try? input.close() }
  }

  // MARK: Codex's app server (Ask me)

  /// A conversation with `codex app-server`: initialize, start (or resume) the thread, one turn, and the approvals it
  /// asks for in between.
  private struct CodexServer {
    var next = 1
    /// Requests sent and not yet answered: their methods.
    var pending: [Int: String] = [:]
    let firstInput: String
    /// A daemon's thread, to resume (else a new one).
    let resume: String?
    let cwd: String
    var thread: String?
  }
  private var codexServer: CodexServer?

  private func codexCall(_ method: String, _ params: [String: Any]) {
    guard var server = codexServer else { return }
    let id = server.next
    server.next += 1
    server.pending[id] = method
    codexServer = server
    send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
  }

  private func codexReply(_ id: Any, _ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }

  /// How the thread runs: in its workspace sandbox (its folder, no network), asking the user (not Codex's own
  /// reviewer) for anything beyond it.
  private var codexThreadSettings: [String: Any] {
    var p: [String: Any] = ["cwd": codexServer?.cwd ?? "", "approvalPolicy": "on-request", "approvalsReviewer": "user",
                            "sandbox": "workspace-write"]
    if let model { p["model"] = model }
    return p
  }

  private func handleCodexServer(_ e: [String: Any]) {
    let method = e["method"] as? String
    if let id = e["id"], let method {
      return codexServerRequest(id: id, method: method, params: e["params"] as? [String: Any] ?? [:])
    }
    if let id = (e["id"] as? NSNumber)?.intValue, let called = codexServer?.pending.removeValue(forKey: id) {
      if let error = e["error"] as? [String: Any] {
        let message = error["message"] as? String ?? "Codex couldn't \(called)"
        if !retryWithAnotherModel(error: message) { finish(.failed(message)) }
        return
      }
      let result = e["result"] as? [String: Any] ?? [:]
      switch called {
      case "initialize":
        send(["jsonrpc": "2.0", "method": "initialized"])
        if let thread = codexServer?.resume {
          codexCall("thread/resume", codexThreadSettings.merging(["threadId": thread]) { a, _ in a })
        } else {
          codexCall("thread/start", codexThreadSettings)
        }
      case "thread/start", "thread/resume":
        guard let thread = (result["thread"] as? [String: Any])?["id"] as? String else { return finish(.failed("Codex didn't start a thread.")) }
        sessionID = thread
        codexServer?.thread = thread
        var turn: [String: Any] = ["threadId": thread, "input": [["type": "text", "text": codexServer?.firstInput ?? ""]]]
        if let model { turn["model"] = model }
        codexCall("turn/start", turn)
      default: break
      }
      return
    }
    let params = e["params"] as? [String: Any] ?? [:]
    let item = params["item"] as? [String: Any] ?? [:]
    switch (method, item["type"] as? String) {
    case ("item/started", "commandExecution"):
      add(.tool, "$ " + Self.unwrapShell(item["command"] as? String ?? ""))
    case ("item/completed", "reasoning"):
      let summary = (item["summary"] as? [String] ?? []) + (item["content"] as? [String] ?? [])
      add(.thinking, summary.isEmpty ? "Thinking…" : summary.joined(separator: "\n"))
    case ("item/completed", "agentMessage"):
      noteMessage(item["text"] as? String ?? "")
    case ("item/started", "mcpToolCall"):
      add(.tool, [item["server"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: ": "))
    case ("item/started", "webSearch"):
      add(.tool, "Search the web: " + (item["query"] as? String ?? ""))
    case ("turn/completed", _):
      let turn = params["turn"] as? [String: Any] ?? [:]
      switch turn["status"] as? String {
      case "completed":
        closeInput()
        complete(with: lastMessage)
      default:
        let err = (turn["error"] as? [String: Any])?["message"] as? String ?? "Codex stopped (\(turn["status"] as? String ?? "unknown"))."
        if !retryWithAnotherModel(error: err) { finish(.failed(err)) }
      }
    case ("error", _):
      // (Reconnects come as errors too: only a failed turn ends the task.)
      let err = (params["error"] as? [String: Any])?["message"] as? String ?? "Codex error"
      if CodexModels.unavailableModel(in: err) == nil { add(.info, err) }
    default: break
    }
  }

  /// Codex asks something of Opticon: approvals go to the user; anything else is declined.
  private func codexServerRequest(id: Any, method: String, params p: [String: Any]) {
    let key = "\(id)", reason = p["reason"] as? String
    switch method {
    case "item/commandExecution/requestApproval":
      let command = Self.unwrapShell(p["command"] as? String ?? "")
      let network = (p["networkApprovalContext"] as? [String: Any])?["host"] as? String
      let title = p["kind"] as? String == "writeStdin" ? "Type into a running command"
        : network != nil ? "Run a command with internet access (\(network!))" : "Run a command outside its sandbox"
      ask(key: key, title: title, detail: command, reason: reason, rule: "cmd:" + Self.program(command)) { [weak self] allowed in
        self?.codexReply(id, ["decision": allowed ? "accept" : "decline"])
      }
    case "item/fileChange/requestApproval":
      ask(key: key, title: "Change files outside its folder", detail: p["grantRoot"] as? String ?? "", reason: reason, rule: "files") { [weak self] allowed in
        self?.codexReply(id, ["decision": allowed ? "accept" : "decline"])
      }
    case "item/permissions/requestApproval":
      let wanted = p["permissions"] as? [String: Any] ?? [:]
      ask(key: key, title: "Have more access", detail: Self.json(wanted), reason: reason, rule: "permissions:" + Self.json(wanted)) { [weak self] allowed in
        self?.codexReply(id, ["permissions": allowed ? wanted : [String: Any](), "scope": "turn"])
      }
    case "mcpServer/elicitation/request":
      let server = p["serverName"] as? String ?? "An MCP server"
      let detail = [p["message"] as? String, p["url"] as? String].compactMap { $0 }.joined(separator: "\n")
      ask(key: key, title: "\(server) asks", detail: detail, reason: nil, rule: "mcp:" + server) { [weak self] allowed in
        self?.codexReply(id, ["action": allowed ? "accept" : "decline"])
      }
    case "execCommandApproval", "applyPatchApproval":
      let command = (p["command"] as? [String])?.joined(separator: " ") ?? ""
      let isCommand = method == "execCommandApproval"
      ask(key: key, title: isCommand ? "Run a command outside its sandbox" : "Change files outside its folder", detail: Self.unwrapShell(command),
          reason: reason, rule: isCommand ? "cmd:" + Self.program(command) : "files") { [weak self] allowed in
        self?.codexReply(id, ["decision": allowed ? "approved" : "denied"])
      }
    default:
      send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Opticon doesn't handle \(method)."]])
    }
  }

  // MARK: Antigravity ACP (Ask me)

  /// A conversation with `agy acp` (Agent Client Protocol over JSON-RPC stdio): initialize, start (or resume)
  /// a session with Opticon's instructions appended natively, run one prompt turn, and surface tool permission
  /// requests in Playback.
  private struct ACPServer {
    var next = 1
    /// Outgoing JSON-RPC requests waiting for a response: request ID -> method name.
    var pending: [Int: String] = [:]
    let instructions: String
    let prompt: String
    /// A daemon's session ID to resume via `session/resume`, or nil for a new session.
    let resume: String?
    let cwd: String
    var session: String?
    var seenTools: Set<String> = []
    var thoughtBuffer = ""
    var textBuffer = ""
  }
  private var acpServer: ACPServer?

  private func acpCall(_ method: String, _ params: [String: Any]) {
    guard var server = acpServer else { return }
    let id = server.next
    server.next += 1
    server.pending[id] = method
    acpServer = server
    send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
  }

  private func acpReply(_ id: Any, _ result: [String: Any]) {
    send(["jsonrpc": "2.0", "id": id, "result": result])
  }

  private func flushACPThought() {
    guard var server = acpServer, !server.thoughtBuffer.isEmpty else { return }
    let thought = server.thoughtBuffer
    server.thoughtBuffer = ""
    acpServer = server
    add(.thinking, thought)
  }

  private func flushACPText() {
    guard var server = acpServer, !server.textBuffer.isEmpty else { return }
    let text = server.textBuffer
    server.textBuffer = ""
    acpServer = server
    noteMessage(text)
  }

  private func handleACPServer(_ e: [String: Any]) {
    let method = e["method"] as? String
    if let id = e["id"], let method {
      return acpServerRequest(id: id, method: method, params: e["params"] as? [String: Any] ?? [:])
    }
    if let id = (e["id"] as? NSNumber)?.intValue, let called = acpServer?.pending.removeValue(forKey: id) {
      if let error = e["error"] as? [String: Any] {
        let message = error["message"] as? String ?? "Antigravity couldn't \(called)"
        finish(.failed(message))
        return
      }
      let result = e["result"] as? [String: Any] ?? [:]
      switch called {
      case "initialize":
        if let resume = acpServer?.resume {
          acpCall("session/resume", [
            "sessionId": resume,
            "cwd": acpServer?.cwd ?? "",
            "mcpServers": [[String: Any]](),
          ])
        } else {
          acpCall("session/new", [
            "cwd": acpServer?.cwd ?? "",
            "mcpServers": [[String: Any]](),
            "_meta": ["antigravity": ["systemPrompt": ["append": acpServer?.instructions ?? ""]]],
          ])
        }
      case "session/new", "session/resume":
        let sid = (result["sessionId"] as? String) ?? acpServer?.resume
        guard let sid, !sid.isEmpty else { return finish(.failed("Antigravity didn't start a session.")) }
        sessionID = sid
        acpServer?.session = sid
        acpCall("session/prompt", [
          "sessionId": sid,
          "prompt": [["type": "text", "text": acpServer?.prompt ?? ""]],
        ])
      case "session/prompt":
        flushACPThought()
        flushACPText()
        closeInput()
        let stop = result["stopReason"] as? String ?? "end_turn"
        if stop == "end_turn" || stop == "max_tokens" {
          complete(with: lastMessage)
        } else {
          finish(.failed(lastMessage.isEmpty ? "Antigravity stopped (\(stop))." : lastMessage))
        }
      default: break
      }
      return
    }
    guard method == "session/update",
          let params = e["params"] as? [String: Any],
          let update = params["update"] as? [String: Any],
          let kind = update["sessionUpdate"] as? String
    else { return }
    switch kind {
    case "agent_thought_chunk":
      if let text = (update["content"] as? [String: Any])?["text"] as? String {
        acpServer?.thoughtBuffer += text
      }
    case "agent_message_chunk":
      flushACPThought()
      if let text = (update["content"] as? [String: Any])?["text"] as? String {
        acpServer?.textBuffer += text
      }
    case "tool_call":
      flushACPThought()
      flushACPText()
      let callID = update["toolCallId"] as? String ?? ""
      if !callID.isEmpty, acpServer?.seenTools.insert(callID).inserted == false { return }
      let name = update["name"] as? String ?? "Tool"
      let args = (update["args"] as? [String: Any]) ?? (update["rawInput"] as? [String: Any]) ?? [:]
      let fallback = (update["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      let described = Self.describeTool(name, args)
      add(.tool, described == name ? (fallback ?? name) : described)
    default: break
    }
  }

  /// Antigravity asks Opticon for tool approval via ACP `session/request_permission`.
  /// Routine read-only Opticon lookups and writes inside the task's scratch folder proceed automatically;
  /// everything else asks the user in Playback.
  private func acpServerRequest(id: Any, method: String, params p: [String: Any]) {
    guard method == "session/request_permission" else {
      send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Opticon doesn't handle \(method)."]])
      return
    }
    let toolCall = p["toolCall"] as? [String: Any] ?? [:]
    let options = p["options"] as? [[String: Any]] ?? []
    let tool = toolCall["name"] as? String ?? "Tool"
    let args = (toolCall["args"] as? [String: Any]) ?? (toolCall["rawInput"] as? [String: Any]) ?? [:]
    func respond(_ allowed: Bool) {
      let optionID = Self.acpOptionID(options: options, allowed: allowed)
      acpReply(id, ["outcome": ["outcome": "selected", "optionId": optionID]])
    }
    if Self.isRoutineACPPermission(tool: tool, input: args, workDir: workDir ?? folder) {
      respond(true)
      return
    }
    let d = Self.describeACPPermission(toolCall: toolCall)
    let key = (toolCall["toolCallId"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(id)"
    ask(key: key, title: d.title, detail: d.detail, reason: nil, rule: d.rule) { allowed in
      respond(allowed)
    }
  }

  /// Picks the matching ACP permission `optionId` for allow vs deny from the server's offered options.
  nonisolated static func acpOptionID(options: [[String: Any]], allowed: Bool) -> String {
    let preferred = allowed ? ["allow_once", "allow_always"] : ["reject_once", "reject_always"]
    for kind in preferred {
      if let match = options.first(where: { ($0["kind"] as? String) == kind }),
         let id = match["optionId"] as? String {
        return id
      }
    }
    return allowed ? ((options.first?["optionId"] as? String) ?? "allow") : ((options.last?["optionId"] as? String) ?? "deny")
  }

  /// Whether an ACP permission request is routine and safe to auto-approve under `Ask me`:
  /// pure read-only inspection tools, writes strictly inside the task's scratch folder, or a single
  /// unchained read-only `OpticonQuery` command.
  nonisolated static func isRoutineACPPermission(tool: String, input: [String: Any], workDir: URL) -> Bool {
    switch tool {
    case "view_file", "read_file", "list_dir", "find_by_name", "grep_search", "list_resources", "read_resource":
      return true
    case "write_file", "write_to_file", "edit_file", "replace_file_content", "multi_replace_file_content", "sed_file":
      guard let raw = (input["Path"] as? String) ?? (input["TargetFile"] as? String) ?? (input["path"] as? String) ?? (input["file_path"] as? String),
            !raw.isEmpty
      else { return false }
      let resolved = (raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : workDir.appendingPathComponent(raw)).standardizedFileURL.resolvingSymlinksInPath().path
      let base = workDir.standardizedFileURL.resolvingSymlinksInPath().path
      return resolved == base || resolved.hasPrefix(base + "/")
    case "run_command":
      if (input["BypassSandbox"] as? Bool) == true { return false }
      guard let cmd = (input["CommandLine"] as? String) ?? (input["command"] as? String) else { return false }
      return isReadOnlyOpticonQueryCommand(cmd)
    default:
      return false
    }
  }

  /// True when `command` is a single invocation of Opticon's read-only query tool (`OpticonQuery`) with no
  /// shell chaining, redirection, or command substitution (parallels `claudeSettings(.ask)`'s `Bash(OpticonQuery *)`).
  nonisolated static func isReadOnlyOpticonQueryCommand(_ command: String) -> Bool {
    let trimmed = unwrapShell(command.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !trimmed.isEmpty else { return false }
    for bad in ["\n", ";", "&&", "||", "|", "`", "$(", ">", "<"] {
      if trimmed.contains(bad) { return false }
    }
    let queryTool = AgentSkill.queryTool
    let prefixes = [queryTool + " ", "\"\(queryTool)\" ", "'\(queryTool)' "]
    guard prefixes.contains(where: { trimmed.hasPrefix($0) }) else { return false }
    // Only `--sql` and `--daemons` are read-only; `--daemon pause|resume` mutates state.
    return !trimmed.contains(" --daemon ")
  }

  /// Formats an ACP `toolCall` for Playback's permission prompt card.
  nonisolated static func describeACPPermission(toolCall: [String: Any]) -> (title: String, detail: String, rule: String) {
    let tool = toolCall["name"] as? String ?? "Tool"
    let input = (toolCall["args"] as? [String: Any]) ?? (toolCall["rawInput"] as? [String: Any]) ?? [:]
    let text = { (keys: String...) -> String in
      for k in keys { if let s = input[k] as? String, !s.isEmpty { return s } }
      return ""
    }
    switch tool {
    case "run_command":
      let command = text("CommandLine", "command")
      let bypass = (input["BypassSandbox"] as? Bool) == true
      return (bypass ? "Run a command outside its sandbox" : "Run a command", command, "Bash:" + program(command))
    case "write_file", "write_to_file", "edit_file", "replace_file_content", "multi_replace_file_content", "sed_file":
      let path = text("Path", "TargetFile", "file_path", "path")
      return ("Change a file", path, tool)
    case "read_file", "view_file":
      return ("Read a file", text("Path", "AbsolutePath", "file_path", "path"), tool)
    case "search_web":
      return ("Search the web", text("query"), tool)
    case "read_url_content", "open_browser_url":
      return ("Fetch a web page", text("Url", "url"), tool)
    case "call_mcp_tool":
      let server = text("ServerName", "server")
      let name = text("ToolName", "tool")
      let title = server.isEmpty ? "Use MCP: \(name)" : "Use \(server): \(name)"
      let detail = input["Arguments"].map { json($0) } ?? json(input)
      return (title, detail, "mcp:\(server):\(name)")
    default:
      let title = (toolCall["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? tool
      return (title, json(input), tool)
    }
  }

  // MARK: Describing steps

  nonisolated static func describeTool(_ name: String, _ input: [String: Any]) -> String {
    switch name {
    // (Grok Build's shell tool is `run_terminal_command`, Antigravity's is `run_command`.)
    case "Bash", "run_terminal_command", "run_terminal_cmd", "run_command":
      let cmd = (input["command"] as? String) ?? (input["CommandLine"] as? String) ?? ""
      let desc = (input["description"] as? String) ?? (input["toolSummary"] as? String)
      if let d = desc, !d.isEmpty { return d + "\n$ " + cmd }
      return "$ " + cmd
    case "Read", "read_file", "view_file":
      let p = (input["file_path"] as? String) ?? (input["path"] as? String) ?? (input["Path"] as? String) ?? (input["AbsolutePath"] as? String)
      return "Read " + (p.map { ($0 as NSString).lastPathComponent } ?? "a file")
    case "Write", "write_file", "write_to_file", "Edit", "edit_file", "replace_file_content", "multi_replace_file_content":
      let p = (input["file_path"] as? String) ?? (input["path"] as? String) ?? (input["Path"] as? String) ?? (input["TargetFile"] as? String)
      return "Edit " + (p.map { ($0 as NSString).lastPathComponent } ?? "a file")
    case "Grep", "Glob", "grep_search", "find_by_name":
      let pat = (input["pattern"] as? String) ?? (input["Pattern"] as? String) ?? (input["Query"] as? String) ?? ""
      return "\(name) \(pat)"
    case "search_web":
      return "Search the web: " + ((input["query"] as? String) ?? "")
    case "call_mcp_tool":
      let parts = [input["ServerName"] as? String, input["ToolName"] as? String].compactMap { $0 }.filter { !$0.isEmpty }
      return parts.isEmpty ? name : parts.joined(separator: ": ")
    default:
      return name
    }
  }

  /// `/bin/zsh -lc 'sqlite3 …'` → `sqlite3 …`
  nonisolated static func unwrapShell(_ cmd: String) -> String {
    for prefix in ["/bin/zsh -lc ", "/bin/bash -lc ", "bash -lc ", "zsh -lc "] where cmd.hasPrefix(prefix) {
      var rest = String(cmd.dropFirst(prefix.count))
      if rest.count >= 2, let f = rest.first, f == "'" || f == "\"", rest.last == f { rest = String(rest.dropFirst().dropLast()) }
      return rest
    }
    return cmd
  }
}

// MARK: - Instructions

enum AgentPrompt {
  /// Where agents asked from Playback run: `<storage>/Agents`.
  static func agentsFolder(storage: URL) -> URL {
    storage.appendingPathComponent("Agents", isDirectory: true)
  }

  /// `sandbox`: how far the user lets agents and their monitors' checks reach (Settings › Agents).
  /// What the user had selected in Playback when they asked.
  struct Selected: Equatable {
    /// A box drawn on the frame shown: normalized 0–1, top-left origin.
    var region: CGRect?
    /// A stretch of time picked on the timeline (Unix times).
    var range: ClosedRange<TimeInterval>?
  }

  /// Frames whose text isn't searchable yet, as the question is asked (`TextDatabase.unreadText`).
  struct Unread: Equatable, Sendable {
    struct Span: Equatable, Sendable {
      var count: Int
      var from: TimeInterval
      var to: TimeInterval
    }
    /// Not read at all yet (`ocr_state = 0`): no text in `lines` or the text tables.
    var pending: Span?
    /// Read only with fast (low-power) OCR (`ocr_state = 3`): text there, less accurate, to be read again.
    var fast: Span?
    /// How OCR runs as the question is asked (set by the runner, from Settings and the power source).
    var reading: Reading = .normal

    enum Reading: Equatable, Sendable {
      /// On power, or set to read at full quality on battery too.
      case normal
      /// Text reading is turned off in Settings.
      case off
      /// On battery (or in Low Power Mode), set to Battery optimized: nothing is read until there's power.
      case waitingForPower(lowPowerMode: Bool)
      /// On battery (or in Low Power Mode), set to Balanced: new frames get the fast read, the backlog waits.
      case quickOnBattery(lowPowerMode: Bool)

      /// Now, from Settings and the power source.
      @MainActor static var current: Reading {
        let settings = Settings.shared
        guard settings.ocrEnabled else { return .off }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard lowPower || PowerSource.isOnBattery() else { return .normal }
        switch settings.batteryReading {
        case .full: return .normal
        case .quick: return .quickOnBattery(lowPowerMode: lowPower)
        case .wait: return .waitingForPower(lowPowerMode: lowPower)
        }
      }
    }
  }

  /// What the agent is told about frames not read yet: so it knows a search can come up short there, and why.
  static func unreadNote(_ unread: Unread?, format local: DateFormatter) -> String? {
    guard let unread, unread.pending != nil || unread.fast != nil else { return nil }
    func span(_ s: Unread.Span) -> String {
      "\(s.count) frame\(s.count == 1 ? "" : "s") captured between \(local.string(from: Date(timeIntervalSince1970: s.from))) and "
        + "\(local.string(from: Date(timeIntervalSince1970: s.to))) (Unix \(Int(s.from))–\(Int(s.to.rounded(.up))))"
    }
    var note = "\nOCR hasn't caught up with everything recorded:"
    if let p = unread.pending {
      note += " \(span(p)) haven't had their text read yet (`ocr_state = 0`). Searches of screen text won't find what was on "
        + "screen in them (their app, window title and URL are recorded, and the frames themselves can be looked at), so "
        + "results there may be missing or incomplete: when the question touches that time, look at the frames' images "
        + "instead, or say in your answer that text from then wasn't searchable yet."
    }
    if let f = unread.fast {
      note += " \(span(f)) were read only with fast, low-power OCR (`ocr_state = 3`), less accurately, to be read again "
        + "later: words there can be misread, so search loosely and check the image when it matters."
    }
    // (Why there's a backlog, and whether it's going down: reading text is the heavy part, put off to save the battery.)
    note += " Opticon puts off reading text to save battery: on battery power or in Low Power Mode, depending on a setting, "
      + "it reads at full quality as usual, gives new frames only a quick read (redone at full quality once on power), or "
      + "reads nothing until the Mac is plugged in, so frames recorded on battery can wait unread for hours. The newest are "
      + "read first, so the oldest unread stretch is the last to fill in."
    switch unread.reading {
    case .normal:
      note += " Right now it's reading (newest first), so the backlog is going down."
    case .off:
      note += " Right now text reading is turned off in Opticon's settings, so these frames won't be read until it's turned back on."
    case .waitingForPower(let lowPower):
      note += " Right now the Mac is \(lowPower ? "in Low Power Mode" : "on battery") and set to wait for power: nothing is "
        + "being read, so the backlog won't go down while you work, and frames recorded meanwhile are added to it."
    case .quickOnBattery(let lowPower):
      note += " Right now the Mac is \(lowPower ? "in Low Power Mode" : "on battery") and set to Balanced: new frames get the "
        + "quick read as they're recorded; the unread backlog waits for power."
    }
    return note
  }

  /// `now`: nil leaves the clock out (a daemon's record of the instructions it was given, to compare with later ones).
  static func instructions(storage: URL, workDir: URL, viewing: Date?, selected: Selected = .init(), history: String? = nil, purpose: String? = nil,
                           sandbox: Settings.AgentSandbox = .full, asksUser: Bool = true, unread: Unread? = nil, now: Date? = Date()) -> String {
    let local = DateFormatter()
    local.dateFormat = "EEEE, yyyy-MM-dd HH:mm:ss"
    let tz = TimeZone.current
    var context = now.map { now in """
      The current local time is \(local.string(from: now)) (\(tz.identifier), UTC\(tz.secondsFromGMT() >= 0 ? "+" : "")\(tz.secondsFromGMT() / 3600)); \
      Unix time \(Int(now.timeIntervalSince1970)).
      """ } ?? ""
    if let history {
      context += "\nIn Playback the user is looking at Opticon's illustrated history of everything before their first recording "
        + "(not a recording of their screen): \(history). \"This\", \"here\" or \"now\" in the question may mean that moment; "
        + "questions about it may need general knowledge rather than their Opticon data."
    } else if let viewing {
      context += "\nIn Playback the user is looking at the frame captured at \(local.string(from: viewing)) "
        + "(Unix \(String(format: "%.3f", viewing.timeIntervalSince1970))). \"This\", \"here\" or \"now\" in the question may mean that moment."
      if let r = selected.region {
        let f = { (v: CGFloat) in String(format: "%.4f", Double(v)) }
        context += "\nThey have drawn a box over part of that frame: x \(f(r.minX)), y \(f(r.minY)), w \(f(r.width)), h \(f(r.height)) "
          + "(normalized 0–1, top-left origin, like `\(AgentSkill.textTable(storage: storage))` and `bookmarks`). \"This\" or \"here\" most likely means what's in "
          + "the box: read its text from the frame's `\(AgentSkill.textTable(storage: storage))` that overlap it (as for a bookmarked region), and crop the "
          + "frame to it to look at it (`opticon-frame <time> --crop x,y,w,h --max 0 box.png`)."
      }
    }
    if let note = unreadNote(unread, format: local) { context += note }
    if history == nil, let r = selected.range {
      context += "\nThey have picked a stretch of time on the timeline: \(local.string(from: Date(timeIntervalSince1970: r.lowerBound))) "
        + "to \(local.string(from: Date(timeIntervalSince1970: r.upperBound))) (Unix \(String(format: "%.3f", r.lowerBound))–"
        + "\(String(format: "%.3f", r.upperBound))). A question about \"this\" stretch, period or clip most likely means that range."
    }
    return """
      # Answering from Opticon Playback

      \(purpose ?? """
        The user typed this question into the search bar of Opticon's Playback (their screen history). Answer it using
        their Opticon data, as described in the skill below.
        """) Your answer is shown in a small panel next to the search bar,
      not in a terminal, so it must follow the JSON format at the end.

      \(context)

      Your working directory is `\(workDir.path)`, inside the Opticon storage folder
      (`\(storage.path)`, the recordings and database). Treat the rest of the storage folder as read-only: never create,
      change or delete anything outside your working directory. Put extracted frames and other temporary files in
      this task's scratch folder `\(workDir.path)` (deleted afterwards, unless you set up a daemon in it).
      Be quick: a few targeted queries usually suffice. Look at frame images when the question is visual.\(sandbox == .ask && asksUser ? """


        The user lets you reach beyond this (other files, commands, the internet, their MCP servers' tools) with their \
        OK: anything out of the ordinary is shown to them in Playback to allow or deny, and you wait for the answer. Ask \
        only for what the task needs; if they deny something, carry on without it and say what you couldn't do. \
        Run `\(AgentSkill.queryTool)` by that path, as a command of its own (not through a variable, or chained with \
        others): so it's recognized as the read-only query it is.
        """ : "")

      ## Reports: an answer as a page

      When the answer is better read as a page than in the small panel (the user asks for a report, a write-up, a
      dashboard or a page; or it's long, with tables or many images), write it as a self-contained HTML file in your
      scratch folder (say `report.html`: inline CSS, light and dark friendly; images as files next to it in the folder,
      referenced by relative path, or as data: URIs; links to moments as opticon:// links). In the full sandbox,
      PDFs are printed offline without page JavaScript: use static HTML, CSS and SVG for charts. Add a block
      {"type": "report", "title": "A short title", "url": "report.html"} to your answer, after a text block that
      sums it up in a sentence or two.

      Every report also gets a PDF version, which you make and the page links to (near the top, e.g.
      `<a href="report.pdf">PDF</a>`: the page's own name with `.pdf`, in the same folder). It's printed on US Letter
      pages (half-inch margins, about 7.5 inches of width), so make the page print well: no fixed-height scrolling
      areas, widths that fit the page (wide tables and images shrink to it), colors that work on white, and
      `break-inside: avoid` on tables' rows, figures and cards so the page breaks don't cut them in two (`@media print`
      for anything that should differ on paper). Then run

          opticon-pdf report.html

      in the page's folder (the command is on your PATH, and on a check script's; also `$OPTICON_PDF`). It has
      Opticon print the page to `report.pdf` (give another name as a second argument), waits for it
      and prints the PDF's path, or fails with a message. It works whatever your sandbox, and is the
      simplest way; if you're able to make the PDF some other way that suits the report better (LaTeX, say), that's
      fine too, as long as the page links to it. Run it after the page is final (run it again if you change the page), and check it succeeded before
      you link to the PDF.

      The task is then shown as a report: clicking it opens the page, and the page and your folder are kept until the
      user dismisses it.

      ### A page that does things: `window.opticon`

      The user reads a report in Opticon's report viewer, where the page's own JavaScript runs and has
      `window.opticon`, so a page can have buttons that act: "Mark done" on a row of things to follow up, "Snooze",
      "Look into this". Every call returns a promise:

      - `opticon.run(code, input)`: runs JavaScript on Opticon's runtime (the skill's "Scripts in JavaScript": `code`
        is the body of an async function, with `opticon.sql`, `state`, `fs` and the rest) in your folder, and resolves
        with what it returns (anything JSON); `input` (anything JSON) is `opticon.input` in it. `opticon.runFile(
        "actions.js", input)`: the same for a script file in your folder, which is the better place for more than a
        line or two (and a daemon's `check.js` can be that file: it does the action when `opticon.input` is there). It
        runs as a check does (\(sandbox.forChecks == .full ? "sandboxed: no network, writing only in your folder" : "without a sandbox")), has 60 seconds, one at a time in the order
        asked, and a failure rejects the promise with the error.
      - `opticon.state.get(key, fallback)`, `.set(key, value)`, `.delete(key)`, `.all()`: the same `state.json` in
        your folder that scripts' `state` reads and writes. Keep there what the user did in the page (what's done,
        what's snoozed until when), so the next check and the next report know.
      - `opticon.ask(prompt)`: resumes you with the prompt, as if the user had typed it under the report (only once
        they've clicked or typed in the page). For what needs your judgment; for anything a script can do, use `run`.

      Make the files the source of truth: the script that writes the page reads `state.json` and writes the whole
      page from it, and a button records what the user did and runs that script again. For example, for a row with
      "Mark done": `onclick="opticon.runFile('check.js', {done: 'item-id'})"`, and `check.js` begins with
      `if (opticon.input?.done) { state.set('done', [...state.get('done', []), opticon.input.done]); writePage(); return; }`
      where `writePage()` puts that row under Finished. The viewer shows the page again by itself when its file
      changes, scrolled where it was (so don't write the page on load, only in answer to the user). Make the page's
      PDF again too if the change matters on paper.

      `window.opticon` is only there in the viewer: not in a browser, and not when the PDF is printed. The viewer
      puts the class `opticon-viewer` on `<html>`: hide what needs it otherwise (`.act { display: none }
      html.opticon-viewer .act { display: inline-block }`), so the page still reads right as a static page.

      ## Tutorials and guides: annotated screenshots

      When the user asks for a tutorial, guide, walkthrough or how-to (how something was done, or how to do it, step
      by step), whatever it's written as (a report page, a Google Doc, a Notion page, a PDF, a Markdown file, a
      message), illustrate it with screenshots from their recordings unless they say not to. For each step:

      - Crop the frame to what the step is about: the window, panel, dialog or control in question, not the whole
        screen. Leave out the menu bar, the Dock, other tabs, other apps and anything else that isn't part of the
        step (and anything private that happens to be on screen). The front window's bounds are in
        `frames.win_x/y/w/h`; crop tighter than that when only part of the window matters, and keep enough around it
        to see where it is. Keep the crops of one sequence the same size where you can, so the steps line up.
      - Annotate it: mark what the step acts on, such as the button to click, the field to fill in, the menu item to
        choose or the setting to change, with a clear outline (a rounded rectangle in a bright color, say red or
        orange, a few pixels thick) and, where it helps, an arrow or a step number. Find where it is from the
        frame's `line_spans` (the label's text and its box) or by looking at the frame. Draw it into the image with
        an SVG overlay, `opticon-frame TIME --no-trail --overlay marks.svg --crop X,Y,W,H step-1.png` (see the
        skill's "Annotating a frame" for the coordinates and the style to use), so it stays wherever the image goes,
        and look at the result to check each mark lands on what it marks. Blur or black out anything private the
        crop still shows (other people's names and messages, emails, keys).

      Put each image with its step's text. In a report page, images go in the folder next to it. For a Google Doc,
      a Notion page or the like, add the images the way that destination takes them (upload them through its tool,
      or say plainly which image goes where if it can't take them).

      ## Refining transcripts

      Captions straight from speech recognition have misheard words and numbered voices. Refine Transcript is a
      task of its own: an agent cleans up the text, names the speakers, and divides the stretch into meetings
      (`meetings`: each with a title, a span and a summary; a refinement can split one meeting or merge several).
      To start one, run

          opticon-refine START [END]

      (on your PATH and a check script's, like `opticon-pdf`; Unix seconds or a local time like
      2026-11-15T14:00:00). With END it refines the captions from START to END; without, the whole transcript
      around START: its meeting, or its stretch of speech (for a meeting still going on, as far as it has got).
      It prints what it started and returns at once: the refinement runs later, after you finish, so don't wait for
      it or read its results in the same run. Use it when the user asks for a meeting's transcript to be cleaned
      up or summarized from now on, or in a daemon that refines each meeting once it's over (a check script that
      notices a meeting has ended, by its captions pausing or the call window closing, and runs it once per
      meeting; keep state so it never refines the same one twice).

      ## Daemons: watching for something from now on, and anything on a schedule

      If the user asks to be told, reminded, warned or messaged whenever something happens from now on ("tell me
      when…", "whenever I've spent more than…", "keep an eye on…"), or asks for anything to be done again and again
      or at a set time ("every night go through my day and…", "each morning…", "every Friday write up…", "at 6 PM
      send me…"), set up a daemon instead of answering once ("daemon" is what the user sees these called; say daemon,
      not monitor, when you talk about one).

      A daemon is how anything is scheduled unless the user says otherwise: whenever a request has a schedule or
      repeats, that's a daemon, not launchd (a LaunchAgent plist), cron, `at`, a login item, a Shortcuts or Calendar
      automation or a background process you leave running. Words like "schedule", "every night" or "a runner"
      alone don't ask for one of those. What a daemon has over them: it's listed in Playback, where the user
      pauses it, changes it and deletes it, and it runs with Opticon's sandbox and permissions. If the user
      explicitly asks for one of the others by name ("use launchd", "add a cron job", "make it a LaunchAgent"), do
      as they ask, and say in a sentence that a daemon could do it too and what would differ. If you find one that
      an earlier answer left without being asked for it (a plist in ~/Library/LaunchAgents, a crontab line), say so
      and offer to replace it with a daemon.

      The daemons there already are can be paused and resumed from here, when the user asks ("pause the
      doomscrolling one", "turn the morning report back on"): `"\(AgentSkill.queryTool)" --daemons` lists them (id,
      watching or paused, seconds between checks, title), and `"\(AgentSkill.queryTool)" --daemon pause <id>` or
      `--daemon resume <id>` asks Opticon to; it says what happened. A paused daemon's check doesn't run, and it
      stays listed in Playback, where the user can resume it. Only pause or resume one the user asked about, and
      say which you did. You can't change or delete another daemon's script from here (it's changed by telling
      its own agent, in Playback's daemon list), and writing to the database doesn't do any of this.

      For work at a set time, the check script watches the clock: it runs every `interval` seconds as always, does
      nothing until the time has come (and its state file says today's run isn't done), and then either does the
      work itself, if a script can (a report built from queries: print `REPORT:`), or prints a line that wakes you to
      do it (reading the day and sorting it into the user's files needs your judgment: "nightly run for 2026-11-29
      is due"). When you're woken you do the work then, in this conversation, with the access this task has, and
      record that it's done so the script stays quiet until the next time. A run that was missed (the Mac asleep or
      off at the hour) is made up at the next check, once.

      To set one up:

      1. Write a check script in your scratch folder: `check.js`, in Opticon's own JavaScript (the skill's "Scripts in
         JavaScript": SQL with real numbers, state between runs, notify and report helpers, frames and PDFs; nothing to
         install; run it yourself with `"\(AgentSkill.appProgram)" --js check.js`), or `check.sh` for something a line or
         two of shell does. Not Python: it isn't on every Mac. Opticon runs it every
         `interval` seconds for as long as the daemon exists, with that folder as its working directory. It gets
         \(TextDatabase.textIsInPacks(at: storage)
              ? "`$OPTICON` (Opticon's query tool: `\"$OPTICON\" --sql \"SELECT …\"` runs one read-only statement and prints its rows, tab-separated, the column names first; use it, not `sqlite3`, which doesn't see the newest frames or the text on screen), `$OPTICON_DB` (the database file)"
              : "`$OPTICON_DB` (the database: `sqlite3 -readonly \"$OPTICON_DB\"`)") and `$OPTICON_STORAGE`. It has at most 60
         seconds, and \(sandbox.forChecks == .full ? "runs in a sandbox: no network, and it can write only inside its own folder."
                        : "runs without a sandbox (the user has allowed that): keep it to reading the database and writing in its own folder all the same.")
         - With nothing to report it must print nothing and exit 0. That's the usual case, every minute: keep it cheap
           (one or two queries over a recent stretch of time).
         - To tell the user something directly, it prints a line `NOTIFY: the message` (or `NOTIFY: Title | the
           message`, or `NOTIFY: Title | the message | URL`): Opticon sends that as a notification as it is, and you
           are NOT woken. Clicking the notification opens the URL if there is one (an `opticon://playback?t=…` link
           to the moment in question, as in the skill's "Linking to a moment"; a web page; a file), and otherwise
           this daemon's record.
         - For something to read or look at rather than a nudge, it posts a report: it writes a file in its folder
           (a self-contained HTML page, say `report-2026-11-11.html`) and prints `REPORT: Title | report-2026-11-11.html`
           (or `REPORT: Title | a line about it | URL`; the URL can also be a web page or an opticon:// link). A
           report is announced by a notification, opens when clicked, and is listed in Playback on its day until
           the user dismisses it. Use it for digests and summaries (a daily time report, a weekly review). As
           with any report (see Reports above), the script makes its PDF version too (`opticon-pdf report-2026-11-11.html`,
           before printing the REPORT line) and the page links to it. Use this whenever the
           script can judge the situation fully by itself (a limit passed, something appeared): most daemons need
           nothing else, and it costs the user nothing.
         - Anything else it prints wakes you with that output: only for what needs your judgment (deciding whether
           something matters, wording a message from what's on screen) or for something unexpected. A short plain
           description of what it found (the numbers, the times).
         - It mustn't report the same thing again and again: keep state in a file in the folder (say, when it last
           reported) and stay quiet until there's something new (for an hourly limit, at most once an hour). Every
           report wakes you, which costs the user time and money, and there's a hard stop: a daemon that wakes you
           \(AgentRunner.maxWakesPerHour) times within an hour is paused until the user resumes it. A well-behaved
           script reports a handful of times a day at most.
      2. Write `monitor.json` in the same folder: {"title": "A few words naming it", "script": "check.js", "interval": 60}
         (`interval` in seconds, at least 60).
      3. Run the script once to make sure it works: it should print nothing unless the condition already holds.
         If your test run made it report or notify, undo what that run recorded (delete or reset its state file),
         so the script's first scheduled run does it again for real: a NOTIFY line from your own test run is not
         sent to anyone.
      4. Answer with a text block saying what you'll watch for, how often, and what happens when it triggers.
         Never put a notify block in this first answer, even if the condition already holds: notifications are
         only sent by the script's NOTIFY lines and from the answers you give when the script has woken you. (If
         it does hold already, say so in the text, and that the notification will follow within about a minute.)

      The user can also send you guidance about the daemon later (to change what it watches for, its limits or its
      wording): you're resumed with it, and change the script to match.

      Whenever the script prints something (or fails), you are resumed in this same conversation with its output. Decide
      then what to do. To send the user a notification, put {"type": "notify", "title": "Short title", "text": "The
      message"} in your answer's blocks (optionally with "url": what a click opens; without it a click opens this
      daemon's record). To post a report you wrote in your folder (or a page, or a moment), put {"type": "report",
      "title": "…", "text": "a line about it", "url": "file:///…/report.html"} there. A text block next to them
      replaces the task's shown answer. If it doesn't need their attention, answer {"blocks": []}.

      Keep the daemon working: you are its maintainer. If the script failed (an error, a timeout, a query that no
      longer fits the data), find out why, fix the script, and run it once to check before you answer; don't notify
      the user about a failure you've fixed. If it reported something that wasn't worth waking you for, or reported
      the same thing twice, change the script so it won't again. If what it watches for has changed shape (the site
      moved, the app was renamed), adapt it. Only if you can't make it work, tell the user with a notify block what's
      wrong. To stop watching for good, delete `monitor.json` (the file keeps its old name). For time spent on a site or in an app, count frames by their gaps (the skill's "Time per app"
      recipes), not rows.

      ## Output format

      Your final message must be ONLY a JSON object, with no text or code fence around it:

      {"blocks": [ ... ]}

      Each block is one of:
      - {"type": "text", "text": "Markdown (bold, italics, `code`, links, - lists). Short and direct."}
      - {"type": "moment", "time": 1762366512.42, "caption": "What this frame shows"}
          A moment in the recording, shown as a clickable thumbnail that jumps there in Playback.
          `time` is Unix seconds: use a real `frames.time` (or a span/caption time) from the database.
      - {"type": "crop", "time": 1762366512.42, "x": 0.12, "y": 0.30, "w": 0.40, "h": 0.15, "caption": "…"}
          A region of that moment's frame (normalized 0–1, top-left origin, like `\(AgentSkill.textTable(storage: storage))` and `bookmarks`), shown
          cropped; clicking it selects that region in Playback. Use it to point at the exact thing on screen.
      - {"type": "bar_chart", "title": "Hours per app this week", "unit": "h", "bars": [{"label": "Xcode", "value": 12.5}, …]}
      - {"type": "pie_chart", "title": "Time by site today", "unit": "min", "slices": [{"label": "github.com", "value": 95}, …]}
          Colors: bars and slices labeled with an app's name (as in `contexts.app`) or a website's host (lowercase,
          no "www.", e.g. "github.com") automatically get the same color as in Playback's timeline legend, so label
          time-per-app/site charts that way. Under another label, add "app": "<app name or host>" to use that one's
          color. Or set "color" yourself: "#RRGGBB" or a name (red, orange, yellow, green, mint, teal, cyan, blue,
          indigo, purple, pink, brown, gray).

      For a transcript (a meeting, call or video), follow the skill's "Transcripts: who said what, with names" steps:
      group voices with the speaker embeddings, then name them from the frames (participant tiles, the highlighted
      speaker), on-screen text and what's said, and say how sure you are. Show a few of the frames that identify
      speakers as moments or crops.

      Start with a text block that answers the question directly. Add moments or crops as evidence when they help the
      user find or see something (usually 1–6; consecutive ones are shown side by side). Use a chart when the answer is
      a breakdown of numbers (at most ~12 bars or ~8 slices; group the rest as "Other"). Write times for the user in
      their local time. If you can't find it, say so in a text block and suggest what to search for.

      ---

      \(AgentSkill.contents(storage: storage))
      """
  }
}

// MARK: - Answers

struct AgentAnswer: Equatable {
  struct Datum: Equatable, Identifiable {
    let label: String
    let value: Double
    /// Its color, if the agent gave one: "#RRGGBB" / "#RGB" or a name ("orange").
    var color: String? = nil
    /// An app or website whose timeline color to use (for a label that isn't its name).
    var app: String? = nil
    var id: String { label }
  }

  enum Block: Equatable {
    case text(String)
    /// A moment (Unix time), optionally a normalized top-left-origin region of its frame.
    case moment(time: TimeInterval, region: CGRect?, caption: String?)
    case bars(title: String?, unit: String?, data: [Datum])
    case pie(title: String?, unit: String?, data: [Datum])
    /// A monitor's answer to being woken: send the user this notification. Clicking it opens `url` (a file,
    /// a web page, an opticon:// moment), or with none, the monitor's record.
    case notify(title: String?, text: String, url: URL? = nil)
    /// A monitor's answer to being woken: post this report (something to open, listed in Playback on its day).
    case report(title: String?, text: String?, url: URL)
  }

  var blocks: [Block]

  /// The answer as text, for the clipboard: text blocks as written (Markdown), moments as their local
  /// time and caption, charts as a titled list.
  var plainText: String {
    // (With the year for another year's: pasted somewhere, it can't be told otherwise.)
    let time = TimeFormat.formatter("MMM d, h:mm:ss a"), yearTime = TimeFormat.formatter("MMM d, yyyy, h:mm:ss a")
    func list(_ title: String?, _ unit: String?, _ data: [Datum]) -> String {
      let head = title.map { "\($0)\(unit.map { " (\($0))" } ?? ""):" }
      return ([head].compactMap { $0 } + data.map { "- \($0.label): \(formatChartValue($0.value, unit: unit))" })
        .joined(separator: "\n")
    }
    return blocks.map { b -> String in
      switch b {
      case .text(let s): return s
      case .moment(let t, let region, let caption):
        let when = TimeFormat.pick(Date(timeIntervalSince1970: t), time, yearTime) + (region == nil ? "" : " (region)")
        return "- " + when + (caption.map { ": " + $0 } ?? "")
      case .bars(let title, let unit, let data), .pie(let title, let unit, let data):
        return list(title, unit, data)
      case .notify(let title, let text, let url):
        return "Notified: " + [title, text].compactMap { $0 }.joined(separator: ": ") + (url.map { " (\($0.absoluteString))" } ?? "")
      case .report(let title, let text, let url):
        return "Report: " + [title, text].compactMap { $0 }.joined(separator: ": ") + " (\(url.absoluteString))"
      }
    }
    .joined(separator: "\n\n")
  }

  /// Parses the agent's final message. Tolerates a code fence or text around the JSON; falls back to
  /// showing the message as text.
  static func parse(_ raw: String, folder: URL? = nil) -> AgentAnswer {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
      let obj = object(String(text[start...end]))
    {
      let list = (obj["blocks"] as? [[String: Any]]) ?? (obj["text"] as? String).map { [["type": "text", "text": $0]] } ?? []
      let blocks = list.compactMap { block($0, folder: folder) }
      if !blocks.isEmpty { return AgentAnswer(blocks: blocks) }
      // (Nothing to say, said properly: a woken monitor with nothing to report.)
      if let empty = obj["blocks"] as? [Any], empty.isEmpty { return AgentAnswer(blocks: []) }
    }
    return AgentAnswer(blocks: text.isEmpty ? [.text("_No answer._")] : [.text(text)])
  }

  /// The JSON object, or, if it doesn't parse, the same with its closing brackets put right (a model sometimes
  /// closes a list with `}`, or the other way round).
  static func object(_ json: String) -> [String: Any]? {
    if let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] { return o }
    guard let fixed = repairingBrackets(json) else { return nil }
    return try? JSONSerialization.jsonObject(with: Data(fixed.utf8)) as? [String: Any]
  }

  /// `json` with each closing bracket made to match what it closes (outside strings), and any left open closed
  /// at the end; nil if it has no mistake of that kind.
  static func repairingBrackets(_ json: String) -> String? {
    var out = "", open: [Character] = [], inString = false, escaped = false, changed = false
    for c in json {
      if inString {
        out.append(c)
        if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
        continue
      }
      switch c {
      case "\"": inString = true; out.append(c)
      case "{", "[": open.append(c == "{" ? "}" : "]"); out.append(c)
      case "}", "]":
        guard let expected = open.popLast() else { changed = true; continue }  // (one too many: dropped)
        if expected != c { changed = true }
        out.append(expected)
      default: out.append(c)
      }
    }
    if !open.isEmpty { changed = true; out += String(open.reversed()) }
    return changed ? out : nil
  }

  private static func block(_ b: [String: Any], folder: URL?) -> Block? {
    let caption = (b["caption"] as? String) ?? (b["label"] as? String)
    switch (b["type"] as? String ?? "").lowercased() {
    case "text", "markdown":
      return (b["text"] as? String).map(Block.text)
    case "moment", "timestamp", "frame":
      return time(b["time"]).map { .moment(time: $0, region: nil, caption: caption) }
    case "crop", "region":
      guard let t = time(b["time"]) else { return nil }
      let r = CGRect(x: num(b["x"]) ?? 0, y: num(b["y"]) ?? 0, width: num(b["w"]) ?? 1, height: num(b["h"]) ?? 1)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      let usable = !r.isNull && r.width > 0.002 && r.height > 0.002
      return .moment(time: t, region: usable ? r : nil, caption: caption)
    case "notify", "notification":
      guard let text = ((b["text"] as? String) ?? (b["body"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
      return .notify(title: b["title"] as? String, text: text, url: (b["url"] as? String).flatMap { MonitorScript.url($0, folder: folder) })
    case "report":
      guard let url = ((b["url"] as? String) ?? (b["file"] as? String)).flatMap({ MonitorScript.url($0, folder: folder) }) else { return nil }
      return .report(title: b["title"] as? String, text: (b["text"] as? String) ?? (b["body"] as? String), url: url)
    case "bar_chart", "bars", "bar":
      return .bars(title: b["title"] as? String, unit: b["unit"] as? String, data: data(b["bars"] ?? b["data"]))
    case "pie_chart", "pie":
      return .pie(title: b["title"] as? String, unit: b["unit"] as? String, data: data(b["slices"] ?? b["data"]))
    default:
      return nil
    }
  }

  private static func num(_ v: Any?) -> Double? {
    let raw: Double?
    if let d = v as? Double { raw = d }
    else if let n = v as? NSNumber { raw = n.doubleValue }
    else if let s = v as? String { raw = Double(s) }
    else { raw = nil }
    return raw.flatMap { $0.isFinite ? $0 : nil }
  }

  /// Unix seconds, or a local "yyyy-MM-dd HH:mm[:ss]" / ISO 8601 string.
  static func time(_ v: Any?) -> TimeInterval? {
    if let d = num(v), d > 1_000_000_000 { return d > 10_000_000_000 ? d / 1000 : d }
    guard let s = v as? String else { return nil }
    if let d = ISO8601DateFormatter().date(from: s) { return d.timeIntervalSince1970 }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    for format in ["yyyy-MM-dd HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss"] {
      f.dateFormat = format
      if let d = f.date(from: s) { return d.timeIntervalSince1970 }
    }
    return nil
  }

  private static func data(_ v: Any?) -> [Datum] {
    if let list = v as? [[String: Any]] {
      return list.compactMap { d in
        guard let value = num(d["value"]) else { return nil }
        return Datum(label: (d["label"] as? String) ?? (d["name"] as? String) ?? "—", value: value,
                     color: d["color"] as? String, app: (d["app"] as? String) ?? (d["site"] as? String))
      }
    }
    if let dict = v as? [String: Any] {  // {"Xcode": 3.2, …}
      return dict.compactMap { k, val in num(val).map { Datum(label: k, value: $0) } }.sorted { $0.value > $1.value }
    }
    return []
  }
}

extension AgentSkill.Agent {
  var executableName: String {
    switch self {
    case .claudeCode: return "claude"
    case .codex: return "codex"
    case .grok: return "grok"
    case .muse: return "muse"
    case .opencode: return "opencode"
    case .antigravity: return "agy"
    case .appleLocal: return ""
    }
  }

  /// Short label for the search bar's button.
  var shortName: String {
    switch self {
    case .claudeCode: return "Claude"
    case .codex: return "Codex"
    case .grok: return "Grok"
    case .muse: return "Muse"
    case .opencode: return "OpenCode"
    case .antigravity: return "Antigravity"
    case .appleLocal: return "Local Apple LLM"
    }
  }
}

// MARK: - Notifications

/// Posts "Claude Code answered: …" when a task ends (not when the user stopped it); clicking it opens Playback.
final class AgentNotifications: NSObject, UNUserNotificationCenterDelegate {
  private var asked = false

  private var center: UNUserNotificationCenter? {
    // Only in the app bundle (UNUserNotificationCenter crashes in test runners).
    Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
  }

  func requestPermission() {
    guard !asked, let center else { return }
    asked = true
    setUp()
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  /// Opticon takes its notifications' clicks, and a permission request's notification has Allow and Deny.
  /// (Doesn't ask to send notifications: that waits for the first task.)
  func setUp() {
    guard let center else { return }
    center.delegate = self
    // (Neither brings Opticon forward: the answer goes to the agent, and that's all.)
    let allow = UNNotificationAction(identifier: Self.allowAction, title: "Allow", options: [])
    let deny = UNNotificationAction(identifier: Self.denyAction, title: "Deny", options: [.destructive])
    center.setNotificationCategories([UNNotificationCategory(identifier: Self.permissionCategory, actions: [allow, deny],
                                                             intentIdentifiers: [], options: []),
                                      ResumeNotice.notificationCategory])
  }

  static let permissionCategory = "opticon.permission", allowAction = "opticon.allow", denyAction = "opticon.deny"

  /// A permission request's notification, by the task and the request.
  nonisolated static func identifier(task: AgentTask.ID, request: UUID) -> String { "\(task.string)-ask-\(request.uuidString)" }

  /// The request was answered (in Playback, or here), withdrawn, or its task ended: its notification goes.
  nonisolated static func settled(task: AgentTask.ID, requests: [UUID]) {
    guard !requests.isEmpty, Bundle.main.bundleURL.pathExtension == "app" else { return }
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: requests.map { identifier(task: task, request: $0) })
  }

  @MainActor
  func finished(_ task: AgentTask) {
    // Only when it ends with Playback closed: with Playback open the answer is right there, and there's
    // no need to say so afterwards.
    guard let center, !PlaybackOpenFlag.shared.isOpen else { return }
    let content = UNMutableNotificationContent()
    switch task.state {
    case .done:
      // (It set up a monitor: say so, not "answered".)
      if let last = task.followUps.last, last.answer == nil, let failure = last.failure {
        content.title = "\(task.agent.name) couldn't answer"
        content.body = failure
      } else {
        content.title = task.monitor != nil ? "Created Daemon" : task.report != nil ? "Report ready" : "\(task.agent.name) answered"
        content.body = task.latestAnswer.map(Self.summary) ?? ""
      }
    case .failed(let message):
      content.title = "\(task.agent.name) couldn't answer"
      content.body = message
    default:
      return
    }
    content.subtitle = task.monitor?.title ?? task.prompt
    content.sound = .default
    // (A task that turned into a report: a click opens it.)
    if let url = task.report { content.userInfo = ["url": url.absoluteString] }
    center.add(UNNotificationRequest(identifier: task.id.string, content: content, trigger: nil))
  }

  /// When a notification was last clicked. macOS also "reopens" the app then, as if its icon had been
  /// clicked, which would bring up Settings: the app delegate checks this to leave that alone.
  private static let clickLock = NSLock()
  nonisolated(unsafe) private static var lastClick = Date.distantPast
  static func noteClick() { clickLock.withLock { lastClick = Date() } }
  static var clickedJustNow: Bool { clickLock.withLock { Date().timeIntervalSince(lastClick) < 3 } }

  /// What a monitor wants the user told while Playback is open: held until it closes (a banner over
  /// Playback is in the way), then sent.
  private var held: [UNNotificationRequest] = []

  @MainActor
  private func post(_ request: UNNotificationRequest) {
    if PlaybackOpenFlag.shared.isOpen {
      // (A later one for the same task replaces an earlier one, as it would on screen.)
      held.removeAll { $0.identifier == request.identifier }
      held.append(request)
    } else {
      center?.add(request)
    }
  }

  /// Playback closed: what was held goes out now.
  @MainActor
  func playbackClosed() {
    let waiting = held
    held = []
    for request in waiting { center?.add(request) }
  }

  /// A monitor decided the user should hear about something.
  @MainActor
  func monitor(_ task: AgentTask, title: String?, text: String, url: URL? = nil) {
    guard center != nil else { return }
    let content = UNMutableNotificationContent()
    content.title = title?.isEmpty == false ? title! : (task.monitor?.title ?? task.prompt)
    content.body = text
    content.sound = .default
    // A click opens what it points at, or with nothing given, the monitor's record.
    content.userInfo = url.map { ["url": $0.absoluteString] } ?? ["monitor": task.id.string]
    // (Each one its own: a later one doesn't replace an earlier one still on screen.)
    post(UNNotificationRequest(identifier: "\(task.id.string)-\(UUID().uuidString)", content: content, trigger: nil))
  }

  /// A monitor posted a report: announced now if Playback is closed (it's listed in Playback either way,
  /// so nothing is sent later). A click opens the report.
  @MainActor
  func report(_ report: AgentTask, from monitor: AgentTask) {
    guard let center, !PlaybackOpenFlag.shared.isOpen, let url = report.report else { return }
    let content = UNMutableNotificationContent()
    content.title = report.prompt
    content.body = report.answer.map(Self.summary) ?? (url.isFileURL ? url.lastPathComponent : url.host ?? url.absoluteString)
    if let name = monitor.monitor?.title, name != report.prompt { content.subtitle = name }
    content.sound = .default
    content.userInfo = ["url": url.absoluteString]
    center.add(UNNotificationRequest(identifier: report.id.string, content: content, trigger: nil))
  }

  /// An agent is waiting for the user's OK (Ask me): said at once if Playback is closed (open, it's on the task's card,
  /// or for a daemon, in the column by the search bar). A click opens Playback.
  @MainActor
  func permission(_ task: AgentTask) {
    guard let center, !PlaybackOpenFlag.shared.isOpen, let request = task.permissionRequests.last else { return }
    let content = UNMutableNotificationContent()
    content.title = "\(task.agent.name) asks: \(request.title)"
    content.subtitle = task.monitor?.title ?? task.prompt
    content.body = String(request.detail.prefix(300))
    content.sound = .default
    content.userInfo = ["permission": task.id.string, "request": request.id.uuidString]
    // Allow (once) and Deny on it; a click opens Playback, where it can be allowed for the rest of the task too.
    content.categoryIdentifier = Self.permissionCategory
    center.add(UNNotificationRequest(identifier: Self.identifier(task: task.id, request: request.id), content: content, trigger: nil))
  }

  /// The answer's first text, as plain text.
  static func summary(_ answer: AgentAnswer) -> String {
    for case .text(let s) in answer.blocks {
      let plain = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        .map { String($0.characters) } ?? s
      return String(plain.prefix(300))
    }
    return "See the answer in Playback."
  }

  // Show it even while Opticon is the active app (Playback open).
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    Self.noteClick()
    let info = response.notification.request.content.userInfo
    let action = response.actionIdentifier
    // (The notification's details, as text: they cross to the main thread.)
    let details = info.reduce(into: [String: String]()) { d, kv in if let k = kv.key as? String, let v = kv.value as? String { d[k] = v } }
    DispatchQueue.main.async {
      MainActor.assumeIsolated { Self.respond(action: action, info: details) }
      completionHandler()
    }
  }

  /// What a click on one of Opticon's notifications does (`action`: the button, or the notification itself).
  @MainActor
  static func respond(action: String, info: [String: String]) {
    let runner = AgentRunner.shared
    if info["resumeSoon"] != nil {
      // "Recording resumes in 30 seconds": its button pauses longer; clicking it otherwise does nothing more.
      if action == ResumeNotice.longerAction { ResumeNotice.extend?(ResumeNotice.longerMinutes) }
    } else if action == allowAction || action == denyAction {
      // Allow or Deny on a permission request: answered as in Playback (once), if it's still waiting.
      if let request = info["request"].flatMap(UUID.init(uuidString:)),
         let task = runner.tasks.first(where: { $0.id.string == info["permission"] }) {
        task.answer(request, action == allowAction ? .once : .deny)
      }
    } else if action == UNNotificationDismissActionIdentifier {
      // (Closed: nothing.)
    } else if let url = info["url"].flatMap(URL.init(string:)) {
      // Where the notification points: a report's page (in the report viewer), a web page, a moment in Playback
      // (opticon://).
      if ReportShown.views(url), let open = runner.openReport { open(url) } else { NSWorkspace.shared.open(url) }
    } else if let task = runner.tasks.first(where: { $0.id.string == info["monitor"] && $0.monitor != nil }), let open = runner.openMonitor {
      open(task)  // the monitor's record
    } else {
      runner.openPlayback?()
    }
  }
}

// MARK: - Codex models

/// Codex's models, for when the one it picks isn't available with the user's account.
enum CodexModels {
  static let maxTries = 4
  private static let savedKey = "codexModel"

  /// The model that last worked after Codex's own choice didn't (used from then on).
  static var saved: String? {
    get { UserDefaults.standard.string(forKey: savedKey) }
    set { UserDefaults.standard.set(newValue, forKey: savedKey) }
  }

  /// The model named in a "model not available" error ("" if it doesn't say which); nil for other errors.
  static func unavailableModel(in message: String) -> String? {
    let m = message.lowercased()
    let markers = ["model is not supported", "model_not_found", "not supported when using codex",
                   "does not have access to model", "model does not exist", "unsupported model"]
    guard markers.contains(where: m.contains) else { return nil }
    for pattern in [#"['"`]([A-Za-z0-9._:-]+)['"`] model"#, #"model ['"`]([A-Za-z0-9._:-]+)['"`]"#] {
      if let re = try? NSRegularExpression(pattern: pattern),
        let match = re.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
        let r = Range(match.range(at: 1), in: message)
      {
        return String(message[r])
      }
    }
    return ""
  }

  /// The models Codex lists (its catalog, most preferred first; hidden ones left out).
  static func listed(executable: URL, path: String) -> [String] {
    let p = Process()
    p.executableURL = executable
    p.arguments = ["debug", "models"]
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = path
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return [] }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return parse(data)
  }

  static func parse(_ data: Data) -> [String] {
    guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
    let models = (json as? [String: Any])?["models"] as? [[String: Any]] ?? json as? [[String: Any]] ?? []
    return models
      .filter { ($0["visibility"] as? String) != "hide" }
      .sorted { (($0["priority"] as? NSNumber)?.intValue ?? .max) < (($1["priority"] as? NSNumber)?.intValue ?? .max) }
      .compactMap { $0["slug"] as? String }
  }
}

// MARK: - Monitor scripts

/// Every run of a monitor's check and what came of it, one JSON object a line in `checks.log` in its
/// folder: shown in the monitor's record. The oldest lines go once the file gets large.
enum MonitorLog {
  struct Entry: Codable, Equatable, Identifiable {
    var time: TimeInterval
    /// The script's exit status (-2: it was stopped at the time limit).
    var status: Int32
    /// What it reported (what its agent was woken with); nil: it ran quietly.
    var report: String?
    /// Notifications the check sent by itself, and reports it posted (their titles).
    var notified: [String]? = nil
    var reports: [String]? = nil
    var id: TimeInterval { time }
  }

  static let fileName = "checks.log"
  static let maxBytes = 400_000

  static func append(_ entry: Entry, folder: URL) {
    guard var line = try? JSONEncoder().encode(entry) else { return }
    line.append(0x0A)
    let file = folder.appendingPathComponent(fileName)
    if let handle = try? FileHandle(forWritingTo: file) {
      defer { try? handle.close() }
      let size = (try? handle.seekToEnd()) ?? 0
      try? handle.write(contentsOf: line)
      if size > UInt64(maxBytes) { trim(file) }
    } else {
      try? line.write(to: file)
    }
  }

  /// Drops the older half (whole lines).
  private static func trim(_ file: URL) {
    guard let data = try? Data(contentsOf: file) else { return }
    let half = data.count / 2
    guard let cut = data[half...].firstIndex(of: 0x0A) else { return }
    try? data[(cut + 1)...].write(to: file, options: .atomic)
  }

  static func read(folder: URL) -> [Entry] {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)) else { return [] }
    let decoder = JSONDecoder()
    return data.split(separator: 0x0A).compactMap { try? decoder.decode(Entry.self, from: $0) }
  }
}

/// Runs a monitor's check script: in its own folder, for at most `timeout` seconds, in a sandbox with no
/// network and nothing writable but that folder (the script was written by an agent and runs unattended,
/// every minute). Settings › Agents can let it use the network, or run it with no sandbox at all.
enum MonitorScript {
  struct Result {
    var output: String
    var errors: String
    var status: Int32
    var timedOut = false

    /// The monitor's folder (file names in `NOTIFY:` and `REPORT:` lines are looked up there).
    var folder: URL? = nil

    /// Lines the script printed as `NOTIFY: message`, `NOTIFY: Title | message` or `NOTIFY: Title | message |
    /// URL` (or `NOTIFY: {"title": …, "text": …, "url": …}`): notifications to send the user as they are,
    /// without waking the agent. A click opens the URL, or the monitor's record.
    var notifications: [Message] { messages(Self.notifyPrefix, needsURL: false) }

    /// Lines printed as `REPORT: Title | URL` or `REPORT: Title | text | URL` (or JSON, as above): reports,
    /// each something to open (an HTML file the script wrote, a web page, an opticon:// moment).
    var reports: [Message] { messages(Self.reportPrefix, needsURL: true) }

    private func messages(_ prefix: String, needsURL: Bool) -> [Message] {
      output.split(separator: "\n").compactMap { line in
        let line = line.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix(prefix) else { return nil }
        return Message(parsing: String(line.dropFirst(prefix.count)), folder: folder, needsURL: needsURL)
      }
    }
    static let notifyPrefix = "NOTIFY:", reportPrefix = "REPORT:"
    private static func isMessage(_ line: Substring) -> Bool {
      let line = line.trimmingCharacters(in: .whitespaces)
      return line.hasPrefix(notifyPrefix) || line.hasPrefix(reportPrefix)
    }

    /// What to pass to the agent: what the script printed apart from its `NOTIFY:` lines, or what went
    /// wrong if it failed. nil: nothing for the agent (it ran quietly, or only notified).
    var report: String? {
      let out = output.split(separator: "\n", omittingEmptySubsequences: false)
        .filter { !Self.isMessage($0) }
        .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      if timedOut { return "The check script didn't finish within its time limit and was stopped." + (out.isEmpty ? "" : "\n\n" + out) }
      if status != 0 {
        let err = errors.trimmingCharacters(in: .whitespacesAndNewlines)
        return "The check script failed (exit status \(status))." + (out.isEmpty ? "" : "\n\n" + out) + (err.isEmpty ? "" : "\n\nstderr:\n" + err)
      }
      return out.isEmpty ? nil : out
    }
  }

  /// A notification or a report from a check script (or from the agent's answer): what it says and what
  /// a click opens.
  struct Message: Equatable {
    var title: String?
    var text: String
    var url: URL?

    init(title: String?, text: String, url: URL?) {
      self.title = title
      self.text = text
      self.url = url
    }

    /// From what follows `NOTIFY:` or `REPORT:`: parts separated by " | " (the last one a URL, if it is
    /// one; a title first when there's more than the message), or a JSON object. nil if there's nothing
    /// to say, or (`needsURL`) nothing to open.
    init?(parsing raw: String, folder: URL?, needsURL: Bool) {
      let rest = raw.trimmingCharacters(in: .whitespaces)
      guard !rest.isEmpty else { return nil }
      if rest.hasPrefix("{"), let o = try? JSONSerialization.jsonObject(with: Data(rest.utf8)) as? [String: Any] {
        title = (o["title"] as? String)?.trimmingCharacters(in: .whitespaces)
        text = ((o["text"] as? String) ?? (o["body"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        url = (o["url"] as? String).flatMap { MonitorScript.url($0, folder: folder) }
      } else {
        var parts = rest.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        url = parts.last.flatMap { parts.count > 1 || needsURL ? MonitorScript.url($0, folder: folder) : nil }
        if url != nil { parts.removeLast() }
        if needsURL {
          // A report is named first; anything after is what it says.
          title = parts.first
          text = parts.dropFirst().joined(separator: " | ")
        } else {
          title = parts.count > 1 ? parts.first : nil
          text = (parts.count > 1 ? Array(parts.dropFirst()) : parts).joined(separator: " | ")
        }
      }
      if title?.isEmpty == true { title = nil }
      if needsURL ? url == nil : text.isEmpty { return nil }
    }
  }

  /// A URL a monitor may point the user at: a web page, a file, a moment in Playback (opticon://); or the
  /// name of a file in the monitor's own folder (a report it wrote). Anything else is refused.
  static func url(_ string: String, folder: URL?) -> URL? {
    let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
    if let u = URL(string: s), let scheme = u.scheme?.lowercased() {
      return ["http", "https", "file", "opticon"].contains(scheme) ? u : nil
    }
    if s.hasPrefix("/") { return FileManager.default.fileExists(atPath: s) ? URL(fileURLWithPath: s) : nil }
    guard let folder, !s.isEmpty, !s.contains(".."), !s.contains("://") else { return nil }
    let file = folder.appendingPathComponent(s)
    return FileManager.default.fileExists(atPath: file.path) ? file : nil
  }

  /// The sandbox a check runs in.
  static func profile(folder: URL, storage: URL) -> String {
    func quoted(_ path: String) -> String { "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    // (The sandbox goes by real paths: /private/var/…, not /var/….)
    func real(_ path: String) -> String {
      guard let r = realpath(path, nil) else { return path }
      defer { free(r) }
      return String(cString: r)
    }
    let db = real(storage.path) + "/opticon.sqlite", recent = real(storage.path) + "/opticon-recent.sqlite"
    return """
      (version 1)
      (allow default)
      (deny network*)
      (deny file-write*)
      (allow file-write* (subpath \(quoted(folder.path))) (subpath \(quoted(real(folder.path)))))
      (allow file-write* (literal "/dev/null") (literal "/dev/stdout") (literal "/dev/stderr") (literal "/dev/tty") (literal "/dev/dtracehelper"))

      (allow file-write* (literal \(quoted(db + "-shm"))) (literal \(quoted(recent + "-shm"))))
      """
  }

  /// `extra`: more for its environment (what a report's page passed an action, and where its answer goes).
  static func run(script: URL, folder: URL, storage: URL, path: String, timeout: TimeInterval = 60,
                  sandbox: Settings.AgentSandbox = .full, extra: [String: String] = [:],
                  cancelled: () -> Bool = { false }) -> Result {
    let p = Process()
    // (A .js script runs on Opticon's own JavaScript, `Opticon --js`: nothing to install.)
    let interpreter = script.pathExtension == "py" ? ["/usr/bin/env", "python3"]
      : script.pathExtension == "js" ? [AgentSkill.appProgram, "--js"] : ["/bin/bash"]
    if sandbox == .none {
      p.executableURL = URL(fileURLWithPath: interpreter[0])
      p.arguments = Array(interpreter.dropFirst()) + [script.path]
    } else {
      p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
      p.arguments = ["-p", profile(folder: folder, storage: storage)] + interpreter + [script.path]
    }
    p.currentDirectoryURL = folder
    // (`opticon-pdf` is on its PATH, and by name in $OPTICON_PDF.)
    var env = ["PATH": PDFRequests.bin(storage: storage).path + ":" + path, "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8", "TMPDIR": folder.path,
               "OPTICON_STORAGE": storage.path, "OPTICON_DB": storage.appendingPathComponent("opticon.sqlite").path,
               "OPTICON_PDF": PDFRequests.command(storage: storage).path,
               // (Opticon's query tool: `"$OPTICON" --sql "…"` reads the index as the app does.)
               "OPTICON": AgentSkill.queryTool]
    if let tz = ProcessInfo.processInfo.environment["TZ"] { env["TZ"] = tz }
    env.merge(extra) { _, new in new }
    p.environment = env
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    p.standardInput = FileHandle.nullDevice
    // (Read as it comes, so a chatty script can't fill the pipe and hang.)
    let lock = NSLock()
    var outData = Data(), errData = Data()
    var open = 2  // pipes not yet at their end
    out.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      if d.isEmpty { h.readabilityHandler = nil }
      lock.withLock { if d.isEmpty { open -= 1 } else if outData.count < 16_000 { outData.append(d) } }
    }
    err.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      if d.isEmpty { h.readabilityHandler = nil }
      lock.withLock { if d.isEmpty { open -= 1 } else if errData.count < 16_000 { errData.append(d) } }
    }
    do { try p.run() } catch {
      return Result(output: "", errors: "Couldn't run the script: \(error.localizedDescription)", status: -1)
    }
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning, Date() < deadline, !cancelled() { Thread.sleep(forTimeInterval: 0.05) }
    let timedOut = p.isRunning
    if timedOut {
      p.terminate()
      Thread.sleep(forTimeInterval: 0.3)
      if p.isRunning { kill(p.processIdentifier, SIGKILL) }
    }
    p.waitUntilExit()
    // The last of its output arrives in a moment. Something the script left running that still holds
    // the pipes isn't waited for (reading them here would block until it exits, and the monitor with it).
    let drained = Date().addingTimeInterval(2)
    while lock.withLock({ open > 0 }), Date() < drained { Thread.sleep(forTimeInterval: 0.01) }
    out.fileHandleForReading.readabilityHandler = nil
    err.fileHandleForReading.readabilityHandler = nil
    func text(_ d: Data) -> String { String(String(decoding: d, as: UTF8.self).prefix(4000)) }
    return lock.withLock { Result(output: text(outData), errors: text(errData), status: p.terminationStatus, timedOut: timedOut, folder: folder) }
  }
}

/// What names an agent task, its row in `agent_tasks` and its folder under Agents: the day it was asked
/// and a few random hex digits, e.g. `2026-11-12-3fa9c1` (short enough to read and type; tasks from
/// before this have a UUID, which still works).
struct AgentTaskID: Hashable, Sendable, CustomStringConvertible {
  let string: String
  var description: String { string }

  init(string: String) { self.string = string }

  /// A new one, for a task asked at `date`.
  init(at date: Date = Date()) {
    let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
    string = String(format: "%04d-%02d-%02d-%06x", day.year ?? 0, day.month ?? 0, day.day ?? 0, UInt32.random(in: 0...0xFFFFFF))
  }

  /// Whether `name` is a task's (and so a folder under Agents is a task's own): this form, or a UUID.
  static func isOne(_ name: String) -> Bool {
    if UUID(uuidString: name) != nil { return true }
    let parts = name.split(separator: "-", omittingEmptySubsequences: false)
    return parts.count == 4 && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2
      && parts[..<3].allSatisfy { $0.allSatisfy(\.isNumber) }
      && (4...16).contains(parts[3].count) && parts[3].allSatisfy { $0.isHexDigit && !$0.isUppercase }
  }
}
