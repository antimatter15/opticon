import Foundation

/// Backpressure on the encode queue, before handing another screenshot to the disk worker.
/// An oversized frame can run alone. Already recorded frames are never dropped by this budget.
final class PendingImageBudget: @unchecked Sendable {
  private let condition = NSCondition()
  private let limit: Int
  private var bytes = 0
  private var cancelled = false

  init(limit: Int = 64 * 1024 * 1024) { precondition(limit > 0); self.limit = limit }
  var pendingBytes: Int { condition.lock(); defer { condition.unlock() }; return bytes }

  func acquire(_ cost: Int) -> Bool {
    condition.lock()
    defer { condition.unlock() }
    while !cancelled && bytes > 0 && cost > limit - bytes { condition.wait() }
    guard !cancelled else { return false }
    bytes += cost
    return true
  }
  func release(_ cost: Int) {
    condition.lock()
    bytes -= cost
    condition.broadcast()
    condition.unlock()
  }
  func cancel() { condition.lock(); cancelled = true; condition.broadcast(); condition.unlock() }
  func resume() { condition.lock(); cancelled = false; condition.unlock() }
}

/// Disk inventory with a one-time recovery scan and an oldest-first heap. Only completed files
/// are published. The lock covers inventory and short file operations, never HEIC encoding or OCR.
final class OCRSpillFiles: @unchecked Sendable {
  struct Entry {
    let name: String
    let frame: (id: Int64, time: TimeInterval)?
    init(name: String) {
      self.name = name
      let parts = name.dropLast(5).split(separator: "-") // .heic
      if parts.count == 2, let id = Int64(parts[0]), let ms = Int64(parts[1]) {
        frame = (id, Double(ms) / 1000)
      } else { frame = nil }
    }
    static func before(_ a: Entry, _ b: Entry) -> Bool {
      let x = a.frame?.id ?? 0, y = b.frame?.id ?? 0
      return x == y ? a.name < b.name : x < y
    }
    var sidecar: String { String(name.dropLast(5)) + ".axtext.json" }
  }
  let folder: URL
  private let lock = NSLock()
  private var loaded = false
  private var heap: [Entry] = []
  private var inFlight: Set<String> = []
  private var known: Set<String> = []
  private(set) var scans = 0

  init(folder: URL) { self.folder = folder }
  var count: Int { lock.withLock { load(); return known.count } }

  private func load() {
    guard !loaded else { return }
    do {
      let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      heap = names.filter { $0.hasSuffix(".heic") && !inFlight.contains($0) }.map { Entry(name: $0) }
      known = Set(heap.map(\.name)).union(inFlight)
      if heap.count > 1 { for i in stride(from: heap.count / 2 - 1, through: 0, by: -1) { siftDown(i) } }
      loaded = true
      scans += 1
    } catch CocoaError.fileReadNoSuchFile {
      loaded = true // First spill creates the folder and publishes itself.
    } catch { /* Unavailable volume: retry the scan later. */ }
  }

  /// Called after stale-file cleanup. A file currently being read must not be handed out twice.
  func reload() {
    lock.withLock { loaded = false; heap.removeAll(); known = inFlight }
  }

  func publish(_ temporary: URL, as name: String) throws {
    try lock.withLock {
      load()
      try FileManager.default.moveItem(at: temporary, to: folder.appendingPathComponent(name))
      guard known.insert(name).inserted else { return }
      heap.append(Entry(name: name))
      var i = heap.count - 1
      while i > 0 {
        let p = (i - 1) / 2
        guard Entry.before(heap[i], heap[p]) else { break }
        heap.swapAt(i, p)
        i = p
      }
    }
  }

  func take() -> Entry? {
    lock.withLock {
      load()
      guard !heap.isEmpty else { return nil }
      let entry = heap[0], last = heap.removeLast()
      if !heap.isEmpty { heap[0] = last; siftDown(0) }
      inFlight.insert(entry.name)
      return entry
    }
  }

  func remove(_ entry: Entry) {
    lock.withLock {
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(entry.name))
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(entry.sidecar))
      inFlight.remove(entry.name)
      known.remove(entry.name)
    }
  }

  private func siftDown(_ start: Int) {
    var i = start
    while i * 2 + 1 < heap.count {
      var child = i * 2 + 1
      if child + 1 < heap.count, Entry.before(heap[child + 1], heap[child]) { child += 1 }
      guard Entry.before(heap[child], heap[i]) else { return }
      heap.swapAt(i, child)
      i = child
    }
  }
}
