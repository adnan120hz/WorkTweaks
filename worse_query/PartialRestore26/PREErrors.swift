// PREErrors.swift — PartialRestoreEngine
//
// Every failure the engine can report. Errors carry the exact step that
// failed so a device-test log can say where the restore stopped.

import Foundation

enum PREError: Error, CustomStringConvertible {
    case notConnected(String)
    case timeout(String)
    case socketClosed(String)
    case invalidMessage(String)
    case lockdownRejected(String)
    case pairingMissing(String)
    case sessionFailed(String)
    case serviceStartFailed(String)
    case deviceMismatch(String)
    case backupBuildFailed(String)
    case restoreRejected(String)
    case restoreAborted(String)
    case featureNotApplicable(String)
    case fileNotFound(String)
    case cancelled

    var description: String {
        switch self {
        case .notConnected(let m): return "not connected: \(m)"
        case .timeout(let m): return "timeout: \(m)"
        case .socketClosed(let m): return "socket closed: \(m)"
        case .invalidMessage(let m): return "invalid message: \(m)"
        case .lockdownRejected(let m): return "lockdown rejected: \(m)"
        case .pairingMissing(let m): return "pairing record missing: \(m)"
        case .sessionFailed(let m): return "session failed: \(m)"
        case .serviceStartFailed(let m): return "service start failed: \(m)"
        case .deviceMismatch(let m): return "device mismatch: \(m)"
        case .backupBuildFailed(let m): return "backup build failed: \(m)"
        case .restoreRejected(let m): return "restore rejected: \(m)"
        case .restoreAborted(let m): return "restore aborted: \(m)"
        case .featureNotApplicable(let m): return "feature not applicable: \(m)"
        case .fileNotFound(let m): return "file not found: \(m)"
        case .cancelled: return "cancelled"
        }
    }
}
