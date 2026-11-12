import AppKit
import SwiftUI

/// Installs Opticon's MCP server (`Opticon --mcp`) into Claude Desktop by adding an `opticon` entry
/// to `mcpServers` in claude_desktop_config.json. Claude Desktop starts it when it next launches;
/// it's available in Desktop's Chat tab (not Cowork or claude.ai).
enum ClaudeDesktopConnector {
  typealias Status = AgentSkill.Status

  static let serverName = "opticon"
  static let bundleID = "com.anthropic.claudefordesktop"

  /// Tests: use this folder instead of Claude's real one.
  nonisolated(unsafe) static var supportFolderOverride: URL?

  static var supportFolder: URL {
    supportFolderOverride
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
  }
  static var configFile: URL { supportFolder.appendingPathComponent("claude_desktop_config.json") }

  /// Claude Desktop has been run on this Mac (its support folder exists) or is installed.
  static var isDesktopInstalled: Bool {
    FileManager.default.fileExists(atPath: supportFolder.path)
      || NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
  }

  /// What Claude Desktop should run: this app's own binary.
  static var entry: [String: Any] {
    ["command": Bundle.main.executableURL?.path ?? "/Applications/Opticon.app/Contents/MacOS/Opticon", "args": ["--mcp"]]
  }

  static func status() -> Status {
    guard let config = try? readConfig(), let servers = config["mcpServers"] as? [String: Any],
      let mine = servers[serverName] as? [String: Any]
    else { return .notInstalled }
    let same = (mine["command"] as? String) == (entry["command"] as? String)
      && (mine["args"] as? [String]) == (entry["args"] as? [String])
    return same ? .installed : .outdated
  }

  static func install() throws {
    var config = try readConfig() ?? [:]
    var servers = config["mcpServers"] as? [String: Any] ?? [:]
    servers[serverName] = entry
    config["mcpServers"] = servers
    try write(config)
  }

  static func uninstall() throws {
    guard var config = try readConfig() else { return }
    var servers = config["mcpServers"] as? [String: Any] ?? [:]
    servers[serverName] = nil
    config["mcpServers"] = servers
    try write(config)
  }

  /// Points an installed entry at this copy of Opticon (it moved, or the args changed).
  static func refreshIfInstalled() {
    if status() == .outdated { try? install() }
  }

  /// The config, or nil if there's no file yet. Throws if it exists but isn't a JSON object, so a
  /// file we can't read is never overwritten.
  private static func readConfig() throws -> [String: Any]? {
    guard let data = try? Data(contentsOf: configFile) else { return nil }
    if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
    guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw NSError(domain: "Opticon", code: 1, userInfo: [NSLocalizedDescriptionKey:
        "Claude Desktop's config file isn't a JSON object, so Opticon left it alone: \(configFile.path)"])
    }
    return obj
  }

  /// Writes the config, after saving the previous version next to it (…json.opticon-backup).
  private static func write(_ config: [String: Any]) throws {
    try FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: configFile.path) {
      let backup = configFile.appendingPathExtension("opticon-backup")
      try? FileManager.default.removeItem(at: backup)
      try FileManager.default.copyItem(at: configFile, to: backup)
    }
    let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
    try data.write(to: configFile, options: .atomic)
  }

  static var isClaudeRunning: Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
  }

  /// Quits Claude Desktop and opens it again, so it starts the server.
  @MainActor
  static func restartClaude() {
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    let appURL = running.first?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    running.forEach { $0.terminate() }
    guard let appURL else { return }
    Task {
      for _ in 0..<50 where isClaudeRunning { try? await Task.sleep(nanoseconds: 200_000_000) }
      try? await NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
  }
}

/// Settings row: install / update / remove the Claude Desktop connector, then restart Claude.
struct ClaudeDesktopConnectorRow: View {
  @State private var status: ClaudeDesktopConnector.Status = .notInstalled
  @State private var error: String?
  /// Installed or removed since Claude last started: it needs a restart to notice.
  @State private var needsRestart = false

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "desktopcomputer").foregroundStyle(.secondary).frame(width: 20, height: 20)
      VStack(alignment: .leading, spacing: 2) {
        Text("Claude Desktop")
        Text(subtitle).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if needsRestart && ClaudeDesktopConnector.isClaudeRunning {
        Button("Restart Claude") {
          ClaudeDesktopConnector.restartClaude()
          needsRestart = false
        }
      }
      switch status {
      case .installed:
        Label("Installed", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green).labelStyle(.titleAndIcon).font(.callout)
        Button { act(ClaudeDesktopConnector.uninstall) } label: { Image(systemName: "minus.circle") }
          .buttonStyle(.borderless)
          .help("Remove the connector")
      case .outdated:
        Button("Update") { act(ClaudeDesktopConnector.install) }
      case .notInstalled:
        Button("Install") { act(ClaudeDesktopConnector.install) }
          .disabled(!ClaudeDesktopConnector.isDesktopInstalled)
      }
    }
    .onAppear { status = ClaudeDesktopConnector.status() }
    if let error {
      Text(error).font(.caption).foregroundStyle(.red)
    }
  }

  /// Only when there's something to say about its state.
  /// What it is, unless there's something to say about its state.
  private var subtitle: String {
    if !ClaudeDesktopConnector.isDesktopInstalled && status == .notInstalled { return "Not found on this Mac" }
    if needsRestart { return "Restart Claude to \(status == .installed ? "use" : "finish removing") it" }
    return "MCP Connector for Claude Desktop Chat"
  }

  private func act(_ f: () throws -> Void) {
    do {
      try f()
      error = nil
      needsRestart = true
    } catch {
      self.error = error.localizedDescription
    }
    status = ClaudeDesktopConnector.status()
  }
}
