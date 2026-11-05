// Vendored from https://github.com/riko2chen/AskForPermission (MIT, see LICENSE in this folder).
// Copied into Opticon rather than linked; local changes are marked "Opticon:".

import SwiftUI

struct ScreenRectReader: NSViewRepresentable {
    @Binding var rect: CGRect

    func makeNSView(context: Context) -> RowRectProbeView.ProbeView {
        RowRectProbeView.ProbeView(onUpdate: { newRect in
            DispatchQueue.main.async { rect = newRect }
        })
    }

    func updateNSView(_ nsView: RowRectProbeView.ProbeView, context: Context) {}
}
