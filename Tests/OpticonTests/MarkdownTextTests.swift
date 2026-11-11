import XCTest
@testable import Opticon

final class MarkdownTextTests: XCTestCase {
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
