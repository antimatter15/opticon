import XCTest
@testable import Opticon

/// Numbers in captions as they'd be written, not as the recognizer spells them out in digits.
final class SpokenNumbersTests: XCTestCase {
  func testPluralsWrittenOut() {
    XCTAssertEqual(SpokenNumbers.tidy("Imagine this happening across 1000000000s of words."), "Imagine this happening across billions of words.")
    XCTAssertEqual(SpokenNumbers.tidy("you can run 1000s of them"), "you can run thousands of them")
    XCTAssertEqual(SpokenNumbers.tidy("100s of people"), "hundreds of people")
    XCTAssertEqual(SpokenNumbers.tidy("100000s of rows"), "hundreds of thousands of rows")
    XCTAssertEqual(SpokenNumbers.tidy("10000000s of users"), "tens of millions of users")
    XCTAssertEqual(SpokenNumbers.tidy("1000000s."), "millions.")
    XCTAssertEqual(SpokenNumbers.tidy("10s of dollars"), "tens of dollars")
  }

  func testDecadesCenturiesAndSmallNumbersStay() {
    for kept in ["back in the 90s", "the 1800s", "the 2000s", "in the 10s", "a 670 credit card", "2 tokens", "5'10", "at 19:30",
                 "3.14159", "version 1.10000", "H2C", "1st", "3rd"] {
      XCTAssertEqual(SpokenNumbers.tidy(kept), kept)
    }
  }

  func testLargeNumbers() {
    XCTAssertEqual(SpokenNumbers.tidy("it cost 3000000 dollars"), "it cost 3 million dollars")
    XCTAssertEqual(SpokenNumbers.tidy("1000000000 parameters"), "1 billion parameters")
    XCTAssertEqual(SpokenNumbers.tidy("$25000000"), "$25 million")
    XCTAssertEqual(SpokenNumbers.tidy("about 25000 people"), "about 25,000 people")
    XCTAssertEqual(SpokenNumbers.tidy("1234567 rows"), "1,234,567 rows")
    XCTAssertEqual(SpokenNumbers.tidy("1500000 rows"), "1,500,000 rows")
  }
}
