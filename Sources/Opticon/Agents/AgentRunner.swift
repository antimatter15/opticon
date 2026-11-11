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
  private var detecting = false

  var availableAgents: [AgentSkill.Agent] { AgentSkill.Agent.allCases.filter { available[$0] != nil } }

  /// The agent Enter runs: the one picked, or the other if the picked one isn't installed.
  var activeAgent: AgentSkill.Agent? {
    available[selectedAgent] != nil ? selectedAgent : availableAgents.first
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
      for agent in AgentSkill.Agent.allCases {
        let url = agent == .codex
          ? Self.bundled(agent) ?? Self.locate(agent.executableName, path: path)
          : Self.locate(agent.executableName, path: path) ?? Self.bundled(agent)
        if let url { found[agent] = url }
      }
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
    var extra = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin",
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

  /// Uses `db` for saving and loads the tasks saved there (once).
  func attach(_ db: TextDatabase?) {
    guard database == nil, let db else { return }
    database = db
    let known = Set(tasks.map(\.id))
    let saved = db.agentTasks().compactMap(AgentTask.init(restoring:)).filter { !known.contains($0.id) }
    saved.forEach(wire)
    tasks.insert(contentsOf: saved, at: 0)
    tasks.forEach(save)  // tasks from before (e.g. marked stopped by a quit) and any asked before attaching
  }

  /// Tests: forget the tasks shown and save to `db` instead (never the real database).
  func attachForTesting(_ db: TextDatabase?) {
    tasks.forEach { $0.onChange = nil; $0.terminate() }
    tasks.removeAll()
    database = nil
    attach(db)
  }

  private func save(_ task: AgentTask) { database?.saveAgentTask(task.record) }

  private func wire(_ task: AgentTask) {
    task.onChange = { [weak self, weak task] in if let task { self?.save(task) } }
  }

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
              history: (position: Double, description: String)? = nil, title: String? = nil, purpose: String? = nil,
              transcript: TimeInterval? = nil, resultFile: String? = nil, onResult: ((Data?) -> Void)? = nil) -> AgentTask? {
    let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !prompt.isEmpty, let agent = agent ?? activeAgent, let exe = available[agent] else { return nil }
    let task = AgentTask(prompt: prompt, agent: agent, executable: exe, storage: storage, viewing: viewing,
                         path: shellPath ?? Self.loginShellPath(), history: history, title: title, purpose: purpose,
                         transcript: transcript)
    task.resultFile = resultFile
    task.onResult = onResult
    task.onFinish = { [weak self, weak task] in
      if let task { self?.notifications.finished(task) }
      self?.startNext()
    }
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
    for t in tasks where t.touches(from: lo, to: hi) { remove(t) }
    guard let db else { return }
    for r in db.agentTasks() where AgentTask(restoring: r)?.touches(from: lo, to: hi) ?? false {
      db.deleteAgentTask(id: r.id)
    }
  }

  /// The same, for several stretches at once.
  func purge(stretches: [ClosedRange<TimeInterval>], db: TextDatabase?) {
    func touched(_ t: AgentTask) -> Bool { stretches.contains { t.touches(from: $0.lowerBound, to: $0.upperBound) } }
    for t in tasks where touched(t) { remove(t) }
    guard let db else { return }
    for r in db.agentTasks() where AgentTask(restoring: r).map(touched) ?? false {
      db.deleteAgentTask(id: r.id)
    }
  }

  /// Stops a running or waiting task, or dismisses a finished one.
  func remove(_ task: AgentTask) {
    task.onChange = nil  // stopping it shouldn't save it again
    task.terminate()
    tasks.removeAll { $0 === task }
    database?.deleteAgentTask(id: task.id.uuidString)
    startNext()
  }

  /// Questions running or waiting their turn (the menu bar shows them).
  @Published private(set) var activeTasks: [AgentTask] = []

  private func startNext() {
    defer { activeTasks = tasks.filter { $0.state == .running || $0.state == .queued } }
    guard !quitting, !tasks.contains(where: { $0.state == .running }),
      let next = tasks.first(where: { $0.state == .queued })
    else { return }
    // Earlier answers fold away so the new one has room.
    withAnimation(AgentTaskCard.spring) {
      for t in tasks where t !== next && t.state.isFinished { t.collapsed = true }
    }
    next.start()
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
  }

  let id: UUID
  /// What the user asked (or the task's title): shown and saved.
  @Published private(set) var prompt: String
  /// A Refine Transcript task: when its transcript starts. Clicking the task opens that transcript.
  let transcript: TimeInterval?
  /// What's sent to the agent: the prompt, or for a task Opticon asked for, its full instructions.
  private let request: String
  /// Instead of "the user typed this question into Playback's search bar": what this task is.
  private let purpose: String?
  /// A file the agent writes in its scratch folder, read when it ends and handed to `onResult`.
  var resultFile: String?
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

  private let executable: URL
  private let storage: URL
  private let viewing: Date?
  private let path: String
  private var process: Process?
  private var buffer = Data()
  private var stderrTail = Data()
  /// The last message the agent wrote (its answer, once it's done).
  private var lastMessage = ""
  /// The final message as the agent wrote it (what `answer` was parsed from), kept for saving.
  private var rawAnswer: String?
  private var workDir: URL?

  init(prompt: String, agent: AgentSkill.Agent, executable: URL, storage: URL, viewing: Date?, path: String,
       history: (position: Double, description: String)? = nil, title: String? = nil, purpose: String? = nil,
       transcript: TimeInterval? = nil) {
    id = UUID()
    self.prompt = title ?? prompt
    self.transcript = transcript
    request = prompt
    self.purpose = purpose
    self.agent = agent
    asked = Date()
    prologue = history?.position
    historyContext = history?.description
    self.executable = executable
    self.storage = storage
    self.viewing = viewing
    self.path = path
  }

  /// A finished task with a given answer (for screenshots and tests).
  init(preview prompt: String, agent: AgentSkill.Agent, answer: AgentAnswer?, steps: [String], running: Bool = false,
       asked: Date = Date()) {
    id = UUID()
    self.prompt = prompt
    request = prompt
    purpose = nil
    transcript = nil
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
    let stepList = steps.map { ["kind": $0.kind.rawValue, "text": $0.text] }
    let stepJSON = (try? JSONSerialization.data(withJSONObject: stepList)).flatMap { String(data: $0, encoding: .utf8) }
    return .init(id: id.uuidString, prompt: prompt, agent: agent.rawValue, asked: asked.timeIntervalSince1970,
                 started: started?.timeIntervalSince1970, finished: finished?.timeIntervalSince1970,
                 state: stateName, answer: saved, steps: stepJSON, collapsed: collapsed, prologue: prologue, transcript: transcript)
  }

  /// A task saved before; one that was still running or waiting when Opticon quit comes back stopped.
  init?(restoring r: TextDatabase.AgentTaskRecord) {
    guard let uuid = UUID(uuidString: r.id), let agent = AgentSkill.Agent(rawValue: r.agent) else { return nil }
    id = uuid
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
    let list = r.steps.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: String]] } ?? []
    steps = list.compactMap { d in
      guard let text = d["text"] else { return nil }
      return Step(kind: Step.Kind(rawValue: d["kind"] ?? "") ?? .info, text: text)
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
    if range.contains(asked.timeIntervalSince1970) { return true }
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
    state = .running
    // Agents work in the storage folder's Agents/ (the only place Codex's sandbox lets them write);
    // each task gets its own scratch folder there, removed when it ends.
    let agentsDir = AgentPrompt.agentsFolder(storage: storage)
    let dir = agentsDir.appendingPathComponent(id.uuidString, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    workDir = dir
    launch(model: agent == .codex ? CodexModels.saved : nil)
  }

  /// Bumped for each launch: output and exits from a process that was replaced are ignored.
  private var generation = 0
  /// Codex: the model asked for (nil: Codex's own choice), and ones that turned out to be unavailable.
  private var model: String?
  private var unavailableModels: Set<String> = []

  /// Starts the agent's process (again, with another model, if the first wasn't available).
  private func launch(model: String?) {
    guard let dir = workDir else { return }
    let agentsDir = dir.deletingLastPathComponent()
    generation += 1
    let gen = generation
    self.model = model
    buffer = Data()
    stderrTail = Data()
    lastMessage = ""
    let instructions = AgentPrompt.instructions(storage: storage, workDir: dir, viewing: viewing, history: historyContext, purpose: purpose)
    let p = Process()
    p.executableURL = executable
    p.currentDirectoryURL = agentsDir
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = path
    env.removeValue(forKey: "CLAUDECODE")  // not a nested session
    p.environment = env
    let stdin: String
    switch agent {
    case .claudeCode:
      p.arguments = [
        "-p", "--output-format", "stream-json", "--verbose",
        // The user's hooks are for their terminal sessions (some talk to the terminal app, which makes
        // macOS ask whether Opticon may control it); none of them apply here.
        "--settings", #"{"disableAllHooks": true}"#,
        "--append-system-prompt", instructions,
        "--add-dir", storage.path,  // the recordings and database, for the file tools
        // Read-only work: the database, frames, and scratch files in its own folder.
        "--allowedTools",
        "Bash(sqlite3:*),Bash(ffmpeg:*),Bash(ffprobe:*),Bash(python3:*),Bash(ls:*),Bash(date:*),Bash(awk:*),Read,Glob,Grep",
      ]
      stdin = request
    case .codex:
      // `notify = []`: no turn-ended hook (it's for the user's interactive sessions).
      p.arguments = ["exec", "--json", "--skip-git-repo-check", "-s", "workspace-write", "-C", agentsDir.path,
                     "-c", "notify=[]"] + (model.map { ["-m", $0] } ?? []) + ["-"]
      stdin = instructions + (purpose == nil ? "\n\n# The user's question\n\n" : "\n\n# The task\n\n") + request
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
          self.stderrTail.append(data)
          if self.stderrTail.count > 8000 { self.stderrTail = self.stderrTail.suffix(4000) }
        }
      }
    }
    p.terminationHandler = { [weak self] proc in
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
      // Off the main thread: a long prompt (a whole transcript) is more than a pipe holds, and writing
      // it waits for the agent to read. An agent that quit at once just makes the write fail.
      let input = inPipe.fileHandleForWriting, bytes = Data(stdin.utf8)
      DispatchQueue.global(qos: .userInitiated).async {
        try? input.write(contentsOf: bytes)
        try? input.close()
      }
      if gen == 1 {
        add(.info, "Started \(agent.name)")
        onChange?()
      }
    } catch {
      finish(.failed("Couldn't start \(agent.name): \(error.localizedDescription)"))
    }
  }

  /// Stops it (interrupt); a waiting task just won't start.
  /// `quitting`: Opticon is about to exit, so there's no later moment to insist in: terminate it now.
  func terminate(quitting: Bool = false) {
    if state == .running || state == .queued { finish(.cancelled) }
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
    if agent == .claudeCode, case .failed(let m) = s, Self.needsSignIn(m) {
      state = .failed(m + "\n\nTo sign in to Claude Code, open Terminal and run `claude` once (or `claude auth login`).")
    }
    finished = Date()
    if let onResult {
      let file = resultFile.flatMap { name in workDir.map { $0.appendingPathComponent(name) } }
      onResult(s == .done ? file.flatMap { try? Data(contentsOf: $0) } : nil)
      self.onResult = nil
    }
    if let workDir { try? FileManager.default.removeItem(at: workDir) }
    onChange?()
    onFinish?()
  }

  nonisolated static func needsSignIn(_ message: String) -> Bool {
    let m = message.lowercased()
    return m.contains("/login") || m.contains("not logged in") || m.contains("invalid api key")
      || m.contains("please log in") || m.contains("oauth token")
  }

  private func add(_ kind: Step.Kind, _ text: String) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    steps.append(Step(kind: kind, text: t))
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
    case .claudeCode: handleClaude(e)
    case .codex: handleCodex(e)
    }
  }

  private func handleClaude(_ e: [String: Any]) {
    switch e["type"] as? String {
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

  private func complete(with text: String) {
    // Codex answered with a model Opticon picked: use it from now on.
    if agent == .codex, let model, !unavailableModels.isEmpty { CodexModels.saved = model }
    rawAnswer = text
    answer = AgentAnswer.parse(text)
    finish(.done)
  }

  private func ended(status: Int32) {
    guard state == .running else { return }
    if status == 0, !lastMessage.isEmpty {
      complete(with: lastMessage)
    } else {
      let err = String(data: stderrTail, encoding: .utf8)?
        .split(separator: "\n").suffix(4).joined(separator: "\n") ?? ""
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

  // MARK: Describing steps

  nonisolated static func describeTool(_ name: String, _ input: [String: Any]) -> String {
    switch name {
    case "Bash":
      let cmd = (input["command"] as? String) ?? ""
      if let d = input["description"] as? String, !d.isEmpty { return d + "\n$ " + cmd }
      return "$ " + cmd
    case "Read":
      return "Read " + ((input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "a file")
    case "Grep", "Glob":
      return "\(name) \(input["pattern"] as? String ?? "")"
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

  static func instructions(storage: URL, workDir: URL, viewing: Date?, history: String? = nil, purpose: String? = nil) -> String {
    let now = Date()
    let local = DateFormatter()
    local.dateFormat = "EEEE, yyyy-MM-dd HH:mm:ss"
    let tz = TimeZone.current
    var context = """
      The current local time is \(local.string(from: now)) (\(tz.identifier), UTC\(tz.secondsFromGMT() >= 0 ? "+" : "")\(tz.secondsFromGMT() / 3600)); \
      Unix time \(Int(now.timeIntervalSince1970)).
      """
    if let history {
      context += "\nIn Playback the user is looking at Opticon's illustrated history of everything before their first recording "
        + "(not a recording of their screen): \(history). \"This\", \"here\" or \"now\" in the question may mean that moment; "
        + "questions about it may need general knowledge rather than their Opticon data."
    } else if let viewing {
      context += "\nIn Playback the user is looking at the frame captured at \(local.string(from: viewing)) "
        + "(Unix \(String(format: "%.3f", viewing.timeIntervalSince1970))). \"This\", \"here\" or \"now\" in the question may mean that moment."
    }
    return """
      # Answering from Opticon Playback

      \(purpose ?? """
        The user typed this question into the search bar of Opticon's Playback (their screen history). Answer it using
        their Opticon data, as described in the skill below.
        """) Your answer is shown in a small panel next to the search bar,
      not in a terminal, so it must follow the JSON format at the end.

      \(context)

      Your working directory is `\(workDir.deletingLastPathComponent().path)`, inside the Opticon storage folder
      (`\(storage.path)`, the recordings and database). Treat the rest of the storage folder as read-only: never create,
      change or delete anything outside your working directory. Put extracted frames and other temporary files in
      this task's scratch folder `\(workDir.path)` (deleted afterwards).
      Be quick: a few targeted queries usually suffice. Look at frame images when the question is visual.

      ## Output format

      Your final message must be ONLY a JSON object, with no text or code fence around it:

      {"blocks": [ ... ]}

      Each block is one of:
      - {"type": "text", "text": "Markdown (bold, italics, `code`, links, - lists). Short and direct."}
      - {"type": "moment", "time": 1762366512.42, "caption": "What this frame shows"}
          A moment in the recording, shown as a clickable thumbnail that jumps there in Playback.
          `time` is Unix seconds: use a real `frames.time` (or a span/caption time) from the database.
      - {"type": "crop", "time": 1762366512.42, "x": 0.12, "y": 0.30, "w": 0.40, "h": 0.15, "caption": "…"}
          A region of that moment's frame (normalized 0–1, top-left origin, like `line_spans` and `bookmarks`), shown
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
  }

  var blocks: [Block]

  /// The answer as text, for the clipboard: text blocks as written (Markdown), moments as their local
  /// time and caption, charts as a titled list.
  var plainText: String {
    let time = DateFormatter()
    time.dateFormat = "MMM d, h:mm:ss a"
    func list(_ title: String?, _ unit: String?, _ data: [Datum]) -> String {
      let head = title.map { "\($0)\(unit.map { " (\($0))" } ?? ""):" }
      return ([head].compactMap { $0 } + data.map { "- \($0.label): \(formatChartValue($0.value, unit: unit))" })
        .joined(separator: "\n")
    }
    return blocks.map { b -> String in
      switch b {
      case .text(let s): return s
      case .moment(let t, let region, let caption):
        let when = time.string(from: Date(timeIntervalSince1970: t)) + (region == nil ? "" : " (region)")
        return "- " + when + (caption.map { ": " + $0 } ?? "")
      case .bars(let title, let unit, let data), .pie(let title, let unit, let data):
        return list(title, unit, data)
      }
    }
    .joined(separator: "\n\n")
  }

  /// Parses the agent's final message. Tolerates a code fence or text around the JSON; falls back to
  /// showing the message as text.
  static func parse(_ raw: String) -> AgentAnswer {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
      let obj = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any]
    {
      let list = (obj["blocks"] as? [[String: Any]]) ?? (obj["text"] as? String).map { [["type": "text", "text": $0]] } ?? []
      let blocks = list.compactMap(block)
      if !blocks.isEmpty { return AgentAnswer(blocks: blocks) }
    }
    return AgentAnswer(blocks: text.isEmpty ? [.text("_No answer._")] : [.text(text)])
  }

  private static func block(_ b: [String: Any]) -> Block? {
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
    case "bar_chart", "bars", "bar":
      return .bars(title: b["title"] as? String, unit: b["unit"] as? String, data: data(b["bars"] ?? b["data"]))
    case "pie_chart", "pie":
      return .pie(title: b["title"] as? String, unit: b["unit"] as? String, data: data(b["slices"] ?? b["data"]))
    default:
      return nil
    }
  }

  private static func num(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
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
    }
  }

  /// Short label for the search bar's button.
  var shortName: String {
    switch self {
    case .claudeCode: return "Claude"
    case .codex: return "Codex"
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
    center.delegate = self
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  @MainActor
  func finished(_ task: AgentTask) {
    guard let center else { return }
    let content = UNMutableNotificationContent()
    switch task.state {
    case .done:
      content.title = "\(task.agent.name) answered"
      content.body = task.answer.map(Self.summary) ?? ""
    case .failed(let message):
      content.title = "\(task.agent.name) couldn't answer"
      content.body = message
    default:
      return
    }
    content.subtitle = task.prompt
    content.sound = .default
    center.add(UNNotificationRequest(identifier: task.id.uuidString, content: content, trigger: nil))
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
    DispatchQueue.main.async {
      MainActor.assumeIsolated { AgentRunner.shared.openPlayback?() }
      completionHandler()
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
