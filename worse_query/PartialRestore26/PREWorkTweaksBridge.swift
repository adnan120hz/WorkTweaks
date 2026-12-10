// PREWorkTweaksBridge.swift — WorkTweaks
//
// The WorkTweaks side of the fresh engine (PartialRestore26, PRE*).
// Adapts the engine to what WorkTweaks already has:
//   - the pairing file (WorkTweaks' imported pairing file — the
//     iOS 17+ RemotePairing record; its keys are all the RSD path
//     needs, no certificates),
//   - the working directory (Documents/PartialRestores, the same
//     folder the legacy minimal-backup builder uses).
//
// The bridge does NOT reimplement the protocol: PREEngine.apply does
// the whole flow (device identity → current-file fetch → sparse
// backup → restore), all through the Rust FFI (al_pre_*). This file
// only finds the pairing file and runs the engine's synchronous
// Apply from the runners' synchronous call sites.
//
// Pairing path note: PairingController.pairingFilePath() is
// @MainActor-isolated, so this nonisolated bridge cannot call it
// from its synchronous context. It reads the canonical files
// directly (PairingStore.primaryURL / secondaryURL — the same two
// files pairingFilePath() prefers, in the same order).

import Foundation

/// Lock-guarded int, for the files-served count the runners report
/// in their progress callback.
final class PREIntBox: @unchecked Sendable {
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
private final class PREBridgeResultBox: @unchecked Sendable {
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
private final class PREBridgeSemaphoreBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    nonisolated init() {}
}

enum PREWorkTweaksBridge {

    /// Sparse backups land here (Documents/PartialRestores — the same
    /// folder the legacy minimal-backup builder uses). Kept after a
    /// run so a device-test log can point at the exact backup.
    static let workDirectory = MinimalBackupBuilder.rootURL

    // MARK: - Apply (synchronous entry point for the runners)

    /// Apply one feature on the fresh engine. Blocks the calling
    /// thread until the engine finishes or the backstop fires — call
    /// off the main thread (the runners do: DispatchQueue.global).
    /// Returns the engine's result, or the first fatal error.
    nonisolated static func apply(
        feature: PREFeature,
        log: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (PRERestoreProgress) -> Void,
        onFilesServed: @escaping @Sendable (Int) -> Void,
        timeoutSeconds: TimeInterval = 600
    ) -> Result<PREApplyResult, Error> {
        runSync(timeoutSeconds: timeoutSeconds) {
            do {
                let pairingPath = try pairingFilePath()
                let engine = PREEngine(pairingPath: pairingPath, workDirectory: workDirectory)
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
        throw PREError.pairingMissing(
            "no pairing file — go to Sandbox → Utilities → Get Pairing File and import one first")
    }

    // MARK: - Sync bridge

    /// Run a blocking operation on a GCD global-queue thread and wait
    /// for it (with a backstop). The engine's FFI calls block, so
    /// they must not run on Swift's cooperative pool: a global-queue
    /// thread is the right place for them. Only for calls that
    /// already run off the main thread.
    private nonisolated static func runSync(
        timeoutSeconds: TimeInterval,
        operation: @escaping @Sendable () -> Result<PREApplyResult, Error>
    ) -> Result<PREApplyResult, Error> {
        let box = PREBridgeResultBox()
        let semaphoreBox = PREBridgeSemaphoreBox()
        DispatchQueue.global(qos: .userInitiated).async {
            box.result = operation()
            semaphoreBox.semaphore.signal()
        }
        if semaphoreBox.semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            return .failure(PREError.timeout(
                "restore did not finish within \(Int(timeoutSeconds))s — " +
                "the device may still be restoring; check the Log"))
        }
        return (box.result as? Result<PREApplyResult, Error>)
            ?? .failure(PREError.timeout("restore finished with no result"))
    }
}
