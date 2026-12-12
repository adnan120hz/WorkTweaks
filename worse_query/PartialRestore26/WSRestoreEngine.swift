// WSRestoreEngine.swift — WorkTweaks
//
// The six-feature partial-restore engine.
//
// The method, on EVERY iOS version, is the WorkSlop package's
// partial restore (IOS27PartialRestore / PartialRestoreEngine):
// a legacy MBDB backup synthesized from nothing — iOS 26 host
// numbers (Status 2.4 / Manifest 9.1 / SystemDomainsVersion 20.0),
// flat payloads named by fileID, no Manifest.db. There is NO
// backup session anywhere in this method: no device pull, no AFC
// backup, no prune, no merge base. The feature builds from empty
// (fresh file, only its keys). The manual photo/video backup the
// user already has is separate — it is the safety net, not part
// of this flow.
//
//   1. Device identity via al_pre_device_info (lockdown GetValue over
//      the RSD tunnel — read-only).
//   2. Build the feature's payloads from empty.
//   3. Domain gate (iOS 27): refuse banned / PosterBoard /
//      unknown-domain payloads before any device work.
//   4. Write the host manifests + Manifest.mbdb + flat payloads
//      into <backupRoot>/<udid>/, and remove Manifest.db.
//   5. Restore via al_pre_restore (mobilebackup2 Restore exchange
//      of the synthesized backup). ShouldReboot is FALSE: the
//      user restarts manually — the menus already say so.
//
// Honest warning, from the package's own file: the package calls
// this MBDB-on-27 method "a diagnostic switch, not a fix" and
// "expected to fail at the restore step on a real iOS 27 device".
// The first device test settles it — CI green is not proof.
//
// The engine never touches UI and never decides policy (which
// feature, whether a risky feature is confirmed) — the caller does
// that. Every FFI call BLOCKS — the bridge runs the engine off the
// main thread (GCD global queue + semaphore, 600s backstop), like
// the runners. The engine is synchronous for that reason: the FFI
// calls are blocking C calls and cannot be awaited.
//
// The transport is WorkTweaks' proven RSD path (Rust FFI,
// `al_pre_device_info` / `al_pre_restore`), which reaches mobilebackup2 over RSD using the
// EXISTING RemotePairing record's keys — no certificates, no legacy
// TLS, no Strengthen step.

import Foundation
import UIKit
import WorkTweaksBackupFFI

/// One engine error, carrying the step that failed.
struct WSError: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

/// Progress reported by the device during a restore.
struct WSRestoreProgress {
    /// 0...100 when a percentage can be computed, else nil.
    var percent: Int?
    /// The device's status string, e.g. "restore", "Complete".
    var status: String
    var message: String?
}

/// Restore options sent with the Restore request.
/// Exactly the reference engine's option set: ONLY
/// `RestoreShouldReboot` and `RestoreSystemFiles` — the other
/// three keys are ABSENT from the plist, not defaulted. The Rust
/// FFI's `RestoreOptions.sparse` makes `to_plist` emit exactly
/// those two keys; the full restore path never sets it, so its
/// 5-key plist is unchanged. No reboot — the user restarts manually.
struct WSRestoreOptions {
    /// Restore system-domain files (the plist locations used here).
    var systemFiles = true
    /// False: the device does not reboot after the restore; the user
    /// restarts manually (the menus say so).
    var shouldReboot = false
    /// Sparse (partial) restore: emit only the two keys above.
    var sparse = true

    /// JSON the Rust FFI's parse_restore_options accepts.
    var restoreOptionsJSON: String {
        let dict: [String: Any] = [
            "RestoreSystemFiles": systemFiles,
            "RestoreShouldReboot": shouldReboot,
            "sparse": sparse,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }
}

struct WSApplyResult {
    var featureID: String
    /// The phone does NOT reboot after a successful restore on this
    /// engine — the user restarts manually.
    var rebootExpected: Bool { false }
    /// The backup directory (kept for inspection after the test).
    var backupDirectory: URL
}

/// The al_pre_device_info JSON, decoded (never logged in full:
//  UDID and serial number are sensitive).
private struct WSDeviceInfoJSON: Decodable {
    var udid: String
    var device_name: String
    var product_type: String
    var product_version: String
    var build_version: String
    var serial_number: String
}

/// Device identity, read from the connected iPhone at runtime via
/// the lockdown dictionary the app already has. Nothing is hardcoded
/// to one phone model.
struct WSDeviceIdentity {
    var productType: String
    var productVersion: String
    var buildVersion: String
    var serialNumber: String
    var targetIdentifier: String
    var deviceName: String

    /// iOS major version, from "27.0.1" etc.
    var majorVersion: Int {
        Int(productVersion.split(separator: ".").first ?? "") ?? 0
    }

    /// iOS 27+ speaks the sqlite Manifest.db; iOS 26 and below the
    /// legacy MBDB format.
    var isIOS27OrLater: Bool { majorVersion >= 27 }

    /// One-line summary for the Log (no UDID, no serial).
    var logSummary: String {
        "\(productType) iOS \(productVersion) (\(buildVersion)), \"\(deviceName)\""
    }
}

/// Box the C progress/log callbacks recover through their ctx
/// pointer. The FFI call is synchronous, so a local strong
/// reference keeps the box alive for the whole call; the callbacks
/// only ever touch it through the ctx pointer, never by capture
/// (C function pointers cannot capture).
private final class WSRestoreCallbackBox: @unchecked Sendable {
    var log: ((String) -> Void)?
    var onProgress: ((WSRestoreProgress) -> Void)?
    var onFilesServed: ((Int) -> Void)?
    nonisolated init() {}
}

final class WSRestoreEngine {
    /// Human-readable log lines (step, message). The device-test
    /// harness writes these to the app Log.
    var log: (String) -> Void = { print("[WSRestoreEngine] \($0)") }
    /// Restore progress (percent + status), in addition to the log.
    var onProgress: ((WSRestoreProgress) -> Void)?
    /// Cumulative number of files served to the device, in addition
    /// to the log.
    var onFilesServed: ((Int) -> Void)?

    /// Path of the pairing file (the iOS 17+ RemotePairing record).
    /// The Rust FFI reads it directly; its keys authenticate the
    /// RSD session — no certificates are involved.
    private let pairingPath: String
    private let backupRoot: URL

    init(pairingPath: String, backupRoot: URL = WSPaths.workRoot) {
        self.pairingPath = pairingPath
        self.backupRoot = backupRoot
    }

    /// Apply one feature. Throws on any failure; on success the
    /// phone does NOT reboot — the user restarts manually. BLOCKS —
    /// call off the main thread.
    func apply(feature: WSFeature, options: WSRestoreOptions = WSRestoreOptions()) throws -> WSApplyResult {
        log("applying \(feature.id) (\(feature.displayName))")

        // 1. Device identity (read-only, over the RSD tunnel).
        let device = try deviceInfo()
        log("device: \(device.logSummary)")

        let deviceDir = WSPaths.deviceDir(backupRoot: backupRoot, udid: device.targetIdentifier)

        if device.isIOS27OrLater {
            try applyIOS27(feature: feature, device: device, deviceDir: deviceDir, options: options)
        } else {
            try applyLegacy(feature: feature, device: device, deviceDir: deviceDir, options: options)
        }

        // Success: remember the daemon selection this Apply just
        // wrote, so the next daemon-file write merges it in instead
        // of silently undoing it (see WSDaemonState). Only the
        // daemon features touch this state.
        switch feature.id {
        case "disable-thermal": WSDaemonState.thermalOn = true
        case "enable-thermal": WSDaemonState.thermalOn = false
        case "block-ota": WSDaemonState.otaOn = true
        case "daemons":
            if let daemons = feature as? WSDaemonsFeature {
                // Bigger-saving quota (Plus 2 applies, Pro
                // unlimited, no free use): counted here, not
                // in the view, because only the engine knows
                // the exact selection that just landed. An
                // apply counts only when it CHANGES the
                // bigger-saving selection to a different
                // non-empty set — re-applying the same set
                // while changing safe-list toggles is free,
                // and turning the whole list back off is
                // free. The overall Daemons counter is
                // recorded by the menu's apply section, like
                // Disable Thermal's.
                let biggerSaving = Set(WSDaemonKeys.biggerSaving)
                let appliedBigger = daemons.disabledLabels.intersection(biggerSaving)
                let rememberedBigger = WSDaemonState.daemonsDisabled.intersection(biggerSaving)
                if !appliedBigger.isEmpty, appliedBigger != rememberedBigger {
                    ThermalDIFreeUse.recordSuccess(for: .daemonsBiggerSaving)
                }
                WSDaemonState.daemonsDisabled = daemons.disabledLabels
            }
        default: break
        }

        log("restore finished — restart the iPhone manually for the change to take effect")
        return WSApplyResult(featureID: feature.id, backupDirectory: deviceDir)
    }

    // MARK: - iOS 27 : MBDB partial restore (WorkSlop package method)

    private func applyIOS27(feature: WSFeature, device: WSDeviceIdentity,
                            deviceDir: URL, options: WSRestoreOptions) throws {
        // The package's IOS27PartialRestore.makeBackup, on
        // WorkTweaks' own RSD restore transport: a legacy MBDB
        // backup synthesized from nothing — iOS 26 host numbers,
        // flat payloads named by fileID, no Manifest.db. No backup
        // pull, no AFC, no prune, no merge base. The feature builds
        // from empty (fresh file, only its keys; any other entries
        // in the original file will be lost).
        let payloads = try feature.payloads(currentFiles: [:], ios27: true)
        guard !payloads.isEmpty else {
            throw WSError("\(feature.id) produced no payloads")
        }
        // Domain gate first, before any device work.
        try WSRestoreDomains.validate(payloads)

        try? FileManager.default.removeItem(at: deviceDir)
        try WSHostManifests.ensure(deviceDir: deviceDir, udid: device.targetIdentifier,
                                   ios27: false, isFullBackup: false)
        log("iOS 27: synthesizing an MBDB partial-restore backup (no device pull) — the feature "
            + "builds from empty (fresh file, only this feature's keys; any other entries in the "
            + "original file will be lost)")

        for payload in payloads {
            let fileID = WSMBDBManifest.fileID(domain: payload.domain,
                                               relativePath: payload.normalizedRelativePath)
            try payload.contents.write(to: deviceDir.appendingPathComponent(fileID))
        }
        let rows = WSMBDBManifest.rows(for: payloads)
        try WSMBDBManifest.encode(rows).write(to: deviceDir.appendingPathComponent("Manifest.mbdb"))
        // No sqlite manifest on this branch.
        try? FileManager.default.removeItem(at: deviceDir.appendingPathComponent("Manifest.db"))
        log("MBDB backup: \(rows.count) row(s), \(payloads.count) payload file(s)")

        // Restore the synthesized backup over RSD.
        try restore(backupDirectory: deviceDir, options: options)
    }

    // MARK: - iOS 26 and below : synthesize MBDB / restore

    private func applyLegacy(feature: WSFeature, device: WSDeviceIdentity,
                             deviceDir: URL, options: WSRestoreOptions) throws {
        // No device pull on the legacy branch: the backup is
        // synthesized from nothing, and the feature builds from
        // empty (fresh file, only this feature's keys).
        try? FileManager.default.removeItem(at: deviceDir)
        try WSHostManifests.ensure(deviceDir: deviceDir, udid: device.targetIdentifier,
                                   ios27: false, isFullBackup: false)
        log("iOS \(device.majorVersion): synthesizing a legacy MBDB backup (no device pull on "
            + "iOS 26 and below) — the feature builds from empty (fresh file, only this "
            + "feature's keys; any other entries in the original file will be lost)")

        let payloads = try feature.payloads(currentFiles: [:], ios27: false)
        guard !payloads.isEmpty else {
            throw WSError("\(feature.id) produced no payloads")
        }
        for payload in payloads {
            let fileID = WSMBDBManifest.fileID(domain: payload.domain,
                                               relativePath: payload.normalizedRelativePath)
            try payload.contents.write(to: deviceDir.appendingPathComponent(fileID))
        }
        let rows = WSMBDBManifest.rows(for: payloads)
        try WSMBDBManifest.encode(rows).write(to: deviceDir.appendingPathComponent("Manifest.mbdb"))
        // No sqlite manifest on the legacy branch.
        try? FileManager.default.removeItem(at: deviceDir.appendingPathComponent("Manifest.db"))
        log("MBDB backup: \(rows.count) row(s), \(payloads.count) payload file(s)")

        try restore(backupDirectory: deviceDir, options: options)
    }

    // MARK: - FFI steps

    /// al_pre_device_info: lockdown identity over the RSD tunnel.
    /// Read-only — no backup, no restore, no device write.
    private func deviceInfo() throws -> WSDeviceIdentity {
        let json = try callFFI(
            failure: { WSError("device identity failed: \($0)") }
        ) { pairC in
            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = al_pre_device_info(pairC, &outJSON, &outError)
            return (rc, outJSON, outError)
        }
        guard let data = json.data(using: .utf8),
              let info = try? JSONDecoder().decode(WSDeviceInfoJSON.self, from: data) else {
            throw WSError("device identity returned unparseable JSON")
        }
        return WSDeviceIdentity(
            productType: info.product_type,
            productVersion: info.product_version,
            buildVersion: info.build_version,
            serialNumber: info.serial_number,
            targetIdentifier: info.udid,
            deviceName: info.device_name)
    }

    /// al_pre_restore: restore the synthesized backup dir.
    private func restore(backupDirectory: URL, options: WSRestoreOptions) throws {
        let box = WSRestoreCallbackBox()
        box.log = log
        box.onProgress = onProgress
        box.onFilesServed = onFilesServed
        let boxPtr = Unmanaged.passUnretained(box).toOpaque()
        let optionsJSON = options.restoreOptionsJSON
        // The callbacks are non-capturing C function pointers: they
        // recover the box through ctx only.
        let logCb: ALLogCallback = { ctx, msg in
            guard let ctx, let msg else { return }
            let box = Unmanaged<WSRestoreCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            box.log?(String(cString: msg))
        }
        let progressCb: ALBackupProgressCb = { ctx, bytesDone, bytesTotal, filesDone, stage in
            guard let ctx else { return }
            let box = Unmanaged<WSRestoreCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            // Files first: the runner's progress line reads the
            // files-served count when onProgress fires.
            box.onFilesServed?(Int(filesDone))
            let percent: Int? = bytesTotal > 0
                ? Int((Double(bytesDone) / Double(bytesTotal) * 100).rounded())
                : nil
            let stageStr = stage.flatMap { String(validatingUTF8: $0) } ?? ""
            box.onProgress?(WSRestoreProgress(percent: percent, status: stageStr, message: nil))
        }
        _ = try callFFI(
            failure: { WSError("restore failed: \($0)") }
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
        failure: (String) -> WSError,
        call: (UnsafePointer<CChar>) -> (Int32, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<CChar>?)
    ) throws -> String {
        var result: Result<String, WSError>!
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

// MARK: - Runner

/// Runs one plist feature on the new engine. Blocks; call off the
/// main thread. The device does NOT reboot at the end — the caller
/// tells the user to restart manually.
///
/// Everything else mirrors the legacy runners: transport gate,
/// KeepAlive (audio) + background task, synchronous blocking call
/// off the main thread, progress callback shape, honest failure
/// messages. Disable Dynamic Island and everything else keep the
/// legacy runners — this file serves ONLY the six features.
enum WSRestoreRunner {

    enum RunError: Error {
        case message(String)
    }

    /// Progress callback: bytes/files done, stage string.
    /// Mirrors FullBackupManager.handleRestoreProgress.
    nonisolated static func run(
        feature: WSFeature,
        progress: @escaping (UInt64, UInt64, UInt32, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        // Transport first — same gate as every other
        // Airlift feature (TransportGate.check()).
        // PairingStore / VPNTunnelStatus are plain enums,
        // so this check is safe off the main thread.
        let transport = TransportGate.check()
        guard transport.isReady else {
            // A refused Apply must leave a line in the app Log,
            // not just a message in the UI. The message names
            // WHICH part is missing (pairing vs VPN).
            let missing: String
            let advice: String
            switch (transport.hasPairing, transport.vpnUp) {
            case (false, false):
                missing = "pairing file is missing and the VPN tunnel is down"
                advice = "Pairing file and VPN tunnel are required before a restore. Go to Sandbox → Utilities → Get Pairing File and connect your VPN app."
            case (false, true):
                missing = "pairing file is missing"
                advice = "No pairing file saved. Go to Sandbox → Utilities → Get Pairing File and pair this iPhone first."
            case (true, false):
                missing = "the VPN tunnel is down (the loopback VPN is off)"
                advice = "The loopback VPN is off. Connect your VPN app (e.g. Local Dev VPN) so the tunnel is up, then try again."
            case (true, true):
                missing = ""
                advice = ""
            }
            log("Apply refused: transport not ready (\(missing))")
            return .failure(.message(advice))
        }
        // KeepAlive is @MainActor but this runner blocks on a
        // background thread: create + start it on the main
        // queue. Both call sites run this off the main thread
        // (DispatchQueue.global), so main.sync cannot deadlock.
        let keepAlive: KeepAlive = DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                let keepAlive = KeepAlive()
                keepAlive.startAudio()
                return keepAlive
            }
        }
        var backgroundTask: UIBackgroundTaskIdentifier = .invalid
        backgroundTask = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
        defer {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated { keepAlive.stopAudio() }
            }
            if backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTask)
            }
        }
        // Files served, for the progress callback — the engine
        // counts them; the runner maps them onto the shared
        // (bytes, total, filesDone, stage) shape.
        let servedBox = WSIntBox()
        let transportProgress: @Sendable (WSRestoreProgress) -> Void = { p in
            progress(UInt64(p.percent ?? 0), 100, UInt32(servedBox.value), p.status)
        }
        let result = WSWorkTweaksBridge.apply(
            feature: feature,
            log: { line in log(line) },
            onProgress: transportProgress,
            onFilesServed: { count in servedBox.value = count }
        )
        switch result {
        case .success(let applyResult):
            guard servedBox.value > 0 else {
                return .failure(.message("The device confirmed the restore but requested no files — the tweak was not applied."))
            }
            log("Partial restore finished — device confirmed, \(servedBox.value) file(s) served, manual restart needed.")
            return .success("Restore finished — \(servedBox.value) file(s) served to the device.")
        case .failure(let error):
            // The failure must reach the app Log.
            log("Apply failed: \(error)")
            return .failure(.message("\(error)"))
        }
    }
}

// MARK: - iOS 18 icon pack runner

/// Runs one icon-pack Apply on the new engine. The mappings come
/// from the SAME bundled Beta-pack assets the legacy builder uses
/// (1024×1024, named by bundle ID) — the catwithabaloon 2.0 pack
/// has no per-app mapping and is NOT used here; the new engine's
/// mapping table stays empty by design, and this runner supplies
/// the verified mapping from the assets already in the app.
/// Blocks; call off the main thread.
enum WSWebClipRestoreRunner {

    enum RunError: Error {
        case message(String)
    }

    nonisolated static func run(
        apps: [IconPackApp],
        hideDisplayNames: Bool,
        asAppClips: Bool,
        progress: @escaping (UInt64, UInt64, UInt32, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        guard !apps.isEmpty else {
            log("Apply failed: no apps selected for the icon pack")
            return .failure(.message("Select at least one app to theme."))
        }
        // Dedupe by bundle ID (same rule as the legacy builder):
        // the same app selected twice restores ONE webclip, with
        // the later selection winning.
        var deduped: [IconPackApp] = []
        for app in apps {
            if let index = deduped.firstIndex(where: { $0.bundleID == app.bundleID }) {
                deduped[index] = app
            } else {
                deduped.append(app)
            }
        }
        // Icon bytes from the bundled imagesets, exactly like the
        // legacy builder — fail honestly when an asset is missing.
        var mappings: [(mapping: WSIconMapping, iconData: Data)] = []
        for app in deduped {
            guard let icon = WebClipIconPack.iconPNGData(for: app) else {
                log("Apply failed: iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName))")
                return .failure(.message("The iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName))."))
            }
            mappings.append((
                mapping: WSIconMapping(bundleID: app.bundleID, displayName: app.displayName, iconFileName: app.imagesetName),
                iconData: icon
            ))
        }
        let feature = WSIconPackFeature(
            mappings: mappings,
            hideDisplayNames: hideDisplayNames,
            asAppClips: asAppClips
        )
        switch WSRestoreRunner.run(feature: feature, progress: progress, log: log) {
        case .success(let message): return .success(message)
        case .failure(let error):
            switch error {
            case .message(let message): return .failure(.message(message))
            }
        }
    }
}

/// A tiny lock-guarded int box for the served-files count.
final class WSIntBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
    nonisolated init() {}
}

/// Non-generic result box for the semaphore bridge. Deliberately
/// non-generic: the generic-box form made swift-frontend 6.3.3
/// segfault (see the same note in WTPartialRestoreTransport.swift),
/// so the result travels as Any and is cast back at the single use
/// site below.
private final class WSBridgeResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _result: Any?
    var result: Any? {
        get { lock.withLock { _result } }
        set { lock.withLock { _result = newValue } }
    }
    nonisolated init() {}
}

/// Box for the semaphore: DispatchSemaphore is not Sendable, so the
/// detached work must not capture one directly. Same shape as the
/// legacy transport's WTSemaphoreBox.
private final class WSBridgeSemaphoreBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    nonisolated init() {}
}

/// The thin bridge between the runners and the engine: pairing-file
/// lookup + the synchronous off-main-thread call.
enum WSWorkTweaksBridge {
    /// Apply one feature. Blocks the calling thread until the engine
    /// finishes or the backstop fires — call off the main thread
    /// (the runners do: DispatchQueue.global). Returns the engine's
    /// result, or the first fatal error.
    nonisolated static func apply(
        feature: WSFeature,
        log: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (WSRestoreProgress) -> Void,
        onFilesServed: @escaping @Sendable (Int) -> Void,
        timeoutSeconds: TimeInterval = 600
    ) -> Result<WSApplyResult, Error> {
        runSync(timeoutSeconds: timeoutSeconds) {
            do {
                let pairingPath = try pairingFilePath()
                let engine = WSRestoreEngine(pairingPath: pairingPath)
                engine.log = log
                engine.onProgress = onProgress
                engine.onFilesServed = onFilesServed
                let result = try engine.apply(feature: feature)
                return .success(result)
            } catch {
                return .failure(error)
            }
        }
    }

    // MARK: - Pairing file

    /// The canonical pairing file: worktweaks_pairing.plist first,
    /// airlift_pairing.plist as fallback — the same order
    /// PairingController.pairingFilePath() uses. Throws an honest
    /// error when there is no file. (The record is the iOS 17+
    /// RemotePairing record — identifier/private_key/public_key.
    /// That is all the RSD path needs; no certificates, no
    /// Strengthen step.)
    private nonisolated static func pairingFilePath() throws -> String {
        for url in [PairingStore.primaryURL, PairingStore.secondaryURL] {
            let path = url.path
            if FileManager.default.fileExists(atPath: path),
               ((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0) > 0 {
                return path
            }
        }
        throw WSError("no pairing file — go to Sandbox → Utilities → Get Pairing File and import one first")
    }

    // MARK: - Sync bridge

    /// Run a blocking operation on a GCD global-queue thread and wait
    /// for it (with a backstop). The engine's FFI calls block, so
    /// they must not run on Swift's cooperative pool: a global-queue
    /// thread is the right place for them. Only for calls that
    /// already run off the main thread.
    private nonisolated static func runSync(
        timeoutSeconds: TimeInterval,
        operation: @escaping @Sendable () -> Result<WSApplyResult, Error>
    ) -> Result<WSApplyResult, Error> {
        let box = WSBridgeResultBox()
        let semaphoreBox = WSBridgeSemaphoreBox()
        DispatchQueue.global(qos: .userInitiated).async {
            box.result = operation()
            semaphoreBox.semaphore.signal()
        }
        if semaphoreBox.semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            return .failure(WSError("restore did not finish within \(Int(timeoutSeconds))s — "
                + "the device may still be restoring; check the Log"))
        }
        return (box.result as? Result<WSApplyResult, Error>)
            ?? .failure(WSError("restore finished with no result"))
    }
}
