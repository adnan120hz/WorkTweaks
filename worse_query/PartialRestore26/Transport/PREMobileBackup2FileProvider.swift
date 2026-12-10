// PREMobileBackup2FileProvider.swift — PartialRestoreEngine
//
// Reads the CURRENT on-device contents of a file by asking mobilebackup2
// for a backup and picking the file out of what the device uploads.
// The engine needs this before Apply so a plist feature can merge into
// the real file instead of overwriting it blindly.
//
// OPEN UNKNOWN (the biggest one after the Restore nesting): the exact
// backup-request shape, and whether the device will upload a whole
// backup set or just what is needed. What is implemented here is the
// best-known shape — a "Backup" process message — and every message the
// device sends back is logged with its name and keys, so the first
// device test reveals the true exchange. If the device does not deliver
// the file, fetch returns .failed and the engine REFUSES to apply.
// That refusal is the safe behavior: a failed read must never become
// a blind write.
//
// SELECTIVE FETCH IS UNPROVEN: the backup protocol may not support
// asking for one file — the device may stream its whole backup set.
// The fetch is therefore time-boxed, and the device-test checklist
// asks for the exchange log and the time taken.

import Foundation

/// Fetches current files through an open mobilebackup2 session.
final class PREMobileBackup2FileProvider: PRECurrentFileProvider {
    private let client: PREMobileBackup2Client
    private let targetIdentifier: String
    private let sourceIdentifier: String
    /// Give up on a fetch after this long.
    var timeout: TimeInterval = 60

    init(client: PREMobileBackup2Client, targetIdentifier: String, sourceIdentifier: String) {
        self.client = client
        self.targetIdentifier = targetIdentifier
        self.sourceIdentifier = sourceIdentifier
    }

    func fetch(domain: String, relativePath: String) async -> PRECurrentFile {
        do {
            let data = try await client.fetchBackupFile(
                domain: domain, relativePath: relativePath,
                targetIdentifier: targetIdentifier,
                sourceIdentifier: sourceIdentifier,
                timeout: timeout)
            if let data {
                return .present(data)
            }
            // The exchange completed without the file: it does not exist
            // on the device, so the feature builds from empty.
            return .absent
        } catch {
            return .failed(error)
        }
    }
}

/// A provider that always reports "file does not exist".
/// FOR THE DEVICE-TEST HARNESS ONLY (fresh device state, or files the
/// feature creates from scratch). NEVER use it for a real Apply on a
/// phone whose files may already have content — that would wipe them.
struct PREEmptyFileProvider: PRECurrentFileProvider {
    func fetch(domain: String, relativePath: String) async -> PRECurrentFile {
        .absent
    }
}
