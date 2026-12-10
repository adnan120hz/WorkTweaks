import Foundation
import Combine

// MARK: - Disable Thermal / Disable Dynamic Island lock / backup flow
//
// Shared by BOTH menus (user order 2026-12-09).
// Correction chain: a 19:27 instruction briefly locked
// Dynamic Island to PC-only; a 19:29 correction
// re-assigned that full lock to Disable Liquid Glass
// instead. DI keeps the shared lock/backup flow, free 1x,
// and the Tweaks-menu direction for re-enabling. The
// "(PC only)" full lock is NOT built here — it belongs
// to the Disable Full Liquid Glass menu (FullBackupView),
// outside Part A.
//
// Rules (per iOS major version), shared by Disable
// Thermal and Disable Dynamic Island:
//   iOS 27: menu starts LOCKED. Two boxes — (1) Backup
//     Photos & Videos and (2) Backup Thermal. Unlocks ONLY
//     when BOTH are done: at least 1 photo or video
//     ACTUALLY saved (opening the box does not count — the
//     count is read live from BackUP_Data) AND thermal
//     backup done.
//   iOS 26: starts LOCKED; unlocks when thermal backup is
//     done only (no photo/video backup needed).
//   iOS 17/18: no backup needed; the menu opens directly.
//
// State is persisted in UserDefaults (thermal backup done)
// and derived live for photos (BackUP_Data count). The
// lock store re-reads both on appear and whenever a sheet
// dismisses, so a completed backup unlocks without a
// relaunch.

enum ThermalDILock {

    /// This iPhone's iOS major version.
    static var iosMajor: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    /// True on iOS 27 — photo/video backup is required.
    static var requiresPhotoBackup: Bool { iosMajor >= 27 }

    /// True on iOS 26 and 27 — thermal backup is required.
    static var requiresThermalBackup: Bool { iosMajor >= 26 }

    /// Photos/videos actually saved in BackUP_Data right
    /// now. Opening the backup box does not count — only
    /// saved items do.
    static var savedPhotoVideoCount: Int {
        PhotoBackupStore.backedUpFiles().filter { PhotoBackupStore.isImageOrVideo($0) }.count
    }

    static var photosDone: Bool { savedPhotoVideoCount >= 1 }

    static var thermalBackupDone: Bool { ThermalBackupStore.hasBackup }

    /// True when the menu (Disable Thermal or Disable
    /// Dynamic Island) may be used.
    static var isUnlocked: Bool {
        (!requiresPhotoBackup || photosDone) &&
        (!requiresThermalBackup || thermalBackupDone)
    }

    enum BoxState {
        case locked
        case pending
        case done

        /// The label key for the box's state row.
        var labelKey: String {
            switch self {
            case .locked: return "Locked"
            case .pending: return "Pending"
            case .done: return "Backup done"
            }
        }
    }

    /// State of the photo/video box. On iOS 17/18/26 the
    /// box is not required — it reports done when at least
    /// one item is saved, pending otherwise; the menu does
    /// not wait on it there.
    static var photoBoxState: BoxState {
        if photosDone { return .done }
        return requiresPhotoBackup ? .locked : .pending
    }

    /// State of the thermal box. On iOS 17/18 the box is
    /// not required — it reports pending until a backup is
    /// saved; the menu does not wait on it there.
    static var thermalBoxState: BoxState {
        if thermalBackupDone { return .done }
        return requiresThermalBackup ? .locked : .pending
    }
}

/// Observable lock state for the Disable Thermal and
/// Disable Dynamic Island views.
/// Refresh on appear and after any backup sheet dismisses.
final class ThermalDILockStore: ObservableObject {
    @Published private(set) var photoCount: Int = 0
    @Published private(set) var thermalDone: Bool = false
    @Published private(set) var unlocked: Bool = false

    func refresh() {
        photoCount = ThermalDILock.savedPhotoVideoCount
        thermalDone = ThermalDILock.thermalBackupDone
        unlocked = ThermalDILock.isUnlocked
    }
}

// MARK: - Thermal backup
//
// Preserves the CURRENT thermal state — the on-device
// /var/db/com.apple.xpc.launchd/disabled.plist — so Enable
// Thermal can restore it later. Stored in the app's
// Documents, own folder, clearly named:
//
//   Documents/ThermalBackup/disabled.plist  (raw bytes)
//   Documents/ThermalBackup/ThermalBackup.json
//     { "savedAt": ISO-8601, "source": "escape" |
//       "fullBackup" | "unknown", "thermalKeyPresent": bool? }
//
// Capture sources, in order:
//   1. Sandbox-escape read of the live file
//      (/private/var/db/com.apple.xpc.launchd/disabled.plist
//      via consumeExtension). UNVERIFIED whether the grant
//      covers /var/db at all — the app has never read
//      outside the MobileGestalt cache and its own
//      containers. If the grant fails, this step fails
//      honestly and capture falls through.
//   2. The newest local full backup's Manifest.db: the
//      DatabaseDomain/com.apple.xpc.launchd/disabled.plist
//      blob is the file as it was on the phone when the
//      backup was made. Verified read path
//      (FullBackupManifestReader).
//   3. Unknown-state marker: no source had the file.
//      The lock still counts the backup as done (the user
//      did the step), and Apply proceeds by building from
//      empty — a fresh file with only the feature's keys,
//      exactly like the legacy engine and Nugget. That
//      cannot restore other disabled-daemon entries it
//      never saw, and the Log + box say so explicitly.
//      (Before the 2026-12-11 fix, unknown made Apply
//      refuse with "do the Backup Thermal step first"
//      while the box already said "Backup done" — the
//      app contradicted itself. Unknown no longer refuses.)
/// One capture attempt's outcome. `.failed` proves nothing (the
/// merge base stays unknown); `.absent` proves the file does not
/// exist on the device. Shared by the thermal / supervision / OTA
/// backup stores — the Apply engine builds from empty for an
/// absent file, and refuses to Apply when the state is unknown.
enum CaptureRead {
    case found(Data)
    case absent
    case failed
}

enum ThermalBackupStore {

    enum Source: String {
        case escape = "escape"
        case fullBackup = "fullBackup"
        case unknown = "unknown"
        /// The file does not exist on the device (nothing to merge
        /// into) — recorded by capture when a source proves it:
        /// the live read found no file, or the newest full backup's
        /// Manifest.db has no row for it. "unknown" stays for
        /// "could not tell" (no live read AND no usable backup).
        case absent = "absent"
        /// The file as the engine last wrote it (Apply succeeded) —
        /// the merge base for the next Apply of the inverse feature.
        case applied = "applied"
    }

    struct Metadata: Codable {
        let savedAt: String
        let source: String
        /// True when the saved plist contains the
        /// com.apple.thermalmonitord key; nil when the
        /// state is unknown (no plist bytes were captured).
        let thermalKeyPresent: Bool?
    }

    static var folderURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("ThermalBackup", isDirectory: true)
    }

    static var plistURL: URL { folderURL.appendingPathComponent("disabled.plist") }
    static var metadataURL: URL { folderURL.appendingPathComponent("ThermalBackup.json") }

    /// True when a thermal backup step has completed
    /// (metadata exists) — the lock's "thermal backup
    /// done". Does NOT mean plist bytes were captured;
    /// check `savedPlist()` for that.
    static var hasBackup: Bool {
        FileManager.default.fileExists(atPath: metadataURL.path)
    }

    /// The saved plist bytes, if capture found the file.
    static func savedPlist() -> Data? {
        try? Data(contentsOf: plistURL)
    }

    static func metadata() -> Metadata? {
        guard let data = try? Data(contentsOf: metadataURL),
              let meta = try? JSONDecoder().decode(Metadata.self, from: data) else { return nil }
        return meta
    }

    /// Capture the current thermal state. Runs off the
    /// main thread; calls completion on the main thread.
    /// Always records metadata (even for the unknown
    /// outcome) so the lock can advance — the metadata
    /// is the record of what was actually captured.
    /// The backups list is snapshotted on the CALLER's
    /// thread: FullBackupManager is @MainActor, so the
    /// background queue below must not read it.
    static func capture(completion: @escaping (Result<Metadata, MessageError>) -> Void) {
        let backups = FullBackupManager.shared.backups
        DispatchQueue.global(qos: .userInitiated).async {
            let result = captureSync(backups: backups)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func captureSync(backups: [FullBackupSummary]) -> Result<Metadata, MessageError> {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            return .failure(MessageError(message: "Could not create the ThermalBackup folder (\(error.localizedDescription))."))
        }
        // 1. Live file via the sandbox escape.
        let live = readLiveDisabledPlist()
        print("[ThermalBackup] live read: \(live)")
        switch live {
        case .found(let live):
            return save(plist: live, source: .escape)
        case .absent:
            // The grant ran and the file is not there — that is
            // proof of absence, not a failure to read.
            return recordAbsent()
        case .failed:
            break
        }
        // 2. Newest local full backup.
        let fromBackup = readFromNewestFullBackup(backups: backups)
        print("[ThermalBackup] full-backup read: \(fromBackup)")
        switch fromBackup {
        case .found(let fromBackup):
            return save(plist: fromBackup, source: .fullBackup)
        case .absent:
            // The backup enumerates every file; no row for this
            // path means it does not exist on the device.
            return recordAbsent()
        case .failed:
            break
        }
        // 3. Unknown state — record it honestly. Apply builds
        // from empty for an unknown state (fresh file, only the
        // feature's keys — the legacy engine and Nugget do the
        // same), and the Log says so; the box no longer claims
        // a backup was saved.
        print("[ThermalBackup] state unreadable — recording unknown")
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: Source.unknown.rawValue,
            thermalKeyPresent: nil
        )
        do {
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
            try? fm.removeItem(at: plistURL)
        } catch {
            return .failure(MessageError(message: "Could not record the thermal backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// Record that the file does not exist on the device. Any
    /// stale plist is removed so a later Apply builds from empty
    /// instead of merging into bytes from another phone/state.
    static func recordAbsent() -> Result<Metadata, MessageError> {
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: Source.absent.rawValue,
            thermalKeyPresent: false
        )
        do {
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
            try? FileManager.default.removeItem(at: plistURL)
        } catch {
            return .failure(MessageError(message: "Could not record the thermal backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// After a successful Apply, store the exact bytes the engine
    /// wrote as the merge base for the next Apply — the inverse
    /// feature needs the post-Apply state, not the pre-Apply one.
    /// Key presence is recomputed from the written bytes.
    static func recordApplied(_ plist: Data) -> Result<Metadata, MessageError> {
        save(plist: plist, source: .applied)
    }

    private static func save(plist: Data, source: Source) -> Result<Metadata, MessageError> {
        let keyPresent: Bool? = {
            guard let dict = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil) as? [String: Any] else { return nil }
            return dict["com.apple.thermalmonitord"] != nil
        }()
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: source.rawValue,
            thermalKeyPresent: keyPresent
        )
        do {
            try plist.write(to: plistURL, options: .atomic)
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
        } catch {
            return .failure(MessageError(message: "Could not save the thermal backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// Attempt 1: read the live disabled.plist through the
    /// sandbox-escape grant. UNVERIFIED: no code in the app has
    /// ever taken a grant on /var/db, so the kernel may refuse it
    /// (-6) or the file may simply be unreadable. Distinguishes
    /// the three outcomes the Apply merge base needs: found /
    /// absent (grant ran, file missing) / failed (grant or read
    /// failed — proves nothing).
    private static func readLiveDisabledPlist() -> CaptureRead {
        // Canonical spelling: /var is a symlink to
        // /private/var (see canonicalScanPath).
        let path = "/private/var/db/com.apple.xpc.launchd/disabled.plist"
        let handle = consumeExtension(path, create: false)
        guard handle > 0 else { return .failed }
        defer { releaseExtension(handle) }
        guard FileManager.default.fileExists(atPath: path) else { return .absent }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return .failed }
        return .found(data)
    }

    /// Attempt 2: the disabled.plist blob from the newest
    /// local full backup (DatabaseDomain). "No backups" or an
    /// unreadable Manifest is .failed; a readable Manifest with
    /// no row for this path is .absent (the backup enumerates
    /// every file, so a missing row means the file is not there).
    private static func readFromNewestFullBackup(backups: [FullBackupSummary]) -> CaptureRead {
        guard let newest = backups.first else { return .failed }
        let dir = FullBackupManager.shared.pristineDir(for: newest.udid)
        guard let entries = try? FullBackupManifestReader.listFiles(backupDir: dir) else { return .failed }
        guard let entry = entries.first(where: {
                  $0.domain == "DatabaseDomain" &&
                  $0.relativePath == "com.apple.xpc.launchd/disabled.plist" &&
                  $0.flags == 1
              }) else { return .absent }
        let blobURL = FullBackupManifestReader.blobURL(backupDir: dir, fileID: entry.fileID)
        guard let data = try? Data(contentsOf: blobURL) else { return .failed }
        return .found(data)
    }
}
