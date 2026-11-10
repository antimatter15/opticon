import CoreGraphics
import Foundation

/// `opticon://playback?t=<time>&crop=x,y,w,h`: opens Playback at a moment, optionally with a region of
/// the frame selected. For agents (and anyone) to link to what they found.
///
/// - `t` (or `time`): Unix seconds (`frames.time`), or a local time like `2026-11-05T14:03:00`.
/// - `crop` (optional): `x,y,w,h`, normalized 0–1 with a top-left origin (like `line_spans`); or
///   separate `x`, `y`, `w`, `h` parameters.
struct OpticonLink: Equatable {
  static let scheme = "opticon"

  var time: TimeInterval
  var region: CGRect?

  static func parse(_ url: URL) -> OpticonLink? {
    guard url.scheme?.lowercased() == scheme,
      let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return nil }
    // opticon://playback?… (the host) or opticon:playback?… / opticon:///playback?… (the path).
    let target = (c.host?.isEmpty == false ? c.host! : c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
    guard target == "playback" || target.isEmpty else { return nil }
    var q: [String: String] = [:]
    for item in c.queryItems ?? [] { if let v = item.value { q[item.name.lowercased()] = v } }
    guard let raw = q["t"] ?? q["time"], let time = AgentAnswer.time(Double(raw) ?? raw as Any) else { return nil }
    var parts: [Double]?
    if let crop = q["crop"] {
      parts = crop.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    } else if let x = q["x"], let y = q["y"], let w = q["w"], let h = q["h"] {
      parts = [x, y, w, h].compactMap(Double.init)
    }
    var region: CGRect?
    if let p = parts, p.count == 4 {
      let r = CGRect(x: p[0], y: p[1], width: p[2], height: p[3]).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      if !r.isNull, r.width > 0.002, r.height > 0.002 { region = r }
    }
    return OpticonLink(time: time, region: region)
  }

  /// The link for a moment (and region).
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
