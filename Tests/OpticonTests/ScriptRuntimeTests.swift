import XCTest
@testable import Opticon

/// `Opticon --js`: scripts run in this process, with what they print and the status they end with.
final class ScriptRuntimeTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-js-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { [folder] in try? FileManager.default.removeItem(at: folder!) }
  }

  private func run(_ code: String, storage: URL? = nil, arguments: [String] = []) -> (status: Int32, out: String, err: String) {
    var out = "", err = ""
    var env = ["HOME": NSHomeDirectory()]
    if let storage { env["OPTICON_STORAGE"] = storage.path }
    let status = ScriptRuntime.run(code, name: "check.js", arguments: arguments, environment: env, directory: folder.path,
                                   output: { out += $0 }, errors: { err += $0 })
    return (status, out, err)
  }

  func testPrintsAndEnds() {
    let r = run("console.log('a', 1, {b: [2]}); console.error('oops'); print(process.argv.length, process.argv[1])", arguments: ["x"])
    XCTAssertEqual(r.status, 0)
    XCTAssertEqual(r.out, "a 1 {\"b\":[2]}\n2 x\n")
    XCTAssertEqual(r.err, "oops\n")
    let exit = run("console.log('before'); process.exit(3); console.log('after')")
    XCTAssertEqual(exit.status, 3)
    XCTAssertEqual(exit.out, "before\n")
    XCTAssertEqual(exit.err, "")
    // await anywhere, and a rejected promise is an error.
    XCTAssertEqual(run("const v = await Promise.resolve(5); console.log(v)").out, "5\n")
    XCTAssertEqual(run("await Promise.reject(new Error('nope'))").status, 1)
  }

  func testErrorsSayWhere() {
    let thrown = run("const a = 1;\nnull.x;")
    XCTAssertEqual(thrown.status, 1)
    XCTAssertTrue(thrown.err.hasPrefix("check.js:2: TypeError"), thrown.err)
    let raised = run("const fs = require('fs');\n\nfs.readFileSync('nope.txt')")
    XCTAssertTrue(raised.err.hasPrefix("check.js:3: Error: ENOENT"), raised.err)
    let inFunction = run("function f() {\n  return require('fs').readFileSync('nope.txt')\n}\nf()")
    XCTAssertTrue(inFunction.err.hasPrefix("check.js:2: "), inFunction.err)
    let unclosed = run("console.log(1")
    XCTAssertTrue(unclosed.err.contains("isn't closed"), unclosed.err)
    let missing = run("require('lodash')")
    XCTAssertTrue(missing.err.contains("not available here"), missing.err)
  }

  func testFilesStateAndCommands() {
    let script = """
      const fs = require('fs'), path = require('path'), { execSync } = require('child_process');
      fs.writeFileSync('a.txt', 'one'); fs.appendFileSync('a.txt', ' two');
      fs.mkdirSync('sub/deep', { recursive: true }); fs.writeJSON('sub/deep/x.json', { n: 1 });
      console.log(fs.readFileSync('a.txt', 'utf8'), fs.readJSON('sub/deep/x.json').n, fs.readJSON('none.json', 'fallback'),
                  fs.existsSync('a.txt'), fs.statSync('sub').isDirectory(), fs.readdirSync('.').join(','));
      console.log(path.join('/a/b', '../c', 'd.txt'), path.dirname('/a/b/c'), path.basename('/a/b.html', '.html'), path.resolve('z') === process.cwd() + '/z');
      console.log(execSync('printf hi'), exec('echo err >&2; exit 2').status, exec('cat', 'piped').stdout);
      try { execSync('exit 5') } catch (e) { console.log('threw', e.status) }
      state.set('runs', state.get('runs', 0) + 1);
      console.log('runs', state.get('runs'));
      """
    let first = run(script)
    XCTAssertEqual(first.status, 0, first.err)
    XCTAssertEqual(first.out, """
      one two 1 fallback true true a.txt,sub
      /a/c/d.txt /a/b b true
      hi 2 piped
      threw 5
      runs 1

      """)
    XCTAssertTrue(run(script).out.hasSuffix("runs 2\n"), "state is kept between runs")
  }

  func testHTMLAndOutputLines() {
    let r = run("""
      const name = '<b>"Tom" & Jerry</b>';
      console.log(String(html`<p title="${name}">${name}</p><ul>${[1, 2].map(i => html`<li>${i}</li>`)}</ul>${html.raw('<hr>')}`));
      opticon.notify('Over an hour\\non X', { title: 'Time', url: opticon.link(1762366512.42) });
      opticon.notify('Just this');
      opticon.report('Daily', 'report.html');
      opticon.wake('Check   this\\n out');
      """)
    XCTAssertEqual(r.status, 0, r.err)
    XCTAssertEqual(r.out, """
      <p title="&lt;b&gt;&quot;Tom&quot; &amp; Jerry&lt;/b&gt;">&lt;b&gt;&quot;Tom&quot; &amp; Jerry&lt;/b&gt;</p><ul><li>1</li><li>2</li></ul><hr>
      NOTIFY: Time | Over an hour on X | opticon://playback?t=1762366512.42
      NOTIFY: Just this
      REPORT: Daily | report.html
      Check   this out

      """)
  }

  func testSQLGivesNumbersAndRefusesWrites() throws {
    _ = try XCTUnwrap(TextDatabase(folder: folder))
    let r = run("""
      const [row] = opticon.sql("SELECT 1 AS a, 2.5 AS b, 'x' AS c, NULL AS d, ? AS e, ? AS f", [7, 'seven']);
      console.log(typeof row.a, row.a + row.b, row.c, row.d, row.e, row.f);
      console.log(opticon.value('SELECT count(*) FROM frames'), opticon.value('SELECT 1 WHERE 0'));
      try { opticon.sql('DELETE FROM frames') } catch (e) { console.log('refused') }
      """, storage: folder)
    XCTAssertEqual(r.status, 0, r.err)
    XCTAssertEqual(r.out, "number 3.5 x null 7 seven\n0 null\nrefused\n")
  }
}
