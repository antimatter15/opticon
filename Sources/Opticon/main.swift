import AppKit

// `Opticon --mcp`: an MCP server over stdio for Claude Desktop (no UI, no recording).
if CommandLine.arguments.contains("--mcp") { MCPServer.run() }
// `Opticon --import-rewind`: brings a Rewind library into the storage folder (no UI, no recording).
if CommandLine.arguments.contains("--import-rewind") { RewindImportCommand.run() }

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.run()
}
