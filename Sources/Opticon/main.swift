import AppKit

// `Opticon --mcp`: an MCP server over stdio for Claude Desktop (no UI, no recording).
if CommandLine.arguments.contains("--mcp") { MCPServer.run() }
// `Opticon --import-rewind`: brings a Rewind library into the storage folder (no UI, no recording).
if CommandLine.arguments.contains("--import-rewind") { RewindImportCommand.run() }
// `Opticon --text-store-status`: how far the text on screen has moved into packs, and what's been checked.
if CommandLine.arguments.contains("--text-store-status") { TextStoreCommand.status() }
// `Opticon --sql "SELECT …"`: one read-only statement on the index, as agents and scripts ask it.
if CommandLine.arguments.contains("--sql") { AgentCommand.sql() }
// `Opticon --daemons`, `--daemon pause|resume <id>`: the daemons listed; one paused or resumed (by the running app).
if CommandLine.arguments.contains("--daemons") || CommandLine.arguments.contains("--daemon") { AgentCommand.daemon() }
// `Opticon --frame TIME [OUT.png]`: the recorded screen at a moment as an image, with the mouse's trail drawn on.
if CommandLine.arguments.contains("--frame") { FrameCommand.commandLine() }
// `Opticon --js SCRIPT.js`: JavaScript for check scripts and agents (JavaScriptCore; Node-like, with Opticon's own calls).
if CommandLine.arguments.dropFirst().first == "--js" { ScriptRuntime.commandLine() }
// Any other `--option` isn't a command: say so and stop, rather than start the app. (Started by
// mistake from a terminal, a build that isn't the installed one has none of its settings: it
// would record, and tidy the library by the defaults, 30 days kept.)
if let unknown = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") }) {
  FileHandle.standardError.write(Data("""
    Opticon: \(unknown) isn't something it does from the command line. It takes --mcp, --import-rewind, \
    --text-store-status, --sql "<statement>", --daemons, --daemon pause|resume <id>, --frame <time> and --js <script>; with none of them it starts the app.

    """.utf8))
  exit(64)
}

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.run()
}
