import Foundation
@testable import Opticon

// Conveniences only the tests use.

extension TextDatabase {
  /// Search results alone (the app takes results and timeline ranges together, from `searchAll`).
  func search(_ raw: String, limit: Int = 300) -> [SearchHit] { searchAll(raw, limit: limit).hits }

  /// When the query was on screen (screen text or app/window/URL).
  func matchingRanges(_ raw: String) -> [ClosedRange<TimeInterval>] { searchAll(raw).ranges }
}

extension SpeakerDiarizer {
  /// The speakers in a chunk of 16 kHz mono audio, or nil if the models aren't available.
  func diarize(_ samples: [Float]) -> Result? { analyze(samples).map { Self.combine($0) } }
}

extension OpticonLink {
  /// The link for a moment (and region), as `parse` reads it.
  var url: URL {
    var c = URLComponents()
    c.scheme = Self.scheme
    c.host = "playback"
    var items = [URLQueryItem(name: "t", value: String(format: "%.3f", time))]
    if let r = region {
      items.append(URLQueryItem(name: "crop", value: [r.minX, r.minY, r.width, r.height].map { String(format: "%.4f", $0) }.joined(separator: ",")))
    }
    c.queryItems = items
    return c.url!
  }
}
