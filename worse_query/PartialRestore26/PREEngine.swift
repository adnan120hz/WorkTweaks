// PREEngine.swift — PartialRestoreEngine
//
// The orchestrator. One Apply, end to end. All device I/O goes
// through the WorkTweaks-owned Rust FFI (rust-core/src/partial.rs),
// which reaches mobilebackup2 over RSD using the EXISTING
// RemotePairing record's keys — no certificates, no legacy TLS,
// no Strengthen step. (The first version of this engine spoke the
// pre-iOS-17 USB lockdownd path — plain TCP to port 62078 plus a
// mutual-TLS session with X.509 certificates from a legacy pairing
// record. On iOS 27 the app's only pairing record is the iOS 17+
// RemotePairing record (keys only), so every Apply failed before
// it connected, and demanding legacy certificates was the wrong
// requirement. Reworked 2026-12-10.)
//
//   1. Device identity via al_pre_device_info (lockdown GetValue
//      over the RSD tunnel — read-only).
//   2. The merge base arrives with the call: saved copies of the
//      files the feature touches (captured by the app's Backup
//      step) plus the paths recorded as absent on the device.
//      SAFETY RULE: a touched path with neither a saved copy nor
//      an absence record REFUSES the Apply — the engine will never
//      overwrite a plist blindly and silently delete keys it has
//      not seen. (A file recorded absent is fine: the feature
//      builds from empty.)
//      The engine NEVER fetches the current file from the device:
//      a mobilebackup2 Backup exchange has no selective-file
//      request, so reading one small file makes the device upload
//      its whole backup set — multi-GB, and the daemon refuses to
//      start when free space is smaller than the data to back up
//      (MBErrorDomain/105, seen on a device test 2026-12-10).
//   3. Build the feature's payloads (merged into the saved files).
//   4. Build the sparse backup; validate it matches the device.
//   5. Restore via al_pre_restore (mobilebackup2 Restore exchange of
//      the Swift-built sparse backup); the phone reboots (normal on
//      iOS 26). The payload bytes are returned so the caller can
//      record them as the new merge base.
//
// The engine never touches UI and never decides policy (which feature,
// whether a risky feature is confirmed) — the caller does that.
// Every FFI call BLOCKS — the bridge runs the engine off the main
// thread (GCD global queue + semaphore, 600s backstop), like the
// runners. The engine is synchronous for that reason: the FFI calls
// are blocking C calls and cannot be awaited.

import Foundation
import WorkTweaksBackupFFI

/// Progress reported by the device during a restore.
struct PRERestoreProgress {
    /// 0...100 when a percentage can be computed, else nil.
    var percent: Int?
    /// The device's status string, e.g. "restore", "Complete".
    var status: String
    var message: String?
}

/// Restore options sent with the Restore request.
/// Defaults are the conservative sparse-restore set: restore only the
/// files in the backup, do not wipe anything the backup does not contain.
struct PRERestoreOptions {
    /// Restore system-domain files (the plist locations used here).
    var systemFiles = true
    /// Ask the device to reboot after the restore (normal on iOS 26).
    var shouldReboot = true
    /// Do not copy files the device does not ask for.
    var dontCopy = true
    /// Keep the device's settings that the backup does not touch.
    var preserveSettings = true
    /// MUST stay false: a sparse backup must never wipe files it does
    /// not contain.
    var removeItemsNotRestored = false

    /// JSON the Rust FFI's parse_restore_options accepts (Restore*
    /// keys — the same keys the full restore sends).
    var restoreOptionsJSON: String {
        let dict: [String: Bool] = [
            "RestoreSystemFiles": systemFiles,
            "RestoreShouldReboot": shouldReboot,
            "RestoreDontCopyBackup": dontCopy,
            "RestorePreserveSettings": preserveSettings,
            "RemoveItemsNotRestored": removeItemsNotRestored,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }
}

struct PREApplyResult {
    var featureID: String
    /// The phone is expected to reboot after a successful restore.
    var rebootExpected: Bool
    /// The sparse backup's SourceIdentifier (for the restore request).
    var sourceIdentifier: String
    /// The backup directory (kept for inspection after the test).
    var backupDirectory: URL
    /// The exact payload bytes the engine wrote — the caller
    /// records them as the new merge base for the inverse feature.
    var appliedFiles: [PREBackupFile]
}

/// The al_pre_device_info JSON, decoded (never logged in full:
//  UDID and serial number are sensitive).
private struct PREDeviceInfoJSON: Decodable {
    var udid: String
    var device_name: String
    var product_type: String
    var product_version: String
    var build_version: String
    var serial_number: String
}

/// Box the C progress/log callbacks recover through their ctx
/// pointer. The FFI call is synchronous, so a local strong
/// reference keeps the box alive for the whole call; the callbacks
/// only ever touch it through the ctx pointer, never by capture
/// (C function pointers cannot capture).
private final class PRERestoreCallbackBox: @unchecked Sendable {
    var log: ((String) -> Void)?
    var onProgress: ((PRERestoreProgress) -> Void)?
    var onFilesServed: ((Int) -> Void)?
    nonisolated init() {}
}

final class PREEngine {
    /// Human-readable log lines (step, message). The device-test harness
    /// writes these to the app Log.
    var log: (String) -> Void = { print("[PREEngine] \($0)") }
    /// Restore progress (percent + status), in addition to the log.
    /// WorkTweaks port adaptation: the bridge maps this onto the
    /// runners' progress callback.
    var onProgress: ((PRERestoreProgress) -> Void)?
    /// Cumulative number of files served to the device, in addition
    /// to the log. WorkTweaks port adaptation (same purpose).
    var onFilesServed: ((Int) -> Void)?

    /// Path of the pairing file (the iOS 17+ RemotePairing record).
    /// The Rust FFI reads it directly; its keys authenticate the
    /// RSD session — no certificates are involved.
    private let pairingPath: String
    private let workDirectory: URL

    init(pairingPath: String, workDirectory: URL) {
        self.pairingPath = pairingPath
        self.workDirectory = workDirectory
    }

    /// Apply one feature. Throws on any failure; on success the phone
    /// is expected to reboot. BLOCKS — call off the main thread.
    /// - Parameters:
    ///   - savedFiles: the merge base — saved copies of the files
    ///     this feature touches, keyed by relative path (from the
    ///     app's Backup step).
    ///   - absentPaths: relative paths recorded as absent on the
    ///     device (the feature builds from empty for those).
    ///   - unknownPaths: relative paths whose on-device state the
    ///     Backup step could NOT read (escape grant refused, no
    ///     local full backup). The feature builds from empty for
    ///     those too — the legacy engine and Nugget both write a
    ///     fresh file in this case — and the Log says so plainly.
    ///     A touched path in none of the three still refuses the
    ///     Apply before any tunnel is dialed: that means the Backup
    ///     step was never attempted at all. The engine never
    ///     fetches from the device.
    func apply(feature: PREFeature, options: PRERestoreOptions = PRERestoreOptions(),
               savedFiles: [String: Data], absentPaths: Set<String>,
               unknownPaths: Set<String> = []) throws -> PREApplyResult {
        log("applying \(feature.id) (\(feature.displayName))")

        // 1. Device identity (read-only, over the RSD tunnel).
        let device = try deviceInfo()
        log("device: \(device.logSummary)")

        // 2. Merge base from the caller — no fetch, ever.
        //    SAFETY RULE: a touched path with neither a saved copy
        //    nor an absence record refuses the Apply — unless the
        //    Backup step ran and recorded the state as unreadable
        //    (unknownPaths): then the feature builds from empty,
        //    exactly like the legacy engine and Nugget, and the
        //    Log records that the file is written fresh. The
        //    engine will never overwrite a plist blindly and
        //    silently delete keys it has not seen — except in
        //    that logged unknown case, where there is nothing to
        //    merge into because the state could not be read.
        var currentFiles: [String: Data] = [:]
        for path in feature.touchedPaths {
            if let data = savedFiles[path.relativePath] {
                log("merge base for \(path.relativePath): saved copy (\(data.count) bytes)")
                currentFiles[path.relativePath] = data
            } else if absentPaths.contains(path.relativePath) {
                log("merge base for \(path.relativePath): recorded absent — feature builds from empty")
            } else if unknownPaths.contains(path.relativePath) {
                log("merge base for \(path.relativePath): state unreadable — no saved copy; feature builds from empty (fresh file, only this feature's keys; any other entries in the original file will be lost)")
            } else {
                throw PREError.restoreAborted(
                    "no saved copy of \(path.relativePath) — do the backup step first, then try again")
            }
        }

        // 3. Feature payloads (merged into the saved files).
        let payloads = try feature.payloads(currentFiles: currentFiles)
        guard !payloads.isEmpty else {
            throw PREError.featureNotApplicable("\(feature.id) produced no payloads")
        }
        log("payloads: \(payloads.count) file(s)")

        // 4. Sparse backup + device-match validation.
        let identity = PREBackupIdentity(device: device, backupName: "PartialRestoreEngine: \(feature.displayName)")
        let backupDir = workDirectory
            .appendingPathComponent("sparse-\(feature.id)-\(UUID().uuidString.prefix(8))")
        let backup = try PREBackupBuilder.build(identity: identity, files: payloads, directory: backupDir)
        guard device.matches(backup: backup.identity) else {
            throw PREError.deviceMismatch("sparse backup does not match the connected device")
        }
        log("sparse backup built at \(backupDir.path) (\(backup.fileIDs.count) file(s))")

        // 5. Restore the sparse backup over RSD.
        try restore(backupDirectory: backupDir, options: options)
        log("restore finished — reboot expected")

        return PREApplyResult(featureID: feature.id, rebootExpected: true,
                              sourceIdentifier: backup.sourceIdentifier,
                              backupDirectory: backupDir,
                              appliedFiles: payloads)
    }

    // MARK: - FFI steps

    /// al_pre_device_info: lockdown identity over the RSD tunnel.
    /// Read-only — no backup, no restore, no device write.
    private func deviceInfo() throws -> PREDeviceIdentity {
        let json = try callFFI(
            failure: { PREError.notConnected("device identity failed: \($0)") }
        ) { pairC in
            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = al_pre_device_info(pairC, &outJSON, &outError)
            return (rc, outJSON, outError)
        }
        guard let data = json.data(using: .utf8),
              let info = try? JSONDecoder().decode(PREDeviceInfoJSON.self, from: data) else {
            throw PREError.notConnected("device identity returned unparseable JSON")
        }
        return PREDeviceIdentity(
            productType: info.product_type,
            productVersion: info.product_version,
            buildVersion: info.build_version,
            serialNumber: info.serial_number,
            targetIdentifier: info.udid,
            deviceName: info.device_name)
    }

    /// al_pre_restore: restore the Swift-built sparse backup dir.
    private func restore(backupDirectory: URL, options: PRERestoreOptions) throws {
        let box = PRERestoreCallbackBox()
        box.log = log
        box.onProgress = onProgress
        box.onFilesServed = onFilesServed
        let boxPtr = Unmanaged.passUnretained(box).toOpaque()
        let optionsJSON = options.restoreOptionsJSON
        // The callbacks are non-capturing C function pointers: they
        // recover the box through ctx only.
        let logCb: ALLogCallback = { ctx, msg in
            guard let ctx, let msg else { return }
            let box = Unmanaged<PRERestoreCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            box.log?(String(cString: msg))
        }
        let progressCb: ALBackupProgressCb = { ctx, bytesDone, bytesTotal, filesDone, stage in
            guard let ctx else { return }
            let box = Unmanaged<PRERestoreCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            // Files first: the runner's progress line reads the
            // files-served count when onProgress fires.
            box.onFilesServed?(Int(filesDone))
            let percent: Int? = bytesTotal > 0
                ? Int((Double(bytesDone) / Double(bytesTotal) * 100).rounded())
                : nil
            let stageStr = stage.flatMap { String(validatingUTF8: $0) } ?? ""
            box.onProgress?(PRERestoreProgress(percent: percent, status: stageStr, message: nil))
        }
        _ = try callFFI(
            failure: { PREError.restoreRejected("restore failed: \($0)") }
        ) { pairC in
            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = backupDirectory.path.withCString { dirC in
                optionsJSON.withCString { optsC in
                    al_pre_restore(pairC, dirC, optsC, logCb, boxPtr, progressCb, boxPtr, &outJSON, &outError)
                }
            }
            return (rc, outJSON, outError)
        }
    }

    // MARK: - FFI plumbing

    /// Run one FFI call and turn its (rc, out_json, out_error) into
    /// a JSON string or a typed error. Frees both out-pointers.
    /// `call` receives the pairing-path C string; it must pass it as
    /// the call's first argument.
    private func callFFI(
        failure: (String) -> PREError,
        call: (UnsafePointer<CChar>) -> (Int32, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<CChar>?)
    ) throws -> String {
        var result: Result<String, PREError>!
        pairingPath.withCString { pairC in
            let (rc, outJSON, outError) = call(pairC)
            let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
            let errStr = outError.flatMap { String(validatingUTF8: $0) }
            if let p = outJSON { wtb_string_free(p) }
            if let p = outError { wtb_string_free(p) }
            guard rc == 0, let jsonStr else {
                result = .failure(failure(tunnelAwareError(errStr ?? "FFI call failed (rc=\(rc)) with no error string")))
                return
            }
            result = .success(jsonStr)
        }
        return try result.get()
    }

    /// The tunnel-down tell: an RSD connection-refused error means
    /// the loopback VPN is off — that was the real blocker in the
    /// 2026-12-10 device test, and it must never again be reported
    /// as a pairing problem. A pairing file that cannot be read is
    /// still named as a pairing problem.
    private func tunnelAwareError(_ message: String) -> String {
        let lower = message.lowercased()
        if lower.contains("rsd connect")
            || lower.contains("connection refused")
            || lower.contains("tunnelfailure") {
            return "the loopback VPN is off — the phone's RSD service refused the connection. " +
                "Connect your VPN app (e.g. Local Dev VPN) so the tunnel is up, then try again."
        }
        if lower.contains("failed to read pairing file") {
            return "no pairing file — go to Sandbox → Utilities → Get Pairing File and import one first"
        }
        if lower.contains("device locked") || lower.contains("mberrordomain/208") || lower.contains("error 208") {
            return "the iPhone is locked — unlock it with Face ID or your passcode, then try again."
        }
        return message
    }
}
