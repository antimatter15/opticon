import CoreGraphics

/// Owned by the live OCR queue. Displays with identical pixel dimensions still show different
/// content; their OCR and merged-text histories must stay separate. Keep only four recent displays.
final class DisplayTextCache {
  struct Key: Equatable {
    let displayID: String?
    let width: Int
    let height: Int
  }
  final class State {
    let engine = TileOCREngine()
    let merge = TextMergeCache()
  }
  private var recent: [(key: Key, state: State)] = []

  func state(for key: Key) -> State {
    if let i = recent.firstIndex(where: { $0.key == key }) {
      let entry = recent.remove(at: i)
      recent.append(entry)
      return entry.state
    }
    // A resolution change replaces that display's old buffers instead of retaining both sizes.
    recent.removeAll { $0.key.displayID == key.displayID }
    if recent.count == 4 { recent.removeFirst() }
    let state = State()
    recent.append((key, state))
    return state
  }
}
