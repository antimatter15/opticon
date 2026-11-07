import Foundation

/// Reconstructed coastlines every 10 million years from today back to 1 billion years ago, from
/// Merdith et al. (2021)'s plate model via the GPlates Web Service (simplified, and cut into 15°
/// tiles so each piece projects cleanly onto a globe). Positions are unit vectors.
enum PaleoCoastlines {
  struct Slice {
    let ma: Int
    let pieces: [[SIMD3<Double>]]
    /// Where the land is gathered (the direction of its average position).
    let centroid: SIMD3<Double>
  }

  static let slices: [Slice] = load()
  static var oldest: Int { slices.last?.ma ?? 0 }

  /// The slices either side of `ma` (millions of years ago) and how far between them.
  static func around(_ ma: Double) -> (Slice, Slice, Double)? {
    guard let first = slices.first, let last = slices.last else { return nil }
    if ma <= Double(first.ma) { return (first, first, 0) }
    if ma >= Double(last.ma) { return (last, last, 0) }
    let i = min(slices.count - 2, Int(ma / 10))
    let a = slices[i], b = slices[i + 1]
    return (a, b, (ma - Double(a.ma)) / Double(b.ma - a.ma))
  }

  static func vector(_ lon: Double, _ lat: Double) -> SIMD3<Double> {
    let l = lon * .pi / 180, p = lat * .pi / 180
    return SIMD3(cos(p) * cos(l), cos(p) * sin(l), sin(p))
  }

  private static func url() -> URL? {
    if let u = Bundle.main.url(forResource: "paleo-coastlines", withExtension: "bin") { return u }
    // Running from the package (tests, debug builds): the repo's Resources folder.
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/paleo-coastlines.bin")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }

  private static func load() -> [Slice] {
    guard let u = url(), let data = try? Data(contentsOf: u, options: .mappedIfSafe), data.count > 8,
          data.prefix(6) == Data("PALEO1".utf8) else { return [] }
    var at = 6
    func read<T: FixedWidthInteger>(_: T.Type) -> T {
      var v: T = 0
      withUnsafeMutableBytes(of: &v) { $0.copyBytes(from: data[(data.startIndex + at)..<(data.startIndex + at + MemoryLayout<T>.size)]) }
      at += MemoryLayout<T>.size
      return T(littleEndian: v)
    }
    var out: [Slice] = []
    let count = Int(read(UInt16.self))
    for _ in 0..<count {
      let ma = Int(read(UInt16.self))
      let n = Int(read(UInt32.self))
      var pieces: [[SIMD3<Double>]] = []
      pieces.reserveCapacity(n)
      var sum = SIMD3<Double>(0, 0, 0)
      for _ in 0..<n {
        let m = Int(read(UInt32.self))
        var piece: [SIMD3<Double>] = []
        piece.reserveCapacity(m)
        for _ in 0..<m {
          let lon = Double(read(Int16.self)) / 100, lat = Double(read(Int16.self)) / 100
          let v = vector(lon, lat)
          piece.append(v)
          sum += v
        }
        pieces.append(piece)
      }
      let len = (sum * sum).sum().squareRoot()
      out.append(Slice(ma: ma, pieces: pieces, centroid: len > 0 ? sum / len : SIMD3(1, 0, 0)))
    }
    return out
  }
}
