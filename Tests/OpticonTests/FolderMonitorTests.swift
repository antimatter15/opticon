import XCTest
@testable import Opticon

final class ExcludedFoldersTests: XCTestCase {
  func testNormalize() {
    XCTAssertEqual(ExcludedFolders.normalize("/Users/me/Taxes/"), "/Users/me/Taxes")
    // A symlinked folder and its target compare equal (Finder reports /private/tmp for /tmp).
    XCTAssertEqual(ExcludedFolders.normalize("/tmp"), ExcludedFolders.normalize("/private/tmp"))
    let sub = "/private/tmp/opticon-folder-test-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: sub, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: sub) }
    XCTAssertTrue(ExcludedFolders.contains(sub, folders: ["/tmp"]))
    XCTAssertEqual(ExcludedFolders.normalize("~/Taxes"), NSHomeDirectory() + "/Taxes")
    XCTAssertEqual(ExcludedFolders.normalize("/"), "/")
  }

  func testContainsFolderAndSubfolders() {
    let folders = ["/Users/me/Taxes"]
    XCTAssertTrue(ExcludedFolders.contains("/Users/me/Taxes", folders: folders))
    XCTAssertTrue(ExcludedFolders.contains("/Users/me/Taxes/", folders: folders))  // Finder's form
    XCTAssertTrue(ExcludedFolders.contains("/Users/me/Taxes/2025/W-2", folders: folders))
    XCTAssertTrue(ExcludedFolders.contains("/users/ME/taxes/2025", folders: folders))  // case-insensitive
    XCTAssertFalse(ExcludedFolders.contains("/Users/me/Taxes2", folders: folders))  // not a prefix match
    XCTAssertFalse(ExcludedFolders.contains("/Users/me", folders: folders))  // parent isn't excluded
    XCTAssertFalse(ExcludedFolders.contains(nil, folders: folders))
    XCTAssertFalse(ExcludedFolders.contains("/Users/me/Taxes", folders: []))
  }

  func testUnicodeForms() {
    let composed = "/Users/me/Caf\u{e9}"   // é
    let decomposed = "/Users/me/Cafe\u{301}"  // e + combining accent
    XCTAssertTrue(ExcludedFolders.contains(decomposed + "/x", folders: [composed]))
  }

  func testMatchNamesTheExcludedFolder() {
    let folders = ["/Users/me/Taxes", "/Users/me/Medical"]
    XCTAssertEqual(ExcludedFolders.match("/Users/me/Medical/2025/", folders: folders), "/Users/me/Medical")
    XCTAssertEqual(ExcludedFolders.match("/Users/me/Taxes", folders: folders), "/Users/me/Taxes")
    XCTAssertNil(ExcludedFolders.match("/Users/me/Photos/2025", folders: folders))  // same name elsewhere
    XCTAssertNil(ExcludedFolders.match(nil, folders: folders))  // Recents, searches: no folder
  }
}
