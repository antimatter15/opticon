import AppKit
import SwiftUI

/// Projects Opticon builds on, with the licenses that require their notices to ship with it.
enum Acknowledgements {
  struct Entry: Identifiable {
    let name: String
    let url: URL
    let note: String
    let license: String?
    var id: String { name }
  }

  static let entries: [Entry] = [
    Entry(
      name: "Dayflow",
      url: URL(string: "https://github.com/JerryZLiu/Dayflow")!,
      note: "Opticon's screen recorder (periodic screenshots saved as HEVC video) is adapted from Dayflow's.",
      license: #"""
      MIT License

      Copyright (c) 2025 Jerry Liu

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.
      """#),
    Entry(
      name: "Retrace",
      url: URL(string: "https://github.com/haseab/retrace")!,
      note: "The text search approach (tile change detection, region OCR caching) is ported from Retrace.",
      license: #"""
      MIT License

      Copyright (c) 2025 Retrace

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.
      """#),
    Entry(
      name: "AskForPermission",
      url: URL(string: "https://github.com/riko2chen/AskForPermission")!,
      note: "The guided permission flow during setup is vendored from AskForPermission.",
      license: #"""
      MIT License

      Copyright (c) 2026 Riko

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.
      """#),
    Entry(
      name: "screenpipe",
      url: URL(string: "https://github.com/screenpipe/screenpipe")!,
      note: "Ideas for privacy features came from screenpipe. No screenpipe code is included.",
      license: nil),
  ]
}

/// One row per acknowledged project: what came from it, a link, and its license.
struct AcknowledgementsList: View {
  var body: some View {
    ForEach(Acknowledgements.entries) { e in
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(e.name)
          Spacer()
          Link(destination: e.url) { Image(systemName: "arrow.up.right.square") }
            .help(e.url.absoluteString)
        }
        Text(e.note).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if let license = e.license {
          DisclosureGroup("License") {
            ScrollView {
              Text(license)
                .font(.system(size: 10, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 160)
          }
          .font(.caption)
        }
      }
    }
  }
}
