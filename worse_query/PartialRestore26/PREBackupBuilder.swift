// PREBackupBuilder.swift — PartialRestoreEngine
//
// Builds a SPARSE MobileBackup: a backup directory that contains ONLY
// the files a feature wants to change — never a full backup.
//
// This file IS the engine from the user's brief
// (PartialRestoreEngine.swift, "Native on-device sparse-restore
// engine (iOS 26) — built from zero"), ported into WorkTweaks for the
// 6 v8.0 partial-restore features. It replaces the first fresh-engine
// builder. The transport is NOT in this file: RSD / lockdown /
// DeviceLink / MobileBackup2 live in the Rust FFI (al_pre_restore)
// and they work — this file only builds the backup dir.
//
// Layout (public MobileBackup format, libimobiledevice):
//   <backup>/
//     Info.plist        device metadata + backup identity
//     Manifest.plist    encryption/version flags
//     Status.plist      IsFullBackup=false, BackupState="new",
//                       SnapshotState="finished"
//     Manifest.db       SQLite: Files(fileID, domain, relativePath,
//                         flags, file) + Properties(key, value).
//                         fileID = SHA-1 of (domain + "-" +
//                         relativePath); the `file` column is an
//                         NSKeyedArchiver MBFile blob (see MBFileRecord).
//     xx/<fileID>       one blob per file, in a 2-hex-char subfolder.
//   (No mbdx: modern restores read Manifest.db directly.)
//
// Flags: 1 = regular file, 2 = directory. Directory rows are written
// for every ancestor directory of every file (mode 040755) — iOS
// validates that parent directory entries exist.
// Only UNENCRYPTED backups are built — the engine refuses encrypted
// backups outright.
//
// TWO CORRECTIONS to the brief file, both device-grounded:
//  1. SystemDomainsVersion "24.0" (NSString) in Info.plist AND
//     Manifest.plist, plus an empty Lockdown dict in Manifest.plist.
//     Without it the device rejects the restore with
//     MBErrorDomain/205 "SystemDomainsVersion not an NSString"
//     (device test 2026-12-11, iPhone12,1 iOS 27.0.1). The brief file
//     omits the key. Nugget uses "20.0"; the iOS-27 fork uses "24.0".
//     If the device still rejects, try "20.0" next.
//  2. Domains/paths stay the Nugget-verified ones from PREFeature
//     (DatabaseDomain / com.apple.xpc.launchd/disabled.plist, ...).
//     The brief file uses RootDomain + var/db/... for disabled.plist
//     and flags it VERIFY itself — the verification already exists
//     (Nugget), so the domain is NOT changed here.

import Foundation
import SQLite3

// SQLITE_TRANSIENT is a C macro, not importable into Swift; this is the
// standard spelling (destructor = "SQLite makes its own copy").
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// One file to place in the sparse backup.
struct PREBackupFile {
    var domain: String
    var relativePath: String
    var data: Data
    /// Owner user/group. System files (DatabaseDomain): 0/0.
    /// User files (ManagedPreferencesDomain, HomeDomain): 501/501.
    var userID: Int
    var groupID: Int
    /// Unix mode, e.g. 0o100644 for a regular file.
    var mode: Int
    /// Protection class. 4 = no protection (standard for these files).
    var protectionClass: Int = 4
}

/// A built sparse backup, on disk and in memory for serving.
final class PRESparseBackup {
    let identity: PREBackupIdentity
    /// Backup UUID (also the SourceIdentifier for the restore request).
    let sourceIdentifier: String
    let directory: URL
    private let blobs: [String: Data]

    init(identity: PREBackupIdentity, sourceIdentifier: String, directory: URL, blobs: [String: Data]) {
        self.identity = identity
        self.sourceIdentifier = sourceIdentifier
        self.directory = directory
        self.blobs = blobs
    }

    /// MobileBackup fileID: SHA-1 of (domain + "-" + relativePath).
    static func fileID(domain: String, relativePath: String) -> String {
        let input = "\(domain)-\(relativePath)"
        return PRESHA1.hexDigest(Data(input.utf8))
    }

    func blob(fileID: String) -> Data? { blobs[fileID] }
    var fileIDs: [String] { Array(blobs.keys) }
}

enum PREBackupBuilder {

    /// Build a sparse backup at `directory` (created if needed) and
    /// return the in-memory handle used to serve files during restore.
    static func build(
        identity: PREBackupIdentity,
        files: [PREBackupFile],
        directory: URL
    ) throws -> PRESparseBackup {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceIdentifier = UUID().uuidString.uppercased()

        // --- Blobs ---------------------------------------------------
        var blobs: [String: Data] = [:]
        for file in files {
            let id = PRESparseBackup.fileID(domain: file.domain, relativePath: file.relativePath)
            let subfolder = directory.appendingPathComponent(String(id.prefix(2)))
            try fm.createDirectory(at: subfolder, withIntermediateDirectories: true)
            try file.data.write(to: subfolder.appendingPathComponent(id))
            blobs[id] = file.data
        }

        // --- Info.plist / Manifest.plist / Status.plist --------------
        try writePlist(infoPlist(identity: identity, sourceIdentifier: sourceIdentifier),
                       to: directory.appendingPathComponent("Info.plist"))
        try writePlist(manifestPlist(identity: identity),
                       to: directory.appendingPathComponent("Manifest.plist"))
        try writePlist(statusPlist(),
                       to: directory.appendingPathComponent("Status.plist"))

        // --- Manifest.db ----------------------------------------------
        try writeManifestDB(identity: identity, files: files,
                            to: directory.appendingPathComponent("Manifest.db"))

        return PRESparseBackup(identity: identity, sourceIdentifier: sourceIdentifier,
                               directory: directory, blobs: blobs)
    }

    // MARK: - Plists

    private static func infoPlist(identity: PREBackupIdentity, sourceIdentifier: String) -> [String: Any] {
        [
            "Build Version": identity.buildVersion,
            "Device Name": identity.deviceName,
            "Display Name": identity.backupName,
            "GUID": sourceIdentifier,
            "Is Encrypted": false,
            "Last Backup Date": Date(),
            "Product Name": "iPhone",
            "Product Type": identity.productType,
            "Product Version": identity.productVersion,
            "Serial Number": identity.serialNumber,
            // Required as an NSString: without it the device
            // rejects the restore with MBErrorDomain/205
            // "SystemDomainsVersion not an NSString"
            // (2026-12-11 device test, iPhone12,1 iOS 27.0.1).
            // Value "24.0": newest value attested in a real
            // device log (2021) and the value the iOS-27
            // WorkSlop fork uses; Nugget uses "20.0". If the
            // device still rejects, try "20.0" next.
            "SystemDomainsVersion": "24.0",
            "Target Identifier": identity.targetIdentifier,
            "Unique Identifier": identity.targetIdentifier,
            "Version": "10.0",
            "Was Passcode Set": false,
        ]
    }

    private static func manifestPlist(identity: PREBackupIdentity) -> [String: Any] {
        [
            "Is Encrypted": false,
            "IsFullBackup": false,
            "Version": "10.0",
            "WasPasscodeSet": false,
            "Target Identifier": identity.targetIdentifier,
            "Unique Identifier": identity.targetIdentifier,
            // Same key as Info.plist above: the daemon builds
            // MBDriveProperties from Manifest.plist, and Nugget
            // + the iOS-27 fork both carry SystemDomainsVersion
            // here (Nugget "20.0" / Version "9.1"; fork "24.0" /
            // Version "10.0"). Lockdown {} is Nugget's shape.
            "SystemDomainsVersion": "24.0",
            "Lockdown": [String: Any](),
        ]
    }

    private static func statusPlist() -> [String: Any] {
        [
            "IsFullBackup": false,
            "BackupState": "new",
            "SnapshotState": "finished",
            "Version": "10.0",
        ]
    }

    private static func writePlist(_ plist: [String: Any], to url: URL) throws {
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url)
        } catch {
            throw PREError.backupBuildFailed("cannot write \(url.lastPathComponent): \(error)")
        }
    }

    // MARK: - Manifest.db

    private static func writeManifestDB(
        identity: PREBackupIdentity,
        files: [PREBackupFile],
        to url: URL
    ) throws {
        // Remove any stale database first: a sparse backup is built fresh.
        try? FileManager.default.removeItem(at: url)

        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else {
            throw PREError.backupBuildFailed("cannot create Manifest.db")
        }
        defer { sqlite3_close(db) }

        try exec(db, sql: """
            CREATE TABLE Files (
                fileID TEXT PRIMARY KEY,
                domain TEXT,
                relativePath TEXT,
                flags INTEGER,
                file BLOB
            );
            """)
        try exec(db, sql: """
            CREATE TABLE Properties (
                key TEXT PRIMARY KEY,
                value BLOB
            );
            """)

        let now = Int(Date().timeIntervalSince1970)
        var rows: [(fileID: String, domain: String, relativePath: String, flags: Int, blob: Data)] = []

        // Directory rows for every ancestor directory of every file.
        var seenDirs = Set<String>()
        for file in files {
            let parts = file.relativePath.split(separator: "/").dropLast()
            var prefix = ""
            for part in parts {
                prefix += "\(part)/"
                let key = "\(file.domain)|\(prefix)"
                guard !seenDirs.contains(key) else { continue }
                seenDirs.insert(key)
                rows.append((
                    fileID: PRESparseBackup.fileID(domain: file.domain, relativePath: prefix),
                    domain: file.domain,
                    relativePath: prefix,
                    flags: 2,
                    blob: try mbFileBlob(size: 0, mode: 0o40755, now: now,
                                         userID: file.userID, groupID: file.groupID,
                                         protectionClass: file.protectionClass)
                ))
            }
        }
        // File rows.
        for file in files {
            rows.append((
                fileID: PRESparseBackup.fileID(domain: file.domain, relativePath: file.relativePath),
                domain: file.domain,
                relativePath: file.relativePath,
                flags: 1,
                blob: try mbFileBlob(size: file.data.count, mode: file.mode, now: now,
                                     userID: file.userID, groupID: file.groupID,
                                     protectionClass: file.protectionClass)
            ))
        }

        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(db,
            "INSERT INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, ?, ?);",
            -1, &insert, nil) == SQLITE_OK, let insert else {
            throw PREError.backupBuildFailed("cannot prepare Manifest.db insert")
        }
        defer { sqlite3_finalize(insert) }

        for row in rows {
            sqlite3_bind_text(insert, 1, row.fileID, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(insert, 2, row.domain, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(insert, 3, row.relativePath, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(insert, 4, Int32(row.flags))
            _ = row.blob.withUnsafeBytes { bytes in
                sqlite3_bind_blob(insert, 5, bytes.baseAddress, Int32(row.blob.count), SQLITE_TRANSIENT)
            }
            guard sqlite3_step(insert) == SQLITE_DONE else {
                throw PREError.backupBuildFailed("Manifest.db insert failed for \(row.relativePath)")
            }
            sqlite3_reset(insert)
            sqlite3_clear_bindings(insert)
        }
    }

    // MARK: - MBFile blob

    /// Builds an NSKeyedArchiver MBFile blob from scratch — the same
    /// shape a real device-authored backup carries in Manifest.db.
    /// The brief file prefers copying the blob from the device's own
    /// backup; Apply has no real-backup dir (the merge base is the
    /// app's saved copy, used for CONTENT), so the fresh build is the
    /// only path here. VERIFY against a real entry (Get Backup File)
    /// before calling this shipped: compare bytes, not just shape.
    private static func mbFileBlob(size: Int, mode: Int, now: Int,
                                   userID: Int, groupID: Int,
                                   protectionClass: Int) throws -> Data {
        NSKeyedArchiver.setClassName("MBFile", for: MBFileRecord.self)
        let rec = MBFileRecord()
        rec.size = size
        rec.mode = mode
        rec.lastModified = Date(timeIntervalSince1970: TimeInterval(now))
        rec.birth = Date(timeIntervalSince1970: TimeInterval(now))
        rec.flags = 0
        rec.groupID = groupID
        rec.userID = userID
        rec.inodeNumber = 0
        rec.protectionClass = protectionClass
        do {
            return try NSKeyedArchiver.archivedData(
                withRootObject: rec, requiringSecureCoding: true)
        } catch {
            throw PREError.backupBuildFailed("cannot encode MBFile blob: \(error)")
        }
    }

    private static func exec(_ db: OpaquePointer?, sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown"
            throw PREError.backupBuildFailed("Manifest.db: \(message)")
        }
    }
}

// MARK: - MBFile record (Manifest.db `file` blob)

/// The MBFile record a real backup stores per file, as an
/// NSKeyedArchiver archive. Only Size is ever updated after the fact
/// (when copying a blob from a real backup); here the record is built
/// fresh with the file's real size/mode/owners.
final class MBFileRecord: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    var size = 0
    var mode = 0o100644
    var lastModified = Date()
    var birth = Date()
    var flags = 0
    var groupID = 0
    var userID = 0
    var inodeNumber = 0
    var protectionClass = 0
    var encryptionKey: Data?

    override init() { super.init() }

    func encode(with coder: NSCoder) {
        coder.encode(size, forKey: "Size")
        coder.encode(mode, forKey: "Mode")
        coder.encode(lastModified, forKey: "LastModified")
        coder.encode(birth, forKey: "Birth")
        coder.encode(flags, forKey: "Flags")
        coder.encode(groupID, forKey: "GroupID")
        coder.encode(userID, forKey: "UserID")
        coder.encode(inodeNumber, forKey: "InodeNumber")
        coder.encode(protectionClass, forKey: "ProtectionClass")
        if let key = encryptionKey {
            coder.encode(key, forKey: "EncryptionKey")
        }
    }

    required init?(coder: NSCoder) {
        size = coder.decodeInteger(forKey: "Size")
        mode = coder.decodeInteger(forKey: "Mode")
        lastModified = coder.decodeObject(forKey: "LastModified") as? Date ?? Date()
        birth = coder.decodeObject(forKey: "Birth") as? Date ?? Date()
        flags = coder.decodeInteger(forKey: "Flags")
        groupID = coder.decodeInteger(forKey: "GroupID")
        userID = coder.decodeInteger(forKey: "UserID")
        inodeNumber = coder.decodeInteger(forKey: "InodeNumber")
        protectionClass = coder.decodeInteger(forKey: "ProtectionClass")
        encryptionKey = coder.decodeObject(forKey: "EncryptionKey") as? Data
        super.init()
    }
}
