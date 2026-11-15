import XCTest
@testable import Opticon

final class MarkdownTextTests: XCTestCase {
  func testRepeatedAnswerRenderingReusesParsedText() {
    let source = Array(repeating: "A **bold** answer with *emphasis*, `code`, and [a link](https://example.com).", count: 30).joined(separator: "\n\n")
    let start = Date()
    let first = MarkdownText.attributed(source)
    for _ in 0..<20 { XCTAssertTrue(MarkdownText.attributed(source) === first) }
    print("repeated Markdown render ms", Date().timeIntervalSince(start) * 1000)
    let changed = MarkdownText.attributed(source + "\n\nNew paragraph")
    XCTAssertFalse(changed === first)
    XCTAssertTrue(changed.string.hasSuffix("New paragraph"))
  }

  func testListsHeadingsAndParagraphs() {
    let md = """
      Six videos, flipped through:

      - **Jared Isaacman interview** (10:04–10:06): talks
        about the ICPS.
      - Kurzgesagt
        * nested point
      1. first
      2) second
      ## Who's who
      Tim Dodd asks; Isaacman answers.
      """
    XCTAssertEqual(MarkdownText.blocks(md), [
      .paragraph("Six videos, flipped through:"),
      .item(marker: "•", depth: 0, text: "**Jared Isaacman interview** (10:04–10:06): talks about the ICPS."),
      .item(marker: "•", depth: 0, text: "Kurzgesagt"),
      .item(marker: "•", depth: 1, text: "nested point"),
      .item(marker: "1.", depth: 0, text: "first"),
      .item(marker: "2.", depth: 0, text: "second"),
      .heading("Who's who", level: 2),
      .paragraph("Tim Dodd asks; Isaacman answers."),
    ])
    XCTAssertEqual(MarkdownText.blocks("-not a list\n#hashtag"), [.paragraph("-not a list\n#hashtag")])
  }
}
