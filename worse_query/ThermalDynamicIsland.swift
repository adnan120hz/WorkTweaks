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
//     Nugget: BasicPlistTweak(FileLocation.springboard,
//     "SBSuppressDynamicIslandCompletely") — default value
//     true, owner/group 501 (the BasicPlistTweak defaults)
//     — tweak_loader.py (~line 278, TweakID.HideDICompletely);
//     basic_plist_locations.py:12
//     ("/var/Managed Preferences/mobile/com.apple.springboard.plist").
//     device_manager.py get_domain_for_path maps
//     "/var/Managed Preferences/" -> "ManagedPreferencesDomain",
//     relative path "mobile/com.apple.springboard.plist".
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
//     The existing FFI al_restore_start (rust-core
//     src/backup.rs, header worktweaks_backup.h) over the
//     Local Dev VPN + pairing file, target host 10.7.0.1
//     (same as FullBackupRestore.restore()). The Rust side
//     REQUIRES the backup at <backup_root>/<UDID>-edited/
//     with an Info.plist (restore_run errors otherwise), so
//     the minimal backup is built in exactly that shape.
//     FullBackupRestore.restore() and its pre-restore checks
//     are NOT reused — they require a <UDID>-edited FULL
//     backup with saved modifications; this path builds its
//     own one-file backup instead.
//
//   Restore flags — see PartialRestoreOptions below.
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

    // MARK: - The two verified targets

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

    /// Nugget Dynamic Island target:
    /// ManagedPreferencesDomain,
    /// mobile/com.apple.springboard.plist, owner 501/501
    /// (BasicPlistTweak defaults). GroupID "mobile" is the
    /// STRING form real backups store (fixture row for
    /// com.apple.springboard.plist: UserID 501,
    /// GroupID "mobile").
    ///
    /// Correction chain (2026-12-09): a 19:27 instruction
    /// briefly locked DI to PC-only; a 19:29 correction
    /// re-assigned that full lock to Disable Liquid Glass
    /// instead. DI keeps the original rules — shared
    /// lock/backup flow, free 1x, mobile partial restore.
    static func disableDynamicIsland() -> PartialRestoreTarget {
        let plist: [String: Any] = ["SBSuppressDynamicIslandCompletely": true]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Disable Dynamic Island",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Show Supervision Mode — VERIFIED from Nugget:
    /// BasicPlistTweak(FileLocation.springboard,
    /// "SBShowSupervisionTextOnLockScreen") — default value
    /// true, owner/group 501 — tweak_loader.py:261-264
    /// (load_springboard, called for every version by
    /// load_all_tweaks); basic_plist_locations.py:12
    /// ("/var/Managed Preferences/mobile/com.apple.springboard.plist");
    /// device_manager.py get_domain_for_path maps
    /// "/var/Managed Preferences/" ->
    /// "ManagedPreferencesDomain", relative path
    /// "mobile/com.apple.springboard.plist". Nugget's UI
    /// label: "Show Supervision Text on Lock Screen"
    /// (gui/pages/tools/springboard.py:24).
    /// GroupID "mobile" is the STRING form real backups
    /// store (fixture row for com.apple.springboard.plist).
    /// Honest scope: this key only makes SpringBoard SHOW
    /// the supervision text on the Lock Screen. It does
    /// NOT put the iPhone into supervised mode — that
    /// needs a supervision identity (Configurator / DEP),
    /// which no plist key creates.
    static func showSupervisionMode() -> PartialRestoreTarget {
        let plist: [String: Any] = ["SBShowSupervisionTextOnLockScreen": true]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Show Supervision Mode",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Hide Supervision Mode from a saved original-state
    /// backup: the exact saved com.apple.springboard.plist
    /// bytes, so the phone goes back to its previous
    /// Lock Screen state byte for byte.
    static func hideSupervisionModeRestoring(savedPlist: Data) -> PartialRestoreTarget {
        PartialRestoreTarget(
            titleKey: "Show Supervision Mode",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: savedPlist,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Hide Supervision Mode with no saved backup: a plist
    /// that explicitly turns the key off. Same limitation
    /// as the thermal fallback — other springboard entries
    /// the phone may have had are NOT restored.
    static func hideSupervisionModeFallback() -> PartialRestoreTarget {
        let plist: [String: Any] = ["SBShowSupervisionTextOnLockScreen": false]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Show Supervision Mode",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Disable Supervision Mode from a saved original-state
    /// backup: the exact saved com.apple.springboard.plist
    /// bytes, so the phone goes back to its previous
    /// Lock Screen state byte for byte. Same target as
    /// hideSupervisionModeRestoring, under the menu's own
    /// title — SupervisionBackupStore.revertTarget() uses
    /// this pair.
    static func disableSupervisionModeRestoring(savedPlist: Data) -> PartialRestoreTarget {
        PartialRestoreTarget(
            titleKey: "Disable Supervision Mode",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: savedPlist,
            userID: .number(501),
            groupID: .string("mobile")
        )
    }

    /// Disable Supervision Mode with no saved backup: a
    /// plist that explicitly turns the key off. Same
    /// limitation as the thermal fallback — other
    /// springboard entries the phone may have had are NOT
    /// restored.
    static func disableSupervisionModeFallback() -> PartialRestoreTarget {
        let plist: [String: Any] = ["SBShowSupervisionTextOnLockScreen": false]
        let data = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        return PartialRestoreTarget(
            titleKey: "Disable Supervision Mode",
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.springboard.plist",
            plistData: data,
            userID: .number(501),
            groupID: .string("mobile")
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
    /// menu ships yet — this exists so the state
    /// OTABackupStore captures is restorable later.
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

// MARK: - Restore flags

/// The Restore* options sent to al_restore_start.
/// Identical values to FullBackupRestore.restoreOptionsJSON()
/// — deliberately: the full restore already proved this
/// combination is the one to use, and Nugget's
/// perform_restore (restore/__init__.py) uses the same
/// three load-bearing choices (system=True, reboot=False,
/// copy=False) via pymobiledevice3's mb.restore().
///
///   RestoreSystemFiles: true — REQUIRED. WorkSlop proved
///     the opposite fails: with system files off the device
///     skips system domains, and both target domains
///     (DatabaseDomain, ManagedPreferencesDomain) are system
///     domains. Nugget's perform_restore always passes
///     system=True for the same reason.
///   RestoreShouldReboot: false — no auto-reboot. The
///     restore finishes while the iPhone is still on, so
///     the Local Dev VPN tunnel survives it; the user
///     restarts manually afterwards (v80 no-reboot build).
///   RestoreDontCopyBackup: true — the device must not copy
///     the backup aside first (the minimal backup is
///     rebuilt on every run anyway; a copy would only burn
///     time and disk on the phone).
///   RestorePreserveSettings: true — same as the full
///     restore; a one-file restore must not wipe settings.
///   RemoveItemsNotRestored: false — a minimal backup
///     lists ONE file; removing everything not in it would
///     be a wipe. This flag must stay false.
enum PartialRestoreOptions {
    static func json() -> String {
        let options: [String: Any] = [
            "RestoreSystemFiles": true,
            "RestoreShouldReboot": false,
            "RestoreDontCopyBackup": true,
            "RestorePreserveSettings": true,
            "RemoveItemsNotRestored": false,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: options),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }
}

// MARK: - Minimal one-file backup builder

/// Builds the minimal backup dir the Rust restore expects:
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

// MARK: - Device UDID resolution (Swift side)
//
// MUST be called on the main thread: FullBackupManager is
// @MainActor, and resolve() reads its backups list. The
// view resolves the UDID first (main thread), then hands
// it to PartialRestoreRunner.run on a background thread.
// The Rust restore derives the UDID from lockdown itself,
// but Swift must name the <UDID>-edited dir BEFORE calling
// it — and no Swift API returns the connected device's
// UDID today. Cascade, most reliable first:
//   1. Newest local full backup (FullBackupManager — its
//      UDID comes from that backup's Info.plist
//      TargetIdentifier). Works today.
//   2. Live lockdown query over the pairing tunnel
//      (al_device_udid, PATCHES-A.md §6, fix round 7):
//      the UDID straight from the connected iPhone.
//      NO full backup is needed — Apply works freely
//      without one. This REPLACES the old pairing-file
//      DeviceID / UniqueDeviceID key guess, which was
//      never verified against a real pairing file.
//   3. Fail honestly — with no mention of a full backup:
//      the UDID lookup needs only the pairing file and
//      the VPN tunnel.
enum PartialRestoreUDID {
    @MainActor
    static func resolve() -> Result<String, MessageError> {
        // refreshBackups loads async; the list read below
        // is the last-known one, which is enough — a UDID
        // only changes when a different iPhone is backed up.
        FullBackupManager.shared.refreshBackups()
        if let newest = FullBackupManager.shared.backups.first, !newest.udid.isEmpty {
            return .success(newest.udid)
        }
        // Step 2 — live lookup. Skipped when the transport
        // is down: the tunnel connect would only time out,
        // so fail fast with the honest error instead of
        // blocking the main thread on a dead tunnel. When
        // the tunnel is up (the normal Apply path — the
        // button is disabled otherwise), the lockdown
        // query itself is fast.
        if TransportGate.check().isReady {
            let pairingPath = PairingController.pairingFilePath()
            var outJSON: UnsafeMutablePointer<CChar>? = nil
            var outError: UnsafeMutablePointer<CChar>? = nil
            let rc = pairingPath.withCString { pairC in
                al_device_udid(pairC, &outJSON, &outError)
            }
            let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
            if let p = outJSON { wtb_string_free(p) }
            if let p = outError { wtb_string_free(p) }
            if rc == 0, let jsonStr,
               let data = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let udid = obj["udid"] as? String, isUDIDShape(udid) {
                return .success(udid)
            }
        }
        return .failure(MessageError(message: "Could not find this iPhone's UDID. Make sure the pairing file is installed and the VPN tunnel is connected, then try again."))
    }

    /// A UDID is 40 lowercase hex characters.
    static func isUDIDShape(_ value: String) -> Bool {
        value.count == 40 && value.allSatisfy { $0.isHexDigit }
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

/// Carries the log/progress closures across the C boundary
/// for `al_restore_start`: its callbacks are C function
/// pointers and cannot capture Swift context, so the
/// closures travel in this box via the `ctx` /
/// `progress_ctx` slots and are read back inside the
/// (non-capturing) callbacks.
final class PartialRestoreCallbacks {
    let log: (String) -> Void
    let progress: (UInt64, UInt64, UInt32, String) -> Void

    init(log: @escaping (String) -> Void, progress: @escaping (UInt64, UInt64, UInt32, String) -> Void) {
        self.log = log
        self.progress = progress
    }
}

// MARK: - Partial restore runner

/// Runs one partial restore off the main thread: resolve
/// the UDID, build the minimal backup, call
/// al_restore_start with the partial-restore flags, keep
/// the app alive (audio keep-alive + background task,
/// same pattern as FullBackupManager). Blocks; call off
/// the main thread. The device does NOT reboot at the end
/// — the caller tells the user to restart manually.
enum PartialRestoreRunner {

    enum RunError: Error {
        case message(String)
    }

    /// Progress callback: bytes/files done, stage string.
    /// Mirrors FullBackupManager.handleRestoreProgress.
    /// `udid` comes from the caller (resolved on the main
    /// thread via PartialRestoreUDID.resolve() — this
    /// function runs on a background thread and must not
    /// touch @MainActor FullBackupManager).
    nonisolated static func run(
        target: PartialRestoreTarget,
        udid: String,
        pairingPath: String,
        progress: @escaping (UInt64, UInt64, UInt32, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        // Transport first — same gate as every other
        // Airlift feature (TransportGate.check()).
        // PairingStore / VPNTunnelStatus are plain enums,
        // so this check is safe off the main thread.
        let transport = TransportGate.check()
        guard transport.isReady else {
            return .failure(.message("Pairing file and VPN tunnel are required before a restore. Go to Sandbox → Utilities → Get Pairing File + VPN Status."))
        }
        let backupDir: URL
        switch MinimalBackupBuilder.build(target: target, udid: udid) {
        case .success(let dir): backupDir = dir
        case .failure(let error):
            switch error {
            case .message(let message): return .failure(.message(message))
            }
        }
        // Sanity: the minimal backup must read back as a
        // device-shaped manifest before any FFI call runs.
        do {
            let entries = try FullBackupManifestReader.listFiles(backupDir: backupDir)
            guard entries.contains(where: { $0.fileID == target.fileID && $0.flags == 1 }) else {
                return .failure(.message("The minimal backup has no file row for \(target.domain)/\(target.relativePath) — refusing to restore."))
            }
        } catch {
            return .failure(.message("The minimal backup's Manifest.db could not be read (\(error)) — refusing to restore."))
        }
        "10.7.0.1".withCString { _ = wtb_set_target_host($0) }
        let options = PartialRestoreOptions.json()
        let root = MinimalBackupBuilder.rootURL.path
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
        var outJSON: UnsafeMutablePointer<CChar>? = nil
        var outError: UnsafeMutablePointer<CChar>? = nil
        // al_restore_start callbacks are C function pointers:
        // they cannot capture the log/progress closures, so
        // the closures travel in a box via the ctx slots.
        // (The established FullBackupRestore pattern can only
        // call static methods, which is not enough here.)
        let callbacks = PartialRestoreCallbacks(log: log, progress: progress)
        let callbacksPtr = Unmanaged.passRetained(callbacks).toOpaque()
        defer { Unmanaged<PartialRestoreCallbacks>.fromOpaque(callbacksPtr).release() }
        let rc = pairingPath.withCString { pairC in
            root.withCString { rootC in
                options.withCString { optsC in
                    al_restore_start(
                        pairC, rootC, optsC,
                        { ctx, msg in
                            guard let msg, let ctx else { return }
                            Unmanaged<PartialRestoreCallbacks>.fromOpaque(ctx).takeUnretainedValue().log(String(cString: msg))
                        },
                        callbacksPtr,
                        { ctx, bytesDone, bytesTotal, filesDone, stage in
                            guard let ctx else { return }
                            Unmanaged<PartialRestoreCallbacks>.fromOpaque(ctx).takeUnretainedValue().progress(bytesDone, bytesTotal, filesDone, stage.flatMap { String(validatingUTF8: $0) } ?? "")
                        },
                        callbacksPtr,
                        &outJSON, &outError
                    )
                }
            }
        }
        let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
        let errStr = outError.flatMap { String(validatingUTF8: $0) }
        if let p = outJSON { wtb_string_free(p) }
        if let p = outError { wtb_string_free(p) }
        guard rc == 0 else {
            return .failure(.message(errStr ?? "Restore failed (rc=\(rc))."))
        }
        return .success(jsonStr ?? "Restore finished.")
    }
}
