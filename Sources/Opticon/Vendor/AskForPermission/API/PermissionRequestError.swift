// Vendored from https://github.com/riko2chen/AskForPermission (MIT, see LICENSE in this folder).
// Copied into Opticon rather than linked; local changes are marked "Opticon:".

import Foundation

public struct PermissionRequestError: Error, Sendable, Equatable {
    public enum Code: String, Sendable {
        case missingHostApplicationBundle
        case settingsWindowNotFound
        case openSystemSettingsFailed
    }

    public let code: Code
    public let message: String

    public init(code: Code, message: String) {
        self.code = code
        self.message = message
    }
}

extension PermissionRequestError: LocalizedError {
    public var errorDescription: String? { message }
}
