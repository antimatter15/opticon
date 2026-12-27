import AppKit
import Foundation
import JavaScriptCore

/// `Opticon --js SCRIPT.js [ARGS…]` (or `--js -e "CODE"`): JavaScript for daemons' check scripts and agents' own
/// scripts, on the JavaScriptCore every Mac has, so nothing needs installing (no Python, Node or jq). Enough of
/// Node's shape that what an agent writes from habit mostly works (console, process, require of fs, path,
/// child_process and os, fetch), and Opticon's own: SQL on the index with real numbers, frames with the mouse's
/// trail and overlays, PDFs, Refine Transcript, notifications and reports, and a state file. Everything is
/// synchronous underneath (fetch's promise is settled before it returns), so a script runs top to bottom; `await`
/// works anywhere, the script being the body of an async function.
///
/// A check runs it in the daemon's sandbox like any script: no network unless the user allowed it, and writes
/// only inside its folder (the OS enforces it; this doesn't check).
enum ScriptRuntime {
  static func commandLine() -> Never {
    signal(SIGPIPE, SIG_IGN)
    var args = Array(CommandLine.arguments.dropFirst())
    args.removeAll { $0 == "--js" }
    let usage = "usage: Opticon --js SCRIPT.js [ARGS…]   or   Opticon --js -e \"CODE\" [ARGS…]"
    guard let first = args.first else { fail(usage, 2) }
    let name: String, code: String
    if first == "-e" {
      guard args.count >= 2 else { fail(usage, 2) }
      (name, code) = ("-e", args[1])
      args.removeFirst(2)
    } else {
      guard let text = try? String(contentsOfFile: first, encoding: .utf8) else { fail("Opticon --js: can't read \(first)", 1) }
      (name, code) = ((first as NSString).lastPathComponent, text)
      args.removeFirst()
    }
    exit(run(code, name: name, arguments: args))
  }

  static func fail(_ message: String, _ status: Int32) -> Never {
    try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
    exit(status)
  }

  /// Runs a script; its exit status (0 unless it threw, or called process.exit).
  @discardableResult
  static func run(_ code: String, name: String, arguments: [String] = [],
                  environment: [String: String] = ProcessInfo.processInfo.environment,
                  directory: String = FileManager.default.currentDirectoryPath,
                  output: @escaping (String) -> Void = { try? FileHandle.standardOutput.write(contentsOf: Data($0.utf8)) },
                  errors: @escaping (String) -> Void = { try? FileHandle.standardError.write(contentsOf: Data($0.utf8)) }) -> Int32 {
    let host = Host(name: name, arguments: arguments, environment: environment, directory: directory, output: output, errors: errors)
    return host.run(code)
  }

  /// Thrown (as a JavaScript exception with this marker) by process.exit, to stop the script where it is.
  static let exitMarker = "__opticon_exit__"

  final class Host {
    let name: String
    let arguments: [String]
    let environment: [String: String]
    let directory: String
    let output: (String) -> Void
    let errors: (String) -> Void
    let context = JSContext()!
    var status: Int32 = 0
    private var index: AgentIndex?
    private var textDB: TextDatabase?

    init(name: String, arguments: [String], environment: [String: String], directory: String,
         output: @escaping (String) -> Void, errors: @escaping (String) -> Void) {
      self.name = name
      self.arguments = arguments
      self.environment = environment
      self.directory = directory
      self.output = output
      self.errors = errors
    }

    var storage: URL {
      environment["OPTICON_STORAGE"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AgentCommand.storageFolder()
    }

    /// A path as the script means it: relative to its working directory.
    func path(_ p: String) -> String {
      let expanded = (p as NSString).expandingTildeInPath
      return expanded.hasPrefix("/") ? expanded : (directory as NSString).appendingPathComponent(expanded)
    }

    // MARK: Running

    func run(_ code: String) -> Int32 {
      var thrown: String?
      context.exceptionHandler = { [weak self] _, exception in
        guard let self, let exception else { return }
        if exception.forProperty("message")?.toString() == ScriptRuntime.exitMarker { return }
        thrown = self.describe(exception)
      }
      install()
      context.evaluateScript(Self.prelude, withSourceURL: URL(string: "opticon:prelude"))
      if let thrown { errors("Opticon --js: the runtime failed to start: \(thrown)\n"); return 70 }
      // The script is the body of an async function (so `await` works at its top level), on its first line so
      // line numbers stay the same.
      lines = code.split(separator: "\n", omittingEmptySubsequences: false).count
      // (What it returns is kept for whoever asked for it: see `__finish`.)
      let wrapped = "(async () => {" + code + "\n})().then(__finish).then(() => __done(null), e => __done(e));"
      context.setObject({ [weak self] (e: JSValue) in
        guard let self, !e.isNull, !e.isUndefined else { return }
        if e.forProperty("message")?.toString() == ScriptRuntime.exitMarker { return }
        thrown = self.describe(e)
      } as @convention(block) (JSValue) -> Void, forKeyedSubscript: "__done" as NSString)
      context.evaluateScript(wrapped, withSourceURL: URL(fileURLWithPath: path(name)))
      if let thrown {
        errors(thrown + "\n")
        return status == 0 ? 1 : status
      }
      return status
    }

    /// "check.js:12: TypeError: …" (and the stack, when there's more than the one frame).
    func describe(_ e: JSValue) -> String {
      let file = URL(fileURLWithPath: path(name)).absoluteString
      let stack = e.forProperty("stack").flatMap { $0.isUndefined ? nil : $0.toString() } ?? ""
      // The line in the script: where the error was raised, or (raised by one of the runtime's own calls) the
      // script's line nearest it on the stack.
      let inScript = stack.split(separator: "\n").lazy.compactMap { frame -> Int? in
        guard let r = frame.range(of: file + ":") else { return nil }
        return Int(frame[r.upperBound...].prefix { $0.isNumber })
      }.first
      let raw = e.forProperty("line").flatMap { $0.isUndefined ? nil : Int($0.toInt32()) }
      let line = e.forProperty("sourceURL")?.toString() == file ? raw : inScript ?? raw
      var text = e.toString() ?? "error"
      // (Past the script's last line is the wrapper's closing: something in the script wasn't closed.)
      if let line, line > lines, text.hasPrefix("SyntaxError") {
        return "\(name): \(text) (at the end of the script: a bracket, brace, parenthesis or string isn't closed)"
      }
      text = text.replacingOccurrences(of: URL(fileURLWithPath: path(name)).absoluteString, with: name)
      var s = line.map { "\(name):\($0): \(text)" } ?? "\(name): \(text)"
      if stack.contains("\n") {
        s += "\n" + stack.split(separator: "\n").filter { !$0.contains("opticon:prelude") && !$0.hasPrefix("global code") && !$0.contains("[native code]") }
          .map { "  at " + $0.replacingOccurrences(of: file, with: name) }.joined(separator: "\n")
      }
      return s
    }

    /// How many lines the script has.
    private var lines = 0

    func raise(_ message: String) {
      context.exception = JSValue(newErrorFromMessage: message, in: context)
    }

    private func set(_ name: String, _ block: Any) {
      context.setObject(block, forKeyedSubscript: name as NSString)
    }

    // MARK: What Swift gives the script (wrapped by the prelude below)

    private func install() {
      set("__out", { [unowned self] (s: String) in output(s) } as @convention(block) (String) -> Void)
      set("__err", { [unowned self] (s: String) in errors(s) } as @convention(block) (String) -> Void)
      set("__exit", { [unowned self] (code: Int32) in
        status = code
        raise(ScriptRuntime.exitMarker)
      } as @convention(block) (Int32) -> Void)
      set("__env", environment)
      set("__argv", [path(name)] + arguments)
      set("__cwd", directory)
      set("__storage", storage.path)

      // Files
      set("__read", { [unowned self] (p: String, base64: Bool) -> Any? in
        guard let d = FileManager.default.contents(atPath: path(p)) else { raise("ENOENT: no such file, open '\(p)'"); return nil }
        return base64 ? d.base64EncodedString() : String(decoding: d, as: UTF8.self)
      } as @convention(block) (String, Bool) -> Any?)
      set("__write", { [unowned self] (p: String, text: String, append: Bool, base64: Bool) in
        let data = base64 ? (Data(base64Encoded: text) ?? Data()) : Data(text.utf8)
        let url = URL(fileURLWithPath: path(p))
        do {
          if append, let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: data)
          } else {
            // (Whole, through a file beside it: an atomic write's temporary file is made elsewhere, which a check's
            // sandbox doesn't allow.)
            let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(getpid()).tmp")
            try data.write(to: temporary)
            if FileManager.default.fileExists(atPath: url.path) {
              _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
            } else {
              try FileManager.default.moveItem(at: temporary, to: url)
            }
          }
        } catch { raise("can't write '\(p)': \(error.localizedDescription)") }
      } as @convention(block) (String, String, Bool, Bool) -> Void)
      set("__exists", { [unowned self] (p: String) in FileManager.default.fileExists(atPath: path(p)) } as @convention(block) (String) -> Bool)
      set("__list", { [unowned self] (p: String) -> Any? in
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path(p)) else { raise("ENOENT: no such directory '\(p)'"); return nil }
        return names.sorted()
      } as @convention(block) (String) -> Any?)
      set("__mkdir", { [unowned self] (p: String) in
        do { try FileManager.default.createDirectory(atPath: path(p), withIntermediateDirectories: true) } catch { raise("can't make '\(p)': \(error.localizedDescription)") }
      } as @convention(block) (String) -> Void)
      set("__remove", { [unowned self] (p: String) in
        do { try FileManager.default.removeItem(atPath: path(p)) } catch { raise("can't remove '\(p)': \(error.localizedDescription)") }
      } as @convention(block) (String) -> Void)
      set("__rename", { [unowned self] (a: String, b: String) in
        do {
          if FileManager.default.fileExists(atPath: path(b)) { try FileManager.default.removeItem(atPath: path(b)) }
          try FileManager.default.moveItem(atPath: path(a), toPath: path(b))
        } catch { raise("can't rename '\(a)': \(error.localizedDescription)") }
      } as @convention(block) (String, String) -> Void)
      set("__stat", { [unowned self] (p: String) -> Any? in
        guard let a = try? FileManager.default.attributesOfItem(atPath: path(p)) else { raise("ENOENT: no such file '\(p)'"); return nil }
        return ["size": (a[.size] as? NSNumber) ?? 0,
                "mtimeMs": ((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000,
                "directory": (a[.type] as? FileAttributeType) == .typeDirectory]
      } as @convention(block) (String) -> Any?)

      // Programs, the network, time
      set("__exec", { [unowned self] (command: String, input: String?) -> Any in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        p.currentDirectoryURL = URL(fileURLWithPath: directory)
        p.environment = environment
        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = input == nil ? FileHandle.nullDevice : inp
        var o = Data(), e = Data()
        let group = DispatchGroup()
        group.enter(); DispatchQueue.global().async { o = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter(); DispatchQueue.global().async { e = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        do { try p.run() } catch { return ["stdout": "", "stderr": "can't run: \(error.localizedDescription)", "status": 127] }
        if let input {
          signal(SIGPIPE, SIG_IGN)
          let bytes = Data(input.utf8)
          group.enter()
          DispatchQueue.global().async {
            try? inp.fileHandleForWriting.write(contentsOf: bytes)
            try? inp.fileHandleForWriting.close()
            group.leave()
          }
        }
        p.waitUntilExit()
        group.wait()
        return ["stdout": String(decoding: o, as: UTF8.self), "stderr": String(decoding: e, as: UTF8.self), "status": p.terminationStatus]
      } as @convention(block) (String, String?) -> Any)
      set("__fetch", { [unowned self] (url: String, options: [String: Any]) -> Any? in
        guard let u = URL(string: url) else { raise("fetch: not a URL: \(url)"); return nil }
        var request = URLRequest(url: u, timeoutInterval: (options["timeout"] as? Double).map { $0 / 1000 } ?? 30)
        request.httpMethod = (options["method"] as? String)?.uppercased() ?? "GET"
        for (k, v) in options["headers"] as? [String: Any] ?? [:] { request.setValue("\(v)", forHTTPHeaderField: k) }
        if let body = options["body"] as? String { request.httpBody = Data(body.utf8) }
        let done = DispatchSemaphore(value: 0)
        var result: (Data?, URLResponse?, Error?)
        // (Nothing cached or kept on disk: a check reads what's there now, and its sandbox can't write the caches.)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        URLSession(configuration: configuration).dataTask(with: request) { d, r, e in result = (d, r, e); done.signal() }.resume()
        done.wait()
        if let e = result.2 { raise("fetch \(url): \(e.localizedDescription)"); return nil }
        let http = result.1 as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (k, v) in http?.allHeaderFields ?? [:] { headers["\(k)".lowercased()] = "\(v)" }
        return ["status": http?.statusCode ?? 0, "url": http?.url?.absoluteString ?? url, "headers": headers,
                "body": String(decoding: result.0 ?? Data(), as: UTF8.self)]
      } as @convention(block) (String, [String: Any]) -> Any?)
      set("__sleep", { (ms: Double) in Thread.sleep(forTimeInterval: max(0, ms) / 1000) } as @convention(block) (Double) -> Void)

      // Opticon
      set("__sql", { [unowned self] (statement: String, params: [Any], maxRows: Int) -> Any? in
        do {
          if index == nil {
            guard let i = AgentIndex(folder: storage) else { raise("opticon.sql: no index at \(storage.path)"); return nil }
            index = i
          }
          let answer = try index!.values(statement, arguments: params.map { $0 is NSNull ? NSNull() : $0 }, maxRows: maxRows)
          // (A blob goes over as hex, made bytes again on the other side: a Uint8Array.)
          let rows = answer.rows.map { row in row.map { v -> Any in
            guard let d = v as? Data else { return v }
            return ["__blob": Self.hex(d)]
          } }
          return ["columns": answer.columns, "rows": rows, "more": answer.more]
        } catch {
          raise("opticon.sql: \(error)")
          return nil
        }
      } as @convention(block) (String, [Any], Int) -> Any?)
      set("__frame", { [unowned self] (time: String, options: [String: Any]) -> Any? in
        frame(time, options)
      } as @convention(block) (String, [String: Any]) -> Any?)
      set("__request", { [unowned self] (kind: String, lines: [String]) -> Any? in
        request(kind, lines)
      } as @convention(block) (String, [String]) -> Any?)
    }

    /// Bytes as lowercase hex (quickly: thousands of voice embeddings can come at once).
    static func hex(_ d: Data) -> String {
      let digits = Array("0123456789abcdef".utf8)
      var out = [UInt8](repeating: 0, count: d.count * 2)
      var i = 0
      for b in d {
        out[i] = digits[Int(b >> 4)]
        out[i + 1] = digits[Int(b & 15)]
        i += 2
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// opticon.frame: the same as `opticon-frame`, in this process.
    private func frame(_ time: String, _ o: [String: Any]) -> Any? {
      func s(_ k: String) -> String { o[k].map { "\($0)" } ?? "" }
      var overlay = s("overlay")
      // (SVG text given directly: written next to the image, then read like a file.)
      var temporary: String?
      if overlay.trimmingCharacters(in: .whitespaces).hasPrefix("<") {
        let f = path(".opticon-overlay-\(getpid()).svg")
        try? overlay.write(toFile: f, atomically: false, encoding: .utf8)
        overlay = f
        temporary = f
      }
      defer { if let temporary { try? FileManager.default.removeItem(atPath: temporary) } }
      let crop: String = {
        if let a = o["crop"] as? [Any] { return a.map { "\($0)" }.joined(separator: ",") }
        if let d = o["crop"] as? [String: Any] { return ["x", "y", "w", "h"].map { "\(d[$0] ?? 0)" }.joined(separator: ",") }
        return s("crop")
      }()
      let request: FrameCommand.Request
      switch FrameCommand.parse([time, s("out").isEmpty ? "" : path(s("out")), (o["trail"] as? Bool) == false ? "0" : "1",
                                 crop, o["max"].map { "\($0)" } ?? "1568", overlay.isEmpty ? "" : path(overlay)]) {
      case .ok(let r): request = r
      case .failed(let why): raise(why.replacingOccurrences(of: "opticon-frame:", with: "opticon.frame:")); return nil
      }
      if textDB == nil { textDB = TextDatabase.readOnly(folder: storage) }
      guard let db = textDB else { raise("opticon.frame: no index at \(storage.path)"); return nil }
      guard let found = FrameCommand.load(request, storage: storage, db: db) else {
        raise("opticon.frame: no recorded frame could be read near that time"); return nil
      }
      let folder = URL(fileURLWithPath: directory, isDirectory: true)
      let runOnMain: () -> FrameCommand.Outcome<String> = {
        MainActor.assumeIsolated {
          _ = NSApplication.shared  // (for drawing the trail)
          return FrameCommand.save(found, for: request, folder: folder)
        }
      }
      let outcome = Thread.isMainThread ? runOnMain() : DispatchQueue.main.sync(execute: runOnMain)
      switch outcome {
      case .failed(let why): raise(why.replacingOccurrences(of: "opticon-frame:", with: "opticon.frame:")); return nil
      case .ok(let text):
        let lines = text.components(separatedBy: "\n")
        let size = { (path: String) -> (Int, Int) in
          guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return (0, 0) }
          return ((p[kCGImagePropertyPixelWidth] as? Int) ?? 0, (p[kCGImagePropertyPixelHeight] as? Int) ?? 0)
        }(lines[0])
        return ["path": lines[0], "time": found.ref.time, "width": size.0, "height": size.1,
                "frameWidth": found.image.width, "frameHeight": found.image.height,
                "app": found.context?.app ?? NSNull(), "window": found.context?.window ?? NSNull(), "url": found.context?.url ?? NSNull(),
                "description": lines.dropFirst().joined(separator: "\n")]
      }
    }

    /// opticon.pdf and opticon.refine: what `opticon-pdf` and `opticon-refine` do, a request file in this folder that
    /// Opticon answers (so only in a task's folder, with Opticon running).
    private func request(_ kind: String, _ lines: [String]) -> Any? {
      let req = path(".opticon-\(kind).\(getpid())-\(Int.random(in: 0...999_999)).\(kind)-request")
      let fm = FileManager.default
      do { try (lines.joined(separator: "\n") + "\n").write(toFile: req, atomically: false, encoding: .utf8) } catch {
        raise("opticon.\(kind): can't write in \(directory)"); return nil
      }
      let deadline = Date().addingTimeInterval(kind == "pdf" ? 40 : 20)
      while Date() < deadline {
        if let ok = try? String(contentsOfFile: req + ".done", encoding: .utf8) {
          try? fm.removeItem(atPath: req + ".done")
          return ok.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let why = try? String(contentsOfFile: req + ".failed", encoding: .utf8) {
          try? fm.removeItem(atPath: req + ".failed")
          raise(why.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "opticon-\(kind):", with: "opticon.\(kind):"))
          return nil
        }
        Thread.sleep(forTimeInterval: 0.2)
      }
      try? fm.removeItem(atPath: req)
      raise("opticon.\(kind): Opticon didn't answer (it answers in a task's own folder, while it's running)")
      return nil
    }

    // MARK: The script's world, in JavaScript

    static let prelude = #"""
    (() => {
    const G = globalThis;
    const inspect = (v, depth = 0) => {
      if (typeof v === 'string') return depth ? JSON.stringify(v) : v;
      if (v === undefined) return 'undefined';
      if (typeof v === 'function') return '[Function ' + (v.name || 'anonymous') + ']';
      if (v instanceof Error) return v.stack ? v.toString() + '\n' + v.stack : v.toString();
      if (v instanceof Date) return v.toISOString();
      if (typeof v !== 'object' || v === null) return String(v);
      try { const flat = JSON.stringify(v); return depth || flat.length <= 100 ? flat : JSON.stringify(v, null, 2); } catch (e) { return String(v); }
    };
    const line = args => args.map(a => inspect(a)).join(' ') + '\n';
    G.console = {
      log: (...a) => __out(line(a)), info: (...a) => __out(line(a)), debug: (...a) => __out(line(a)),
      warn: (...a) => __err(line(a)), error: (...a) => __err(line(a)),
      table: rows => __out(line([rows])),
    };
    G.print = G.console.log;

    G.process = {
      env: __env, argv: __argv, platform: 'darwin', pid: 0,
      cwd: () => __cwd,
      exit: (code = 0) => __exit(code | 0),
      stdout: { write: s => { __out(String(s)); return true; } },
      stderr: { write: s => { __err(String(s)); return true; } },
    };

    const statOf = p => { const s = __stat(p); return { size: s.size, mtimeMs: s.mtimeMs, mtime: new Date(s.mtimeMs),
      isDirectory: () => s.directory, isFile: () => !s.directory }; };
    const fs = {
      readFileSync: (p, enc) => __read(String(p), enc === 'base64' || (enc && enc.encoding === 'base64')),
      writeFileSync: (p, data, enc) => __write(String(p), typeof data === 'string' ? data : JSON.stringify(data), false,
                                               enc === 'base64' || (enc && enc.encoding === 'base64')),
      appendFileSync: (p, data) => __write(String(p), String(data), true, false),
      existsSync: p => __exists(String(p)),
      readdirSync: p => __list(String(p)),
      mkdirSync: p => __mkdir(String(p)),
      rmSync: (p, o) => { if (__exists(String(p))) __remove(String(p)); else if (!(o && o.force)) __remove(String(p)); },
      unlinkSync: p => __remove(String(p)),
      renameSync: (a, b) => __rename(String(a), String(b)),
      statSync: p => statOf(String(p)),
      // (Not Node's: JSON in and out of a file.)
      readJSON: (p, fallback) => { if (!__exists(String(p))) { if (fallback !== undefined) return fallback; }
                                   try { return JSON.parse(__read(String(p), false)); }
                                   catch (e) { if (fallback !== undefined) return fallback; throw e; } },
      writeJSON: (p, v) => __write(String(p), JSON.stringify(v, null, 2), false, false),
    };
    fs.promises = Object.fromEntries(Object.entries(fs).filter(([k]) => k.endsWith('Sync'))
      .map(([k, f]) => [k.replace(/Sync$/, ''), async (...a) => f(...a)]));

    const path = {
      sep: '/',
      join: (...parts) => path.normalize(parts.filter(p => p !== '').join('/')),
      normalize: p => { const abs = p.startsWith('/'); const out = [];
        for (const s of p.split('/')) { if (s === '' || s === '.') continue; if (s === '..' && out.length && out[out.length - 1] !== '..') out.pop(); else if (s !== '..' || !abs) out.push(s); }
        return (abs ? '/' : '') + out.join('/') || (abs ? '/' : '.'); },
      resolve: (...parts) => { let r = __cwd; for (const p of parts) r = p.startsWith('/') ? p : r + '/' + p; return path.normalize(r); },
      dirname: p => { const i = p.replace(/\/+$/, '').lastIndexOf('/'); return i < 0 ? '.' : i === 0 ? '/' : p.slice(0, i); },
      basename: (p, ext) => { let b = p.replace(/\/+$/, '').split('/').pop(); if (ext && b.endsWith(ext)) b = b.slice(0, -ext.length); return b; },
      extname: p => { const b = path.basename(p); const i = b.lastIndexOf('.'); return i > 0 ? b.slice(i) : ''; },
      isAbsolute: p => p.startsWith('/'),
    };

    const run = (command, input) => __exec(String(command), input === undefined ? null : String(input));
    const child_process = {
      execSync: (command, o = {}) => { const r = run(command, o.input);
        if (r.status !== 0) { const e = new Error('Command failed (' + r.status + '): ' + command + (r.stderr ? '\n' + r.stderr : ''));
                              e.status = r.status; e.stdout = r.stdout; e.stderr = r.stderr; throw e; }
        return r.stdout; },
      spawnSync: (cmd, args = [], o = {}) => { const q = s => "'" + String(s).replace(/'/g, "'\\''") + "'";
        const r = run([cmd, ...args].map(q).join(' '), o.input); return { status: r.status, stdout: r.stdout, stderr: r.stderr }; },
    };
    // (Not Node's: a command's output, errors and status, without throwing.)
    G.exec = run;

    const os = { platform: () => 'darwin', homedir: () => __env.HOME || '', tmpdir: () => __env.TMPDIR || '/tmp', EOL: '\n' };

    const modules = { fs, path, child_process, os, 'node:fs': fs, 'node:path': path, 'node:child_process': child_process, 'node:os': os,
                      'fs/promises': fs.promises, 'node:fs/promises': fs.promises };
    G.require = name => { if (name in modules) return modules[name];
      throw new Error("require('" + name + "'): not available here (fs, path, child_process and os are; there are no packages)"); };

    G.sleep = ms => __sleep(ms);
    G.setTimeout = (f, ms = 0, ...a) => { __sleep(ms); f(...a); return 0; };
    G.clearTimeout = () => {};

    class Headers { constructor(h) { this._h = h || {}; } get(k) { return this._h[String(k).toLowerCase()] ?? null; }
      has(k) { return String(k).toLowerCase() in this._h; } entries() { return Object.entries(this._h); } }
    G.fetchSync = (url, o = {}) => {
      const r = __fetch(String(url), { method: o.method, headers: o.headers, timeout: o.timeout,
        body: o.body === undefined ? undefined : typeof o.body === 'string' ? o.body : JSON.stringify(o.body) });
      return { ok: r.status >= 200 && r.status < 300, status: r.status, url: r.url, headers: new Headers(r.headers),
               text: () => r.body, json: () => JSON.parse(r.body), body: r.body };
    };
    G.fetch = async (url, o) => { const r = G.fetchSync(url, o);
      return { ...r, text: async () => r.body, json: async () => JSON.parse(r.body) }; };

    // Escaping for HTML: html`<td>${name}</td>` escapes what's put in (arrays are joined); html.raw(s) isn't escaped.
    const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
    class Raw { constructor(s) { this.s = s; } toString() { return this.s; } }
    const piece = v => v instanceof Raw ? v.s : Array.isArray(v) ? v.map(piece).join('') : v == null || v === false ? '' : esc(v);
    G.html = (strings, ...values) => new Raw(strings.reduce((a, s, i) => a + s + (i < values.length ? piece(values[i]) : ''), ''));
    G.html.raw = s => new Raw(String(s));
    G.html.escape = esc;

    // State kept between runs, in state.json in the working folder.
    const stateFile = 'state.json';
    let stateData = null;
    const loadState = () => stateData ?? (stateData = fs.readJSON(stateFile, {}));
    G.state = {
      get: (k, fallback) => { const v = loadState()[k]; return v === undefined ? fallback : v; },
      set: (k, v) => { loadState()[k] = v; fs.writeJSON(stateFile, stateData); return v; },
      delete: k => { delete loadState()[k]; fs.writeJSON(stateFile, stateData); },
      all: () => ({ ...loadState() }),
    };

    // A blob from SQL: its bytes.
    const HEX = new Int8Array(128); for (let i = 0; i < 10; i++) HEX[48 + i] = i;
    for (let i = 0; i < 6; i++) { HEX[97 + i] = 10 + i; HEX[65 + i] = 10 + i; }
    const bytes = h => { const u = new Uint8Array(h.length >> 1);
      for (let i = 0, j = 0; i < u.length; i++, j += 2) u[i] = (HEX[h.charCodeAt(j)] << 4) | HEX[h.charCodeAt(j + 1)];
      return u; };

    // Voices: captions' embeddings as Float32Arrays, and comparing them.
    const floats = u => u && u.length >= 4 ? new Float32Array(u.buffer.slice(u.byteOffset, u.byteOffset + (u.length & ~3))) : null;
    const vec = x => x == null ? null : x instanceof Float32Array ? x : x.embedding ?? null;
    const dot = (a, b) => { if (!a || !b || a.length !== b.length) return null; let s = 0; for (let i = 0; i < a.length; i++) s += a[i] * b[i]; return s; };
    const unit = v => { let n = 0; for (let i = 0; i < v.length; i++) n += v[i] * v[i]; n = Math.sqrt(n) || 1;
      const u = new Float32Array(v.length); for (let i = 0; i < v.length; i++) u[i] = v[i] / n; return u; };
    const sum = vs => { const m = new Float32Array(vs[0].length); for (const v of vs) for (let i = 0; i < m.length; i++) m[i] += v[i]; return m; };
    // (The most common length among them: embeddings of different lengths are never compared.)
    const commonLength = vs => { const n = {}; for (const v of vs) if (v) n[v.length] = (n[v.length] || 0) + 1;
      return +(Object.entries(n).sort((a, b) => b[1] - a[1])[0] || [0])[0]; };
    const voice = {
      similarity: (a, b) => dot(vec(a), vec(b)),
      mean: items => { const vs = items.map(vec).filter(Boolean); if (!vs.length) return null;
        const len = commonLength(vs); return unit(sum(vs.filter(v => v.length === len))); },
      // Each line's embedding with what the stretch's lines share taken out (the room, the call's audio, the
      // recording), made unit length again. Copies; one length only. (Not what group does by default: see there.)
      centered: (lines, o = {}) => { const len = o.length ?? commonLength(lines.map(vec));
        const same = lines.filter(l => vec(l) && vec(l).length === len); if (same.length < 2) return same.map(l => ({ ...l }));
        const m = sum(same.map(vec)); for (let i = 0; i < m.length; i++) m[i] /= same.length;
        return same.map(l => { const e = vec(l), c = new Float32Array(len); for (let i = 0; i < len; i++) c[i] = e[i] - m[i];
          return { ...l, embedding: unit(c) }; }); },
      // Groups lines by voice: each line joins the voice whose average it's most like, if that's at least
      // `threshold`, else starts a new one. Lines of the most common embedding length only (o.length for another).
      // Sets line.voice (1, 2, …) on the lines given, and returns the voices: [{voice, lines, mean}], most lines first.
      group: (lines, o = {}) => {
        const len = o.length ?? commonLength(lines.map(vec));
        // (Compared as they are, 128-number embeddings matched the names Refine Transcript gave 7,400 lines best at 0.75:
        // 97% of pairs put together were one person, 95% of one person's pairs were put together. Centring first
        // did worse at every threshold. 256-number ones: same voice > 0.5, different < 0.3.)
        const centre = o.center ?? false;
        const usable = lines.filter(l => vec(l) && vec(l).length === len);
        const vs = (centre ? voice.centered(usable, { length: len }) : usable).map(vec);
        const threshold = o.threshold ?? (centre ? (len === 128 ? 0.2 : 0.25) : (len === 128 ? 0.75 : 0.5));
        // (Each voice kept as the sum of its lines and that sum's length: its average's direction without dividing.)
        const sums = [], norms = [], members = [];
        usable.forEach((l, n) => {
          const v = vs[n];
          let best = -1, bestSim = -Infinity;
          for (let k = 0; k < sums.length; k++) {
            const s = sums[k]; let d = 0;
            for (let i = 0; i < len; i++) d += v[i] * s[i];
            const sim = d / norms[k];
            if (sim > bestSim) { bestSim = sim; best = k; }
          }
          if (best < 0 || bestSim < threshold) { sums.push(new Float32Array(v)); norms.push(Math.sqrt(dot(v, v)) || 1); members.push([l]); }
          else { const s = sums[best]; for (let i = 0; i < len; i++) s[i] += v[i]; norms[best] = Math.sqrt(dot(s, s)) || 1; members[best].push(l); }
        });
        const order = members.map((m, k) => k).sort((a, b) => members[b].length - members[a].length);
        for (const l of lines) l.voice = null;
        return order.map((k, i) => { for (const l of members[k]) l.voice = i + 1;
          return { voice: i + 1, lines: members[k], mean: voice.mean(members[k]) }; });
      },
      // The lines that sound like `sample` (a line, an embedding, or a voice's mean), most alike first, down to `min`.
      like: (sample, lines, min) => { const s = vec(sample) ?? sample?.mean; if (!s) return [];
        const floor = min ?? (s.length === 128 ? 0.75 : 0.5);
        return lines.map(l => ({ line: l, similarity: dot(s, vec(l)) })).filter(x => x.similarity != null && x.similarity >= floor)
          .sort((a, b) => b.similarity - a.similarity); },
    };

    const one = s => String(s).replace(/\s*\n\s*/g, ' ').trim();
    // Run for a report's page (its `opticon.run` in the report viewer): what the page passed is `opticon.input`,
    // and what the script returns goes back to it, as JSON in the file Opticon named.
    let input, inputRead = false;
    G.__finish = v => { const f = __env.OPTICON_RESULT;
      if (f) __write(f, JSON.stringify(v === undefined ? null : v) ?? 'null', false, false); };
    const opticon = {
      storage: __storage,
      get input() { if (!inputRead) { inputRead = true; const s = __env.OPTICON_INPUT; input = s == null ? undefined : JSON.parse(s); }
                    return input; },
      sql: (statement, params = [], o = {}) => {
        if (!Array.isArray(params)) params = [params];
        const r = __sql(String(statement), params.map(p => p instanceof Date ? p.getTime() / 1000 : p ?? null), o.maxRows ?? 10000);
        const value = v => v !== null && typeof v === 'object' && '__blob' in v ? bytes(v.__blob) : v;
        const rows = r.rows.map(row => Object.fromEntries(r.columns.map((c, i) => [c, value(row[i])])));
        if (r.more) console.warn('opticon.sql: more rows than ' + (o.maxRows ?? 10000) + ' (add LIMIT, or pass { maxRows })');
        return rows;
      },
      value: (statement, params = []) => { const rows = opticon.sql(statement, params, { maxRows: 1 });
        return rows.length ? Object.values(rows[0])[0] : null; },
      frame: (time, o = {}) => __frame(String(time instanceof Date ? time.getTime() / 1000 : time), o),
      pdf: (page, out) => __request('pdf', [path.resolve(page), path.resolve(out ?? page.replace(/\.[^./]*$/, '') + '.pdf')]),
      refine: (start, end) => __request('refine', [String(start instanceof Date ? start.getTime() / 1000 : start),
                                                   end == null ? '' : String(end instanceof Date ? end.getTime() / 1000 : end)]),
      // NOTIFY: message, or Title | message, or Title | message | URL
      notify: (message, o = {}) => __out('NOTIFY: ' + (o.url ? [o.title || 'Opticon', message, o.url] : o.title ? [o.title, message] : [message])
        .map(one).join(' | ') + '\n'),
      report: (title, file, o = {}) => __out('REPORT: ' + (o.text || o.url
        ? [title, o.text || '', o.url || file].map(one).join(' | ') : one(title) + ' | ' + one(file)) + '\n'),
      wake: message => __out(one(message) + '\n'),
      link: (time, crop) => 'opticon://playback?t=' + (time instanceof Date ? time.getTime() / 1000 : time)
        + (crop ? '&crop=' + (Array.isArray(crop) ? crop : [crop.x, crop.y, crop.w, crop.h]).join(',') : ''),
      now: () => Date.now() / 1000,
      today: () => { const d = new Date(); d.setHours(0, 0, 0, 0); return d.getTime() / 1000; },
      ago: seconds => Date.now() / 1000 - seconds,
      // Captions from start to end (Unix seconds or Dates), oldest first, each with its voice embedding as a
      // Float32Array (null where there's none): {id, start, end, source, text, speaker, name, embedding}.
      // o.source: 'system' or 'microphone' only.
      voices: (start, end, o = {}) => {
        const t = x => x instanceof Date ? x.getTime() / 1000 : x;
        const rows = opticon.sql(`SELECT id, start, "end", source, text, speaker, speaker_name AS name, embedding FROM captions
          WHERE start < ? AND "end" > ?` + (o.source ? ' AND source = ?' : '') + ' ORDER BY start',
          [t(end), t(start), ...(o.source ? [o.source] : [])], { maxRows: o.maxRows ?? 50000 });
        for (const r of rows) r.embedding = floats(r.embedding);
        return rows;
      },
      voice,
    };
    G.opticon = opticon;
    })();
    """#
  }
}
