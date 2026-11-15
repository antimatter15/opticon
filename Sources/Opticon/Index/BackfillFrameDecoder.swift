import AVFoundation

/// Owned by the backfill queue. Call image under SegmentRewrites' lock: an image generator must
/// not read a video while it is being replaced, and its frame numbers belong to that version.
final class BackfillFrameDecoder {
  private var generators: [String: AVAssetImageGenerator] = [:]
  private var generation = -1

  func image(for frame: TextDatabase.PendingFrame, in folder: URL) -> CGImage? {
    let current = SegmentRewrites.generation
    if current != generation {
      generators.removeAll()
      generation = current
    }
    let url = folder.appendingPathComponent(frame.segmentPath)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let generator = generators[frame.segmentPath] ?? {
      let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
      g.requestedTimeToleranceBefore = .zero
      g.requestedTimeToleranceAfter = .zero
      if generators.count >= 4 { generators.removeAll() }
      generators[frame.segmentPath] = g
      return g
    }()
    return generator.imageNow(at: CMTime(value: CMTimeValue(frame.frameIndex), timescale: SegmentFormat.playbackFPS))
  }
}
