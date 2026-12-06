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

  func testTables() {
    let md = """
      Your slice:

      | Cap | Your share | If $12M |
      |---|:---:|--:|
      | $80M (about the last round) | 1.25% | **$150K** |
      | $40M | ~2.5% | ~$300K | extra |
      | `a|b` | x \\| y |
      After it.
      """
    XCTAssertEqual(MarkdownText.blocks(md), [
      .paragraph("Your slice:"),
      .table(header: ["Cap", "Your share", "If $12M"], alignments: [.left, .center, .right], rows: [
        ["$80M (about the last round)", "1.25%", "**$150K**"],
        ["$40M", "~2.5%", "~$300K"],
        ["`a|b`", "x | y", ""],
      ]),
      .paragraph("After it."),
    ])
    let text = MarkdownText.attributed(md)
    XCTAssertTrue(text.string.contains("$150K"))
    XCTAssertFalse(text.string.contains("|---"))
    // Its cells are in a table; the paragraph after isn't.
    let cell = (text.string as NSString).range(of: "1.25%").location
    let style = text.attribute(.paragraphStyle, at: cell, effectiveRange: nil) as? NSParagraphStyle
    XCTAssertTrue(style?.textBlocks.first is NSTextTableBlock)
    let after = (text.string as NSString).range(of: "After it.").location
    XCTAssertEqual((text.attribute(.paragraphStyle, at: after, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.count, 0)
    // A table last of all.
    XCTAssertTrue(MarkdownText.attributed("a | b\n--|--\n1 | 2").string.hasSuffix("2"))
  }

  /// A lone "~" means about; "~~" strikes through.
  func testTildes() {
    let text = MarkdownText.attributed("~$300K to ~$1.25M, ~~gone~~, `~x~`")
    XCTAssertEqual(text.string, "~$300K to ~$1.25M, gone, ~x~")
    let struck = (text.string as NSString).range(of: "gone").location
    XCTAssertNotNil(text.attribute(.strikethroughStyle, at: struck, effectiveRange: nil))
    XCTAssertNil(text.attribute(.strikethroughStyle, at: 2, effectiveRange: nil))
  }
}
