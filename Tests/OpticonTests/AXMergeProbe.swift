import AVFoundation
import XCTest
@testable import Opticon

/// How OCR and the Accessibility text kept for frames (`frame_ax`) compare, on a real library's frames.
/// OPTICON_AX_PROBE=<manifest.json> (rows of id, path, idx, time, app, items as hex, from the index and
/// the file of open recordings), OPTICON_AX_STORAGE=<storage folder> (the videos are read, nothing written),
/// OPTICON_AX_OUT=<folder> for the report and crops of where the two disagree.
final class AXMergeProbe: XCTestCase {
  struct Row: Decodable { let id: Int64; let path: String; let idx: Int; let time: Double; let app: String; let items: String }

  func testCompareOCRWithAccessibility() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let manifest = env["OPTICON_AX_PROBE"], let storage = env["OPTICON_AX_STORAGE"], let out = env["OPTICON_AX_OUT"]
    else { throw XCTSkip("set OPTICON_AX_PROBE, OPTICON_AX_STORAGE, OPTICON_AX_OUT") }
    let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: URL(fileURLWithPath: manifest)))
    let outURL = URL(fileURLWithPath: out)
    let engine = TileOCREngine()
    var report: [[String: Any]] = []
    var counts: [String: Int] = [:]
    var app = ""
    func count(_ k: String, _ n: Int = 1) { counts[k, default: 0] += n; counts["\(app)|\(k)", default: 0] += n }
    var crops = 0

    for row in rows {
      app = row.app
      guard let blob = Data(hexString: row.items), let ax = TextDatabase.decodeAX(blob) else { count("frames.ax-undecodable"); continue }
      let asset = AVURLAsset(url: URL(fileURLWithPath: storage).appendingPathComponent(row.path))
      let gen = AVAssetImageGenerator(asset: asset)
      gen.requestedTimeToleranceBefore = .zero
      gen.requestedTimeToleranceAfter = .zero
      guard let image = try? await gen.image(at: CMTime(value: CMTimeValue(row.idx), timescale: SegmentFormat.playbackFPS)).image
      else { count("frames.undecodable"); continue }
      let ocr = try engine.recognize(image, context: nil, level: .accurate)
      count("frames")
      count("ocr.lines", ocr.count)
      count("ax.items", ax.count)
      count("ax.labels", ax.filter(\.isLabel).count)
      let current = TextMerger.merge(ocr: ocr, ax: ax)
      count("merge.replaced", current.replaced)
      count("merge.added", current.added)

      // Each OCR line against the smallest Accessibility element containing its centre.
      let margin: CGFloat = 0.004
      var coveredAX = Set<Int>()
      // What today's merge actually changed (its first boxes are the OCR lines, in order), and from what kind of element.
      for (n, line) in ocr.enumerated() where current.boxes[n].text != line.text {
        let center = CGPoint(x: line.rect.midX, y: line.rect.midY)
        let from = ax.filter { $0.rect.insetBy(dx: -margin, dy: -margin).contains(center) }
          .sorted { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
        let src = from.first { TextMerger.similarity(current.boxes[n].text, $0.text) > 0.5 || $0.text.contains(current.boxes[n].text) } ?? from.first
        let kind = src.map { $0.isLabel ? "changed.by-label" : $0.text.contains("\n") ? "changed.by-multi" : "changed.by-text" } ?? "changed.?"
        count(kind)
        var entry: [String: Any] = ["frame": row.id, "app": row.app, "kind": kind, "ocr": line.text, "merged": current.boxes[n].text,
                                    "sim": TextMerger.similarity(line.text, current.boxes[n].text)]
        // (Crops of the doubtful ones: a result not much like what OCR read.)
        let doubtful = TextMerger.similarity(line.text, current.boxes[n].text) < 0.6
        if doubtful, crops < 400, let crop = image.cropping(toNormalized: line.rect.insetBy(dx: -0.01, dy: -line.rect.height * 0.4)),
          let dest = CGImageDestinationCreateWithURL(outURL.appendingPathComponent("crops/m\(crops).png") as CFURL, "public.png" as CFString, 1, nil) {
          CGImageDestinationAddImage(dest, crop, nil)
          CGImageDestinationFinalize(dest)
          entry["crop"] = "m\(crops).png"
          crops += 1
        }
        report.append(entry)
      }
      for line in ocr {
        let center = CGPoint(x: line.rect.midX, y: line.rect.midY)
        let containing = ax.indices.filter { ax[$0].rect.insetBy(dx: -margin, dy: -margin).contains(center) }
          .sorted { ax[$0].rect.width * ax[$0].rect.height < ax[$1].rect.width * ax[$1].rect.height }
        guard let i = containing.first else { count("line.no-ax"); continue }
        coveredAX.insert(i)
        let item = ax[i]
        let single = item.rect.height < line.rect.height * 1.8
        let kind: String
        var axText = item.text
        if item.isLabel {
          kind = "label"
        } else if single {
          let sim = TextMerger.similarity(line.text, item.text)
          if TextMerger.normalized(line.text) == TextMerger.normalized(item.text) { kind = "single.same" }
          else if TextMerger.untruncated(line.text, item.text) != nil { kind = "single.truncated" }
          else if TextMerger.onlyDigitsDiffer(line.text, item.text) { kind = "single.digits" }
          else if sim >= 0.75 { kind = "single.similar" }
          else if sim >= 0.5 { kind = "single.somewhat" }
          else { kind = "single.different" }
        } else {
          if let m = TextMerger.alignedSubstring(of: line.text, in: item.text) {
            axText = m
            kind = TextMerger.normalized(m) == TextMerger.normalized(line.text) ? "multi.same" : "multi.aligned-differs"
          } else {
            kind = "multi.unaligned"
          }
        }
        count("line.\(kind)")
        if kind != "single.same", kind != "multi.same", kind != "label" {
          var entry: [String: Any] = ["frame": row.id, "app": row.app, "kind": kind, "ocr": line.text, "ax": String(axText.prefix(300)),
                                      "axWhole": item.text.count, "sim": TextMerger.similarity(line.text, axText)]
          // A crop of the line as it was on screen, to see which is right.
          if crops < 120, let crop = image.cropping(toNormalized: line.rect.insetBy(dx: -0.01, dy: -line.rect.height * 0.4)) {
            let name = "c\(crops)-\(kind).png"
            if let dest = CGImageDestinationCreateWithURL(outURL.appendingPathComponent("crops/" + name) as CFURL, "public.png" as CFString, 1, nil) {
              CGImageDestinationAddImage(dest, crop, nil)
              CGImageDestinationFinalize(dest)
              entry["crop"] = name
              crops += 1
            }
          }
          report.append(entry)
        }
      }
      // Accessibility items no OCR line fell in: added today, or left out (overlapping OCR, or a label).
      for (i, item) in ax.enumerated() where !coveredAX.contains(i) {
        let overlaps = ocr.contains { $0.rect.insetBy(dx: -margin, dy: -margin).intersects(item.rect) }
        let k = item.isLabel ? "ax.unmatched.label" : overlaps ? "ax.unmatched.overlapping" : "ax.unmatched.free"
        count(k)
        if !item.isLabel {
          report.append(["frame": row.id, "app": row.app, "kind": k, "ax": String(item.text.prefix(300)), "axWhole": item.text.count,
                         "rect": [item.rect.minX, item.rect.minY, item.rect.width, item.rect.height].map { Double($0) }])
        }
      }
      // Multi-line elements: how much of their text OCR saw at all (hidden or scrolled-off text shows as low).
      for item in ax where !item.isLabel && item.text.contains("\n") {
        let inside = ocr.filter { item.rect.insetBy(dx: -margin, dy: -margin).contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
        let seen = inside.map(\.text).joined(separator: " ").count
        count("multi.elements")
        count("multi.chars.ax", item.text.count)
        count("multi.chars.ocr", seen)
      }
    }
    let summary = counts.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value)" }.joined(separator: "\n")
    print(summary)
    try summary.write(to: outURL.appendingPathComponent("summary.tsv"), atomically: true, encoding: .utf8)
    let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted])
    try data.write(to: outURL.appendingPathComponent("report.json"))
  }
}

private extension Data {
  init?(hexString: String) {
    var bytes = [UInt8](); bytes.reserveCapacity(hexString.count / 2)
    var i = hexString.startIndex
    while i < hexString.endIndex {
      let j = hexString.index(i, offsetBy: 2)
      guard let b = UInt8(hexString[i..<j], radix: 16) else { return nil }
      bytes.append(b); i = j
    }
    self.init(bytes)
  }
}

/// What `AXTextReader` gives for an app right now (OPTICON_AX_LIVE=<bundle id>), with and without the on-screen check.
final class AXLiveProbe: XCTestCase {
  func testReadLive() throws {
    guard let bundle = ProcessInfo.processInfo.environment["OPTICON_AX_LIVE"],
          let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
          let screen = NSScreen.screens.first else { throw XCTSkip("set OPTICON_AX_LIVE") }
    let display = CGRect(origin: .zero, size: screen.frame.size)
    var all = AXTextReader.Access()
    all.onScreen = { (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[CFString: Any]] ?? []).compactMap { w in
      (w[kCGWindowNumber] as? Int).map { (CGWindowID($0), CGRect.zero) } } }
    let before = AXTextReader.read(pid: app.processIdentifier, display: display, access: all)
    let now = AXTextReader.read(pid: app.processIdentifier, display: display)
    print("without the check:", before.map(\.text))
    print("with the check:   ", now.map(\.text))
  }
}
