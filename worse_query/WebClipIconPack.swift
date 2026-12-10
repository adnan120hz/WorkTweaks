import Foundation
import UIKit
import SQLite3
import WorkTweaksBackupFFI

// MARK: - iOS 18 icon pack — WebClip engine (partial restore)
//
// Mechanism VERIFIED from Cowabunga Lite source (leminlimez,
// GPL-3.0) — see ~/workspace/thermal-di-build-2/WEBCLIP-RESEARCH.md
// for the full verification report with source lines. Summary:
//
//   Domain: HomeDomain.
//   Path: Library/WebClips/<folder>.webclip
//   Folder name: "Cowabunga_<bundleID>,<displayName>.webclip"
//     — the comma is load-bearing (Cowabunga's homeScreenApps.c
//     splits on it to recover bundle ID + name; the Cowabunga_
//     prefix is how already-themed apps are detected).
//   Each .webclip folder holds EXACTLY 2 files:
//     Info.plist — 15 keys verbatim (see infoPlistData below;
//       NO URL key; targeting is via ApplicationBundleIdentifier)
//     icon.png — PNG written verbatim, no resize.
//   Title is the label under the icon; "" hides it ("Hide
//     Display Names", ThemingManager.swift:313, 324).
//   IsAppClip is a per-call parameter ("As App Clips" toggle,
//     ThemingManager.swift:232-234).
//
// Packaging — NOT Cowabunga's: Cowabunga builds a legacy
// Manifest.mbdb backup (CreateBackup.sh) and restores with
// idevicebackup2 --system --skip-apps. WorkTweaks' own engine
// uses Manifest.db + two-character subfolders (the round-1
// minimal-backup pattern in ThermalDynamicIsland.swift).
// This file preserves the domain/path/plist/icon SHAPE and
// reuses the round-1 backup format, transport gate, restore
// flags and runner pattern — it does not build a second
// restore path. The one unavoidable duplication: round-1's
// MinimalBackupBuilder / PartialRestoreRunner are hard-wired
// to ONE file, and a WebClip apply is 2 files per app x N
// apps, so the builder and runner below are generalised
// copies of that code (same dir shape, same plist field
// sets, same MBFile writer, same flags, same transport).
// A future refactor can generalise MinimalBackupBuilder to
// N targets and delete the copy; until then the two must
// be kept in step.
//
// Fix round 8, item 3 — WorkSlop reconciliation
// (WorkSlop-Mobile-New, WorkSlop/IOS18Icons.swift +
// PayloadBuilder.swift / PayloadSpec.swift, checked
// 2026-12-10). WorkSlop's WebClip Info.plist keys are
// IDENTICAL to Cowabunga Lite's 15 keys (verified
// key-by-key), so the Cowabunga payload above stands.
// What WorkSlop added, and is ported here:
//   - display-name sanitising in folderName ("," and "/"
//     → space): a comma in the name would break the
//     bundleID,name split, a slash would break the path.
//   - dedupe by bundle ID in filesForApps (later wins):
//     the same app selected twice must not restore two
//     webclips targeting one bundle ID.
// What is deliberately NOT taken from WorkSlop:
//   - folder prefix stays "Cowabunga_" (WorkSlop uses
//     "WorkSlop_"); the prefix is how already-themed apps
//     are detected, and the Cowabunga one is established.
//   - icons stay the 1024×1024 Beta-pack assets
//     (catwithabaloon); WorkSlop's catalog is 60×60 PNGs
//     (2.0 pack) with no per-app mapping at that size.
//   - a missing icon still fails the whole build naming
//     the asset (WorkSlop stages the Info.plist anyway
//     and only warns) — a half-themed pack is worse than
//     an honest failure.
//   - transport is the Swift transport (item 1), not
//     WorkSlop's mbdb synthesizer: WorkTweaks keeps its
//     Manifest.db + <aa>/<fileID> backup format, and the
//     transport's resolver bridges the two layouts.
//
// REMOVAL IS NOT BUILT. Cowabunga's eraseAppliedTheme()
// deletes the staging folders and re-restores, but whether
// the restore actually removes the on-device folders is
// NOT stated in source (research §9.4). No remove button
// ships here; do not add one by guessing at deletion
// behaviour. See BUILD-NOTES-WEBCLIP.md.
//
// BLOCKED — device test required before shipping:
// Cowabunga Lite is an iOS 15+ era tool; nothing in source
// speaks to iOS 26/27. Whether SpringBoard on iOS 26/27
// honours IconIsScreenShotBased:false + icon.png for a
// bundle-identifier webclip, whether the WebClip appears
// immediately after the restore (no respring/reboot step
// exists in Cowabunga's apply path), and whether a partial
// restore on iOS 27 triggers the recovery security wipe
// are all open device-test questions. Test phone only.
// Nugget's README warns: "DO NOT USE THIS ON iOS 27! It
// will most likely result in data loss. Apple has patched
// the partial restore method that Nugget uses."

// MARK: - WebClip payload

/// The WebClip payload shape, verified from Cowabunga Lite.
/// No backup building or restoring here — only the folder
/// name, the 15-key Info.plist, and the icon bytes.
enum WebClipIconPack {

    /// Backup domain for every WebClip file.
    static let domain = "HomeDomain"

    /// Parent folder of every .webclip folder.
    static let webClipsPath = "Library/WebClips"

    /// "Cowabunga_<bundleID>,<displayName>.webclip"
    /// (ThemingManager.swift:131). displayName is the app's
    /// current Home Screen name — WorkTweaks uses the English
    /// label from IconPackAssets (see that file's header:
    /// the app cannot read the device's localized Home
    /// Screen names, and the bundle ID is what targets the
    /// app, so the English name part is safe).
    /// The display name is sanitised (WorkSlop rule, fix
    /// round 8 item 3): "," and "/" become a space — a
    /// comma in the name would break the bundleID,name
    /// split the folder name relies on, and a slash would
    /// break the path.
    static func folderName(for app: IconPackApp) -> String {
        let safeName = app.displayName
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "/", with: " ")
        return "Cowabunga_\(app.bundleID),\(safeName).webclip"
    }

    /// Relative path of the .webclip folder inside the domain.
    static func folderRelativePath(for app: IconPackApp) -> String {
        "\(webClipsPath)/\(folderName(for: app))"
    }

    /// Relative path of Info.plist inside the domain.
    static func infoPlistRelativePath(for app: IconPackApp) -> String {
        "\(folderRelativePath(for: app))/Info.plist"
    }

    /// Relative path of icon.png inside the domain.
    static func iconRelativePath(for app: IconPackApp) -> String {
        "\(folderRelativePath(for: app))/icon.png"
    }

    /// The 15-key Info.plist, VERBATIM from Cowabunga Lite
    /// makeInfoPlist (ThemingManager.swift:38-56; identical
    /// in WINThemingManager.swift:36-54). Serialised as XML,
    /// like Cowabunga's PropertyListSerialization default
    /// (see the worked example in WEBCLIP-RESEARCH.md §8).
    ///   - NO URL key: a normal Safari webclip carries one;
    ///     Cowabunga's does not. Targeting is entirely by
    ///     ApplicationBundleIdentifier.
    ///   - Title is the label under the icon: the app's
    ///     display name, or "" when hideDisplayNames is on.
    ///   - IsAppClip is the "As App Clips" toggle.
    ///   - Every other key is a hard-coded constant, the
    ///     same value for every app.
    static func infoPlistData(for app: IconPackApp, hideDisplayNames: Bool, asAppClips: Bool) -> Data? {
        let dict: [String: Any] = [
            "ApplicationBundleIdentifier": app.bundleID,
            "ApplicationBundleVersion": 1,
            "ClassicMode": false,
            "ConfigurationIsManaged": false,
            "ContentMode": "UIWebClipContentModeRecommended",
            "FullScreen": true,
            "IconIsPrecomposed": false,
            "IconIsScreenShotBased": false,
            "IgnoreManifestScope": false,
            "IsAppClip": asAppClips,
            "Orientations": 0,
            "ScenelessBackgroundLaunch": false,
            "Title": hideDisplayNames ? "" : app.displayName,
            "WebClipStatusBarStyle": "UIWebClipStatusBarStyleDefault",
            "RemovalDisallowed": false,
        ]
        return try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    /// icon.png bytes for the app, from its bundled imageset.
    /// NOTE — re-encoded, not byte-identical: an asset catalog
    /// does not expose raw file bytes at runtime, so the icon
    /// is decoded (UIImage) and re-encoded as PNG (pngData()).
    /// Pixels and dimensions are preserved (lossless PNG,
    /// 1024x1024, no resize — Cowabunga likewise never
    /// resizes; SpringBoard scales at display time). This is
    /// the only honest way to ship the icon from an imageset;
    /// byte-verbatim staging would need the PNGs as bundle
    /// resources instead. Returns nil when the imageset is
    /// missing — the builder then fails honestly, naming it.
    static func iconPNGData(for app: IconPackApp) -> Data? {
        guard let image = UIImage(named: app.imagesetName) else { return nil }
        return image.pngData()
    }
}

// MARK: - Multi-file minimal backup builder

/// Builds the minimal backup dir the Rust restore expects,
/// for a user-selected SUBSET of the 35 apps (not
/// all-or-nothing):
///   <root>/<UDID>-edited/
///     Info.plist, Manifest.plist, Manifest.db,
///     Status.plist, <xx>/<fileID> (one blob per file)
///
/// Same shape as round-1 MinimalBackupBuilder (same root
/// dir, same Info/Manifest/Status field sets, same
/// MBFile writer, same two-character blob subfolders),
/// generalised from one file to 2 files per WebClip x N
/// WebClips. Per .webclip folder:
///   directory row (flags 2) for the folder itself,
///   file row (flags 1) for Info.plist,
///   file row (flags 1) for icon.png.
/// Plus directory rows (flags 2) for the domain root (""),
/// "Library" and "Library/WebClips" — iOS validates that
/// parent directory entries exist.
///
/// Row template (fixture-verified HomeDomain rows —
/// ~/workspace/fullbackup-fixture/: UserID 501, GroupID
/// "mobile" (string), Mode 33188 / ProtectionClass 4 for
/// files, Mode 0o40755 / Size 0 for directories).
/// No Manifest.mbdx is written: the fixture has none and
/// the Rust restore path never reads one (same open
/// device-test question as round-1, BUILD-NOTES-A.md §4.6).
enum WebClipBackupBuilder {

    enum BuildError: Error {
        case message(String)
    }

    /// One file to put in the backup: its relative path,
    /// its bytes, and its Manifest row ownership.
    struct BackupFile {
        let relativePath: String
        let data: Data
        let userID: FullBackupTemplateID
        let groupID: FullBackupTemplateID
    }

    /// The files for the selected apps, in apply order:
    /// Info.plist then icon.png per app. Fails honestly
    /// when an icon asset is missing or a plist cannot be
    /// encoded — nothing is written in that case.
    /// Apps are deduped by bundle ID (WorkSlop rule, fix
    /// round 8 item 3): the same app selected twice restores
    /// ONE webclip, with the later selection winning.
    static func filesForApps(_ apps: [IconPackApp], hideDisplayNames: Bool, asAppClips: Bool) -> Result<[BackupFile], BuildError> {
        var deduped: [IconPackApp] = []
        for app in apps {
            if let index = deduped.firstIndex(where: { $0.bundleID == app.bundleID }) {
                deduped[index] = app
            } else {
                deduped.append(app)
            }
        }
        var files: [BackupFile] = []
        for app in deduped {
            guard let plist = WebClipIconPack.infoPlistData(for: app, hideDisplayNames: hideDisplayNames, asAppClips: asAppClips) else {
                return .failure(.message("Could not build the WebClip Info.plist for \(app.displayName)."))
            }
            guard let icon = WebClipIconPack.iconPNGData(for: app) else {
                return .failure(.message("The iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName))."))
            }
            files.append(BackupFile(relativePath: WebClipIconPack.infoPlistRelativePath(for: app), data: plist, userID: .number(501), groupID: .string("mobile")))
            files.append(BackupFile(relativePath: WebClipIconPack.iconRelativePath(for: app), data: icon, userID: .number(501), groupID: .string("mobile")))
        }
        return .success(files)
    }

    /// Build (or rebuild) the minimal backup for the
    /// selected apps. Any previous dir for this UDID is
    /// removed first — the backup is rebuilt fresh on every
    /// run, so a stale blob can never be restored by accident.
    /// The dir is shared with round-1 (MinimalBackupBuilder
    /// root/editedDir) so the Rust restore finds it in the
    /// same <UDID>-edited shape.
    static func build(apps: [IconPackApp], hideDisplayNames: Bool, asAppClips: Bool, udid: String) -> Result<URL, BuildError> {
        switch filesForApps(apps, hideDisplayNames: hideDisplayNames, asAppClips: asAppClips) {
        case .failure(let error): return .failure(error)
        case .success(let files): return build(files: files, udid: udid)
        }
    }

    /// Build the minimal backup for an already-resolved file
    /// list. Same Info/Manifest/Status plists as round-1.
    static func build(files: [BackupFile], udid: String) -> Result<URL, BuildError> {
        let dir = MinimalBackupBuilder.editedDir(udid: udid)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: dir.path) {
                try fm.removeItem(at: dir)
            }
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return .failure(.message("Could not create the partial-restore folder (\(error.localizedDescription))."))
        }
        // Info.plist — same field set rust-core's
        // build_info_plist writes (backup.rs), minus the
        // lockdown values Swift cannot read (same as round-1).
        let info: [String: Any] = [
            "DeviceName": UIDevice.current.name,
            "ProductType": machineName(),
            "ProductVersion": UIDevice.current.systemVersion,
            "TargetIdentifier": udid,
            "UniqueIdentifier": udid,
        ]
        // Manifest.plist — same three keys as the fixture
        // backup (IsEncrypted false, Version "10.0",
        // WasPasscodeSet false).
        let manifest: [String: Any] = [
            "IsEncrypted": false,
            "Version": "10.0",
            "WasPasscodeSet": false,
        ]
        // Status.plist — SnapshotState "finished" is the
        // gate every restore check reads; IsFullBackup
        // false (this is a partial backup, not a full
        // backup — it must never be mistaken for one).
        let status: [String: Any] = [
            "SnapshotState": "finished",
            "IsFullBackup": false,
            "Version": "10.0",
            "UUID": udid,
        ]
        for (name, dict) in [("Info.plist", info), ("Manifest.plist", manifest), ("Status.plist", status)] {
            guard let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) else {
                return .failure(.message("Could not encode \(name) for the partial-restore backup."))
            }
            do {
                try data.write(to: dir.appendingPathComponent(name), options: .atomic)
            } catch {
                return .failure(.message("Could not write \(name) (\(error.localizedDescription))."))
            }
        }
        // The blobs: raw file bytes at <xx>/<fileID>.
        for file in files {
            let fileID = FullBackupHash.fileID(domain: WebClipIconPack.domain, relativePath: file.relativePath)
            let blobURL = dir
                .appendingPathComponent(String(fileID.prefix(2)), isDirectory: true)
                .appendingPathComponent(fileID)
            do {
                try fm.createDirectory(at: blobURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try file.data.write(to: blobURL, options: .atomic)
            } catch {
                return .failure(.message("Could not write the blob for \(file.relativePath) (\(error.localizedDescription))."))
            }
        }
        // Manifest.db from scratch.
        switch writeManifestDB(dir: dir, files: files) {
        case .failure(let error): return .failure(error)
        case .success: break
        }
        return .success(dir)
    }

    /// Create Manifest.db with the Files table: one file row
    /// (flags 1) per file, plus directory rows (flags 2) for
    /// the domain root and every parent component of every
    /// file's relative path (deduplicated). Same row shapes
    /// as round-1 (directory Mode 0o40755 / Size 0; file
    /// Mode 33188 / ProtectionClass 4; int-epoch timestamps;
    /// MBFile archive via FullBackupManifestWriter.archiveMBFile).
    private static func writeManifestDB(dir: URL, files: [BackupFile]) -> Result<Void, BuildError> {
        let dbPath = dir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(.message("Manifest.db could not be created."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
        sqlite3_busy_timeout(handle, 5000)
        func exec(_ sql: String) -> Bool {
            sql.withCString { sqlite3_exec(handle, $0, nil, nil, nil) == SQLITE_OK }
        }
        guard exec("CREATE TABLE Files ( fileID TEXT PRIMARY KEY, domain TEXT, relativePath TEXT, flags INTEGER, file BLOB)") else {
            return .failure(.message("Manifest.db: the Files table could not be created."))
        }
        guard exec("BEGIN") else {
            return .failure(.message("Manifest.db: the transaction could not start."))
        }
        let unixNow = Int(Date().timeIntervalSince1970)
        var inode: Int64 = 0
        // Directory rows: domain root ("") plus every parent
        // component of every file, deduplicated, in first-seen
        // order (e.g. "Library", "Library/WebClips",
        // "Library/WebClips/Cowabunga_...webclip").
        var parentPaths: [String] = [""]
        for file in files {
            let components = file.relativePath.split(separator: "/").dropLast().map(String.init)
            var running = ""
            for component in components {
                running = running.isEmpty ? component : running + "/" + component
                if !parentPaths.contains(running) {
                    parentPaths.append(running)
                }
            }
        }
        // Directory rows use the first file's ownership
        // (all WebClip files are 501/"mobile").
        let dirUserID = files.first?.userID ?? .number(501)
        let dirGroupID = files.first?.groupID ?? .string("mobile")
        for parent in parentPaths {
            inode += 1
            let fileID = FullBackupHash.fileID(domain: WebClipIconPack.domain, relativePath: parent)
            let record: [String: Any] = [
                "Birth": NSNumber(value: unixNow),
                "Flags": NSNumber(value: 0),
                "GroupID": dirGroupID.plistValue,
                "InodeNumber": NSNumber(value: inode),
                "LastModified": NSNumber(value: unixNow),
                "LastStatusChange": NSNumber(value: unixNow),
                "Mode": NSNumber(value: 0o40755),
                "ProtectionClass": NSNumber(value: 4),
                "RelativePath": parent,
                "Size": NSNumber(value: 0),
                "UserID": dirUserID.plistValue,
            ]
            guard insertRow(handle: handle, fileID: fileID, domain: WebClipIconPack.domain, relativePath: parent, flags: 2, record: record) else {
                _ = exec("ROLLBACK")
                return .failure(.message("Manifest.db: the folder row for \(WebClipIconPack.domain)/\(parent) could not be written."))
            }
        }
        // The file rows.
        for file in files {
            inode += 1
            let fileID = FullBackupHash.fileID(domain: WebClipIconPack.domain, relativePath: file.relativePath)
            let record: [String: Any] = [
                "Birth": NSNumber(value: unixNow),
                "Flags": NSNumber(value: 0),
                "GroupID": file.groupID.plistValue,
                "InodeNumber": NSNumber(value: inode),
                "LastModified": NSNumber(value: unixNow),
                "LastStatusChange": NSNumber(value: unixNow),
                "Mode": NSNumber(value: 33188),
                "ProtectionClass": NSNumber(value: 4),
                "RelativePath": file.relativePath,
                "Size": NSNumber(value: file.data.count),
                "UserID": file.userID.plistValue,
            ]
            guard insertRow(handle: handle, fileID: fileID, domain: WebClipIconPack.domain, relativePath: file.relativePath, flags: 1, record: record) else {
                _ = exec("ROLLBACK")
                return .failure(.message("Manifest.db: the file row for \(WebClipIconPack.domain)/\(file.relativePath) could not be written."))
            }
        }
        guard exec("COMMIT") else {
            _ = exec("ROLLBACK")
            return .failure(.message("Manifest.db: the transaction could not commit — nothing was written."))
        }
        return .success(())
    }

    private static func insertRow(handle: OpaquePointer, fileID: String, domain: String, relativePath: String, flags: Int32, record: [String: Any]) -> Bool {
        guard let archive = FullBackupManifestWriter.archiveMBFile(record) else { return false }
        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, ?, ?)", -1, &insert, nil) == SQLITE_OK,
              let insert else { return false }
        defer { sqlite3_finalize(insert) }
        sqlite3_bind_text(insert, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 2, domain, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 3, relativePath, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_int(insert, 4, flags)
        archive.withUnsafeBytes { ptr in
            sqlite3_bind_blob(insert, 5, ptr.baseAddress, Int32(archive.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        return sqlite3_step(insert) == SQLITE_DONE
    }
}

// MARK: - WebClip partial restore runner

/// Runs one WebClip apply off the main thread: transport
/// gate, build the multi-file minimal backup, sanity-check
/// it reads back, push it over the pure-Swift transport
/// (WTPartialRestoreTransport, fix round 8 item 1 —
/// ported from WorkSlop; same restore flags as the
/// round-1 FFI path: SystemFiles true / ShouldReboot
/// false / DontCopy true / PreserveSettings true /
/// RemoveItemsNotRestored false), keep the app alive.
/// Blocks; call off the main thread. `udid` comes from
/// the caller (resolved on the main thread via
/// PartialRestoreUDID.resolve() — this function runs on
/// a background thread and must not touch @MainActor
/// FullBackupManager). The device does NOT reboot at the
/// end — the caller tells the user to restart manually
/// (same as round-1).
enum WebClipRestoreRunner {

    enum RunError: Error {
        case message(String)
    }

    /// Progress callback: bytes/files done, stage string.
    /// Mirrors FullBackupManager.handleRestoreProgress.
    nonisolated static func run(
        apps: [IconPackApp],
        hideDisplayNames: Bool,
        asAppClips: Bool,
        udid: String,
        progress: @escaping (UInt64, UInt64, UInt32, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        // Transport first — same gate as every other
        // Airlift feature (TransportGate.check()).
        // PairingStore / VPNTunnelStatus are plain enums,
        // so this check is safe off the main thread.
        let transport = TransportGate.check()
        guard transport.isReady else {
            return .failure(.message("Pairing file and VPN tunnel are required before a restore. Go to Sandbox → Utilities → Get Pairing File and connect your VPN app."))
        }
        guard !apps.isEmpty else {
            return .failure(.message("Select at least one app to theme."))
        }
        let backupDir: URL
        switch WebClipBackupBuilder.build(apps: apps, hideDisplayNames: hideDisplayNames, asAppClips: asAppClips, udid: udid) {
        case .success(let dir): backupDir = dir
        case .failure(let error):
            switch error {
            case .message(let message): return .failure(.message(message))
            }
        }
        // Sanity: the minimal backup must read back as a
        // device-shaped manifest with EVERY expected file
        // row before any transport call runs.
        do {
            let entries = try FullBackupManifestReader.listFiles(backupDir: backupDir)
            for app in apps {
                for relativePath in [WebClipIconPack.infoPlistRelativePath(for: app), WebClipIconPack.iconRelativePath(for: app)] {
                    let fileID = FullBackupHash.fileID(domain: WebClipIconPack.domain, relativePath: relativePath)
                    guard entries.contains(where: { $0.fileID == fileID && $0.flags == 1 }) else {
                        return .failure(.message("The minimal backup has no file row for \(WebClipIconPack.domain)/\(relativePath) — refusing to restore."))
                    }
                }
            }
        } catch {
            return .failure(.message("The minimal backup's Manifest.db could not be read (\(error)) — refusing to restore."))
        }
        // KeepAlive is @MainActor but this runner blocks on a
        // background thread: create + start it on the main
        // queue. The call site runs this off the main thread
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
        // Fix round 8, item 1: the restore itself now runs on
        // the pure-Swift WorkSlop-ported transport
        // (WTPartialRestoreTransport), not the Rust
        // al_restore_start path. Same flags as the round-1
        // FFI path (SystemFiles true / ShouldReboot false /
        // DontCopy true / PreserveSettings true /
        // RemoveItemsNotRestored false — now sent by
        // WTBackup2Client.runPartialRestore). The Swift
        // transport loads the pairing file itself, dials the
        // lockdown service over the tunnel (10.7.0.1 first,
        // 127.0.0.1 fallback), serves the backup's files on
        // demand, and requires the device to confirm
        // (DLMessageProcessMessage ErrorCode 0) AND at least
        // one file served — otherwise it fails honestly.
        // The runner is synchronous, so the async transport
        // is bridged with a semaphore (10-minute backstop).
        let fileCount: Int = {
            (try? FullBackupManifestReader.listFiles(backupDir: backupDir).count) ?? (apps.count * 2)
        }()
        let transportProgress: @Sendable (Double, String) -> Void = { fraction, stage in
            let clamped = min(max(fraction, 0), 1)
            progress(
                UInt64(clamped * 100), 100,
                UInt32(Int(clamped * Double(max(fileCount, 1)))),
                stage
            )
        }
        let servedResult = WTTransportSync.pushPartialRestore(
            from: backupDir, udid: udid,
            progress: transportProgress, log: log)
        let served: Int
        switch servedResult {
        case .success(let count): served = count
        case .failure(let error):
            return .failure(.message(error.localizedDescription))
        }
        guard served > 0 else {
            return .failure(.message("The device confirmed the restore but requested no files — the icon pack was not applied."))
        }
        // Post-restore state check: a fresh lockdown +
        // mobilebackup2 connection asks the device whether
        // it is still restoring. A transport error here only
        // means the re-check could not run (the in-exchange
        // confirmation already happened), so it is logged,
        // not failed on. A device state of "still restoring"
        // IS failed on — the restore is not confirmed.
        switch WTTransportSync.verifyRestore() {
        case .success(let confirmed):
            guard confirmed else {
                return .failure(.message("The device did not confirm the restore finished — it still reports restoring. Check the Log; the files may still be applying."))
            }
        case .failure(let error):
            log("Post-restore state check could not run (\(error.localizedDescription)) — proceeding on the in-exchange confirmation.")
        }
        log("Partial restore finished — device confirmed, \(served) file(s) served.")
        return .success("Restore finished — \(served) file(s) served to the device.")
    }
}
