import AppKit

// `Opticon --mcp`: an MCP server over stdio for Claude Desktop (no UI, no recording).
if CommandLine.arguments.contains("--mcp") { MCPServer.run() }

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.run()
}
