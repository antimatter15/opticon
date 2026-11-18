import CommonCrypto
import Foundation

/// Reads a SQLCipher 4 database (Rewind's `db-enc.sqlite3`) by writing a decrypted copy that plain
/// SQLite opens. Nothing but CommonCrypto is needed: SQLCipher encrypts each 4096-byte page on its
/// own (AES-256-CBC, with the page's IV and an HMAC-SHA512 of it in the last 80 bytes), and the key
/// comes from the passphrase and the 16 bytes of salt the file starts with (PBKDF2-HMAC-SHA512,
/// 256,000 rounds). The copy keeps those 80 bytes per page as reserved space (zeroed), as the file's
/// own header says, so every page stays where it was.
///
/// Pages still in the write-ahead log (`-wal`) are encrypted the same way; the committed ones are
/// written over the copy's, which is what a checkpoint would have done.
enum SQLCipher {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  struct Result {
    /// Pages in the decrypted copy.
    var pages = 0
    /// Pages taken from the write-ahead log.
    var walPages = 0
    /// Pages whose HMAC didn't match (damaged; written as zeros). 0 for a sound file.
    var damaged = 0
  }

  static let pageSize = 4096
  private static let reserve = 80, ivSize = 16, macSize = 64, saltSize = 16
  /// The page at the 1 GB mark, which SQLite keeps for file locks and never writes: nothing to decrypt.
  private static let lockPage = 0x4000_0000 / pageSize + 1
  private static let header = Array("SQLite format 3\0".utf8)

  private struct Keys {
    var cipher: [UInt8]
    var hmac: [UInt8]
  }

  /// The salt a database file starts with, or nil if it's a plain SQLite file (or unreadable).
  static func isEncrypted(_ database: URL) -> Bool {
    guard let f = try? FileHandle(forReadingFrom: database), let start = try? f.read(upToCount: 16), start.count == 16
    else { return false }
    return Array(start) != header
  }

  /// Whether `passphrase` opens `database` (its first page's HMAC matches).
  static func opens(_ database: URL, passphrase: String) -> Bool {
    let fd = open(database.path, O_RDONLY)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var page = [UInt8](repeating: 0, count: pageSize)
    guard pread(fd, &page, pageSize, 0) == pageSize, let keys = keys(passphrase, salt: Array(page[0..<saltSize])) else { return false }
    var out = [UInt8](repeating: 0, count: pageSize)
    return decryptPage(page, into: &out, number: 1, keys: keys)
  }

  /// Writes a decrypted copy of `database` (and of what its `wal` has committed) to `output`,
  /// readable only by the user. `progress` is called with 0…1 now and then.
  @discardableResult
  static func decrypt(database: URL, wal: URL?, passphrase: String, to output: URL,
                      progress: ((Double) -> Void)? = nil) throws -> Result {
    let source = open(database.path, O_RDONLY)
    guard source >= 0 else { throw Failure(description: "can't open \(database.path)") }
    defer { close(source) }
    var info = stat()
    guard fstat(source, &info) == 0, info.st_size >= off_t(pageSize) else { throw Failure(description: "\(database.lastPathComponent) is empty") }
    let pageCount = Int(info.st_size) / pageSize

    var first = [UInt8](repeating: 0, count: pageSize)
    guard pread(source, &first, pageSize, 0) == pageSize else { throw Failure(description: "can't read \(database.lastPathComponent)") }
    guard let keys = keys(passphrase, salt: Array(first[0..<saltSize])) else { throw Failure(description: "key derivation failed") }
    var check = [UInt8](repeating: 0, count: pageSize)
    guard decryptPage(first, into: &check, number: 1, keys: keys) else {
      throw Failure(description: "the passphrase doesn't open \(database.lastPathComponent) (or it isn't a SQLCipher 4 database)")
    }

    let dest = open(output.path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
    guard dest >= 0 else { throw Failure(description: "can't write \(output.path)") }
    defer { close(dest) }

    var result = Result(pages: pageCount)
    // A batch of pages at a time, decrypted on every core.
    let batch = 4096
    let workers = max(1, ProcessInfo.processInfo.activeProcessorCount)
    let input = UnsafeMutableRawPointer.allocate(byteCount: batch * pageSize, alignment: 16384)
    let plain = UnsafeMutableRawPointer.allocate(byteCount: batch * pageSize, alignment: 16384)
    defer {
      input.deallocate()
      plain.deallocate()
    }
    let damaged = Counter()
    var page = 0
    while page < pageCount {
      let n = min(batch, pageCount - page)
      let bytes = n * pageSize
      guard pread(source, input, bytes, off_t(page * pageSize)) == bytes else {
        throw Failure(description: "read failed at page \(page + 1) of \(database.lastPathComponent)")
      }
      let base = page
      // (The pointers are only read and written at each worker's own pages.)
      nonisolated(unsafe) let from = input, to = plain
      DispatchQueue.concurrentPerform(iterations: workers) { w in
        var i = w
        while i < n {
          let number = base + i + 1
          let ok = number != lockPage
            && decryptPage(UnsafeRawBufferPointer(start: from + i * pageSize, count: pageSize),
                           into: UnsafeMutableRawBufferPointer(start: to + i * pageSize, count: pageSize),
                           number: UInt32(number), keys: keys)
          if !ok {
            memset(to + i * pageSize, 0, pageSize)
            if number != lockPage { damaged.add() }
          }
          i += workers
        }
      }
      guard pwrite(dest, plain, bytes, off_t(page * pageSize)) == bytes else {
        throw Failure(description: "write failed (disk full?) at \(output.path)")
      }
      page += n
      progress?(Double(page) / Double(pageCount))
    }
    result.damaged = damaged.value

    if let wal, FileManager.default.fileExists(atPath: wal.path) {
      let applied = try applyWAL(wal, to: dest, keys: keys)
      result.walPages = applied.pages
      result.damaged += applied.damaged
      if let size = applied.databasePages {
        result.pages = size
        ftruncate(dest, off_t(size * pageSize))
      }
    }
    // The copy has its log's pages in it and no log of its own: say so in its header (bytes 18 and 19:
    // 2 means "has a write-ahead log", which would make SQLite look for one before reading).
    var legacy: [UInt8] = [1, 1]
    guard pwrite(dest, &legacy, 2, 18) == 2 else { throw Failure(description: "write failed at \(output.path)") }
    return result
  }

  // MARK: Pages

  private static func keys(_ passphrase: String, salt: [UInt8]) -> Keys? {
    var cipher = [UInt8](repeating: 0, count: 32)
    let phrase = Array(passphrase.utf8)
    let made = phrase.withUnsafeBufferPointer { p in
      p.withMemoryRebound(to: CChar.self) { chars in
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars.baseAddress, chars.count, salt, salt.count,
                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 256_000, &cipher, cipher.count)
      }
    }
    guard made == kCCSuccess else { return nil }
    // The HMAC key: two rounds over the cipher key, with every salt byte flipped by 0x3a.
    let macSalt = salt.map { $0 ^ 0x3a }
    var mac = [UInt8](repeating: 0, count: 32)
    let made2 = cipher.withUnsafeBufferPointer { p in
      p.withMemoryRebound(to: CChar.self) { chars in
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars.baseAddress, chars.count, macSalt, macSalt.count,
                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 2, &mac, mac.count)
      }
    }
    guard made2 == kCCSuccess else { return nil }
    return Keys(cipher: cipher, hmac: mac)
  }

  private static func decryptPage(_ page: [UInt8], into out: inout [UInt8], number: UInt32, keys: Keys) -> Bool {
    page.withUnsafeBytes { p in out.withUnsafeMutableBytes { o in decryptPage(p, into: o, number: number, keys: keys) } }
  }

  /// One page, decrypted into `out` (both `pageSize` long). False if its HMAC doesn't match.
  /// Page 1 starts with the salt in place of SQLite's header, which is put back.
  private static func decryptPage(_ page: UnsafeRawBufferPointer, into out: UnsafeMutableRawBufferPointer,
                                  number: UInt32, keys: Keys) -> Bool {
    guard let p = page.baseAddress, let o = out.baseAddress else { return false }
    let skip = number == 1 ? saltSize : 0
    let size = pageSize - reserve - skip  // the encrypted bytes
    let iv = p + skip + size
    var mac = [UInt8](repeating: 0, count: macSize)
    var context = CCHmacContext()
    CCHmacInit(&context, CCHmacAlgorithm(kCCHmacAlgSHA512), keys.hmac, keys.hmac.count)
    CCHmacUpdate(&context, p + skip, size + ivSize)
    var le = number.littleEndian
    CCHmacUpdate(&context, &le, 4)
    CCHmacFinal(&context, &mac)
    guard memcmp(mac, iv + ivSize, macSize) == 0 else { return false }
    var moved = 0
    let status = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0, keys.cipher, keys.cipher.count,
                         iv, p + skip, size, o + skip, size, &moved)
    guard status == kCCSuccess, moved == size else { return false }
    if number == 1 { memcpy(o, header, saltSize) }
    memset(o + pageSize - reserve, 0, reserve)
    return true
  }

  // MARK: Write-ahead log

  /// Writes the log's committed pages over the decrypted copy's, in order. A frame counts while its
  /// salts are the log's own and its running checksum holds (what SQLite itself goes by); frames after
  /// the last commit are left out.
  private static func applyWAL(_ wal: URL, to dest: Int32, keys: Keys) throws -> (pages: Int, damaged: Int, databasePages: Int?) {
    let fd = open(wal.path, O_RDONLY)
    guard fd >= 0 else { return (0, 0, nil) }
    defer { close(fd) }
    var head = [UInt8](repeating: 0, count: 32)
    guard pread(fd, &head, 32, 0) == 32 else { return (0, 0, nil) }
    func be(_ b: [UInt8], _ at: Int) -> UInt32 {
      UInt32(b[at]) << 24 | UInt32(b[at + 1]) << 16 | UInt32(b[at + 2]) << 8 | UInt32(b[at + 3])
    }
    let magic = be(head, 0)
    guard magic == 0x377f_0682 || magic == 0x377f_0683, Int(be(head, 8)) == pageSize else { return (0, 0, nil) }
    let bigEndianSums = magic == 0x377f_0683
    let salt1 = be(head, 16), salt2 = be(head, 20)

    var s0: UInt32 = 0, s1: UInt32 = 0
    func sum(_ bytes: UnsafeRawBufferPointer) {
      var i = 0
      while i + 8 <= bytes.count {
        let a = bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self), b = bytes.loadUnaligned(fromByteOffset: i + 4, as: UInt32.self)
        s0 = s0 &+ (bigEndianSums ? a.bigEndian : a.littleEndian) &+ s1
        s1 = s1 &+ (bigEndianSums ? b.bigEndian : b.littleEndian) &+ s0
        i += 8
      }
    }
    head.withUnsafeBytes { sum(UnsafeRawBufferPointer(rebasing: $0[0..<24])) }
    guard s0 == be(head, 24), s1 == be(head, 28) else { return (0, 0, nil) }

    let frameSize = 24 + pageSize
    var frame = [UInt8](repeating: 0, count: frameSize)
    var plain = [UInt8](repeating: 0, count: pageSize)
    var pending: [(number: UInt32, offset: off_t)] = []  // this transaction's pages, by where they are in the log
    var applied = 0, damaged = 0
    var databasePages: Int?
    var offset: off_t = 32
    while pread(fd, &frame, frameSize, offset) == frameSize {
      let number = be(frame, 0), commit = be(frame, 4)
      guard number > 0, be(frame, 8) == salt1, be(frame, 12) == salt2 else { break }
      frame.withUnsafeBytes {
        sum(UnsafeRawBufferPointer(rebasing: $0[0..<8]))
        sum(UnsafeRawBufferPointer(rebasing: $0[24...]))
      }
      guard s0 == be(frame, 16), s1 == be(frame, 20) else { break }
      pending.append((number, offset + 24))
      if commit != 0 {
        for p in pending {
          guard pread(fd, &frame, pageSize, p.offset) == pageSize else { continue }
          if decryptPage(frame, into: &plain, number: p.number, keys: keys) {
            guard pwrite(dest, plain, pageSize, off_t(Int(p.number) - 1) * off_t(pageSize)) == pageSize else {
              throw Failure(description: "write failed (disk full?)")
            }
            applied += 1
          } else {
            damaged += 1
          }
        }
        pending.removeAll(keepingCapacity: true)
        databasePages = Int(commit)
      }
      offset += off_t(frameSize)
    }
    return (applied, damaged, databasePages)
  }

  private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
  }
}
