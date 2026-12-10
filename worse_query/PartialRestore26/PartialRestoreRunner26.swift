// PartialRestoreRunner26.swift — WorkTweaks
//
// Runs the six swapped features on the fresh from-scratch engine
// (PartialRestore26, PRE*) instead of the legacy WorkSlop-ported
// transport (WTPartialRestoreTransport):
//   Disable Thermal, Enable Thermal, Show Supervision,
//   Disable Supervision, iOS 18 Icon, Disable OTA.
//
// What changes vs. the legacy runners (PartialRestoreRunner /
// WebClipRestoreRunner):
//   - No UDID resolution: the new engine reads the device identity
//     from lockdown itself and validates the sparse backup against
//     it — the UDID lookup (local backup → Swift transport → FFI)
//     is not needed on this path.
//   - No minimal-backup building here: the engine builds its own
//     sparse backup (PREBackupBuilder) from the feature's payloads,
//     merged into the SAVED copies of those files (captured by the
//     Backup step — the engine never fetches from the device).
//     The legacy whole-file replacement is gone on this path:
//     Enable Thermal / Disable Supervision DELETE their key from
//     the live file instead of restoring saved bytes, and Disable
//     Thermal / Show Supervision / Disable OTA merge their keys
//     into the live file instead of writing a fresh plist. The
//     backup stores (ThermalBackupStore, SupervisionBackupStore,
//     OTABackupStore) are captured by the lock boxes — the UI/lock
//     flow is unchanged — and Apply now consumes their saved bytes
//     as the merge base (or their recorded-absent state).
//   - The device DOES reboot at the end on this path: the engine
//     sends ShouldReboot true (reboot after Apply on iOS 26 is
//     normal, per the brief). The legacy path asked for no reboot
//     and told the user to restart manually; the success message
//     shown by the menus is unchanged.
//   - The post-restore state re-check (WTTransportSync.verifyRestore)
//     has no equivalent here: the engine's restore loop returns
//     only when the device reports completion/disconnect, and that
//     IS the confirmation. The served-files guard below (the device
//     must have requested at least one file) is kept from the
//     legacy runners.
//
// Everything else mirrors the legacy runners: transport gate,
// KeepAlive (audio) + background task, synchronous blocking call
// off the main thread, progress callback shape, honest failure
// messages. Disable Dynamic Island and everything else keep the
// legacy runners — this file serves ONLY the six swapped features.

import Foundation
import UIKit

/// Runs one plist feature on the fresh engine. Blocks; call off the
/// main thread. The device is expected to reboot at the end — the
/// caller tells the user to restart manually (same message as the
/// legacy path).
enum PartialRestoreRunner26 {

    enum RunError: Error {
        case message(String)
    }

    /// Progress callback: bytes/files done, stage string.
    /// Mirrors FullBackupManager.handleRestoreProgress.
    nonisolated static func run(
        feature: PREFeature,
        progress: @escaping (UInt64, UInt64, UInt32, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        // Transport first — same gate as every other
        // Airlift feature (TransportGate.check()).
        // PairingStore / VPNTunnelStatus are plain enums,
        // so this check is safe off the main thread.
        let transport = TransportGate.check()
        guard transport.isReady else {
            // Logging-gap fix: a refused Apply must leave a line in
            // the app Log, not just a message in the UI — the
            // 2026-12-10 device test exported a Log with zero Apply
            // lines because this return never logged. The message
            // names WHICH part is missing (pairing vs VPN): the
            // 2026-12-10 test failed on the tunnel being down, and
            // the old blanket message hid that.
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
        let servedBox = PREIntBox()
        let transportProgress: @Sendable (PRERestoreProgress) -> Void = { p in
            progress(UInt64(p.percent ?? 0), 100, UInt32(servedBox.value), p.status)
        }
        let result = PREWorkTweaksBridge.apply(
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
            // Record the written bytes as the new merge base for
            // the inverse feature. A write failure is logged, never
            // fatal to the Apply.
            switch PREWorkTweaksBridge.recordApplied(feature: feature, result: applyResult) {
            case .success:
                log("Saved the applied state as the new merge base.")
            case .failure(let error):
                log("Warning: could not save the applied state (\(error.message)) — the next Apply of the inverse feature may refuse until the backup step runs again.")
            }
            log("Partial restore finished — device confirmed, \(servedBox.value) file(s) served, reboot expected.")
            return .success("Restore finished — \(servedBox.value) file(s) served to the device.")
        case .failure(let error):
            // Logging-gap fix (same as the gate above): the failure
            // must reach the app Log. The pairing error that failed
            // the 2026-12-10 device test never appeared in the Log
            // because this branch returned without logging.
            // PREError is CustomStringConvertible, not LocalizedError:
            // "\(error)" carries the step that failed; localizedDescription
            // would only say the operation could not be completed.
            log("Apply failed: \(error)")
            return .failure(.message("\(error)"))
        }
    }
}

// MARK: - iOS 18 icon pack runner (fresh engine)

/// Runs one icon-pack Apply on the fresh engine. The mappings come
/// from the SAME bundled Beta-pack assets the legacy builder uses
/// (1024×1024, named by bundle ID) — the catwithabaloon 2.0 pack
/// has no per-app mapping and is NOT used here; the new engine's
/// mapping table stays empty by design, and this runner supplies
/// the verified mapping from the assets already in the app.
/// Blocks; call off the main thread.
enum WebClipRestoreRunner26 {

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
        var mappings: [(mapping: PREIconMapping, iconData: Data)] = []
        for app in deduped {
            guard let icon = WebClipIconPack.iconPNGData(for: app) else {
                log("Apply failed: iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName))")
                return .failure(.message("The iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName))."))
            }
            mappings.append((
                mapping: PREIconMapping(bundleID: app.bundleID, displayName: app.displayName, iconFileName: app.imagesetName),
                iconData: icon
            ))
        }
        let feature = PREIconPackFeature(
            mappings: mappings,
            hideDisplayNames: hideDisplayNames,
            asAppClips: asAppClips
        )
        switch PartialRestoreRunner26.run(feature: feature, progress: progress, log: log) {
        case .success(let message): return .success(message)
        case .failure(let error):
            switch error {
            case .message(let message): return .failure(.message(message))
            }
        }
    }
}
