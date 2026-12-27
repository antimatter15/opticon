import WebKit
import XCTest
@testable import Opticon

/// What a report's page can do through `window.opticon` in the report viewer: run scripts in its task's folder, keep
/// state there, and ask its author.
final class ReportBridgeTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-bridge-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { [folder] in try? FileManager.default.removeItem(at: folder!) }
  }

  private func run(code: String? = nil, file: String? = nil, input: String = "null") -> Result<String, ReportBridge.Failure> {
    ReportBridge.run(code: code, file: file, input: input, folder: folder, storage: folder, path: "/usr/bin:/bin",
                     sandbox: .full, inProcess: true)
  }

  private func leftovers() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".opticon-action") }
  }

  /// Code from the page gets what the page passed and gives back what it returns; what it keeps in `state` is in
  /// the folder's state.json, where the page's own `opticon.state` reads it.
  func testCodeRunsWithItsInputAndReturnsAValue() throws {
    let r = run(code: "state.set('done', [...state.get('done', []), opticon.input.id]); return { done: state.get('done'), n: 1 + 1 }",
                input: #"{"id":"a7"}"#)
    XCTAssertEqual(try r.get(), #"{"done":["a7"],"n":2}"#)
    XCTAssertEqual(ReportBridge.stateValue("done", in: folder), #"["a7"]"#)
    // Nothing returned is null; no input is undefined; await works.
    XCTAssertEqual(try run(code: "await Promise.resolve(1)").get(), "null")
    XCTAssertEqual(try run(code: "return opticon.input === null").get(), "true")
    XCTAssertEqual(leftovers(), [])
  }

  /// A failure says why, naming the page's code "action.js" and its line.
  func testAFailureSaysWhy() {
    guard case .failure(let why) = run(code: "const a = 1;\nnull.x") else { return XCTFail("it should have failed") }
    XCTAssertTrue(why.message.hasPrefix("action.js:2: TypeError"), why.message)
    guard case .failure(let exit) = run(code: "process.exit(3)") else { return XCTFail("it should have failed") }
    XCTAssertEqual(exit.message, "The script ended with status 3.")
    XCTAssertEqual(leftovers(), [])
    guard case .failure(let big) = run(code: "return 1", input: String(repeating: "1", count: ReportBridge.maxInput + 1)) else { return XCTFail() }
    XCTAssertTrue(big.message.contains("too large"))
  }

  /// A script file in the folder is run by name (a daemon's check, doing what a button asked); nothing outside it is.
  func testAScriptFileInTheFolderRuns() throws {
    try """
      if (opticon.input?.done) {
        state.set('done', [...state.get('done', []), opticon.input.done]);
        require('fs').writeFileSync('report.html', '<h2>Finished</h2>' + state.get('done').join(','));
        return 'written';
      }
      console.log('a check: nothing to report');
      """.write(to: folder.appendingPathComponent("check.js"), atomically: true, encoding: .utf8)
    XCTAssertEqual(try run(file: "check.js", input: #"{"done":"x1"}"#).get(), #""written""#)
    XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("report.html"), encoding: .utf8), "<h2>Finished</h2>x1")
    // (Run as a check, with no input, it's a check.)
    XCTAssertEqual(try run(file: "check.js").get(), "null")
    for bad in ["../check.js", "/etc/hosts", "missing.js", "report.html", ""] {
      guard case .failure = run(file: bad) else { return XCTFail("\(bad) should be refused") }
    }
  }

  func testStateIsKeptInTheFoldersStateFile() throws {
    XCTAssertNil(ReportBridge.stateValue("snoozed", in: folder))
    XCTAssertEqual(ReportBridge.allState(in: folder), "{}")
    _ = try ReportBridge.setState("snoozed", to: #"{"until":1700000000,"ids":[1,2]}"#, in: folder).get()
    _ = try ReportBridge.setState("note", to: #""a \"b\"""#, in: folder).get()
    _ = try ReportBridge.setState("nothing", to: "null", in: folder).get()
    XCTAssertEqual(ReportBridge.stateValue("snoozed", in: folder), #"{"ids":[1,2],"until":1700000000}"#)
    XCTAssertEqual(ReportBridge.stateValue("nothing", in: folder), "null")
    // A script sees what the page set, and the page what a script set.
    XCTAssertEqual(try run(code: "state.set('seen', state.get('note')); return state.get('snoozed').ids.length").get(), "2")
    XCTAssertEqual(ReportBridge.stateValue("seen", in: folder), #""a \"b\"""#)
    _ = try ReportBridge.setState("note", to: nil, in: folder).get()
    XCTAssertNil(ReportBridge.stateValue("note", in: folder))
    guard case .failure = ReportBridge.setState("x", to: "{not json", in: folder) else { return XCTFail() }
  }

  /// The page's side: `window.opticon` in a web view, its calls answered as the viewer answers them.
  @MainActor func testThePagesOpticon() async throws {
    _ = NSApplication.shared
    final class Handler: NSObject, WKScriptMessageHandlerWithReply {
      var setting: ReportBridge.Setting
      init(_ setting: ReportBridge.Setting) { self.setting = setting }
      func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                 replyHandler: @escaping (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
          ReportBridge.answer(message.body, setting: setting) { result in
            switch result {
            case .success(let json): replyHandler(json, nil)
            case .failure(let why): replyHandler(nil, why.message)
            }
          }
        }
      }
    }
    var asked: [String] = []
    let handler = Handler(ReportBridge.Setting(home: folder, storage: folder, path: "/usr/bin:/bin", sandbox: .full,
                                               ask: { asked.append($0); return true }, inProcess: true))
    let config = WKWebViewConfiguration()
    config.userContentController.addUserScript(WKUserScript(source: ReportBridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    config.userContentController.addScriptMessageHandler(handler, contentWorld: .page, name: "opticon")
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
    let page = folder.appendingPathComponent("report.html")
    // (The page tries to ask its author as it loads.)
    try """
      <html><body><h1>Things to track</h1>
      <script>opticon.ask('on load').then(() => { window.loadAsk = 'asked' }, e => { window.loadAsk = e.message })</script>
      </body></html>
      """.write(to: page, atomically: true, encoding: .utf8)
    web.loadFileURL(page, allowingReadAccessTo: folder)
    for _ in 0..<100 where web.isLoading { try await Task.sleep(nanoseconds: 50_000_000) }

    func js(_ body: String) async throws -> String {
      let value = try await web.callAsyncJavaScript("try { return JSON.stringify(await (async () => { \(body) })()) } catch (e) { return 'ERROR ' + e.message }",
                                                    contentWorld: .page)
      return value as? String ?? "nil"
    }
    let viewer = try await js("return [opticon.viewer, document.documentElement.classList.contains('opticon-viewer')]")
    XCTAssertEqual(viewer, "[true,true]")
    let ran = try await js("return await opticon.run('return { twice: opticon.input.n * 2 }', { n: 21 })")
    XCTAssertEqual(ran, #"{"twice":42}"#)
    let failed = try await js("return await opticon.run('missing()')")
    XCTAssertTrue(failed.hasPrefix("ERROR action.js:1: ReferenceError"), failed)
    let state = try await js("""
      await opticon.state.set('done', ['a']);
      await opticon.run("state.set('done', [...state.get('done'), 'b'])");
      const all = await opticon.state.all();
      await opticon.state.delete('done');
      return [all, await opticon.state.get('done', 'none'), await opticon.state.get('done')];
      """)
    XCTAssertEqual(state, #"[{"done":["a","b"]},"none",null]"#)
    // Asking the agent waits for the user to have clicked or typed in the page: what the page tried as it loaded
    // was refused. (What's run from here counts as the user's doing.)
    let unasked = try await js("return window.loadAsk")
    XCTAssertTrue(unasked.hasPrefix("\"opticon.ask: only after"), unasked)
    XCTAssertEqual(asked, [])
    // Asked, it goes to the page's author; one that can't be asked says so; without a task's folder nothing runs.
    let did = try await js("return await opticon.ask(' look into this ')")
    XCTAssertEqual(did, "true")
    XCTAssertEqual(asked, ["look into this"])
    var answer: Result<String?, ReportBridge.Failure>?
    handler.setting.ask = { _ in false }
    handler.setting.home = nil
    ReportBridge.answer(["op": "ask", "prompt": "again"], setting: handler.setting) { answer = $0 }
    guard case .failure = answer else { return XCTFail("it can't be asked") }
    let homeless = try await js("return await opticon.run('return 1')")
    XCTAssertTrue(homeless.hasPrefix("ERROR opticon.run: this page isn't in a task's folder"), homeless)
  }
}
