// Makes the web history's symbols: each SF Symbol as a drawing per weight (web/prologue/sym/<name>@<weight>.svg,
// used as a mask by P.Sym in js/ui.js), and its size at 100 points in web/prologue/data/symbols.js.
//
//     swift scripts/web-symbol-export.swift tortoise.fill hare    these symbols (new ones are added to symbols.js)
//     swift scripts/web-symbol-export.swift                       every symbol already in symbols.js, again
//
// Then scripts/web-symbols.py, which lists the ones the pages draw (sym-used.txt): only those are published,
// copied into the app and kept in the repository (`git add -f` a new one: the rest of web/prologue/sym is ignored).
//
// The outlines are the ones the system draws with (a symbol's glyph draws itself into a PDF, whose paths are read
// back: there's no public way to ask for them). Each drawing is checked against the system's own picture of the
// symbol, and where they differ (the system paints `display`'s screen faintly, which the glyph doesn't) the picture
// is kept instead, as <name>@<weight>.png, and symbols.js says so: [width, height, "png"].
import AppKit

/// One thing a symbol's glyph draws: an outline (2 pixels a point, y up) that's filled, or cut out of what's under it.
struct Layer { let path: CGPath; let erase: Bool; let evenOdd: Bool }

/// What a glyph draws, in order. It's asked to draw into a PDF and the page's paths are read back; a cut-out is
/// a fill with no opacity there (on screen it's drawn to clear what's under it).
func layers(_ glyph: NSObject, _ size: NSSize) -> [Layer] {
  let data = NSMutableData()
  var box = CGRect(x: 0, y: 0, width: size.width * 4, height: size.height * 4)
  guard let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return [] }
  let draw = NSSelectorFromString("drawInContext:")
  guard glyph.responds(to: draw) else { return [] }
  ctx.beginPDFPage(nil)
  typealias Draw = @convention(c) (AnyObject, Selector, CGContext) -> Void
  unsafeBitCast(glyph.method(for: draw), to: Draw.self)(glyph, draw, ctx)
  ctx.endPDFPage(); ctx.closePDF()
  guard let provider = CGDataProvider(data: data), let page = CGPDFDocument(provider)?.page(at: 1), let dict = page.dictionary else { return [] }
  var contents: CGPDFStreamRef?, resources: CGPDFDictionaryRef?, states: CGPDFDictionaryRef?
  guard CGPDFDictionaryGetStream(dict, "Contents", &contents), let contents else { return [] }
  var format = CGPDFDataFormat.raw
  guard let bytes = CGPDFStreamCopyData(contents, &format) else { return [] }
  var opacity: [String: CGFloat] = [:]
  if CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources, CGPDFDictionaryGetDictionary(resources, "ExtGState", &states), let states {
    CGPDFDictionaryApplyBlock(states, { key, object, _ in
      var state: CGPDFDictionaryRef?, ca: CGPDFReal = 1
      if CGPDFObjectGetValue(object, .dictionary, &state), let state, CGPDFDictionaryGetNumber(state, "ca", &ca) { opacity[String(cString: key)] = ca }
      return true
    }, nil)
  }
  var out: [Layer] = [], stack: [String] = [], erase = false, path = CGMutablePath()
  func n(_ back: Int) -> CGFloat { CGFloat(Double(stack[stack.count - back]) ?? 0) }
  for token in String(decoding: bytes as Data, as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" }).map(String.init) {
    switch token {
    case "m" where stack.count >= 2: path.move(to: CGPoint(x: n(2), y: n(1)))
    case "l" where stack.count >= 2: path.addLine(to: CGPoint(x: n(2), y: n(1)))
    case "c" where stack.count >= 6: path.addCurve(to: CGPoint(x: n(2), y: n(1)), control1: CGPoint(x: n(6), y: n(5)), control2: CGPoint(x: n(4), y: n(3)))
    case "v" where stack.count >= 4: path.addCurve(to: CGPoint(x: n(2), y: n(1)), control1: path.currentPoint, control2: CGPoint(x: n(4), y: n(3)))
    case "y" where stack.count >= 4: path.addCurve(to: CGPoint(x: n(2), y: n(1)), control1: CGPoint(x: n(4), y: n(3)), control2: CGPoint(x: n(2), y: n(1)))
    case "re" where stack.count >= 4: path.addRect(CGRect(x: n(4), y: n(3), width: n(2), height: n(1)))
    case "h": path.closeSubpath()
    case "f", "F", "f*": out.append(Layer(path: path, erase: erase, evenOdd: token == "f*")); path = CGMutablePath()
    case "gs": erase = (opacity[String((stack.last ?? "").dropFirst())] ?? 1) == 0
    case "q", "Q", "cs", "sc", "scn", "g", "rg", "k", "ri", "i", "j", "J", "w", "M", "d": break
    default:
      // Anything else (a transform, a clip, a picture) isn't understood: no layers, so the symbol is kept as a picture.
      if Double(token) == nil && !token.hasPrefix("/") { return [] }
      stack.append(token); continue
    }
    stack.removeAll()
  }
  return out
}

/// How opaque each pixel is (2 a point) of something drawn in a box of `size` points.
func alpha(_ size: NSSize, _ draw: (CGContext) -> Void) -> [UInt8] {
  let w = Int(ceil(size.width * 2)), h = Int(ceil(size.height * 2))
  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.scaleBy(x: 2, y: 2)
  draw(ctx)
  let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
  return (0..<(w * h)).map { p[$0 * 4 + 3] }
}

/// The layers as an SVG the size of the symbol's box, in points with y down. A cut-out is a mask on everything before it.
func svgText(_ layers: [Layer], size: NSSize, origin: CGPoint) -> String {
  func num(_ v: CGFloat) -> String {
    var s = String(format: "%.2f", Double(v))
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s == "-0" ? "0" : s
  }
  func point(_ p: CGPoint) -> String { num(origin.x + p.x / 2) + " " + num(size.height - origin.y - p.y / 2) }
  func d(_ path: CGPath) -> String {
    var out = ""
    path.applyWithBlock { e in
      let p = e.pointee.points
      switch e.pointee.type {
      case .moveToPoint: out += "M" + point(p[0])
      case .addLineToPoint: out += "L" + point(p[0])
      case .addQuadCurveToPoint: out += "Q" + point(p[0]) + " " + point(p[1])
      case .addCurveToPoint: out += "C" + point(p[0]) + " " + point(p[1]) + " " + point(p[2])
      case .closeSubpath: out += "Z"
      @unknown default: break
      }
    }
    return out
  }
  var body = "", defs = "", masks = 0
  for l in layers {
    let rule = l.evenOdd ? " fill-rule=\"evenodd\"" : ""
    if l.erase {
      masks += 1
      defs += "<mask id=\"m\(masks)\" maskUnits=\"userSpaceOnUse\" x=\"0\" y=\"0\" width=\"\(num(size.width))\" height=\"\(num(size.height))\"><rect width=\"\(num(size.width))\" height=\"\(num(size.height))\" fill=\"#fff\"/><path fill=\"#000\"\(rule) d=\"\(d(l.path))\"/></mask>"
      body = "<g mask=\"url(#m\(masks))\">\(body)</g>"
    } else {
      body += "<path\(rule) d=\"\(d(l.path))\"/>"
    }
  }
  return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(num(size.width)) \(num(size.height))\" preserveAspectRatio=\"none\">\(defs)\(body)</svg>\n"
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let out = root.appendingPathComponent("web/prologue/sym")
let table = root.appendingPathComponent("web/prologue/data/symbols.js")
let head = "// Each symbol's size at 100 points, by weight. Written by scripts/web-symbol-export.swift; don't edit by hand.\nwindow.P = window.P || {};\nP.symbols = "

var metrics: [String: Any] = [:]
if let text = try? String(contentsOf: table, encoding: .utf8), let a = text.range(of: "P.symbols = ")?.upperBound, let b = text.range(of: ";", options: .backwards)?.lowerBound,
  let known = try? JSONSerialization.jsonObject(with: Data(text[a..<b].utf8)) as? [String: Any] {
  metrics = known
}
let asked = Array(CommandLine.arguments.dropFirst())
let names = asked.isEmpty ? metrics.keys.sorted() : asked
let weights: [(String, NSFont.Weight)] = [("ultralight", .ultraLight), ("thin", .thin), ("light", .light), ("regular", .regular), ("medium", .medium),
                                           ("semibold", .semibold), ("bold", .bold), ("heavy", .heavy), ("black", .black)]
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var made = 0, pictures: [String] = []
for name in names {
  guard NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else {
    FileHandle.standardError.write("no such symbol: \(name)\n".data(using: .utf8)!)
    continue
  }
  var sizes: [String: Any] = [:]
  for (label, weight) in weights {
    let config = NSImage.SymbolConfiguration(pointSize: 100, weight: weight)
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { continue }
    let size = image.size
    let rect = NSRect(origin: .zero, size: size)
    let system = alpha(size) { ctx in
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
      image.draw(in: rect)
      NSGraphicsContext.restoreGraphicsState()
    }
    let svg = out.appendingPathComponent("\(name)@\(label).svg"), png = out.appendingPathComponent("\(name)@\(label).png")
    try? FileManager.default.removeItem(at: svg); try? FileManager.default.removeItem(at: png)
    // Where the glyph's drawing starts in the picture (points, from the bottom left), and its layers at 2 pixels a point.
    var drawn: [Layer] = [], origin = CGPoint.zero
    if let glyph = image.representations.first?.perform(NSSelectorFromString("vectorGlyph"))?.takeUnretainedValue() as? NSObject,
      let r = (glyph.value(forKey: "alignmentRect") as? NSValue)?.rectValue {
      drawn = layers(glyph, size)
      origin = CGPoint(x: max(0, r.minX), y: max(0, r.minY))
    }
    let mine = alpha(size) { ctx in
      ctx.translateBy(x: origin.x, y: origin.y); ctx.scaleBy(x: 0.5, y: 0.5)
      for l in drawn { ctx.setBlendMode(l.erase ? .clear : .normal); ctx.addPath(l.path); ctx.fillPath(using: l.evenOdd ? .evenOdd : .winding) }
    }
    var off = 0.0
    for i in 0..<system.count { off += abs(Double(system[i]) - Double(mine[i])) }
    if !drawn.isEmpty, off / Double(system.count) < 0.5 {
      try svgText(drawn, size: size, origin: origin).write(to: svg, atomically: true, encoding: .utf8)
      sizes[label] = [Double(size.width), Double(size.height)]
      continue
    }
    pictures.append("\(name)@\(label)")
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * 2)), pixelsHigh: Int(ceil(size.height * 2)), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: rect)
    NSColor.white.set()
    rect.fill(using: .sourceIn)
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: png)
    sizes[label] = [Double(size.width), Double(size.height), "png"]
    continue
  }
  metrics[name] = sizes
  made += 1
}
let json = try JSONSerialization.data(withJSONObject: metrics, options: [.sortedKeys])
try (head + String(decoding: json, as: UTF8.self) + ";\n").write(to: table, atomically: true, encoding: .utf8)
print("exported \(made) symbols (\(metrics.count) in symbols.js)" + (pictures.isEmpty ? "" : "; kept as pictures: " + pictures.joined(separator: " ")))
