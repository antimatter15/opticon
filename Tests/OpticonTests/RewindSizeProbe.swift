import XCTest
@testable import Opticon

/// A plain copy of Rewind's database to look at (what's in it, and how much room each part takes),
/// made as the importer makes its own: from a clone of the encrypted file and its write-ahead
/// log, which are only read.
///
///   OPTICON_REWIND_PLAIN=<a folder for the copy> swift test -c release -Xswiftc -enable-testing --filter RewindSizeProbe
///
/// The copy holds everything Rewind read on screen: it's to be deleted when it's been looked at.
final class RewindSizeProbe: XCTestCase {
  func testMakingAPlainCopyOfRewindsDatabase() throws {
    guard let out = ProcessInfo.processInfo.environment["OPTICON_REWIND_PLAIN"] else { throw XCTSkip("set OPTICON_REWIND_PLAIN") }
    let folder = URL(fileURLWithPath: out, isDirectory: true)
    let fm = FileManager.default
    try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let original = RewindImporter.defaultRewindFolder.appendingPathComponent("db-enc.sqlite3")
    let snapshot = folder.appendingPathComponent("snapshot.sqlite3"), log = folder.appendingPathComponent("snapshot.sqlite3-wal")
    let plain = folder.appendingPathComponent("rewind.sqlite3")
    for url in [snapshot, log, plain] { try? fm.removeItem(at: url) }
    func clone(_ from: URL, _ to: URL) throws {
      if clonefile(from.path, to.path, 0) != 0 { try fm.copyItem(at: from, to: to) }
    }
    try clone(original, snapshot)
    let originalLog = URL(fileURLWithPath: original.path + "-wal")
    if fm.fileExists(atPath: originalLog.path) { try clone(originalLog, log) }
    XCTAssertTrue(SQLCipher.isEncrypted(snapshot))
    let started = Date()
    let result = try SQLCipher.decrypt(database: snapshot, wal: fm.fileExists(atPath: log.path) ? log : nil, passphrase: RewindImporter.passphrase, to: plain)
    print(String(format: "a plain copy made in %.0f s; %d damaged pages", Date().timeIntervalSince(started), result.damaged))
    for url in [snapshot, log] { try? fm.removeItem(at: url) }
  }
}
