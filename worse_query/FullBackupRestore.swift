import Foundation
import WorkTweaksBackupFFI

// MARK: - Full backup restore (Phase 3 — GATED OFF)
//
// The restore entry point exists so the Phase 3 task has
// the checks and the FFI call wired up — but it can NEVER
// run in this build:
//
//   * gateEnabled is false, and restore() refuses with an
//     honest error unless it is true.
//   * NO UI calls restore(). There is no restore button,
//     no restore row, and no confirmation screen in this
//     build.
//
// Why: restore is whole-backup-or-nothing, reboots the
// device, and the worst case is a failed boot needing a
// recovery-mode firmware restore (data loss without a valid
// backup elsewhere). Per the design doc, restore is only
// offered after an unmodified-backup restore test succeeds
// on the test phone. Until then the backup that gets
// restored is the MODIFIED backup in principle — but no
// restore runs at all.

enum FullBackupRestore {

    /// Hard gate. False in this build; flipping it alone
    /// enables nothing in the UI (there is no UI that calls
    /// restore()).
    static let gateEnabled = false

    enum RestoreError: Error {
        case gateClosed(String)
        case preCheckFailed(String)
        case restoreFailed(String)
    }

    /// Restore the backup at `backupDir` (the MODIFIED /
    /// edited backup, never the raw one — the user-confirmed
    /// flow). Refuses unless gateEnabled is true.
    ///
    /// Blocks; call off the main thread. The device reboots
    /// at the end (RestoreShouldReboot).
    static func restore(
        backupDir: URL,
        udid: String,
        pairingPath: String
    ) -> Result<String, RestoreError> {
        guard gateEnabled else {
            return .failure(.gateClosed("Restore is not available in this build. It stays off until an unmodified backup has been restored successfully on the test phone."))
        }
        switch preRestoreChecks(backupDir: backupDir, udid: udid) {
        case .failure(let error):
            return .failure(error)
        case .success:
            break
        }
        // Point the backup Rust core at the Local Dev VPN gateway,
        // the same target every other Airlift feature uses.
        "10.7.0.1".withCString { _ = wtb_set_target_host($0) }
        let options = restoreOptionsJSON()
        let root = backupDir.deletingLastPathComponent().path
        var outJSON: UnsafeMutablePointer<CChar>? = nil
        var outError: UnsafeMutablePointer<CChar>? = nil
        let rc = pairingPath.withCString { pairC in
            root.withCString { rootC in
                options.withCString { optsC in
                    al_restore_start(
                        pairC, rootC, optsC,
                        { _, msg in
                            guard let msg else { return }
                            FullBackupManager.handleLogLine(String(cString: msg))
                        },
                        nil,
                        { _, bytesDone, bytesTotal, filesDone, stage in
                            FullBackupManager.handleProgress(
                                bytesDone: bytesDone,
                                bytesTotal: bytesTotal,
                                filesDone: filesDone,
                                stage: stage.flatMap { String(validatingUTF8: $0) } ?? ""
                            )
                        },
                        nil,
                        &outJSON, &outError
                    )
                }
            }
        }
        let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
        let errStr = outError.flatMap { String(validatingUTF8: $0) }
        if let p = outJSON { wtb_string_free(p) }
        if let p = outError { wtb_string_free(p) }
        guard rc == 0 else {
            return .failure(.restoreFailed(errStr ?? "restore failed (rc=\(rc))"))
        }
        return .success(jsonStr ?? "Restore finished.")
    }

    // MARK: - Pre-restore checks
    //
    // Implemented now so they exist for the Phase 3 task.
    // Each returns a failure naming exactly what is wrong;
    // all must pass before any restore runs.

    /// All pre-restore checks, in order.
    static func preRestoreChecks(backupDir: URL, udid: String) -> Result<Void, RestoreError> {
        if case .failure(let error) = checkStatusFinished(backupDir: backupDir) { return .failure(error) }
        if case .failure(let error) = checkInfoPresent(backupDir: backupDir) { return .failure(error) }
        if case .failure(let error) = checkNotEncrypted(backupDir: backupDir) { return .failure(error) }
        if case .failure(let error) = checkManifestReadable(backupDir: backupDir) { return .failure(error) }
        if case .failure(let error) = checkBackupDirMatchesUDID(backupDir: backupDir, udid: udid) { return .failure(error) }
        return .success(())
    }

    /// Status.plist SnapshotState must be "finished" — an
    /// unfinished backup must never be restored.
    static func checkStatusFinished(backupDir: URL) -> Result<Void, RestoreError> {
        guard let status = plistDictionary(at: backupDir.appendingPathComponent("Status.plist")),
              (status["SnapshotState"] as? String) == "finished" else {
            return .failure(.preCheckFailed("Status.plist does not say this backup finished — refusing to restore an unfinished backup."))
        }
        return .success(())
    }

    /// Info.plist must be present — idevicebackup2 refuses
    /// to restore a backup without one.
    static func checkInfoPresent(backupDir: URL) -> Result<Void, RestoreError> {
        let infoURL = backupDir.appendingPathComponent("Info.plist")
        guard FileManager.default.fileExists(atPath: infoURL.path),
              plistDictionary(at: infoURL) != nil else {
            return .failure(.preCheckFailed("Info.plist is missing or unreadable — refusing to restore."))
        }
        return .success(())
    }

    /// Manifest.plist IsEncrypted must be false — encrypted
    /// backups are out of scope for this feature.
    static func checkNotEncrypted(backupDir: URL) -> Result<Void, RestoreError> {
        guard let manifest = plistDictionary(at: backupDir.appendingPathComponent("Manifest.plist")) else {
            return .failure(.preCheckFailed("Manifest.plist is missing or unreadable — refusing to restore."))
        }
        if (manifest["IsEncrypted"] as? NSNumber)?.boolValue == true {
            return .failure(.preCheckFailed("This backup is encrypted — encrypted restores are not supported."))
        }
        return .success(())
    }

    /// Manifest.db must open read-only and list its Files
    /// table — a manifest that cannot be read cannot be
    /// restored from.
    static func checkManifestReadable(backupDir: URL) -> Result<Void, RestoreError> {
        do {
            let files = try FullBackupManifestReader.listFiles(backupDir: backupDir)
            guard !files.isEmpty else {
                return .failure(.preCheckFailed("Manifest.db lists no files — refusing to restore an empty manifest."))
            }
        } catch {
            return .failure(.preCheckFailed("Manifest.db could not be read (\(error)) — refusing to restore."))
        }
        return .success(())
    }

    /// The backup dir's name must be the UDID being
    /// restored — restoring the wrong device's backup is a
    /// mistake this check exists to catch.
    static func checkBackupDirMatchesUDID(backupDir: URL, udid: String) -> Result<Void, RestoreError> {
        guard backupDir.lastPathComponent == udid || backupDir.lastPathComponent == "\(udid)-edited" else {
            return .failure(.preCheckFailed("Backup directory \(backupDir.lastPathComponent) does not match UDID \(udid) — refusing to restore."))
        }
        return .success(())
    }

    // MARK: - Restore options
    //
    // Matches idevicebackup2's restore options (design doc
    // §2.3): never restore system files, reboot at the end,
    // do not copy the backup aside first, preserve settings,
    // do not remove items that were not restored.

    static func restoreOptionsJSON() -> String {
        let options: [String: Any] = [
            "RestoreSystemFiles": false,
            "RestoreShouldReboot": true,
            "RestoreDontCopyBackup": true,
            "RestorePreserveSettings": true,
            "RemoveItemsNotRestored": false,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: options),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private static func plistDictionary(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return nil }
        return dict
    }
}
