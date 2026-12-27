import Foundation
import WebKit

/// What a report's page can do in the report viewer, through `window.opticon` (put there before the page's own
/// scripts): ask the agent that made it something (`ask`), run JavaScript on Opticon's runtime in its task's folder
/// (`run`, `runFile`: as a daemon's check runs, in the same sandbox), and keep state there (`state`, the same
/// `state.json` its scripts use). So a page can have a "Mark done" button that records it and writes the page again.
/// Only in the viewer: in a browser, and when its PDF is printed, there's no `window.opticon`.
enum ReportBridge {
  /// The page's side. Everything returns a promise; what's passed and returned goes over as JSON.
  static let script = #"""
    (() => {
      if (window.opticon) return
      const fail = e => { throw new Error(typeof e === 'string' ? e : (e && e.message) || 'opticon: failed') }
      const call = (op, a = {}) => webkit.messageHandlers.opticon.postMessage({ op, ...a })
        .then(r => r == null ? undefined : JSON.parse(r), fail)
      const json = v => JSON.stringify(v === undefined ? null : v)
      window.opticon = Object.freeze({
        viewer: true,
        // (Not as the page loads: only once the user has clicked or typed in it, so a page can't ask by itself,
        // again each time what it asked for changes it.)
        ask: prompt => navigator.userActivation && !navigator.userActivation.hasBeenActive
          ? Promise.reject(new Error('opticon.ask: only after the user has clicked or typed in the page'))
          : call('ask', { prompt: String(prompt) }),
        run: (code, input) => call('run', { code: String(code), input: json(input) }),
        runFile: (file, input) => call('run', { file: String(file), input: json(input) }),
        state: Object.freeze({
          get: (key, fallback) => call('get', { key: String(key) }).then(v => v === undefined ? fallback : v),
          set: (key, value) => call('set', { key: String(key), value: json(value) }).then(() => value),
          delete: key => call('delete', { key: String(key) }),
          all: () => call('all'),
        }),
      })
      // For the page's styles: what only works here (a button that calls opticon) can be shown only here.
      if (document.documentElement) document.documentElement.classList.add('opticon-viewer')
    })()
    """#

  struct Failure: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
  }

  /// One at a time, in the order asked: two clicks one after the other each see what the one before did.
  static let queue = DispatchQueue(label: "opticon.report-actions", qos: .userInitiated)

  /// The most a page may pass a script.
  static let maxInput = 200_000

  /// Runs JavaScript for a page: `code` (the body of an async function), or the script `file` in `folder` (the
  /// page's task's). `input`: JSON, the script's `opticon.input`. The JSON of what it returned (null for nothing), or
  /// why it failed (what it printed as errors). `inProcess`: in this process and without the sandbox (tests).
  static func run(code: String?, file: String?, input: String, folder: URL, storage: URL, path: String,
                  sandbox: Settings.AgentSandbox, timeout: TimeInterval = 60, inProcess: Bool = false) -> Result<String, Failure> {
    guard input.utf8.count <= maxInput else { return .failure(Failure("opticon.run: the input is too large")) }
    let fm = FileManager.default
    let id = "\(getpid())-\(UInt32.random(in: 0...0xFFFFFF))"
    let result = folder.appendingPathComponent(".opticon-action-\(id).result")
    var script: URL, temporary: URL?
    if let file {
      // A script of the task's own, by its name in the folder.
      guard !file.isEmpty, !file.hasPrefix("/"), !file.components(separatedBy: "/").contains(".."), file.hasSuffix(".js") else {
        return .failure(Failure("opticon.runFile: \(file) isn't a .js script in the report's folder"))
      }
      script = folder.appendingPathComponent(file)
      guard fm.fileExists(atPath: script.path) else { return .failure(Failure("opticon.runFile: there's no \(file) in the report's folder")) }
    } else {
      script = folder.appendingPathComponent(".opticon-action-\(id).js")
      do { try (code ?? "").write(to: script, atomically: false, encoding: .utf8) } catch {
        return .failure(Failure("opticon.run: can't write in the report's folder"))
      }
      temporary = script
    }
    defer {
      if let temporary { try? fm.removeItem(at: temporary) }
      try? fm.removeItem(at: result)
    }
    let extra = ["OPTICON_INPUT": input, "OPTICON_RESULT": result.path]
    var status: Int32 = 0, errors = "", timedOut = false
    if inProcess {
      var env = ["HOME": NSHomeDirectory(), "OPTICON_STORAGE": storage.path]
      env.merge(extra) { _, new in new }
      let text = (try? String(contentsOf: script, encoding: .utf8)) ?? ""
      status = ScriptRuntime.run(text, name: script.lastPathComponent, environment: env, directory: folder.path,
                                 output: { _ in }, errors: { errors += $0 })
    } else {
      let r = MonitorScript.run(script: script, folder: folder, storage: storage, path: path, timeout: timeout,
                                sandbox: sandbox, extra: extra)
      (status, errors, timedOut) = (r.status, r.errors, r.timedOut)
    }
    // (Code given by the page is "action.js" in what's said of an error, not its temporary file.)
    if let temporary { errors = errors.replacingOccurrences(of: temporary.lastPathComponent, with: "action.js") }
    if timedOut { return .failure(Failure("It took more than \(Int(timeout)) seconds, and was stopped.")) }
    guard status == 0 else {
      let said = errors.trimmingCharacters(in: .whitespacesAndNewlines)
      return .failure(Failure(said.isEmpty ? "The script ended with status \(status)." : said))
    }
    let returned = (try? String(contentsOf: result, encoding: .utf8)) ?? "null"
    return .success(returned.isEmpty ? "null" : returned)
  }

  // MARK: State (state.json in the task's folder, as the scripts' `state`)

  static func stateFile(_ folder: URL) -> URL { folder.appendingPathComponent("state.json") }

  static func state(in folder: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: stateFile(folder)),
      let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return all
  }

  private static func json(_ value: Any) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  /// The JSON of a key's value; nil if there's none.
  static func stateValue(_ key: String, in folder: URL) -> String? {
    state(in: folder)[key].flatMap(json)
  }

  static func allState(in folder: URL) -> String { json(state(in: folder)) ?? "{}" }

  /// Sets a key to a value (as JSON), or with nil takes it away.
  static func setState(_ key: String, to value: String?, in folder: URL) -> Result<Void, Failure> {
    var all = state(in: folder)
    if let value {
      guard let parsed = try? JSONSerialization.jsonObject(with: Data(value.utf8), options: [.fragmentsAllowed]) else {
        return .failure(Failure("opticon.state.set: the value isn't JSON"))
      }
      all[key] = parsed
    } else {
      all[key] = nil
    }
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]).write(to: stateFile(folder), options: .atomic)
      return .success(())
    } catch {
      return .failure(Failure("opticon.state: can't write state.json: \(error.localizedDescription)"))
    }
  }

  // MARK: A message from the page

  /// What a page's call needs: its task's folder (nil: the page isn't in one, and can do none of this), where the
  /// recordings are, how scripts run, and how its agent is asked.
  struct Setting {
    var home: URL?
    var storage: URL
    var path: String
    var sandbox: Settings.AgentSandbox
    /// Asks the page's author (false: it can't be asked).
    var ask: @MainActor (String) -> Bool
    var inProcess = false
  }

  /// Answers one call from the page (`body`: what its `opticon` sent), with JSON text (nil for nothing) or why not.
  @MainActor
  static func answer(_ body: Any, setting: Setting, reply: @escaping @MainActor (Result<String?, Failure>) -> Void) {
    guard let m = body as? [String: Any], let op = m["op"] as? String else { return reply(.failure(Failure("opticon: not understood"))) }
    if op == "ask" {
      let prompt = (m["prompt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !prompt.isEmpty else { return reply(.failure(Failure("opticon.ask: nothing to ask"))) }
      return reply(setting.ask(prompt) ? .success("true")
                   : .failure(Failure("opticon.ask: the agent that made this report can't be asked (it's no longer listed, or isn't installed)")))
    }
    guard let home = setting.home else {
      return reply(.failure(Failure("opticon.\(op == "run" ? "run" : "state"): this page isn't in a task's folder")))
    }
    let key = m["key"] as? String ?? ""
    queue.async {
      let result: Result<String?, Failure>
      switch op {
      case "run":
        result = run(code: m["code"] as? String, file: m["file"] as? String, input: m["input"] as? String ?? "null",
                     folder: home, storage: setting.storage, path: setting.path, sandbox: setting.sandbox,
                     inProcess: setting.inProcess).map { $0 }
      case "get": result = .success(stateValue(key, in: home))
      case "all": result = .success(allState(in: home))
      case "set": result = setState(key, to: m["value"] as? String ?? "null", in: home).map { nil }
      case "delete": result = setState(key, to: nil, in: home).map { nil }
      default: result = .failure(Failure("opticon: there's no \(op)"))
      }
      DispatchQueue.main.async { MainActor.assumeIsolated { reply(result) } }
    }
  }
}
