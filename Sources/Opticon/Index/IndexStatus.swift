import Foundation
import Combine

/// Thread-safe holder for the current TextIndexer and the OCR power policy, read from the
/// encode and OCR queues.
final class IndexerBox: @unchecked Sendable {
  private let lock = NSLock()
  private var _indexer: TextIndexer?
  private var enabled = true

  var indexer: TextIndexer? {
    get { lock.withLock { _indexer } }
    set { lock.withLock { _indexer = newValue } }
  }

  func setPolicy(enabled: Bool) {
    lock.withLock { self.enabled = enabled }
  }

  /// Full quality on power; on battery or in Low Power Mode, new frames get fast recognition
  /// (and are redone at full quality later) while the backlog waits.
  var mode: OCRMode {
    guard lock.withLock({ enabled }) else { return .off }
    if ProcessInfo.processInfo.isLowPowerModeEnabled || TextIndexer.onBattery { return .fast }
    return .accurate
  }
}

/// Numbers shown in Settings: index progress.
@MainActor
final class IndexStatus: ObservableObject {
  @Published var frames = 0
  @Published var pending = 0
  @Published var fast = 0
  @Published var texts = 0

  weak var indexer: TextIndexer?
  private var timer: Timer?

  func startPolling() {
    refresh()
    guard timer == nil else { return }
    let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshCounts() }
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  func stopPolling() {
    timer?.invalidate()
    timer = nil
  }

  func refresh() {
    refreshCounts()
  }

  private func refreshCounts() {
    guard let db = indexer?.db else { return }
    Task.detached(priority: .utility) {
      let s = db.stats()
      await MainActor.run {
        self.frames = s.frames
        self.pending = s.pending
        self.fast = s.fast
        self.texts = s.lines
      }
    }
  }
}
