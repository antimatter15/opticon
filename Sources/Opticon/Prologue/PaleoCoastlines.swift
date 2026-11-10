import CoreGraphics
import Foundation

/// Where the land was, every 20 million years from today back to 1 billion years ago: the
/// coastlines of Merdith et al. (2021)'s plate model (via the GPlates Web Service), rasterized to
/// 1° land masks. Drawn onto a globe by sampling, with smoothing, so continents drift and morph
/// between slices.
enum PaleoCoastlines {
  struct Slice {
    let ma: Int
    /// 1 for land, row by row from 90°N and 180°W, `width` × `height` cells.
    let mask: [UInt8]
    /// Where the land is gathered (the direction of its average position).
    let centroid: SIMD3<Double>
  }

  private(set) static var width = 360, height = 180
  static let slices: [Slice] = load()
  static var oldest: Int { slices.last?.ma ?? 0 }

  /// The slices either side of `ma` (millions of years ago) and how far between them.
  static func around(_ ma: Double) -> (Slice, Slice, Double)? {
    guard slices.count > 1, let first = slices.first, let last = slices.last else { return nil }
    if ma <= Double(first.ma) { return (first, first, 0) }
    if ma >= Double(last.ma) { return (last, last, 0) }
    let step = Double(slices[1].ma - slices[0].ma)
    let i = min(slices.count - 2, Int(ma / step))
    let a = slices[i], b = slices[i + 1]
    return (a, b, (ma - Double(a.ma)) / Double(b.ma - a.ma))
  }

  static func vector(_ lon: Double, _ lat: Double) -> SIMD3<Double> {
    let l = lon * .pi / 180, p = lat * .pi / 180
    return SIMD3(cos(p) * cos(l), cos(p) * sin(l), sin(p))
  }

  /// How much of the area near (lon, lat) is land, 0…1, smoothly between cells.
  static func land(_ s: Slice, lon: Double, lat: Double) -> Double {
    let fx = (lon + 180) - 0.5, fy = (90 - lat) - 0.5
    let x0 = Int(floor(fx)), y0 = Int(floor(fy))
    let tx = fx - Double(x0), ty = fy - Double(y0)
    func at(_ x: Int, _ y: Int) -> Double {
      let xx = ((x % width) + width) % width, yy = min(height - 1, max(0, y))
      return Double(s.mask[yy * width + xx])
    }
    let top = at(x0, y0) * (1 - tx) + at(x0 + 1, y0) * tx
    let bottom = at(x0, y0 + 1) * (1 - tx) + at(x0 + 1, y0 + 1) * tx
    return top * (1 - ty) + bottom * ty
  }

  /// The land of the globe seen along `view` (with `east` and `north` across it) at `ma`, as an
  /// image `size` pixels across (transparent where there's ocean or space).
  static func globeImage(ma: Double, view: SIMD3<Double>, east: SIMD3<Double>, north: SIMD3<Double>, size: Int,
                         color: (r: Double, g: Double, b: Double), opacity: Double) -> CGImage? {
    guard size > 2, let (a, b, f) = around(ma) else { return nil }
    var pixels = [UInt32](repeating: 0, count: size * size)
    let n = Double(size)
    for j in 0..<size {
      let ny = 1 - (Double(j) + 0.5) / n * 2
      for i in 0..<size {
        let nx = (Double(i) + 0.5) / n * 2 - 1
        let rr = nx * nx + ny * ny
        guard rr < 1 else { continue }
        let v = east * nx + north * ny + view * (1 - rr).squareRoot()
        let lon = atan2(v.y, v.x) * 180 / .pi, lat = asin(max(-1, min(1, v.z))) * 180 / .pi
        let m = land(a, lon: lon, lat: lat) * (1 - f) + (f > 0 ? land(b, lon: lon, lat: lat) * f : 0)
        // Smooth the 1° cells into soft coastlines.
        let t = min(1, max(0, (m - 0.3) / 0.4))
        let alpha = t * t * (3 - 2 * t) * opacity
        guard alpha > 0.003 else { continue }
        let A = UInt32(alpha * 255), R = UInt32(color.r * alpha * 255), G = UInt32(color.g * alpha * 255), B = UInt32(color.b * alpha * 255)
        pixels[j * size + i] = R | G << 8 | B << 16 | A << 24
      }
    }
    return pixels.withUnsafeMutableBytes { buf in
      CGContext(data: buf.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
  }

  private static func url() -> URL? {
    if let u = Bundle.main.url(forResource: "paleo-coastlines", withExtension: "bin") { return u }
    // Running from the package (tests, debug builds): the repo's Resources folder.
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/paleo-coastlines.bin")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }

  /// The file: "PALEOM", UInt16 width, height, slice count and step (Ma), then raw DEFLATE of each
  /// slice's mask, one bit per cell, rows padded to whole bytes, most significant bit first.
  private static func load() -> [Slice] {
    guard let u = url(), let file = try? Data(contentsOf: u), file.count > 14, file.prefix(6) == Data("PALEOM".utf8) else { return [] }
    let h = [UInt8](file.prefix(14))
    func u16(_ at: Int) -> Int { Int(h[at]) | Int(h[at + 1]) << 8 }
    let w = u16(6), ht = u16(8), count = u16(10), step = u16(12)
    guard let body = try? (file.dropFirst(14) as NSData).decompressed(using: .zlib) as Data else { return [] }
    let bytes = [UInt8](body)
    let rowBytes = (w + 7) / 8
    guard bytes.count >= rowBytes * ht * count else { return [] }
    width = w
    height = ht
    var out: [Slice] = []
    for s in 0..<count {
      var mask = [UInt8](repeating: 0, count: w * ht)
      var sum = SIMD3<Double>(0, 0, 0)
      for y in 0..<ht {
        let lat = 90 - (Double(y) + 0.5) * 180 / Double(ht)
        for x in 0..<w where bytes[(s * ht + y) * rowBytes + x / 8] & (0x80 >> UInt8(x % 8)) != 0 {
          mask[y * w + x] = 1
          sum += vector(-180 + (Double(x) + 0.5) * 360 / Double(w), lat) * cos(lat * .pi / 180)
        }
      }
      let len = (sum * sum).sum().squareRoot()
      out.append(Slice(ma: s * step, mask: mask, centroid: len > 0 ? sum / len : SIMD3(1, 0, 0)))
    }
    return out
  }
}
