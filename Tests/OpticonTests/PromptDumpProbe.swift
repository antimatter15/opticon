import XCTest
@testable import Opticon

/// Opt-in (OPTICON_PROMPT_OUT=<file>): writes the instructions a Playback question gets, for trying them on an agent by hand.
final class PromptDumpProbe: XCTestCase {
  @MainActor func testDump() throws {
    guard let out = ProcessInfo.processInfo.environment["OPTICON_PROMPT_OUT"] else { throw XCTSkip("set OPTICON_PROMPT_OUT") }
    let storage = Settings.shared.storageFolder
    let work = AgentPrompt.agentsFolder(storage: storage).appendingPathComponent("probe")
    var text = AgentPrompt.instructions(storage: storage, workDir: work, viewing: Date(timeIntervalSince1970: 1795470409.375), sandbox: .ask)
    text = text.replacingOccurrences(of: AgentSkill.queryTool, with: "/Applications/Opticon.app/Contents/MacOS/OpticonQuery")
    try text.write(toFile: out, atomically: true, encoding: .utf8)
  }
}
