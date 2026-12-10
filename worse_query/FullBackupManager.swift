import Foundation
import Combine
import UIKit
import WorkTweaksBackupFFI

// MARK: - Full device backup manager (Phase 1 + Phase 2)
//
// Creates a full backup of this iPhone over the existing
// pairing + VPN tunnel transport (the Airlift tunnel),
// lists the backups under Documents/FullBackups, and owns
// the copy-on-write edited duplicate that Phase 2 edits
// happen in.
//
// FFI contract — implemented by the WorkTweaks-owned Rust
// crate against these exact signatures; the declarations
// come from WorkTweaksBackupFFI/worktweaks_backup.h and the
// calls below use them as imported. Nothing here is Airlift:
// the backup framework is built in the WorkTweaks repo
// itself (own crate + xcframework + CI workflow), and
// aircard-ios stays Airlift-only. This file will NOT LINK
// until the WorkTweaksBackupFFI.xcframework is built and
// present — that is expected; nothing here is stubbed or
// routed around with dlsym.
//
//   al_backup_start(pairing_path, backup_root, log_cb, ctx,
//       progress_cb, progress_ctx, out_json, out_error)
//       -> Int32 (blocks; called off the main thread;
//       out_json: {"udid","backup_dir","files","bytes"})
//   al_backup_cancel()
//   al_backup_list(backup_root, out_json, out_error) -> Int32
//       (JSON array of {"udid","device_name",
//       "product_version","date","bytes","finished"})
//   al_backup_info(backup_root, udid, out_json, out_error)
//       -> Int32 (Info.plist fields + snapshot_state)
//   al_backup_extract_file(backup_root, udid, domain,
//       relative_path, dest_path, out_error) -> Int32
//   al_backup_will_encrypt(pairing_path,
//       out_will_encrypt, out_error) -> Int32
//   al_restore_start(...) — called ONLY from
//       FullBackupRestore.restore, which
//       FullBackupManager.startRestore runs after the
//       modified-only checks (edited duplicate + saved
//       modifications vs the pristine copy). A raw backup
//       is never restorable.
//
// Logging follows the codebase style: print with a
// [FullBackup] prefix.

struct FullBackupSummary: Identifiable, Equatable {
    let udid: String
    let deviceName: String
    let productVersion: String
    /// Last Backup Date from Info.plist, or the FFI list's
    /// date when that parses.
    let date: Date?
    /// Total bytes of the backup directory on disk.
    let bytes: Int64
    /// Status.plist SnapshotState == "finished".
    let finished: Bool

    var id: String { udid }

    var backupDirName: String { udid }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

@MainActor
/// A plain-text backup error: the message is shown to the user as-is.
/// (Swift's Result requires Failure: Error, and a bare
/// String does not conform — same pattern as FullBackupManifestError.)
struct FullBackupError: Error {
    let message: String
}

final class FullBackupManager: ObservableObject {

    static let shared = FullBackupManager()

    // MARK: - Published state

    @Published var backups: [FullBackupSummary] = []
    @Published var isRefreshing = false
    @Published var isBackingUp = false
    @Published var progressBytesDone: UInt64 = 0
    @Published var progressBytesTotal: UInt64 = 0
    @Published var progressFilesDone: UInt32 = 0
    @Published var progressStage: String = ""
    /// When the current backup run started (set when the
    /// run begins, reset on each start). Drives the elapsed
    /// clock; read only while isBackingUp.
    @Published var backupStartedAt: Date? = nil
    /// When the engine last reported progress MOVEMENT
    /// (bytesDone/filesDone/bytesTotal changed). The stall
    /// banner reads it: no movement for 60s while a run is
    /// active means the transfer may be stalled. Set to the
    /// run start at startBackup so the first minute never
    /// counts as stalled.
    @Published var lastProgressAt: Date? = nil
    @Published var statusMessage: String? = nil
    @Published var lastError: String? = nil
    /// A pre-start REFUSAL (iOS gate, transport not ready,
    /// free space, encryption check) — the backup never
    /// started. Kept apart from lastError on purpose: a
    /// refusal must not read as a failed run, and a failed
    /// run must not read as a refusal. The view shows this
    /// under its own "Cannot start backup" header.
    @Published var startRefusal: String? = nil
    @Published var freeSpaceBytes: Int64? = nil
    @Published var isPreparingEditedCopy = false

    // MARK: - Restore state (Phase 3)
    //
    // Written by handleRestoreProgress during a restore
    // run and by startRestore on completion. The restore
    // progress fields are separate from the backup ones
    // so a restore never overwrites backup progress.

    @Published var isRestoring = false
    @Published var restoreBytesDone: UInt64 = 0
    @Published var restoreBytesTotal: UInt64 = 0
    @Published var restoreFilesDone: UInt32 = 0
    @Published var restoreStage: String = ""
    @Published var restoreStatusMessage: String? = nil
    @Published var restoreError: String? = nil

    /// Set when the user taps Cancel Backup; the running
    /// FFI call's completion reports "cancelled" instead of
    /// "failed" when this is set.
    private var cancelRequested = false

    /// The `UIBackgroundTask` held around a backup/restore
    /// run (see begin/endBackgroundTask). `.invalid` when
    /// no run is active.
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// True while a backup run holds the audio keep-alive.
    private let keepAlive = KeepAlive()

    // MARK: - Background task (stuck-backup fix, 2026-12-03)
    //
    // A `UIBackgroundTask` around each backup/restore run, in
    // addition to the audio keep-alive (which stays the
    // PRIMARY background mechanism — the task only adds a
    // grace window for transitions, e.g. the app briefly
    // backgrounding before the audio session engages, or an
    // audio interruption). It does NOT keep a multi-hour
    // backup alive on its own: iOS grants roughly 30
    // seconds. What it does buy: (a) the run survives brief
    // backgrounding that would otherwise suspend it
    // instantly, and (b) a defined expiration hook. On
    // expiration the task is ended (required) but the run is
    // NOT cancelled — it continues under the audio
    // keep-alive, and if the device then stays silent the
    // 10-minute DL read timeout fails it cleanly with
    // "backup interrupted" instead of a silent stall. If the
    // app is suspended outright, the timeout fires promptly
    // on resume for the same reason.
    //
    // The task is begun when a run starts (after the
    // pre-start checks pass) and ended on EVERY exit path:
    // the run completion (finished / failed / cancelled)
    // and failStart (refusal after the run began). It is
    // never left running past the run — a leaked task would
    // be ended by iOS and logged, and would not help anyone.

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in
                print("[FullBackup] background task expired — ending it; run continues under the audio keep-alive")
                self?.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: - iOS-range gate (26.0 – 27.3 beta 1)
    //
    // The same range as Normal Deploy: worse_query is
    // patched in iOS 27.3 beta 2, so the escape-dependent
    // transport does not work there, and Liquid Glass only
    // exists from iOS 26. Reuses SupportInfo's gate and the
    // existing translated gate strings (AppDataView /
    // DeployView wording), so the feature can never disagree
    // with Deploy about a version.

    var gateReason: String? {
        switch SupportInfo.normalDeployGate {
        case .available:
            return nil
        case .belowMinimum:
            return L("Requires iOS 26.0 or later.")
        case .aboveMaximum:
            return L("Blocked above iOS 27.3 beta 1 — worse_query is patched in iOS 27.3 beta 2.")
        case .unknownBuild:
            return L("Could not read this iPhone's iOS build number.")
        }
    }

    var isGateOpen: Bool { gateReason == nil }

    // MARK: - Transport gate

    var transportStatus: TransportGate.Status { TransportGate.check() }
    var isTransportReady: Bool { transportStatus.isReady }

    // MARK: - Paths

    /// Documents/FullBackups — pristine backups live here
    /// as <UDID>/, edited duplicates as <UDID>-edited/.
    var backupRoot: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("FullBackups", isDirectory: true)
    }

    func pristineDir(for udid: String) -> URL {
        backupRoot.appendingPathComponent(udid, isDirectory: true)
    }

    func editedDir(for udid: String) -> URL {
        backupRoot.appendingPathComponent("\(udid)-edited", isDirectory: true)
    }

    func hasEditedCopy(for udid: String) -> Bool {
        FileManager.default.fileExists(atPath: editedDir(for: udid).path)
    }

    // MARK: - Free-space pre-check

    /// Free bytes for important usage on the backup volume
    /// (Documents). The backup needs its full size free on
    /// the phone; the device also enforces this during the
    /// run (DLMessageGetFreeDiskSpace), so this pre-check is
    /// a sanity floor, not the real requirement.
    static let minimumFreeSpaceBytes: Int64 = 5 * 1024 * 1024 * 1024

    func refreshFreeSpace() {
        let values = try? backupRoot.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        freeSpaceBytes = Int64(values?.volumeAvailableCapacityForImportantUsage ?? -1)
        if let free = freeSpaceBytes, free >= 0 {
            print("[FullBackup] free space on backup volume: \(free) bytes")
        }
    }

    /// Nil when there is room to start; a user-facing
    /// refusal otherwise.
    func freeSpaceRefusal() -> String? {
        refreshFreeSpace()
        guard let free = freeSpaceBytes, free >= 0 else { return nil }
        if free < Self.minimumFreeSpaceBytes {
            return L("Not enough free space on this iPhone to hold a full backup. Free some space and try again.")
        }
        return nil
    }

    // MARK: - Backup-encryption pre-check (FFI)

    /// True when the device says its backups would be
    /// encrypted. Unencrypted backups only: refuse honestly
    /// when encryption is on — the user must turn backup
    /// encryption off first (needs the backup password).
    /// Nonisolated: it only touches statics + FFI, so the
    /// backup start can run it off the main thread (it opens
    /// a lockdown session and must never block the UI).
    /// The pairing path comes in as a parameter (computed by
    /// the caller on the main thread) so this never touches
    /// the main-actor PairingController.
    nonisolated func checkWillEncrypt(pairingPath: String) -> Result<Bool, FullBackupError> {
        guard PairingStore.hasPairingFile else {
            return .failure(FullBackupError(message: "Pairing file is required before checking backup encryption."))
        }
        var outWillEncrypt: Int32 = 0
        var outError: UnsafeMutablePointer<CChar>? = nil
        let rc = pairingPath.withCString { pairC in
            al_backup_will_encrypt(pairC, &outWillEncrypt, &outError)
        }
        defer { if let p = outError { wtb_string_free(p) } }
        guard rc == 0 else {
            let err = outError.flatMap { String(validatingUTF8: $0) } ?? "rc=\(rc)"
            print("[FullBackup] will-encrypt check failed: \(err)")
            return .failure(FullBackupError(message: "Backup encryption could not be checked (\(err)) — the backup was not started."))
        }
        print("[FullBackup] WillEncrypt = \(outWillEncrypt != 0)")
        return .success(outWillEncrypt != 0)
    }

    // MARK: - List (FFI, with a local-scan fallback)
    //
    // The FFI list is the primary source; when it fails
    // (or its JSON does not parse) the manager falls back
    // to scanning Documents/FullBackups locally — Info.plist
    // + Status.plist + Manifest.plist per <UDID>/ dir. The
    // fallback is also what reads a synthesised fixture
    // backup placed under the root, with no FFI involved.

    func refreshBackups() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let root = backupRoot.path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = root.withCString { rootC in
                al_backup_list(rootC, &outJSON, &outError)
            }
            let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
            let errStr = outError.flatMap { String(validatingUTF8: $0) }
            if let p = outJSON { wtb_string_free(p) }
            if let p = outError { wtb_string_free(p) }
            var found: [FullBackupSummary]? = nil
            if rc == 0, let jsonStr, let data = jsonStr.data(using: .utf8),
               let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                found = array.compactMap { Self.summary(fromFFIListRow: $0) }
                print("[FullBackup] al_backup_list: \(found?.count ?? 0) backup(s)")
            } else {
                print("[FullBackup] al_backup_list failed (rc=\(rc)): \(errStr ?? "no detail") — falling back to a local scan")
            }
            let scanned = found ?? Self.scanBackupRoot()
            Task { @MainActor in
                guard let self else { return }
                self.backups = scanned.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                self.isRefreshing = false
            }
        }
    }

    private nonisolated static func summary(fromFFIListRow row: [String: Any]) -> FullBackupSummary? {
        guard let udid = row["udid"] as? String, !udid.isEmpty else { return nil }
        var date: Date? = nil
        if let dateStr = row["date"] as? String {
            date = ISO8601DateFormatter().date(from: dateStr)
                ?? {
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX")
                    f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
                    return f.date(from: dateStr)
                }()
        }
        return FullBackupSummary(
            udid: udid,
            deviceName: row["device_name"] as? String ?? udid,
            productVersion: row["product_version"] as? String ?? "",
            date: date,
            bytes: (row["bytes"] as? NSNumber)?.int64Value ?? 0,
            finished: row["finished"] as? Bool ?? false
        )
    }

    /// Local scan of Documents/FullBackups: every <UDID>/
    /// dir holding an Info.plist, a Manifest.db or a
    /// Status.plist is a backup. The Manifest.db requirement
    /// was dropped (2026-12-04 audit): an unfinished backup
    /// whose transfer never started has Info.plist only (the
    /// 245-byte case) and must still be listed, so the user
    /// gets its Retry / Delete actions instead of silence.
    /// Edited duplicates (<UDID>-edited) are skipped here,
    /// same as the FFI list path.
    nonisolated static func scanBackupRoot() -> [FullBackupSummary] {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = docs.appendingPathComponent("FullBackups", isDirectory: true)
        guard let children = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        var out: [FullBackupSummary] = []
        for dir in children where dir.lastPathComponent.hasSuffix("-edited") == false {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue,
                  FileManager.default.fileExists(atPath: dir.appendingPathComponent("Info.plist").path)
                    || FileManager.default.fileExists(atPath: dir.appendingPathComponent("Manifest.db").path)
                    || FileManager.default.fileExists(atPath: dir.appendingPathComponent("Status.plist").path) else {
                continue
            }
            let udid = dir.lastPathComponent
            let info = plistDictionary(at: dir.appendingPathComponent("Info.plist"))
            let status = plistDictionary(at: dir.appendingPathComponent("Status.plist"))
            let manifest = plistDictionary(at: dir.appendingPathComponent("Manifest.plist"))
            let isEncrypted = (manifest?["IsEncrypted"] as? NSNumber)?.boolValue ?? false
            if isEncrypted {
                print("[FullBackup] scan: skipping encrypted backup \(udid)")
                continue
            }
            let finished = (status?["SnapshotState"] as? String) == "finished"
            let bytes = directorySize(dir)
            out.append(FullBackupSummary(
                udid: udid,
                deviceName: info?["DeviceName"] as? String ?? udid,
                productVersion: info?["ProductVersion"] as? String ?? "",
                date: info?["Last Backup Date"] as? Date,
                bytes: bytes,
                finished: finished
            ))
        }
        print("[FullBackup] local scan: \(out.count) backup(s) under FullBackups/")
        return out
    }

    private nonisolated static func plistDictionary(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return nil }
        return dict
    }

    private nonisolated static func directorySize(_ url: URL) -> Int64 {
        var total: Int64 = 0
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        for case let file as URL in enumerator {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    /// The finished backup's dir from al_backup_start's
    /// out JSON ({"udid","backup_dir","files","bytes"}).
    /// Prefers the explicit backup_dir; falls back to the
    /// pristine dir for the udid. Nil when the JSON has
    /// neither — the post-run manifest check is then
    /// skipped (browse still reports the specific reason).
    func finishedBackupDir(fromJSON jsonStr: String?) -> URL? {
        guard let jsonStr, let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let dir = obj["backup_dir"] as? String, !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        if let udid = obj["udid"] as? String, !udid.isEmpty {
            return pristineDir(for: udid)
        }
        return nil
    }

    // MARK: - Backup start / cancel

    /// Full pre-check chain, then the blocking FFI backup
    /// run off the main thread with the audio keep-alive
    /// held for the whole transfer. A full backup is tens
    /// of GB over the VPN tunnel and can take hours — the
    /// keep-alive is the only proven trick in this codebase
    /// for staying alive, and it is not a guarantee.
    func startBackup() {
        guard !isBackingUp else { return }
        lastError = nil
        startRefusal = nil
        statusMessage = nil
        if let reason = gateReason {
            startRefusal = reason
            print("[FullBackup] start refused (iOS gate): \(reason)")
            return
        }
        guard isTransportReady else {
            startRefusal = "Pairing file and VPN tunnel are required before a full backup. Go to Sandbox → Utilities → Get Pairing File and connect your VPN app."
            print("[FullBackup] start refused (transport not ready)")
            return
        }
        if let refusal = freeSpaceRefusal() {
            startRefusal = refusal
            print("[FullBackup] start refused (free space)")
            return
        }

        isBackingUp = true
        cancelRequested = false
        progressBytesDone = 0
        progressBytesTotal = 0
        progressFilesDone = 0
        progressStage = ""
        backupStartedAt = Date()
        lastProgressAt = Date()
        keepAlive.startAudio()
        beginBackgroundTask()
        print("[FullBackup] starting full backup into \(backupRoot.path)")

        let pairingPath = PairingController.pairingFilePath()
        let root = backupRoot.path
        // Point the backup Rust core at the VPN gateway (10.7.0.1),
        // the same target every other Airlift feature uses.
        "10.7.0.1".withCString { _ = wtb_set_target_host($0) }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            // Encryption pre-check first, off the main
            // thread — it opens a lockdown session.
            switch self.checkWillEncrypt(pairingPath: pairingPath) {
            case .failure(let message):
                Task { @MainActor in self.failStart(message.message) }
                return
            case .success(true):
                Task { @MainActor in
                    self.failStart(L("Backup encryption is on — turn off backup encryption in Finder or iTunes first (you need the backup password), then try again."))
                }
                print("[FullBackup] start refused (backup encryption on)")
                return
            case .success(false):
                break
            }

            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = pairingPath.withCString { pairC in
                root.withCString { rootC in
                    al_backup_start(
                        pairC, rootC,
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
            let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
            let errStr = outError.flatMap { String(validatingUTF8: $0) }
            if let p = outJSON { wtb_string_free(p) }
            if let p = outError { wtb_string_free(p) }
            Task { @MainActor in
                // `self` is already the non-optional value unwrapped by
                // the outer `[weak self]` guard above; no second unwrap.
                self.keepAlive.stopAudio()
                self.endBackgroundTask()
                self.isBackingUp = false
                if self.cancelRequested {
                    self.statusMessage = L("Backup cancelled.")
                    print("[FullBackup] cancelled by user")
                } else if rc == 0 {
                    self.statusMessage = L("Full backup finished.")
                    print("[FullBackup] finished: \(jsonStr ?? "")")
                    // Post-run manifest check: "finished" only
                    // means Status.plist said so — it never
                    // verified Manifest.db is readable. A
                    // finished backup with a bad manifest
                    // (empty / truncated / no Files table /
                    // WAL sidecars) must be surfaced now, not
                    // only at first browse. The specific
                    // reason goes to lastError next to the
                    // finished status; the backup itself is
                    // still listed as Finished.
                    if let dir = self.finishedBackupDir(fromJSON: jsonStr) {
                        switch FullBackupManifestReader.validateManifest(backupDir: dir) {
                        case .success:
                            break
                        case .failure(let reason):
                            self.lastError = reason.message
                            print("[FullBackup] finished but Manifest.db failed validation: \(reason.message)")
                        }
                    }
                    self.refreshBackups()
                } else {
                    // A timed-out DL read surfaces here as
                    // "backup interrupted: timed out ..." from
                    // the Rust side — show the translated
                    // interruption text, not "Full backup
                    // failed." with the raw engine string.
                    // Device error 105 (insufficient free disk
                    // space — the device enforces it via
                    // DLMessageGetFreeDiskSpace; the 5 GB
                    // pre-check is only a floor, a real backup
                    // needs about as much free space as the
                    // data on the iPhone) gets the same
                    // treatment: a plain-language refusal, not
                    // the raw "device reported error 105".
                    if let errStr, errStr.contains("backup interrupted: timed out") {
                        self.lastError = L("The backup was interrupted — the iPhone stopped sending data for 10 minutes. It may be locked or waiting for the passcode. Keep the iPhone unlocked and try again.")
                    } else if let errStr, errStr.contains("error 105") {
                        self.lastError = L("Not enough free space on this iPhone for the full backup. A full backup needs about as much free space as the data on the iPhone. Free some space and try again.")
                    } else {
                        self.lastError = "\(L("Full backup failed.")) \(errStr ?? "rc=\(rc)")"
                    }
                    print("[FullBackup] failed (rc=\(rc)): \(errStr ?? "")")
                }
            }
        }
    }

    /// Abort a start that was refused after the run began
    /// (encryption check): stop the keep-alive, clear the
    /// running state, and report the refusal — NOT a run
    /// failure: the backup never started.
    private func failStart(_ message: String) {
        keepAlive.stopAudio()
        endBackgroundTask()
        isBackingUp = false
        startRefusal = message
        print("[FullBackup] start refused: \(message)")
    }

    func cancelBackup() {
        guard isBackingUp else { return }
        cancelRequested = true
        al_backup_cancel()
        print("[FullBackup] cancel requested")
        // The Rust side wakes even a DL read blocked
        // mid-stall (vendored Notify) and the run reports
        // "cancelled"; the startBackup completion above
        // reports the outcome. The keep-alive stops there too.
    }

    /// Delete a backup: removes the pristine dir and the
    /// edited duplicate if one exists, then refreshes the
    /// list. Used for unfinished backups whose Manifest.db
    /// never appeared (0 files transferred). Runs off the
    /// main thread — a backup dir can be tens of GB — and
    /// the caller dismisses the browser after calling this.
    func deleteBackup(udid: String) {
        let pristine = pristineDir(for: udid)
        let edited = editedDir(for: udid)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            try? FileManager.default.removeItem(at: pristine)
            try? FileManager.default.removeItem(at: edited)
            print("[FullBackup] deleted backup \(udid) (pristine + edited copy if present)")
            Task { @MainActor in
                self?.refreshBackups()
            }
        }
    }

    // MARK: - Restore start (Phase 3)
    //
    // Restores the MODIFIED backup only. Same pre-check
    // shape as startBackup (iOS gate, then transport),
    // plus the modified-only verification: a backup with no
    // saved modifications is refused honestly and no
    // restore runs. The FFI restore runs off the main
    // thread with the audio keep-alive held, like a backup
    // run. Restore has never run on any device — the first
    // restore on the test phone is the real test.

    func startRestore(backup: FullBackupSummary) {
        guard !isRestoring else { return }
        restoreError = nil
        restoreStatusMessage = nil
        if let reason = gateReason {
            restoreError = reason
            print("[FullBackup] restore refused (iOS gate): \(reason)")
            return
        }
        guard isTransportReady else {
            restoreError = "Pairing file and VPN tunnel are required before a restore. Go to Sandbox → Utilities → Get Pairing File and connect your VPN app."
            print("[FullBackup] restore refused (transport not ready)")
            return
        }
        guard hasSavedModifications(udid: backup.udid) else {
            restoreError = "This backup has no saved changes — restore runs only on the modified backup."
            print("[FullBackup] restore refused (no saved modifications for \(backup.udid))")
            return
        }

        isRestoring = true
        restoreBytesDone = 0
        restoreBytesTotal = 0
        restoreFilesDone = 0
        restoreStage = ""
        keepAlive.startAudio()
        beginBackgroundTask()
        print("[FullBackup] starting restore of the edited backup for \(backup.udid)")

        let edited = editedDir(for: backup.udid)
        let udid = backup.udid
        let pairingPath = PairingController.pairingFilePath()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = FullBackupRestore.restore(backupDir: edited, udid: udid, pairingPath: pairingPath)
            Task { @MainActor in
                // `self` is already the non-optional value unwrapped by
                // the outer `[weak self]` guard above; no second unwrap.
                self.keepAlive.stopAudio()
                self.endBackgroundTask()
                self.isRestoring = false
                switch result {
                case .success(let message):
                    self.restoreStatusMessage = L("Restore finished. Restart the iPhone manually now.")
                    print("[FullBackup] restore finished: \(message)")
                case .failure(let error):
                    let detail: String
                    switch error {
                    case .preCheckFailed(let message), .restoreFailed(let message):
                        detail = message
                    }
                    // A timed-out DL read surfaces as
                    // "restore interrupted: timed out ..." — show
                    // the translated interruption text.
                    if detail.contains("restore interrupted: timed out") {
                        self.restoreError = L("The restore was interrupted — the iPhone stopped sending data for 10 minutes. It may be locked or waiting for the passcode. Keep the iPhone unlocked and try again.")
                    } else {
                        self.restoreError = detail
                    }
                    print("[FullBackup] restore failed: \(detail)")
                }
            }
        }
    }

    // MARK: - Modified-backup detection (Phase 3)

    /// True when the edited duplicate for this UDID has
    /// saved modifications vs the pristine backup. False
    /// when there is no edited copy or no differences.
    func hasSavedModifications(udid: String) -> Bool {
        !modifiedFiles(udid: udid).isEmpty
    }

    /// The files that differ between the edited duplicate
    /// and the pristine backup, sorted by domain then path.
    /// [] when there is no edited copy or no differences.
    func modifiedFiles(udid: String) -> [FullBackupModifiedFile] {
        FullBackupModifiedFiles.modifiedFiles(pristineDir: pristineDir(for: udid), editedDir: editedDir(for: udid))
    }

    // MARK: - C-callback trampolines (nonisolated)
    //
    // The FFI callbacks cannot capture Swift state, so they
    // call these static entry points, which forward to the
    // shared manager on the main actor — the same pattern
    // AirliftWalletEngine uses for syslog lines.

    nonisolated static func handleLogLine(_ line: String) {
        // The print IS the Log. The status line is left
        // alone — log lines arrive far too often to show.
        print("[FullBackup] \(line)")
    }

    /// Per-batch, NOT overall — verified from the vendored
    /// crate (mobilebackup2.rs handle_upload_files):
    /// file_count and bytes_done are re-declared at 0 per
    /// DLMessageUploadFiles batch, bytes_total is that
    /// batch's expected bytes (array index 3, 0 if
    /// unknown), and the device's overall_progress is
    /// parsed but dropped by the delegate. The UI therefore
    /// labels the percent "current batch", never overall;
    /// the device overall percent is NOT plumbed (it would
    /// need an FFI signature change + xcframework rebuild).
    nonisolated static func handleProgress(bytesDone: UInt64, bytesTotal: UInt64, filesDone: UInt32, stage: String) {
        Task { @MainActor in
            // lastProgressAt moves ONLY when the numbers
            // move — a callback that reports the same
            // bytes/files is not progress, so a stalled
            // transfer still trips the 60s stall banner.
            if bytesDone != shared.progressBytesDone
                || bytesTotal != shared.progressBytesTotal
                || filesDone != shared.progressFilesDone {
                shared.lastProgressAt = Date()
            }
            shared.progressBytesDone = bytesDone
            shared.progressBytesTotal = bytesTotal
            shared.progressFilesDone = filesDone
            shared.progressStage = stage
        }
    }

    /// Restore-progress trampoline: mirrors handleProgress
    /// but writes the RESTORE fields, so a restore run never
    /// overwrites backup progress. Called from the
    /// al_restore_start progress callback in
    /// FullBackupRestore.restore.
    nonisolated static func handleRestoreProgress(bytesDone: UInt64, bytesTotal: UInt64, filesDone: UInt32, stage: String) {
        Task { @MainActor in
            shared.restoreBytesDone = bytesDone
            shared.restoreBytesTotal = bytesTotal
            shared.restoreFilesDone = filesDone
            shared.restoreStage = stage
        }
    }

    // MARK: - Copy-on-write edited duplicate (Phase 2)
    //
    // Edits never touch the pristine backup. The first edit
    // duplicates the whole backup dir to <UDID>-edited/ and
    // every later edit reuses that duplicate. The pristine
    // copy's location is shown in the UI.

    func prepareEditedCopy(for udid: String, completion: @escaping (Result<URL, FullBackupError>) -> Void) {
        let edited = editedDir(for: udid)
        if FileManager.default.fileExists(atPath: edited.path) {
            print("[FullBackup] edited copy already exists: \(edited.path)")
            completion(.success(edited))
            return
        }
        let pristine = pristineDir(for: udid)
        guard FileManager.default.fileExists(atPath: pristine.path) else {
            completion(.failure(FullBackupError(message: "The pristine backup for \(udid) is missing.")))
            return
        }
        isPreparingEditedCopy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try FileManager.default.copyItem(at: pristine, to: edited)
                print("[FullBackup] edited copy created: \(edited.path) (pristine untouched at \(pristine.path))")
                Task { @MainActor in
                    self?.isPreparingEditedCopy = false
                    completion(.success(edited))
                }
            } catch {
                print("[FullBackup] edited copy failed: \(error)")
                Task { @MainActor in
                    self?.isPreparingEditedCopy = false
                    completion(.failure(FullBackupError(message: "The edited copy could not be created (\(error.localizedDescription)). Nothing was changed.")))
                }
            }
        }
    }

    /// Whether the blob in the edited copy differs from the
    /// pristine blob — i.e. this file has a staged edit.
    func isFileStaged(udid: String, fileID: String) -> Bool {
        let pristine = FullBackupManifestReader.blobURL(backupDir: pristineDir(for: udid), fileID: fileID)
        let edited = FullBackupManifestReader.blobURL(backupDir: editedDir(for: udid), fileID: fileID)
        guard let a = try? Data(contentsOf: pristine),
              let b = try? Data(contentsOf: edited) else { return false }
        return a != b
    }
}
