import AppKit
import Foundation

/// Opticon opened straight from its disk image, without being dragged to Applications first: setup's Get
/// Started copies it into /Applications, quits, and opens the copy (setup carries on at its next step), with the
/// disk image ejected in between. Run from the image, it would be gone once the image is ejected or the Mac
/// restarts, and wouldn't open at login.
enum AppMover {
  static let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)

  /// Where the app really is. Opened from a quarantined place (a disk image, Downloads), macOS runs it from a
  /// randomized read-only copy (App Translocation); this is the place it was opened from.
  static var originalBundleURL: URL {
    let url = Bundle.main.bundleURL
    guard url.path.contains("/AppTranslocation/") else { return url }
    // SecTranslocateCreateOriginalPathForURL: in Security.framework, not in the SDK's headers.
    typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
    guard let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
          let symbol = dlsym(security, "SecTranslocateCreateOriginalPathForURL") else { return url }
    let original = unsafeBitCast(symbol, to: Original.self)
    return original(url as CFURL, nil).map { $0.takeRetainedValue() as URL } ?? url
  }

  /// Running from a mounted volume (its disk image), not from a folder on this Mac's disk.
  static var runningFromDiskImage: Bool {
    let path = originalBundleURL.standardizedFileURL.path
    return path.hasPrefix("/Volumes/") && !path.hasPrefix(applications.path + "/")
  }

  /// The disk image's mount point, if the app is on a mounted disk image (not another disk).
  static func diskImageMountPoint() -> String? {
    guard let volume = try? originalBundleURL.resourceValues(forKeys: [.volumeURLKey]).volume?.standardizedFileURL.path
    else { return nil }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    p.arguments = ["info", "-plist"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let images = info["images"] as? [[String: Any]] else { return nil }
    let mounts = images.flatMap { ($0["system-entities"] as? [[String: Any]]) ?? [] }.compactMap { $0["mount-point"] as? String }
    return mounts.contains(volume) ? volume : nil
  }

  enum MoveError: LocalizedError {
    case copyFailed(String)
    var errorDescription: String? {
      switch self {
      case .copyFailed(let why): return "Opticon couldn't be copied to Applications: \(why)"
      }
    }
  }

  /// Copies the app to /Applications (an older copy there goes to the Trash), then quits; once it has, the disk
  /// image is ejected and the copy opened. Throws (and stays open) if it couldn't be copied.
  @MainActor static func moveToApplicationsAndRelaunch() throws {
    let source = originalBundleURL
    let destination = applications.appendingPathComponent(source.lastPathComponent)
    let fm = FileManager.default
    do {
      if fm.fileExists(atPath: destination.path) { try fm.trashItem(at: destination, resultingItemURL: nil) }
      try fm.copyItem(at: source, to: destination)
    } catch {
      // Not allowed to write to /Applications (a standard account): ask for an administrator's password.
      try copyAsAdministrator(from: source, to: destination, after: error)
    }
    // Downloaded, the copy is quarantined like the image; it's the same notarized app the user already opened.
    run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", destination.path])

    let pid = ProcessInfo.processInfo.processIdentifier
    let eject = diskImageMountPoint().map { "/usr/bin/hdiutil detach -quiet \(quoted($0)) || true; " } ?? ""
    let script = "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; \(eject)/usr/bin/open \(quoted(destination.path))"
    let relaunch = Process()
    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
    relaunch.arguments = ["-c", script]
    try relaunch.run()
    NSApp.terminate(nil)
  }

  private static func copyAsAdministrator(from source: URL, to destination: URL, after error: Error) throws {
    let command = "/bin/rm -rf \(quoted(destination.path)) && /usr/bin/ditto \(quoted(source.path)) \(quoted(destination.path))"
    let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    var failure: NSDictionary?
    NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?.executeAndReturnError(&failure)
    if let failure {
      throw MoveError.copyFailed((failure[NSAppleScript.errorMessage] as? String) ?? error.localizedDescription)
    }
  }

  private static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

  private static func run(_ tool: String, _ arguments: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = arguments
    try? p.run()
    p.waitUntilExit()
  }
}
