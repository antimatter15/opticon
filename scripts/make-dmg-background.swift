// Renders Resources/dmg-background.tiff (1x + 2x) for the installer disk image.
// Run: swift scripts/make-dmg-background.swift
// The layout matches scripts/build.sh: a 600×400 window, Opticon centered at (150, 185) and
// Applications at (450, 185), in points from the top left.
import AppKit

let size = NSSize(width: 600, height: 400)

func render(scale: CGFloat) -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  defer { NSGraphicsContext.restoreGraphicsState() }

  // Soft light background.
  NSGradient(colors: [NSColor(white: 0.985, alpha: 1), NSColor(white: 0.93, alpha: 1)])!
    .draw(in: NSRect(origin: .zero, size: size), angle: -90)

  // Arrow from the app to Applications (AppKit coordinates: y up, so 400 - 185).
  let y = size.height - 185
  let arrow = NSBezierPath()
  arrow.move(to: NSPoint(x: 240, y: y))
  arrow.line(to: NSPoint(x: 352, y: y))
  arrow.lineWidth = 5
  arrow.lineCapStyle = .round
  let color = NSColor(white: 0.55, alpha: 1)
  color.setStroke()
  arrow.stroke()
  let head = NSBezierPath()
  head.move(to: NSPoint(x: 366, y: y))
  head.line(to: NSPoint(x: 344, y: y + 14))
  head.line(to: NSPoint(x: 344, y: y - 14))
  head.close()
  color.setFill()
  head.fill()

  // Caption under the icons.
  let p = NSMutableParagraphStyle()
  p.alignment = .center
  let caption = NSAttributedString(string: "Drag Opticon to Applications to install", attributes: [
    .font: NSFont.systemFont(ofSize: 15, weight: .medium),
    .foregroundColor: NSColor(white: 0.35, alpha: 1),
    .paragraphStyle: p,
  ])
  caption.draw(in: NSRect(x: 0, y: 62, width: size.width, height: 24))
  return rep
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
  .appendingPathComponent("Resources/dmg-background.tiff")
let image = NSImage(size: size)
image.addRepresentation(render(scale: 1))
image.addRepresentation(render(scale: 2))
try! image.tiffRepresentation(using: .lzw, factor: 1)!.write(to: out)
print("Wrote \(out.path)")
