// Opticon: light/dark-aware colors for the guide UI (the original hard-coded light-mode values).

import AppKit
import SwiftUI

enum GuideColors {
    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua, .vibrantDark, .vibrantLight]).map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
    }

    /// The well behind the draggable app icon (light gray in light mode).
    static let iconWell = NSColor(name: nil) { a in
        isDark(a) ? NSColor(calibratedWhite: 0.24, alpha: 1) : NSColor(calibratedWhite: 0.8902, alpha: 1)
    }

    /// Hairline borders (black 8% in light mode, white 12% in dark).
    static let hairline = NSColor(name: nil) { a in
        isDark(a) ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.08)
    }
}
