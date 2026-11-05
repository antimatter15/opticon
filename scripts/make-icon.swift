// Renders Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

func render(_ px: Int) -> Data {
  let s = CGFloat(px)
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let inset = s * 0.1
  let body = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
  let bg = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
  NSGradient(colors: [NSColor(red: 0.18, green: 0.19, blue: 0.27, alpha: 1),
                      NSColor(red: 0.05, green: 0.05, blue: 0.09, alpha: 1)])!.draw(in: bg, angle: -90)
  let c = NSPoint(x: s / 2, y: s / 2)
  let r = body.width * 0.30
  let ring = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
  ring.lineWidth = body.width * 0.055
  NSColor(white: 1, alpha: 0.92).setStroke()
  ring.stroke()
  // Tick marks around the ring.
  for i in 0..<12 {
    let a = CGFloat(i) / 12 * .pi * 2
    let p = NSBezierPath()
    p.move(to: NSPoint(x: c.x + cos(a) * r * 1.22, y: c.y + sin(a) * r * 1.22))
    p.line(to: NSPoint(x: c.x + cos(a) * r * 1.36, y: c.y + sin(a) * r * 1.36))
    p.lineWidth = body.width * 0.022
    p.lineCapStyle = .round
    NSColor(white: 1, alpha: i == 3 ? 0.9 : 0.35).setStroke()
    p.stroke()
  }
  let d = r * 0.85
  NSColor(red: 1, green: 0.28, blue: 0.27, alpha: 1).setFill()
  NSBezierPath(ovalIn: NSRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)).fill()
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
  try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print("wrote Resources/AppIcon.icns")
