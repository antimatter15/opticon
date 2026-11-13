// Takes a picture of a web page with WebKit (the engine Safari uses), at 2x, without opening a window.
//   swiftc -O scripts/webshot.swift -o build/webshot
//   build/webshot <file-or-url> <width> <height> <out.png> [wait-seconds]
// A local file may use ?query: "web/prologue/artifact.html?c=18&e=12&t=0.9". The page is given until
// window.__ready is true (or `wait` seconds, default 8) before the picture is taken.
// WEBSHOT_EVAL="expression" also prints that expression's value in the page, as JSON.
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count >= 5, let width = Double(args[2]), let height = Double(args[3]) else {
  print("usage: webshot <file-or-url> <width> <height> <out.png> [wait]"); exit(2)
}
let wait = args.count > 5 ? Double(args[5]) ?? 8 : 8

final class Shooter: NSObject, WKNavigationDelegate {
  let web: WKWebView
  let window: NSWindow
  let out: URL
  var deadline = Date()
  init(size: NSSize, out: URL) {
    let config = WKWebViewConfiguration()
    config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
    web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
    window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["WEBSHOT_LIGHT"] == "1" ? .aqua : .darkAqua)
    window.contentView = web
    window.orderBack(nil)
    self.out = out
    super.init()
    web.navigationDelegate = self
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { deadline = Date().addingTimeInterval(wait); poll() }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { print("failed: \(error)"); exit(1) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { print("failed: \(error)"); exit(1) }
  func poll() {
    web.evaluateJavaScript("[window.__ready === true, (window.__errors || []).join('\\n')]") { value, _ in
      let pair = value as? [Any]
      let ready = pair?.first as? Bool ?? false
      if let errors = pair?.last as? String, !errors.isEmpty { FileHandle.standardError.write(("page errors:\n" + errors + "\n").data(using: .utf8)!) }
      if ready || Date() > self.deadline {
        if !ready { FileHandle.standardError.write("warning: window.__ready never became true\n".data(using: .utf8)!) }
        // WEBSHOT_EVAL="expression": its value (as JSON) is printed before the picture is taken.
        if let js = ProcessInfo.processInfo.environment["WEBSHOT_EVAL"] {
          self.web.evaluateJavaScript("JSON.stringify(" + js + ")") { value, error in
            print(value as? String ?? "null: \(String(describing: error))")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.shoot() }
          }
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.shoot() }
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.poll() }
      }
    }
  }
  func shoot() {
    let config = WKSnapshotConfiguration()
    config.rect = web.bounds
    config.snapshotWidth = NSNumber(value: Double(web.bounds.width))
    web.takeSnapshot(with: config) { image, error in
      guard let image else { print("snapshot failed: \(String(describing: error))"); exit(1) }
      // (The picture as WebKit made it, with its colour profile: 2 pixels per point on a Retina display.)
      guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("no image"); exit(1) }
      try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: self.out)
      exit(0)
    }
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let shooter = Shooter(size: NSSize(width: width, height: height), out: URL(fileURLWithPath: args[4]))
var target = args[1]
if target.hasPrefix("http://") || target.hasPrefix("https://") || target.hasPrefix("file://") {
  shooter.web.load(URLRequest(url: URL(string: target)!))
} else {
  var query = ""
  if let q = target.firstIndex(of: "?") { query = String(target[q...]); target = String(target[..<q]) }
  let file = URL(fileURLWithPath: target).standardizedFileURL
  let url = URL(string: file.absoluteString + query)!
  // (Read access to the whole repository: the pictures live in Resources/.)
  shooter.web.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
}
app.run()
