// Makes the web history's symbols: each SF Symbol as a white picture per weight (web/prologue/sym/<name>@<weight>.png,
// used as a mask by P.Sym in js/ui.js), and its size at 100 points in web/prologue/data/symbols.js.
//
//     swift scripts/web-symbol-export.swift tortoise.fill hare    these symbols (new ones are added to symbols.js)
//     swift scripts/web-symbol-export.swift                       every symbol already in symbols.js, again
//
// Then scripts/web-symbols.py, which lists the ones the pages draw (sym-used.txt): only those are published,
// copied into the app and kept in the repository (`git add -f` a new one: the rest of web/prologue/sym is ignored).
import AppKit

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
var made = 0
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
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * 2)), pixelsHigh: Int(ceil(size.height * 2)), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(origin: .zero, size: size)
    image.draw(in: rect)
    NSColor.white.set()
    rect.fill(using: .sourceIn)
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name)@\(label).png"))
    sizes[label] = [Double(size.width), Double(size.height)]
  }
  metrics[name] = sizes
  made += 1
}
let json = try JSONSerialization.data(withJSONObject: metrics, options: [.sortedKeys])
try (head + String(decoding: json, as: UTF8.self) + ";\n").write(to: table, atomically: true, encoding: .utf8)
print("exported \(made) symbols (\(metrics.count) in symbols.js)")
