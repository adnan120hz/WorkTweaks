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
// the whole flow (device identity → saved merge base → sparse
// backup → restore), all through the Rust FFI (al_pre_*). This file
// only finds the pairing file, computes the merge base from the
// app's locally saved backup copies, and runs the engine's
// synchronous Apply from the runners' synchronous call sites.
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
                // Merge base FIRST: a missing saved copy refuses the
                // Apply here, before any tunnel is dialed — and
                // without starting a mobilebackup2 Backup exchange
                // (no fetch exists any more). An unreadable state
                // (Backup step ran, state could not be read) does
                // NOT refuse: the feature builds from empty, like
                // the legacy engine and Nugget, and the engine logs
                // that the file is written fresh.
                let (savedFiles, absentPaths, unknownPaths) = try mergeBase(for: feature)
                let pairingPath = try pairingFilePath()
                let engine = PREEngine(pairingPath: pairingPath, workDirectory: workDirectory)
                engine.log = log
                engine.onProgress = onProgress
                engine.onFilesServed = onFilesServed
                let result = try engine.apply(feature: feature, savedFiles: savedFiles, absentPaths: absentPaths, unknownPaths: unknownPaths)
                return .success(result)
            } catch {
                return .failure(error)
            }
        }
    }

    // MARK: - Merge base (locally saved copies, never a fetch)

    /// The merge base for one feature: saved copies of its touched
    /// files, keyed by relative path, plus the paths recorded as
    /// absent on the device and the paths whose state the Backup
    /// step could not read. The engine refuses to Apply only when
    /// a touched path has none of the three — i.e. the Backup step
    /// was never attempted. The backup step is mandatory on
    /// iOS 26/27 before Apply, so one of the three exists in the
    /// normal flow.
    nonisolated static func mergeBase(for feature: PREFeature) throws -> (savedFiles: [String: Data], absentPaths: Set<String>, unknownPaths: Set<String>) {
        var savedFiles: [String: Data] = [:]
        var absentPaths: Set<String> = []
        var unknownPaths: Set<String> = []
        for path in feature.touchedPaths {
            let (state, backupStep) = savedCopy(for: feature, relativePath: path.relativePath)
            switch state {
            case .saved(let data):
                savedFiles[path.relativePath] = data
            case .absent:
                absentPaths.insert(path.relativePath)
            case .unknown:
                unknownPaths.insert(path.relativePath)
            case .missing:
                throw PREError.restoreAborted(
                    "no saved copy of \(path.relativePath) — do the \(backupStep) step first, then try again")
            }
        }
        return (savedFiles, absentPaths, unknownPaths)
    }

    /// What the Backup step recorded for one touched path.
    /// - saved: bytes were captured (the merge base).
    /// - absent: the Backup step proved the file does not exist
    ///   on the device (build from empty).
    /// - unknown: the Backup step ran but could not read the
    ///   state (escape grant refused, no local full backup).
    ///   Build from empty, like the legacy engine and Nugget,
    ///   and say so in the Log — never silently pretend the
    ///   state was read.
    /// - missing: no Backup-step record at all (the step was
    ///   never attempted) — Apply refuses.
    private enum SavedState {
        case saved(Data)
        case absent
        case unknown
        case missing
    }

    /// One touched path's saved state, plus the backup-step name
    /// for the refusal message. The Icon Pack touches no plist
    /// (webclips are new files), so its list is empty and this
    /// is never called for it.
    private nonisolated static func savedCopy(for feature: PREFeature, relativePath: String) -> (SavedState, String) {
        switch feature.id {
        case "disable-thermal", "enable-thermal":
            return (thermalSavedState(), "Backup Thermal")
        case "show-supervision", "delete-supervision":
            return (supervisionSavedState(), "Backup Supervision State")
        case "block-ota":
            return (otaSavedState(), "Backup OTA State")
        default:
            return (.missing, "Backup")
        }
    }

    /// Thermal state: absent / saved bytes / unreadable / never
    /// attempted. A metadata record with source "unknown" means
    /// the capture ran and both read paths failed — that is
    /// .unknown, not .missing: re-doing the step would fail the
    /// same way, so Apply must not tell the user to redo it.
    private nonisolated static func thermalSavedState() -> SavedState {
        guard let meta = ThermalBackupStore.metadata() else { return .missing }
        if meta.source == ThermalBackupStore.Source.absent.rawValue { return .absent }
        if let data = ThermalBackupStore.savedPlist() { return .saved(data) }
        if meta.source == ThermalBackupStore.Source.unknown.rawValue { return .unknown }
        return .missing
    }

    private nonisolated static func supervisionSavedState() -> SavedState {
        guard let meta = SupervisionBackupStore.metadata() else { return .missing }
        if meta.source == SupervisionBackupStore.Source.absent.rawValue { return .absent }
        if let data = SupervisionBackupStore.savedPlist() { return .saved(data) }
        if meta.source == SupervisionBackupStore.Source.unknown.rawValue { return .unknown }
        return .missing
    }

    private nonisolated static func otaSavedState() -> SavedState {
        guard let meta = OTABackupStore.metadata() else { return .missing }
        if meta.source == OTABackupStore.Source.absent.rawValue { return .absent }
        if let data = OTABackupStore.savedPlist() { return .saved(data) }
        if meta.source == OTABackupStore.Source.unknown.rawValue { return .unknown }
        return .missing
    }

    /// After a successful Apply, record the exact bytes the engine
    /// wrote as the new merge base for the inverse feature. Called
    /// by the runner after its served-files guard passes. A write
    /// failure is reported back (the runner logs it) and never
    /// fails the Apply itself.
    nonisolated static func recordApplied(feature: PREFeature, result: PREApplyResult) -> Result<Void, MessageError> {
        for file in result.appliedFiles {
            let res: Result<Void, MessageError>
            switch feature.id {
            case "disable-thermal", "enable-thermal":
                res = ThermalBackupStore.recordApplied(file.data).map { _ in () }
            case "show-supervision", "delete-supervision":
                res = SupervisionBackupStore.recordApplied(file.data).map { _ in () }
            case "block-ota":
                res = OTABackupStore.recordApplied(file.data).map { _ in () }
            default:
                continue
            }
            if case .failure(let error) = res {
                return .failure(error)
            }
        }
        return .success(())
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
