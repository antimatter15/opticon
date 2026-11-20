import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// `opticon-frame TIME [OUT.png]`: a command agents and their check scripts run to get the recorded screen at a
/// moment as an image, with the cursor's trail over the seconds before it drawn on (as Playback shows it), without
/// needing ffmpeg. Like `opticon-pdf`, it leaves a request file in the caller's folder and Opticon answers it
/// (`PDFRequests` watches for them): the image, and a description of the frame and what the mouse did.
enum FrameCommand {
  nonisolated static func command(storage: URL) -> URL { PDFRequests.bin(storage: storage).appendingPathComponent("opticon-frame") }

  nonisolated static let script = #"""
    #!/bin/sh
    # opticon-frame TIME [OUT.png|OUT.jpg] [--no-trail] [--overlay MARKS.svg] [--crop X,Y,W,H] [--max PIXELS]
    # Has Opticon save the recorded screen at TIME (Unix seconds or a local time like 2026-11-15T14:00:00; the
    # nearest captured frame) as an image, with the mouse's trail over the seconds before it drawn on (moves blue,
    # drags orange, clicks as small rings, scrolls as arrows; fainter the longer before). Prints the image's path,
    # then the frame's time, app, window and URL, and the clicks and scrolls in the trail.
    #   --no-trail          just the frame
    #   --crop X,Y,W,H      a region, normalized 0-1 from the top left (like frames.win_x/y/w/h and text boxes)
    #   --overlay MARKS.svg an SVG drawn over the frame (before cropping), in the full frame's pixels
    #   --max PIXELS        longest side (default 1568; 0 for the full size)
    usage() { echo "usage: opticon-frame TIME [OUT.png] [--no-trail] [--overlay MARKS.svg] [--crop X,Y,W,H] [--max PIXELS]" >&2; exit 2; }
    [ $# -ge 1 ] || usage
    time=$1; shift
    out=""; trail=1; crop=""; max=1568; overlay=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --no-trail) trail=0 ;;
        --crop) [ $# -ge 2 ] || usage; crop=$2; shift ;;
        --max) [ $# -ge 2 ] || usage; max=$2; shift ;;
        --overlay) [ $# -ge 2 ] || usage; overlay=$2; shift ;;
        -*) usage ;;
        *) out=$1 ;;
      esac
      shift
    done
    abs() { case "$1" in /*) printf '%s\n' "$1" ;; *) printf '%s\n' "$PWD/$1" ;; esac; }
    [ -n "$out" ] && out=$(abs "$out")
    [ -n "$overlay" ] && overlay=$(abs "$overlay")
    req="$PWD/.opticon-frame.$$.frame-request"
    rm -f "$req.done" "$req.failed"
    printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$time" "$out" "$trail" "$crop" "$max" "$overlay" > "$req" || { echo "opticon-frame: can't write in this folder" >&2; exit 1; }
    i=0
    while [ $i -lt 300 ]; do
      if [ -f "$req.done" ]; then cat "$req.done"; rm -f "$req.done"; exit 0; fi
      if [ -f "$req.failed" ]; then cat "$req.failed" >&2; rm -f "$req.failed"; exit 1; fi
      sleep 0.2
      i=$((i + 1))
    done
    rm -f "$req"
    echo "opticon-frame: Opticon didn't answer (is it running?)" >&2
    exit 1

    """#

  enum Outcome<T> {
    case ok(T)
    /// What's printed as the error.
    case failed(String)
  }

  struct Request {
    var time: TimeInterval
    /// Where to write it (nil: a name of its own in `folder`).
    var out: URL?
    var trail = true
    var crop: CGRect?
    var maxSize = 1568
    /// An SVG drawn over the frame, in its pixels.
    var overlay: URL?
  }

  /// The request file's lines (TIME, OUT, TRAIL, CROP, MAX), or why they're no good.
  static func parse(_ lines: [String]) -> Outcome<Request> {
    func line(_ i: Int) -> String { lines.indices.contains(i) ? lines[i].trimmingCharacters(in: .whitespaces) : "" }
    guard let t = AgentAnswer.time(line(0)) else {
      return .failed("opticon-frame: TIME must be Unix seconds or a local time like 2026-11-15T14:00:00")
    }
    var r = Request(time: t)
    if !line(1).isEmpty { r.out = URL(fileURLWithPath: line(1)) }
    r.trail = line(2) != "0"
    if !line(3).isEmpty {
      let v = line(3).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
      guard v.count == 4, v[2] > 0, v[3] > 0 else { return .failed("opticon-frame: --crop takes X,Y,W,H, each 0-1") }
      r.crop = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      if r.crop!.isEmpty { return .failed("opticon-frame: the crop is outside the frame") }
    }
    if !line(4).isEmpty {
      guard let m = Int(line(4)), m >= 0 else { return .failed("opticon-frame: --max takes a number of pixels") }
      r.maxSize = m
    }
    if !line(5).isEmpty { r.overlay = URL(fileURLWithPath: line(5)) }
    if let out = r.out, !["png", "jpg", "jpeg"].contains(out.pathExtension.lowercased()) {
      return .failed("opticon-frame: OUT must end in .png or .jpg")
    }
    return .ok(r)
  }

  /// A frame found for a request: which, its picture, the mouse input before it, and what was on screen.
  struct Found {
    var ref: (path: String, index: Int, time: TimeInterval)
    var image: CGImage
    var input: [(offset: Int, json: String)]
    var context: AppContext?
  }

  /// The nearest frame to the request's time that can be decoded (nil if none), read off the main thread.
  nonisolated static func load(_ request: Request, storage: URL, db: TextDatabase) -> Found? {
    guard var ref = db.nearestFrame(to: request.time) else { return nil }
    // The newest frames can be in the video still being written, not readable yet: step back.
    var image = MCPServer.Server.decode(url: storage.appendingPathComponent(ref.path), index: ref.index)
    var tries = 0
    while image == nil, tries < 30, let earlier = db.nearestFrame(to: ref.time, beforeOnly: true) {
      ref = earlier
      image = MCPServer.Server.decode(url: storage.appendingPathComponent(ref.path), index: ref.index)
      tries += 1
    }
    guard let image else { return nil }
    let input = request.trail ? db.inputBefore(segmentPath: ref.path, frameIndex: ref.index, reach: MouseTrail.reach) : []
    return Found(ref: ref, image: image, input: input, context: db.context(segmentPath: ref.path, frameIndex: ref.index))
  }

  /// The picture asked for (trail drawn on, cropped, scaled) and the lines describing it.
  @MainActor static func picture(_ found: Found, for request: Request) -> Outcome<(image: CGImage, lines: [String])> {
    let events = found.input.flatMap { part in
      InputRecorder.stored(part.json).map { e in
        var e = e
        e.ms += part.offset
        return e
      }
    }.sorted { $0.ms < $1.ms }
    var image = request.trail && !events.isEmpty ? withTrail(found.image, events: events) ?? found.image : found.image
    if let overlay = request.overlay {
      guard let svg = try? Data(contentsOf: overlay) else { return .failed("opticon-frame: can't read \(overlay.path)") }
      switch withOverlay(image, svg: svg, frame: found.image) {
      case .ok(let drawn): image = drawn
      case .failed(let why): return .failed(why)
      }
    }
    // (Where a point of the full frame is in the saved image: cropped, then scaled.)
    var origin = CGPoint.zero
    if let c = request.crop {
      let W = CGFloat(image.width), H = CGFloat(image.height)
      let rect = CGRect(x: c.minX * W, y: c.minY * H, width: c.width * W, height: c.height * H).integral
      if let cropped = image.cropping(to: rect) { image = cropped; origin = rect.origin }
    }
    let cropped = CGSize(width: image.width, height: image.height)
    if request.maxSize > 0 { image = MCPServer.Server.scaled(image, max: CGFloat(request.maxSize)) }
    let scale = CGFloat(image.width) / cropped.width
    let (w, h) = (CGFloat(image.width), CGFloat(image.height))
    let place = { (x: Double, y: Double) -> CGPoint? in
      let p = CGPoint(x: (x - origin.x) * scale, y: (y - origin.y) * scale)
      return p.x >= 0 && p.y >= 0 && p.x <= w && p.y <= h ? p : nil
    }
    var lines = describe(time: found.ref.time, asked: request.time, context: found.context, events: request.trail ? events : nil, place: place)
    lines.insert("Full frame: \(found.image.width) × \(found.image.height) pixels (overlays and --crop are in these); this image: "
                 + "\(image.width) × \(image.height)", at: 1)
    return .ok((image, lines))
  }

  /// Saves the picture where the request says (or a name of its own in `folder`); what to print, or why it couldn't.
  @MainActor static func save(_ found: Found, for request: Request, folder: URL) -> Outcome<String> {
    let image: CGImage, lines: [String]
    switch picture(found, for: request) {
    case .ok(let p): (image, lines) = p
    case .failed(let why): return .failed(why)
    }
    let out = request.out ?? folder.appendingPathComponent("frame-\(Int(found.ref.time)).png")
    let jpeg = ["jpg", "jpeg"].contains(out.pathExtension.lowercased())
    guard let data = jpeg ? MCPServer.Server.jpeg(image) : png(image), (try? data.write(to: out)) != nil else {
      return .failed("opticon-frame: couldn't write \(out.path)")
    }
    return .ok(([out.path] + lines).joined(separator: "\n"))
  }

  /// Makes the image for `request` in `folder` (its default place), for the app answering `opticon-frame`.
  @MainActor static func run(_ request: Request, folder: URL, storage: URL, db: TextDatabase) async -> Outcome<String> {
    guard let found = await Task.detached(priority: .userInitiated, operation: { load(request, storage: storage, db: db) }).value
    else { return .failed("opticon-frame: no recorded frame could be read near that time") }
    return save(found, for: request, folder: folder)
  }

  /// `Opticon --frame TIME [OUT] [--no-trail] [--crop X,Y,W,H] [--max N] [--storage FOLDER]`: the same as
  /// `opticon-frame`, for agents outside Opticon (Claude Code, Codex in a terminal), without the app running.
  static func commandLine() -> Never {
    var args = Array(CommandLine.arguments.dropFirst())
    args.removeAll { $0 == "--frame" }
    func fail(_ message: String, _ code: Int32 = 1) -> Never {
      FileHandle.standardError.write(Data((message.replacingOccurrences(of: "opticon-frame:", with: "Opticon --frame:") + "\n").utf8))
      exit(code)
    }
    let usage = "usage: Opticon --frame TIME [OUT.png|OUT.jpg] [--no-trail] [--overlay MARKS.svg] [--crop X,Y,W,H] [--max PIXELS] [--storage FOLDER]"
    var time: String?, out = "", trail = "1", crop = "", max = "1568", overlay = "", storage = AgentCommand.storageFolder()
    var i = 0
    while i < args.count {
      let a = args[i]
      func next() -> String {
        guard i + 1 < args.count else { fail(usage, 2) }
        return args[i + 1]
      }
      switch a {
      case "--no-trail": trail = "0"
      case "--crop": crop = next(); i += 1
      case "--max": max = next(); i += 1
      case "--overlay": overlay = URL(fileURLWithPath: next()).standardizedFileURL.path; i += 1
      case "--storage": storage = URL(fileURLWithPath: next(), isDirectory: true); i += 1
      default:
        if a.hasPrefix("--") { fail(usage, 2) }
        if time == nil { time = a } else { out = URL(fileURLWithPath: a).standardizedFileURL.path }
      }
      i += 1
    }
    guard let time else { fail(usage, 2) }
    let request: Request
    switch parse([time, out, trail, crop, max, overlay]) {
    case .ok(let r): request = r
    case .failed(let why): fail(why, 2)
    }
    guard let db = TextDatabase.readOnly(folder: storage) else { fail("Opticon --frame: no index at \(storage.path)") }
    guard let found = load(request, storage: storage, db: db) else { fail("Opticon --frame: no recorded frame could be read near that time") }
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let outcome = MainActor.assumeIsolated {
      _ = NSApplication.shared  // (for drawing the trail)
      return save(found, for: request, folder: folder)
    }
    switch outcome {
    case .ok(let text): print(text); exit(0)
    case .failed(let why): fail(why)
    }
  }

  /// The frame with the trail drawn on, as Playback draws it over a frame shown about 1600 points wide.
  @MainActor static func withTrail(_ frame: CGImage, events: [InputRecorder.StoredEvent]) -> CGImage? {
    let pixels = CGSize(width: frame.width, height: frame.height)
    let scale = max(1, pixels.width / 1600)
    let size = CGSize(width: pixels.width / scale, height: pixels.height / scale)
    let view = ZStack(alignment: .topLeading) {
      Image(decorative: frame, scale: scale).resizable().frame(width: size.width, height: size.height)
      MouseTrail(events: events, imageSize: pixels, frame: CGRect(origin: .zero, size: size))
    }
    .frame(width: size.width, height: size.height)
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return renderer.cgImage
  }

  /// The image with an SVG drawn over it (AppKit's SVG: shapes, text, masks, clips, filters; not markers), stretched to
  /// its size: the SVG's viewBox is meant to be the frame's pixels. `href="opticon:frame"` is the frame itself (to blur
  /// or dim part of it); any other reference out of the SVG (a file, a URL) is refused, as it would read what the
  /// caller may not.
  @MainActor static func withOverlay(_ image: CGImage, svg data: Data, frame: CGImage) -> Outcome<CGImage> {
    guard var svg = String(data: data, encoding: .utf8) else { return .failed("opticon-frame: the overlay isn't UTF-8 text") }
    let hrefs = (try? NSRegularExpression(pattern: #"(?:xlink:)?href\s*=\s*["']([^"']*)["']|url\(\s*["']?([^)"'\s]*)"#))?
      .matches(in: svg, range: NSRange(svg.startIndex..., in: svg))
      .compactMap { m in [1, 2].lazy.compactMap { Range(m.range(at: $0), in: svg).map { String(svg[$0]) } }.first } ?? []
    if let bad = hrefs.first(where: { !$0.hasPrefix("#") && !$0.hasPrefix("data:") && $0 != "opticon:frame" }) {
      return .failed("opticon-frame: the overlay refers to \(bad.prefix(80)): only #ids, data: URIs and opticon:frame are allowed")
    }
    if hrefs.contains("opticon:frame") {
      guard let jpeg = MCPServer.Server.jpeg(frame) else { return .failed("opticon-frame: couldn't encode the frame for the overlay") }
      svg = svg.replacingOccurrences(of: "opticon:frame", with: "data:image/jpeg;base64," + jpeg.base64EncodedString())
    }
    guard let marks = NSImage(data: Data(svg.utf8)), marks.isValid else {
      return .failed("opticon-frame: the overlay couldn't be read as SVG")
    }
    let (w, h) = (image.width, image.height)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return .failed("opticon-frame: couldn't draw the overlay") }
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    ctx.draw(image, in: rect)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    marks.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
    guard let out = ctx.makeImage() else { return .failed("opticon-frame: couldn't draw the overlay") }
    return .ok(out)
  }

  /// What's printed after the image's path: the frame, and the clicks and scrolls in its trail.
  /// `place`: where a point of the full frame is in the saved image (nil: outside it, cropped off or on another display).
  static func describe(time: TimeInterval, asked: TimeInterval, context: AppContext?, events: [InputRecorder.StoredEvent]?,
                       place: (Double, Double) -> CGPoint? = { CGPoint(x: $0, y: $1) }) -> [String] {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    var head = "Frame captured \(f.string(from: Date(timeIntervalSince1970: time))) (time \(String(format: "%.3f", time))"
    if abs(time - asked) > 5 { head += "; the nearest to the time asked, \(Int(abs(time - asked))) s away" }
    head += ")"
    var lines = [head]
    if let c = context { lines.append([c.app, c.window, c.url].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")) }
    guard let events else { return lines }
    let shown = events.filter { $0.kind == .down || $0.kind == .scroll }
    if events.isEmpty {
      lines.append("Mouse: no movement in the \(Int(MouseTrail.reach)) s before.")
    } else if shown.isEmpty {
      lines.append("Mouse in the \(Int(MouseTrail.reach)) s before: moved, no clicks or scrolls.")
    } else {
      lines.append("Mouse in the \(Int(MouseTrail.reach)) s before (x, y in this image's pixels, from the top left):")
      for e in shown {
        let when = String(format: "%.1f s before", -Double(e.ms) / 1000)
        let at = place(e.x, e.y).map { "at \(Int($0.x.rounded())), \(Int($0.y.rounded()))" } ?? "outside this image"
        if e.kind == .down {
          let what = [1: "single", 2: "double", 3: "triple"][e.clicks] ?? "\(e.clicks)×"
          let button = e.button == 1 ? "right" : e.button == 0 ? "" : "other-button"
          lines.append("  \(when): \([what, button].filter { !$0.isEmpty }.joined(separator: " ")) click \(at)\(e.target.map { " on \($0)" } ?? "")")
        } else {
          lines.append("  \(when): scrolled \(e.dy > 0 ? "up" : e.dy < 0 ? "down" : e.dx > 0 ? "left" : "right") \(at)")
        }
      }
    }
    return lines
  }

  static func png(_ img: CGImage) -> Data? {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, img, nil)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }
}
