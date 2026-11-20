import XCTest
@testable import Opticon

final class AXMergeTests: XCTestCase {
  typealias Box = TextDatabase.TextBox
  func box(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 0.3, _ h: CGFloat = 0.02) -> Box {
    Box(text: t, rect: CGRect(x: x, y: y, width: w, height: h))
  }

  func testRepeatedParagraphMergeBenchmark() {
    let paragraph = Array(repeating: "The quick brown fox jumps over the lazy dog.", count: 15).joined(separator: " ")
    let ax = [AXTextItem(text: paragraph, rect: CGRect(x: 0, y: 0, width: 1, height: 1))]
    let ocr = (0..<15).map { box("The quick brovvn fox jumps over the lazy dog.", 0.1, Double($0) * 0.04) }
    let start = Date()
    let cache = TextMergeCache()
    let expected = TextMerger.merge(ocr: ocr, ax: ax).boxes
    for _ in 0..<20 { XCTAssertEqual(cache.merge(ocr, ax), expected) }
    XCTAssertEqual(cache.merges, 1)
    print("repeated merge cached ms", Date().timeIntervalSince(start) * 1000)
    let moved = [AXTextItem(text: paragraph, rect: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1))]
    XCTAssertEqual(cache.merge(ocr, moved), TextMerger.merge(ocr: ocr, ax: moved).boxes)
    XCTAssertEqual(cache.merges, 2)
    let changed = [box("Different OCR text", 0.1, 0.1)]
    XCTAssertEqual(cache.merge(changed, moved), TextMerger.merge(ocr: changed, ax: moved).boxes)
    XCTAssertEqual(cache.merges, 3)
  }

  func testCachedMergeStillAppliesChangedPrivacySettings() {
    let original = TextIndexer.scrubKinds
    defer { TextIndexer.scrubKinds = original }
    let cache = TextMergeCache()
    let lines = [box("sk-proj-AbCdEfGhIjKlMnOpQrStUvWx1234", 0.1, 0.1)]
    TextIndexer.scrubKinds = []
    XCTAssertEqual(TextIndexer.merged(lines, [], cache: cache), lines)
    TextIndexer.scrubKinds = .secrets
    XCTAssertEqual(TextIndexer.merged(lines, [], cache: cache).map(\.text), ["[REDACTED]"])
    XCTAssertEqual(cache.merges, 1)
  }

  func testSingleLineAXTextReplacesOCRMisread() {
    let ocr = [box("Quarterlv revenue rnodel", 0.1, 0.1)]
    let ax = [AXTextItem(text: "Quarterly revenue model", rect: CGRect(x: 0.09, y: 0.095, width: 0.32, height: 0.03))]
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    XCTAssertEqual(r.boxes.map(\.text), ["Quarterly revenue model"])
    XCTAssertEqual(r.boxes[0].rect, ocr[0].rect)   // OCR's line geometry is kept
    XCTAssertEqual(r.replaced, 1)
  }

  func testParagraphIsSplitAcrossOCRLines() {
    // One AX paragraph covering three OCR lines; each line gets its exact part of the paragraph.
    let para = "The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs. How vexingly quick daft zebras jump!"
    let ax = [AXTextItem(text: para, rect: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.08))]
    let ocr = [box("The quick brovvn fox jumps over the", 0.1, 0.205, 0.45),
               box("lazy dog. Pack my box with five dozen", 0.1, 0.23, 0.45),
               box("liquor jugs. How vexinglv quick daft zebras jump!", 0.1, 0.255, 0.45)]
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    XCTAssertEqual(r.boxes.map(\.text), ["The quick brown fox jumps over the",
                                         "lazy dog. Pack my box with five dozen",
                                         "liquor jugs. How vexingly quick daft zebras jump!"])
    XCTAssertEqual(r.replaced, 2)
    XCTAssertEqual(r.added, 0)  // the paragraph itself isn't added again
  }

  func testDifferentButSimilarStringIsNotTakenForTheLine() {
    // An element holding a shortened version of a command must not replace the command itself.
    let ocr = [box("date +sT; until [ $(wc -l < /tmp/log) -gt 3 ]; do sleep 1; done", 0.1, 0.4, 0.6)]
    let ax = [AXTextItem(text: "date +sT; until $(wc /tmp/log)", rect: CGRect(x: 0.095, y: 0.395, width: 0.61, height: 0.03))]
    XCTAssertEqual(TextMerger.merge(ocr: ocr, ax: ax).boxes.map(\.text), [ocr[0].text])
  }

  func testUnrelatedAXTextDoesntReplace() {
    let ocr = [box("Invoice #4521", 0.1, 0.1)]
    let ax = [AXTextItem(text: "Settings", rect: CGRect(x: 0.09, y: 0.095, width: 0.32, height: 0.03))]
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    XCTAssertEqual(r.boxes.first?.text, "Invoice #4521")
    XCTAssertEqual(r.replaced, 0)
  }

  func testMissedTextIsAddedButRedundantTextIsNot() {
    let ocr = [box("File Edit View", 0.0, 0.0, 0.2, 0.02)]
    let ax = [AXTextItem(text: "Edit", rect: CGRect(x: 0.05, y: 0.0, width: 0.03, height: 0.02)),        // inside OCR's line
              AXTextItem(text: "Low contrast label", rect: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.02))]  // OCR missed it
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    XCTAssertEqual(r.boxes.map(\.text), ["File Edit View", "Low contrast label"])
    XCTAssertEqual(r.added, 1)
  }

  func testLabelsCorrectButAreNeverAdded() {
    // "Back" is an icon-only button's label: not on screen as text, so not added.
    let ax = [AXTextItem(text: "Back", rect: CGRect(x: 0.0, y: 0.07, width: 0.02, height: 0.03), isLabel: true)]
    XCTAssertTrue(TextMerger.merge(ocr: [], ax: ax).boxes.isEmpty)
    // …but a label matching what OCR read still corrects it.
    let ocr = [box("Instal1 and Relaunch", 0.88, 0.34, 0.08, 0.02)]
    let fix = [AXTextItem(text: "Install and Relaunch", rect: CGRect(x: 0.87, y: 0.335, width: 0.09, height: 0.025), isLabel: true)]
    XCTAssertEqual(TextMerger.merge(ocr: ocr, ax: fix).boxes.map(\.text), ["Install and Relaunch"])
  }

  /// What a library's frames showed (OCR against Accessibility, Chrome): a text element's text is taken where it's
  /// about as long as what OCR read, even when OCR read it quite differently.
  func testTextElementWinsWhereItIsTheSameLength() {
    let ocr = [box("AII", 0.72, 0.93, 0.02, 0.02)]
    let ax = [AXTextItem(text: "All", rect: CGRect(x: 0.715, y: 0.925, width: 0.03, height: 0.03))]
    XCTAssertEqual(TextMerger.merge(ocr: ocr, ax: ax).boxes.map(\.text), ["All"])
  }

  /// A tab's label is its whole title while the tab shows its start: the label corrects what was seen and strips
  /// what an icon beside it was read as, but never adds what wasn't seen.
  func testLabelsCleanUpButDontExtendWhatWasSeen() {
    func merged(_ text: String, _ label: String) -> String {
      let ocr = [box(text, 0.3, 0.01, 0.06, 0.02)]
      let ax = [AXTextItem(text: label, rect: CGRect(x: 0.29, y: 0.0, width: 0.08, height: 0.04), isLabel: true)]
      return TextMerger.merge(ocr: ocr, ax: ax).boxes.first?.text ?? ""
    }
    XCTAssertEqual(merged("• optico", "opticon/CHANGELOG.md at main · antimatter15/opticon"), "optico")
    XCTAssertEqual(merged("W Form S", "Form Studio | Formlabs"), "Form S")
    XCTAssertEqual(merged("Hackel", "Hacker News"), "Hacker")
    XCTAssertEqual(merged("Your C", "Your Orders"), "Your O")
    XCTAssertEqual(merged("- Create", "Create"), "Create")
    XCTAssertEqual(merged("New Chrome available :", "New Chrome available"), "New Chrome available")
    XCTAssertEqual(merged("•(88)3", "(88) 3D DRAM"), "(88) 3")
    XCTAssertEqual(merged("1 (11) Sa", "(11) Sessions"), "(11) Se")
    XCTAssertEqual(merged("Invoice", "Settings"), "Invoice", "not that label")
  }

  func testLiveNumbersKeepWhatWasOnScreen() {
    let ocr = [box("6m 41.6s", 0.5, 0.5, 0.05, 0.02)]
    let ax = [AXTextItem(text: "6m 43.7s", rect: CGRect(x: 0.495, y: 0.495, width: 0.06, height: 0.03))]
    XCTAssertEqual(TextMerger.merge(ocr: ocr, ax: ax).boxes.map(\.text), ["6m 41.6s"])
    // A real misread that also has digits is still fixed.
    let ocr2 = [box("Snow 126 more..", 0.5, 0.5, 0.1, 0.02)]
    let ax2 = [AXTextItem(text: "Show 126 more…", rect: CGRect(x: 0.495, y: 0.495, width: 0.11, height: 0.03))]
    XCTAssertEqual(TextMerger.merge(ocr: ocr2, ax: ax2).boxes.map(\.text), ["Show 126 more…"])
  }

  func testTruncatedLineGetsTheFullTextOnceAndNothingIsAddedAgain() {
    let full = "You're the assistant behind Tinkertreat, an audio app someone listens to through AirPods."
    let ocr = [box("You're the assistant behind Tinkertrea...", 0.1, 0.3, 0.3, 0.02)]
    let ax = [AXTextItem(text: full, rect: CGRect(x: 0.1, y: 0.295, width: 0.3, height: 0.03))]
    let r = TextMerger.merge(ocr: ocr, ax: ax)
    XCTAssertEqual(r.boxes.map(\.text), [full])
    XCTAssertEqual(r.added, 0)
  }

  func testKeepsWordsTheElementLeavesOutButDropsGlyphs() {
    XCTAssertEqual(TextMerger.keepingSurroundingWords(ocr: "@sol what does this do", replacement: "what does this do"),
                   "@sol what does this do")
    XCTAssertEqual(TextMerger.keepingSurroundingWords(ocr: "• Paprika", replacement: "Paprika"), "Paprika")
    XCTAssertEqual(TextMerger.keepingSurroundingWords(ocr: "~ pupper • ~/thermal-printer/qu...", replacement: "pupper · ~/thermal-printer/queue"),
                   "pupper · ~/thermal-printer/queue")
    XCTAssertEqual(TextMerger.keepingSurroundingWords(ocr: "Snow 126 more", replacement: "Show 126 more"), "Show 126 more")
    XCTAssertEqual(TextMerger.keepingSurroundingWords(ocr: "1° (29) Ses", replacement: "(29) Sessions"), "(29) Sessions")
  }

  func testAlignmentHandlesWordBoundaries() {
    XCTAssertEqual(TextMerger.alignedSubstring(of: "over the lazy", in: "jumps over the lazy dog"), "over the lazy")
    XCTAssertEqual(TextMerger.alignedSubstring(of: "ver the laz", in: "jumps over the lazy dog"), "over the lazy")
    XCTAssertNil(TextMerger.alignedSubstring(of: "completely different", in: "jumps over the lazy dog"))
  }
}

extension AXMergeTests {
  func testChangingCounterReusesParagraphAlignmentsAndRechecksGeometry() {
    let lines = (0..<60).map { "Document line \($0): The quick brown fox jumps over the lazy dog." }
    let paragraph = lines.joined(separator: " ")
    let ocr = lines.enumerated().map { i, text in
      box(text.replacingOccurrences(of: "brown", with: "brovvn"), 0.1, 0.01 + Double(i) * 0.012, 0.6, 0.01)
    }
    let para = AXTextItem(text: paragraph, rect: CGRect(x: 0.05, y: 0, width: 0.7, height: 0.8))
    let cache = TextMergeCache()
    func inputs(_ n: Int) -> [AXTextItem] {
      [para, AXTextItem(text: "Counter \(n)", rect: CGRect(x: 0.85, y: 0.9, width: 0.1, height: 0.04))]
    }
    XCTAssertTrue(cache.merge(ocr, inputs(0)) == TextMerger.merge(ocr: ocr, ax: inputs(0)).boxes)
    let computations = cache.alignmentComputations
    let start = Date()
    for i in 1...10 {
      let result = cache.merge(ocr, inputs(i))
      XCTAssertTrue(Array(result.prefix(60)).map(\.text) == lines)
      XCTAssertEqual(result.last?.text, "Counter \(i)")
    }
    print("ten changing-counter merges with sixty distinct lines ms", Date().timeIntervalSince(start) * 1000)
    XCTAssertEqual(cache.alignmentComputations, computations)
    var moved = para
    moved = AXTextItem(text: moved.text, rect: CGRect(x: 0.8, y: 0, width: 0.1, height: 0.8))
    XCTAssertTrue(cache.merge(ocr, [moved]) == TextMerger.merge(ocr: ocr, ax: [moved]).boxes)
    // New paragraph contents and a new OCR line must not reuse stale corrections.
    let changed = AXTextItem(text: paragraph.replacingOccurrences(of: "brown", with: "green"), rect: para.rect)
    var editedOCR = ocr
    editedOCR[0] = box("A completely different line", 0.1, 0.01, 0.6, 0.01)
    XCTAssertTrue(cache.merge(editedOCR, [changed]) == TextMerger.merge(ocr: editedOCR, ax: [changed]).boxes)
    XCTAssertGreaterThan(cache.alignmentComputations, computations)
  }

  func testAlignmentCacheRetainsMissesAndPreservesUnicodeAndCandidateOrder() {
    let cache = TextMergeCache()
    let ocr = [box("Café naïve résumé", 0.1, 0.1), box("completely unrelated words", 0.1, 0.15)]
    let a = AXTextItem(text: "Café naïve résumé and the rest of this paragraph", rect: CGRect(x: 0, y: 0, width: 0.8, height: 0.8))
    let b = AXTextItem(text: "Coffee naive resumes in another paragraph", rect: a.rect)
    for items in [[a, b], [b, a], [a], [a]] {
      XCTAssertTrue(cache.merge(ocr, items) == TextMerger.merge(ocr: ocr, ax: items).boxes)
    }
    let before = cache.alignmentComputations
    let unrelated = AXTextItem(text: "New counter", rect: CGRect(x: 0.85, y: 0.9, width: 0.1, height: 0.05))
    XCTAssertTrue(cache.merge(ocr, [a, unrelated]) == TextMerger.merge(ocr: ocr, ax: [a, unrelated]).boxes)
    XCTAssertEqual(cache.alignmentComputations, before, "failed matches are cached too")
  }
}
