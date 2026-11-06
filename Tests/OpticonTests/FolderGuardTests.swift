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

  func testBlockedWindows() {
    let folders = ["/Users/me/Taxes"]
    let visible: [CGWindowID: String] = [1: "2025", 2: "Downloads", 3: "Recents", 4: "2025", 5: "2025"]
    let known: [CGWindowID: (title: String, folder: String?)] = [
      1: ("2025", "/Users/me/Taxes/2025"),
      2: ("Downloads", "/Users/me/Downloads"),
      3: ("Recents", nil),
      4: ("2025", "/Users/me/Photos/2025"),  // same name, different folder: recorded
      // 5: a window Finder didn't list (e.g. a tab) titled like an excluded one: left out
    ]
    XCTAssertEqual(FolderGuard.blocked(visible: visible, known: known, folders: folders), [1, 5])
    XCTAssertEqual(FolderGuard.blocked(visible: visible, known: known, folders: []), [])
  }
}
