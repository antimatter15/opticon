import Foundation
import Combine

/// Thread-safe holder for the current TextIndexer and the OCR power policy, read from the
/// encode and OCR queues.
final class IndexerBox: @unchecked Sendable {
  private let lock = NSLock()
  private var _indexer: TextIndexer?
  private var enabled = true
  private var onBattery = Settings.BatteryReading.wait

  var indexer: TextIndexer? {
    get { lock.withLock { _indexer } }
    set { lock.withLock { _indexer = newValue } }
  }

  func setPolicy(enabled: Bool, onBattery: Settings.BatteryReading) {
    lock.withLock {
      self.enabled = enabled
      self.onBattery = onBattery
    }
  }

  /// Full quality on power. On battery or in Low Power Mode, as Settings says: the same; or new frames
  /// get fast recognition (redone at full quality later) while the backlog waits; or nothing is read.
  var mode: OCRMode {
    let (enabled, onBattery) = lock.withLock { (self.enabled, self.onBattery) }
    guard enabled else { return .off }
    guard ProcessInfo.processInfo.isLowPowerModeEnabled || PowerSource.isOnBattery() else { return .accurate }
    switch onBattery {
    case .full: return .accurate
    case .quick: return .fast
    case .wait: return .waiting
    }
  }
}

/// Numbers shown in Settings: index progress.
@MainActor
final class IndexStatus: ObservableObject {
  @Published var frames = 0
  @Published var pending = 0
  @Published var fast = 0

  weak var indexer: TextIndexer?
  private var timer: Timer?

  func startPolling() {
    refreshCounts()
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

  private func refreshCounts() {
    guard let db = indexer?.db else { return }
    Task.detached(priority: .utility) {
      let s = db.stats(includingLines: false)
      await MainActor.run {
        self.frames = s.frames
        self.pending = s.pending
        self.fast = s.fast
      }
    }
  }
}
