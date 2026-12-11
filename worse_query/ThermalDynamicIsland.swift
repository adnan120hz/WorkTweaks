import Foundation
import UIKit
import SQLite3
import CryptoKit
import WorkTweaksBackupFFI

// MARK: - Disable Thermal / Disable Dynamic Island — partial-restore engine
//
// Mechanisms (verified from Nugget source, leminlimez, AGPL-3.0):
//
//   Disable Thermal
//     Nugget: AdvancedPlistTweak(FileLocation.disabledDaemons,
//     {"com.apple.thermalmonitord": true}, owner=0, group=0)
//     — tweak_loader.py load_daemons(); daemons_tweak.py:4;
//     basic_plist_locations.py:27
//     ("/var/db/com.apple.xpc.launchd/disabled.plist").
//     device_manager.py get_domain_for_path maps "/var/db/" ->
//     "DatabaseDomain", relative path
//     "com.apple.xpc.launchd/disabled.plist".
//     This menu writes ONLY the thermal key. Nugget's full
//     Daemons tweak writes six keys at once; the other five
//     are NOT written here.
//
//   Disable Dynamic Island
//     Same Nugget location as above
//     ("SBSuppressDynamicIslandCompletely", owner/group 501,
//     ManagedPreferencesDomain,
//     "mobile/com.apple.springboard.plist") — but it NO LONGER
//     runs on this file's legacy minimal-backup path. It runs
//     on the GN engine as WSDisableDynamicIslandFeature
//     (PartialRestore26/WSFeature.swift): XML plist payload,
//     primary + HomeDomain mirror on iOS 27, device identity
//     from the engine — never al_device_udid.
//
//   Fix round 8, item 2 — WorkSlop cross-check
//     (WorkSlop-Mobile-New, NuggetCore/TweakDomainMap.swift
//     + GoldenNuggetPort.swift / PayloadSpec.swift, checked
//     2026-12-10). The ENGINE changed to WorkSlop's; the
//     LOCATIONS did not — Nugget wins wherever WorkSlop
//     differs:
//       Thermal: MATCH — WorkSlop `dm-thermalmonitord` /
//         `in-disable-thermal`: DatabaseDomain,
//         /var/db/com.apple.xpc.launchd/disabled.plist,
//         com.apple.thermalmonitord=true.
//       Dynamic Island: ABSENT in WorkSlop —
//         SBSuppressDynamicIslandCompletely appears nowhere
//         in its NuggetCore/PayloadSpec, so Nugget's
//         location above stands as-is (now shipped via the
//         GN engine as WSDisableDynamicIslandFeature).
//       Disable OTA: MISMATCH — WorkSlop has no Nugget
//         DisableOTAFile 7-key spec; its `dm-ota` is the
//         DAEMON mechanism (disabled.plist
//         com.apple.mobile.softwareupdated + springboard
//         SBNeverBreadcrumb), a different mechanism. Nugget's
//         DisableOTAFile (7 keys in ManagedPreferencesDomain
//         com.apple.MobileAsset.plist) wins and is unchanged.
//     TweakDomainMap itself agrees with Nugget
//     ("/var/Managed Preferences/" → ManagedPreferencesDomain,
//     "/var/db/" → DatabaseDomain).
//
//   Whole-file replacement
//     Nugget builds a FRESH plist dict with only the tweak
//     keys (BasicPlistTweak.apply_tweak /
//     AdvancedPlistTweak.apply_tweak in tweak_classes.py)
//     and restores it over the on-device file — it does NOT
//     merge with the file already on the phone. The restore
//     therefore replaces every other entry in
//     disabled.plist / com.apple.springboard.plist. That is
//     why the thermal backup exists: it preserves the
//     on-device file so Enable Thermal can put it back.
//
//   Transport
//     Fix round 8, item 1: the pure-Swift transport in
//     WTPartialRestoreTransport.swift (ported from
//     WorkSlop-Mobile-New's RestoreEngine) over the
//     VPN tunnel (external VPN app) + pairing file, target host
//     10.7.0.1 (127.0.0.1 fallback). The transport
//     REQUIRES the backup at <backup_root>/<UDID>-edited/
//     with an Info.plist, so the minimal backup is built
//     in exactly that shape. FullBackupRestore.restore()
//     and its pre-restore checks are NOT reused — they
//     require a <UDID>-edited FULL backup with saved
//     modifications; this path builds its own one-file
//     backup instead. The Rust al_restore_start path is
//     no longer used by partial restore (it stays for the
//     full restore in FullBackupRestore). Disable Dynamic
//     Island no longer uses this path either — it runs on
//     the GN engine; the minimal-backup builder below
//     remains only because WebClipBackupBuilder shares its
//     editedDir helper.
//
//   Restore flags — sent by WTBackup2Client.runPartialRestore
//   (see its doc comment): SystemFiles true / ShouldReboot
//   false / DontCopy true / PreserveSettings true /
//   RemoveItemsNotRestored false.
//   No auto-reboot: the user restarts manually (same as the
//   v80 no-reboot build, commit 6c26ead5).
//
//   NEVER RUN ON THE MAIN PHONE FIRST. Partial restore has
//   never run on a real device from this app, and Nugget's
//   own README warns: "DO NOT USE THIS ON iOS 27! It will
//   most likely result in data loss. Apple has patched the
//   partial restore method that Nugget uses."
//   (nugget README.md:11). Test phone only.

// MARK: - One restore target

/// One plist file to restore: everything the minimal
/// backup builder and the UI need for it.
struct PartialRestoreTarget {
    /// e.g. "Disable Thermal".
    let titleKey: String
    /// Restore domain, e.g. "DatabaseDomain".
    let domain: String
    /// Path inside the domain, e.g.
    /// "com.apple.xpc.launchd/disabled.plist".
    let relativePath: String
    /// The plist bytes to restore.
    let plistData: Data
    /// Manifest UserID for the file row.
    let userID: FullBackupTemplateID
    /// Manifest GroupID for the file row.
    let groupID: FullBackupTemplateID

    /// SHA-1 fileID of "domain-relativePath" — the blob
    /// name (FullBackupHash.fileID).
    var fileID: String { FullBackupHash.fileID(domain: domain, relativePath: relativePath) }

    // MARK: - The verified targets (legacy minimal-backup shape)

    /// Nugget thermal target: DatabaseDomain,
    /// com.apple.xpc.launchd/disabled.plist, owner 0/0.
    static func disableThermal() -> PartialRestoreTarget {
        let plist: [String: Any] = ["com.apple.thermalmonitord": true]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Disable Thermal",
            domain: "DatabaseDomain",
            relativePath: "com.apple.xpc.launchd/disabled.plist",
            plistData: data,
            userID: .number(0),
            groupID: .number(0)
        )
    }

    /// Enable Thermal, no saved backup: a plist that
    /// explicitly re-enables the daemon. This does NOT
    /// restore any other disabled-daemon entries the phone
    /// may have had — only a saved thermal backup does
    /// that (see ThermalBackupStore). Shown with a warning
    /// in the UI; never silently presented as a full revert.
    static func enableThermalFallback() -> PartialRestoreTarget {
        let plist: [String: Any] = ["com.apple.thermalmonitord": false]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Enable Thermal",
            domain: "DatabaseDomain",
            relativePath: "com.apple.xpc.launchd/disabled.plist",
            plistData: data,
            userID: .number(0),
            groupID: .number(0)
        )
    }

    /// Enable Thermal from a saved backup: the exact bytes
    /// ThermalBackupStore captured, so the phone goes back
    /// to its previous disabled.plist byte for byte.
    static func enableThermalRestoring(savedPlist: Data) -> PartialRestoreTarget {
        PartialRestoreTarget(
            titleKey: "Enable Thermal",
            domain: "DatabaseDomain",
            relativePath: "com.apple.xpc.launchd/disabled.plist",
            plistData: savedPlist,
            userID: .number(0),
            groupID: .number(0)
        )
    }

    /// Disable OTA — VERIFIED from Nugget (leminlimez,
    /// AGPL-3.0, v5.2.0):
    /// AdvancedPlistTweak(FileLocation.ota, {7 keys},
    /// is_risky=True) — tweak_loader.py:425-437
    /// (load_risky, called for every version by
    /// load_all_tweaks); basic_plist_locations.py:31
    /// ("/var/Managed Preferences/mobile/com.apple.MobileAsset.plist");
    /// device_manager.py get_domain_for_path maps
    /// "/var/Managed Preferences/" ->
    /// "ManagedPreferencesDomain", relative path
    /// "mobile/com.apple.MobileAsset.plist".
    /// Nugget's UI label: "Disable OTA"
    /// (gui/pages/tools/risky.py:24-25, the Risky page
    /// checkbox; the tweak only applies when Nugget's
    /// risky tweaks are allowed — tweak_classes.py:83-85).
    /// The 7 keys, verbatim: the four
    /// MobileAssetServerURL-* keys point at
    /// "https://mesu.apple.com/assets/tvOS16DeveloperSeed",
    /// MobileAssetSUAllowOSVersionChange and
    /// MobileAssetSUAllowSameVersionFullReplacement are
    /// false, and MobileAssetAssetAudience is
    /// "65254ac3-f331-4c19-8559-cbe22f5bc1a6".
    /// Owner/group 501 (the AdvancedPlistTweak defaults —
    /// tweak_classes.py:69-77). Like every Nugget plist
    /// tweak, this writes a FRESH plist with only the
    /// tweak keys — it replaces the whole on-device
    /// com.apple.MobileAsset.plist. That is why the
    /// original-state backup exists.
    /// NOT the Daemons-page OTA toggle: Daemon.OTA
    /// (daemons_tweak.py:5-10) disables four OTA daemons
    /// via disabled.plist — a different mechanism. The
    /// "Disable OTA" checkbox is DisableOTAFile.
    static func disableOTA() -> PartialRestoreTarget {
        let plist: [String: Any] = [
            "MobileAssetServerURL-com.apple.MobileAsset.MobileSoftwareUpdate.UpdateBrain": "https://mesu.apple.com/assets/tvOS16DeveloperSeed",
            "MobileAssetSUAllowOSVersionChange": false,
            "MobileAssetSUAllowSameVersionFullReplacement": false,
            "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdate": "https://mesu.apple.com/assets/tvOS16DeveloperSeed",
            "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdateBrain": "https://mesu.apple.com/assets/tvOS16DeveloperSeed",
            "MobileAssetServerURL-com.apple.MobileAsset.SoftwareUpdate": "https://mesu.apple.com/assets/tvOS16DeveloperSeed",
            "MobileAssetAssetAudience": "65254ac3-f331-4c19-8559-cbe22f5bc1a6",
        ]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Disable OTA",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.MobileAsset.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Re-enable OTA from a saved original-state backup:
    /// the exact saved com.apple.MobileAsset.plist bytes,
    /// so the phone goes back to its previous
    /// software-update state byte for byte. No Enable OTA
    /// menu ships yet — this exists so a saved state can be
    /// restored later.
    static func disableOTAReverting(savedPlist: Data) -> PartialRestoreTarget {
        PartialRestoreTarget(
            titleKey: "Disable OTA",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.MobileAsset.plist",
            plistData: savedPlist,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Re-enable OTA with no saved backup: an EMPTY plist
    /// (no override keys at all), which restores the
    /// default update-server behaviour. Same fallback
    /// limitation as Enable Thermal — other MobileAsset
    /// entries the phone may have had are NOT restored.
    static func disableOTAFallback() -> PartialRestoreTarget {
        let plist: [String: Any] = [:]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Disable OTA",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.MobileAsset.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }
}

// MARK: - Minimal one-file backup builder

/// Builds the minimal backup dir the partial-restore
/// transport expects:
///   <root>/<UDID>-edited/
///     Info.plist, Manifest.plist, Manifest.db,
///     Status.plist, <xx>/<fileID> (the plist blob)
///
/// Manifest.db is created FROM SCRATCH with sqlite3 —
/// there is no existing backup to derive template values
/// from, so the row uses the values verified against the
/// fixture backup (~/workspace/fullbackup-fixture/):
///   Files table: fileID TEXT PRIMARY KEY, domain TEXT,
///   relativePath TEXT, flags INTEGER, file BLOB.
///   File row (flags 1): Mode 33188 (0o100644),
///   ProtectionClass 4, int-epoch Birth / LastModified /
///   LastStatusChange, MBFile archive via
///   FullBackupManifestWriter.archiveMBFile (same writer
///   Add File uses — the device-shaped flat form).
///   Directory rows (flags 2) for the domain root and
///   every parent component: Mode 0o40755, Size 0 — iOS
///   validates that parent directory entries exist, so a
///   lone file row is not enough.
/// No Manifest.mbdx is written: the fixture has none and
/// the Rust restore path never reads one; whether the
/// device wants one on restore is an open device-test
/// question (see BUILD-NOTES-A.md).
enum MinimalBackupBuilder {

    enum BuildError: Error {
        case message(String)
    }

    /// Root for partial-restore backups — Documents/
/// PartialRestores, kept apart from Documents/FullBackups
    /// so the full-restore gates never see these dirs.
    static var rootURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("PartialRestores", isDirectory: true)
    }

    /// The <UDID>-edited dir for this target.
    static func editedDir(udid: String) -> URL {
        rootURL.appendingPathComponent("\(udid)-edited", isDirectory: true)
    }

    /// Build (or rebuild) the minimal backup for `target`.
    /// Any previous dir for this UDID is removed first —
    /// the minimal backup is rebuilt fresh on every run,
    /// so a stale blob can never be restored by accident.
    static func build(target: PartialRestoreTarget, udid: String) -> Result<URL, BuildError> {
        let dir = editedDir(udid: udid)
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
        // lockdown values Swift cannot read (SerialNumber,
        // GUID, ICCID, IMEI, MEID are omitted, exactly like
        // build_info_plist omits absent values).
        // TargetIdentifier + UniqueIdentifier are the UDID:
        // the restore request carries the plain UDID as
        // SourceIdentifier, so the device asks for
        // "<UDID>/Manifest.db" and the delegate serves the
        // -edited dir (backup.rs restore_run).
        // SystemDomainsVersion (NSString) is required: the
        // device rejects a restore without it with
        // MBErrorDomain/205 (fresh-engine device test
        // 2026-12-11; value "24.0" per the iOS-27 fork,
        // Nugget uses "20.0").
        let info: [String: Any] = [
            "DeviceName": UIDevice.current.name,
            "ProductType": machineName(),
            "ProductVersion": UIDevice.current.systemVersion,
            "TargetIdentifier": udid,
            "UniqueIdentifier": udid,
            "SystemDomainsVersion": "24.0",
        ]
        // Manifest.plist — same three keys as the fixture
        // backup (IsEncrypted false, Version "10.0",
        // WasPasscodeSet false), plus SystemDomainsVersion
        // (same 205 reason as Info.plist above).
        let manifest: [String: Any] = [
            "IsEncrypted": false,
            "Version": "10.0",
            "WasPasscodeSet": false,
            "SystemDomainsVersion": "24.0",
            "Lockdown": [String: Any](),
        ]
        // Status.plist — SnapshotState "finished" is the
        // gate every restore check reads; IsFullBackup
        // false (this is a one-file partial backup, not a
        // full backup — it must never be mistaken for one).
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
        // The blob: raw plist bytes at <xx>/<fileID>.
        let blobURL = dir
            .appendingPathComponent(String(target.fileID.prefix(2)), isDirectory: true)
            .appendingPathComponent(target.fileID)
        do {
            try fm.createDirectory(at: blobURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try target.plistData.write(to: blobURL, options: .atomic)
        } catch {
            return .failure(.message("Could not write the plist blob (\(error.localizedDescription))."))
        }
        // Manifest.db from scratch.
        switch writeManifestDB(dir: dir, target: target) {
        case .failure(let error): return .failure(error)
        case .success: break
        }
        return .success(dir)
    }

    /// Create Manifest.db with the Files table, one file
    /// row (flags 1) plus directory rows (flags 2) for the
    /// domain root and each parent component of the file's
    /// relative path.
    private static func writeManifestDB(dir: URL, target: PartialRestoreTarget) -> Result<Void, BuildError> {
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
        // Directory rows first: domain root ("") then each
        // parent component, e.g. "com.apple.xpc.launchd"
        // for DatabaseDomain and "mobile" for
        // ManagedPreferencesDomain. Inode numbers are
        // 1-based in row order (Nugget uses random 64-bit
        // inodes; the device ignores the value on restore —
        // the fixture uses small sequential inodes).
        var inode: Int64 = 0
        var parentPaths: [String] = [""]
        let components = target.relativePath.split(separator: "/").dropLast().map(String.init)
        var running = ""
        for component in components {
            running = running.isEmpty ? component : running + "/" + component
            parentPaths.append(running)
        }
        for parent in parentPaths {
            inode += 1
            let fileID = FullBackupHash.fileID(domain: target.domain, relativePath: parent)
            let record: [String: Any] = [
                "Birth": NSNumber(value: unixNow),
                "Flags": NSNumber(value: 0),
                "GroupID": target.groupID.plistValue,
                "InodeNumber": NSNumber(value: inode),
                "LastModified": NSNumber(value: unixNow),
                "LastStatusChange": NSNumber(value: unixNow),
                "Mode": NSNumber(value: 0o40755),
                "ProtectionClass": NSNumber(value: 4),
                "RelativePath": parent,
                "Size": NSNumber(value: 0),
                "UserID": target.userID.plistValue,
            ]
            guard insertRow(handle: handle, fileID: fileID, domain: target.domain, relativePath: parent, flags: 2, record: record) else {
                _ = exec("ROLLBACK")
                return .failure(.message("Manifest.db: the folder row for \(target.domain)/\(parent) could not be written."))
            }
        }
        // The file row.
        inode += 1
        let record: [String: Any] = [
            "Birth": NSNumber(value: unixNow),
            "Flags": NSNumber(value: 0),
            "GroupID": target.groupID.plistValue,
            "InodeNumber": NSNumber(value: inode),
            "LastModified": NSNumber(value: unixNow),
            "LastStatusChange": NSNumber(value: unixNow),
            "Mode": NSNumber(value: 33188),
            "ProtectionClass": NSNumber(value: 4),
            "RelativePath": target.relativePath,
            "Size": NSNumber(value: target.plistData.count),
            "UserID": target.userID.plistValue,
        ]
        guard insertRow(handle: handle, fileID: target.fileID, domain: target.domain, relativePath: target.relativePath, flags: 1, record: record) else {
            _ = exec("ROLLBACK")
            return .failure(.message("Manifest.db: the file row for \(target.domain)/\(target.relativePath) could not be written."))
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

/// A plain-text error: the failure value is just a
/// human-readable message. Swift's `Result` requires
/// `Failure: Error`, and `String` is not one — so the
/// partial-restore helpers that fail with a message use
/// this instead of `Result<_, String>`.
struct MessageError: Error {
    let message: String
}
