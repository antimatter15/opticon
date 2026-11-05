// Vendored from https://github.com/riko2chen/AskForPermission (MIT, see LICENSE in this folder).
// Copied into Opticon rather than linked; local changes are marked "Opticon:".

import Foundation

enum PermissionRowCatalog {
    struct Entry: Identifiable {
        let id: String
        let kind: PermissionKind
        let accentSystemImage: String

        init(kind: PermissionKind, accentSystemImage: String) {
            self.id = kind.rawValue
            self.kind = kind
            self.accentSystemImage = accentSystemImage
        }
    }

    static let entries: [Entry] = [
        Entry(kind: .accessibility, accentSystemImage: "figure.wave"),
        Entry(kind: .screenRecording, accentSystemImage: "rectangle.inset.filled.and.cursorarrow"),
        Entry(kind: .inputMonitoring, accentSystemImage: "keyboard"),
        Entry(kind: .fullDiskAccess, accentSystemImage: "internaldrive"),
        Entry(kind: .developerTools, accentSystemImage: "hammer"),
        Entry(kind: .appManagement, accentSystemImage: "app.badge.checkmark"),
    ]
}
