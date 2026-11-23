import XCTest
@testable import Opticon

/// Opt-in (OPTICON_SHOTS_PROBE=1): copies the newest transcript on the real library with its screenshots, and says what
/// went on the clipboard (put back as it was after). The RTFD is left in the scratch folder given, to look at.
final class TranscriptScreenshotsProbe: XCTestCase {
  @MainActor func testCopy() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["OPTICON_SHOTS_PROBE"] == "1")
    _ = NSApplication.shared
    let folder = Settings.shared.storageFolder
    let db = try XCTUnwrap(TextDatabase.readOnly(folder: folder))
    let now = Date().timeIntervalSince1970
    let all = db.captions(from: now - 86400 * 3, to: now); let caption = try XCTUnwrap(all.isEmpty ? nil : all[all.count / 2])
    let model = PlaybackModel(); model.database = db
    model.loadStandaloneTranscript(around: caption.start)
    for _ in 0..<500 where model.transcriptLines.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
    let pb = NSPasteboard.general
    let saved = (pb.pasteboardItems ?? []).map { item in item.types.map { ($0, item.data(forType: $0)) } }
    defer {
      pb.clearContents()
      pb.writeObjects(saved.map { types in
        let item = NSPasteboardItem()
        for (t, d) in types { if let d { item.setData(d, forType: t) } }
        return item
      })
    }
    // (The last 12 lines.)
    model.transcriptSelection = Set(model.transcriptLines.suffix(12).map(\.id))
    let t = Date()
    model.copyTranscriptWithScreenshots(all: false)
    for _ in 0..<6000 where model.copyingScreenshots != nil { try await Task.sleep(nanoseconds: 10_000_000) }
    let rtfd = try XCTUnwrap(pb.data(forType: .rtfd))
    let html = try XCTUnwrap(pb.string(forType: .html))
    let text = try XCTUnwrap(pb.string(forType: .string))
    if let out = ProcessInfo.processInfo.environment["OPTICON_SHOTS_OUT"] {
      let doc = try NSAttributedString(data: rtfd, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
      let wrapper = try doc.fileWrapper(from: NSRange(location: 0, length: doc.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
      try wrapper.write(to: URL(fileURLWithPath: out), options: .atomic, originalContentsURL: nil)
    }
    print(String(format: "PROBE %d lines, %d pictures, rtfd %d KB, html %d KB, %.1f s", text.split(separator: "\n").count,
                 html.components(separatedBy: "<img").count - 1, rtfd.count / 1024, html.utf8.count / 1024, Date().timeIntervalSince(t)))
    for (i, item) in (pb.pasteboardItems ?? []).enumerated() {
      print("PROBE item", i, item.types.map(\.rawValue).joined(separator: " "), item.string(forType: .fileURL) ?? "")
    }
    print("PROBE", text.split(separator: "\n").prefix(3).joined(separator: " | "))
  }
}
