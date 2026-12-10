// PREEngine.swift — PartialRestoreEngine
//
// The orchestrator. One Apply, end to end:
//   1. Lockdown handshake → device identity.
//   2. Fetch the CURRENT contents of every file the feature will touch.
//      SAFETY RULE: if a current file cannot be fetched, the engine
//      REFUSES to apply — it will never overwrite a plist blindly and
//      silently delete keys it has not seen. (A file that does not exist
//      on the device is fine: the feature builds from empty.)
//   3. Build the feature's payloads (merged into the current files).
//   4. Build the sparse backup; validate it matches the device.
//   5. Start mobilebackup2; restore; the phone reboots (normal on iOS 26).
//
// The engine never touches UI and never decides policy (which feature,
// whether a risky feature is confirmed) — the caller does that.

import Foundation

/// Where the phone's own lockdown service is reached.
/// On-device this is never the app sandbox's loopback: it is the tunnel
/// endpoint (see docs/TRANSPORT.md). No default is provided on purpose —
/// the caller must say where the tunnel is.
struct PREEndpoint {
    var lockdownHost: String
    var lockdownPort: UInt16 = 62078
}

/// What a current-file fetch returned for one path.
enum PRECurrentFile {
    /// The file exists; here are its bytes.
    case present(Data)
    /// The file does not exist on the device (feature builds from empty).
    case absent
    /// The fetch itself failed — the engine must refuse to apply.
    case failed(Error)
}

/// Supplies current on-device file contents before an Apply.
protocol PRECurrentFileProvider {
    func fetch(domain: String, relativePath: String) async -> PRECurrentFile
}

struct PREApplyResult {
    var featureID: String
    /// The phone is expected to reboot after a successful restore.
    var rebootExpected: Bool
    /// The sparse backup's SourceIdentifier (for the restore request).
    var sourceIdentifier: String
    /// The backup directory (kept for inspection after the test).
    var backupDirectory: URL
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

    private let endpoint: PREEndpoint
    private let pairing: PREPairingRecord
    private let workDirectory: URL
    /// Builds the current-file provider from a connected mobilebackup2
    /// session. Default: the real provider (backup fetch). The harness
    /// may substitute PREEmptyFileProvider — only for fresh device state.
    private let fileProviderFactory: (PREMobileBackup2Client, String, String) -> PRECurrentFileProvider

    init(endpoint: PREEndpoint, pairing: PREPairingRecord,
         workDirectory: URL,
         fileProviderFactory: @escaping (PREMobileBackup2Client, String, String) -> PRECurrentFileProvider = { client, target, source in
            PREMobileBackup2FileProvider(client: client, targetIdentifier: target, sourceIdentifier: source)
         }) {
        self.endpoint = endpoint
        self.pairing = pairing
        self.workDirectory = workDirectory
        self.fileProviderFactory = fileProviderFactory
    }

    /// Apply one feature. Throws on any failure; on success the phone
    /// is expected to reboot.
    func apply(feature: PREFeature, options: PRERestoreOptions = PRERestoreOptions()) async throws -> PREApplyResult {
        log("applying \(feature.id) (\(feature.displayName))")

        // 1. Lockdown handshake + device identity.
        let lockdown = PRELockdownClient(host: endpoint.lockdownHost, port: endpoint.lockdownPort)
        let device = try await lockdown.connect(pairing: pairing)
        log("device: \(device.logSummary)")
        defer { lockdown.disconnect() }

        // 2. MobileBackup2 session (used for the current-file fetch AND
        // the restore, on the same connection).
        let (servicePort, wantsSSL) = try await lockdown.startService("com.apple.mobilebackup2")
        log("mobilebackup2 on port \(servicePort) (ssl: \(wantsSSL))")
        let backup2 = PREMobileBackup2Client(host: endpoint.lockdownHost)
        backup2.onMessage = { [weak self] name, message in
            self?.log("mobilebackup2 ← \(name) keys=\(message.keys.sorted())")
        }
        backup2.onProgress = { [weak self] progress in
            self?.log("restore: \(progress.status) \(progress.percent.map { "\($0)%" } ?? "")")
            self?.onProgress?(progress)
        }
        backup2.onFilesServed = { [weak self] count in
            self?.onFilesServed?(count)
        }
        try await backup2.connect(port: servicePort, wantsSSL: wantsSSL, pairing: pairing)
        defer { backup2.disconnect() }

        // 3. Fetch the CURRENT contents of every file the feature touches.
        //    SAFETY RULE: if a current file cannot be fetched, the engine
        //    REFUSES to apply — it will never overwrite a plist blindly
        //    and silently delete keys it has not seen. (A file that does
        //    not exist on the device is fine: the feature builds from empty.)
        let fileProvider = fileProviderFactory(backup2, device.targetIdentifier, UUID().uuidString.uppercased())
        var currentFiles: [String: Data] = [:]
        for path in feature.touchedPaths {
            log("fetching current \(path.domain)/\(path.relativePath)")
            switch await fileProvider.fetch(domain: path.domain, relativePath: path.relativePath) {
            case .present(let data):
                currentFiles[path.relativePath] = data
            case .absent:
                log("  not present on device — feature builds from empty")
            case .failed(let error):
                throw PREError.restoreAborted(
                    "cannot read current \(path.relativePath): \(error) — " +
                    "refusing to overwrite it blindly")
            }
        }

        // 4. Feature payloads (merged into current contents).
        let payloads = try feature.payloads(currentFiles: currentFiles)
        guard !payloads.isEmpty else {
            throw PREError.featureNotApplicable("\(feature.id) produced no payloads")
        }
        log("payloads: \(payloads.count) file(s)")

        // 5. Sparse backup + device-match validation.
        let identity = PREBackupIdentity(device: device, backupName: "PartialRestoreEngine: \(feature.displayName)")
        let backupDir = workDirectory
            .appendingPathComponent("sparse-\(feature.id)-\(UUID().uuidString.prefix(8))")
        let backup = try PREBackupBuilder.build(identity: identity, files: payloads, directory: backupDir)
        guard device.matches(backup: backup.identity) else {
            throw PREError.deviceMismatch("sparse backup does not match the connected device")
        }
        log("sparse backup built at \(backupDir.path) (\(backup.fileIDs.count) file(s))")

        // 6. Restore on the same mobilebackup2 session.
        try await backup2.restore(
            backup: backup,
            targetIdentifier: device.targetIdentifier,
            sourceIdentifier: backup.sourceIdentifier,
            options: options)
        log("restore finished — reboot expected")

        return PREApplyResult(featureID: feature.id, rebootExpected: true,
                              sourceIdentifier: backup.sourceIdentifier,
                              backupDirectory: backupDir)
    }
}
