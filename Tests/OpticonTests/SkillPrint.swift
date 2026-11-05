import XCTest
@testable import Opticon

/// Writes the generated skill to OPTICON_SKILL_OUT (for checking its recipes by hand).
final class SkillPrint: XCTestCase {
  func testWriteSkill() throws {
    guard let out = ProcessInfo.processInfo.environment["OPTICON_SKILL_OUT"] else { throw XCTSkip("set OPTICON_SKILL_OUT") }
    let storage = URL(fileURLWithPath: NSHomeDirectory() + "/Movies/Opticon")
    try AgentSkill.contents(storage: storage).write(toFile: out, atomically: true, encoding: .utf8)
  }
}
