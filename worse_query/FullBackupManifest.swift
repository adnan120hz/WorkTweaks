import Foundation
import SQLite3
import CryptoKit

// MARK: - Full backup manifest (Manifest.db)
//
// Reads a device backup's Manifest.db — the same file the
// backup browser lists and the inspector dumps — and
// updates it after an edit (Size only — there is no
// content-hash field). Edits commit for real into the
// EDITED duplicate; the pristine backup is never written.
//
// READ PATH IS QUERY-FREE (2026-12-03): listFiles,
// fileBlob and deriveTemplateValues parse the SQLite file
// format directly (FullBackupManifestDirectReader) — no
// SQL text, no sqlite3_prepare. The only SQL left in this
// file is the WRITE path (commitEditedBlob / addFile /
// addFolder) and
// rawFileBlobs (modified-detection for the Restore menu),
// which stay on SQLite deliberately: the writer needs
// transactions, and hand-editing B-tree pages is out of
// scope.
//
// Schema, verified 2026-12-02 against a synthesised fixture
// backup (~/workspace/fullbackup-fixture/<UDID>/, 5 rows) and
// independently confirmed by the coordinator:
//
//  * Files table: fileID TEXT PRIMARY KEY, domain TEXT,
//    relativePath TEXT, flags INTEGER, file BLOB.
//  * fileID is SHA-1 of "domain-relativePath" (e.g. the
//    sms.db row is SHA1("HomeDomain-Library/SMS/sms.db")).
//    Editing a file's bytes NEVER renames its blob.
//  * The `file` blob is an NSKeyedArchiver binary plist of
//    an MBFile object with exactly these keys: Birth,
//    GroupID, InodeNumber, LastModified, LastStatusChange,
//    Mode, ProtectionClass, RelativePath, Size, UserID.
//  * There is NO content-hash / digest field — only Size
//    records the file length, and every fixture row's Size
//    equals its blob's actual byte length. The commit code
//    therefore updates ONLY Size. It writes no hash field,
//    because none exists.
//  * The fixture has NO Manifest.mbdx. Real backups made by
//    the Rust backup path do carry one (the device uploads
//    it). Its modern layout is unverified, so after a
//    successful DB write the writer rebuilds it in the
//    documented legacy layout and reports honestly if the
//    rebuild fails.
//
// Honest caveat that still stands: the fixture proves the
// format; only a real iOS 27 backup — and a restore of an
// edited backup on the test phone — proves iOS 27 accepts
// an updated Size on restore. Nothing below guesses past
// that.

// MARK: - SHA-1 (blob names)

enum FullBackupHash {
    /// Lowercase hex SHA-1 of data.
    static func sha1Hex(of data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The blob name for a file: SHA-1 of "domain-path".
    static func fileID(domain: String, relativePath: String) -> String {
        sha1Hex(of: Data("\(domain)-\(relativePath)".utf8))
    }
}

// MARK: - Manifest rows

struct FullBackupFileEntry: Identifiable {
    let fileID: String
    let domain: String
    let relativePath: String
    let flags: Int
    /// Byte length of the `file` blob (from length(file) —
    /// the blob itself is NOT loaded for the list).
    let blobSize: Int64

    var id: String { fileID }

    /// The blob file's name on disk is the fileID.
    var blobFileName: String { fileID }

    var isPlist: Bool { relativePath.hasSuffix(".plist") }
}

// MARK: - Read-only manifest access

enum FullBackupManifestReader {

    /// All files in the backup, ordered by domain then path.
    /// The `file` blobs are not loaded — only their lengths —
    /// so a 100k-file backup lists without loading 100k
    /// blobs into memory. Same code path for a real backup
    /// and for the fixture.
    ///
    /// Query-free: the Manifest.db bytes are parsed
    /// directly (FullBackupManifestDirectReader) — no SQL
    /// text, no sqlite3_prepare. The old Files SELECT was
    /// deleted, not patched: on a real finished backup the
    /// prepare failed while the open succeeded, and the
    /// generic "Files query failed" error hid which of
    /// (empty / truncated / no Files table / WAL sidecars)
    /// it was. The direct reader reports the specific one.
    static func listFiles(backupDir: URL) throws -> [FullBackupFileEntry] {
        try FullBackupManifestDirectReader.listFiles(backupDir: backupDir)
    }

    /// Light check (exists, non-empty, valid header, page 1
    /// parses, Files table present). Used by the startBackup
    /// post-run check so a finished backup with a bad
    /// manifest is surfaced immediately.
    static func validateManifest(backupDir: URL) -> Result<Void, FullBackupManifestError> {
        FullBackupManifestDirectReader.validateManifest(backupDir: backupDir)
    }

    /// The raw `file` blob for one row (the NSKeyedArchiver
    /// MBFile plist), or nil when the row is missing.
    /// Query-free: targeted lookup in the direct reader.
    static func fileBlob(backupDir: URL, fileID: String) -> Data? {
        FullBackupManifestDirectReader.fileBlob(backupDir: backupDir, fileID: fileID)
    }

    /// All raw `file` blobs in the manifest, keyed by
    /// fileID, read in ONE connection. Used by the
    /// modified-backup comparison so a 100k-file backup is
    /// not re-opened per row. Nil when Manifest.db is
    /// missing or cannot be read.
    static func rawFileBlobs(backupDir: URL) -> [String: Data]? {
        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        guard FileManager.default.fileExists(atPath: dbPath) else { return nil }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        defer { sqlite3_close(handle) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT fileID, file FROM Files", -1, &stmt, nil) == SQLITE_OK,
              let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        var out: [String: Data] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let fileID = columnText(stmt, 0),
                  sqlite3_column_type(stmt, 1) == SQLITE_BLOB,
                  let bytes = sqlite3_column_blob(stmt, 1) else { continue }
            out[fileID] = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 1)))
        }
        return out
    }

    /// The blob file on disk, by fileID. Unencrypted backups
    /// store the raw file bytes under this name.
    static func blobURL(backupDir: URL, fileID: String) -> URL {
        backupDir.appendingPathComponent(fileID)
    }

    /// Decode an MBFile `file` blob into its flat key/value
    /// dict (Birth, GroupID, InodeNumber, LastModified,
    /// LastStatusChange, Mode, ProtectionClass, RelativePath,
    /// Size, UserID). The blob is an NSKeyedArchiver archive
    /// of the private MBFile class, so it is unarchived with
    /// MBFile mapped onto NSDictionary — never by guessing
    /// at the $objects array layout.
    static func decodeFileBlob(_ blob: Data) -> [String: Any]? {
        do {
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: blob)
            unarchiver.requiresSecureCoding = false
            unarchiver.setClass(NSDictionary.self, forClassName: "MBFile")
            guard let dict = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSDictionary else {
                return nil
            }
            unarchiver.finishDecoding()
            var out: [String: Any] = [:]
            for key in dict.allKeys {
                guard let k = key as? String else { continue }
                out[k] = dict[k]
            }
            return out
        } catch {
            print("[FullBackup] MBFile decode failed: \(error)")
            return nil
        }
    }

    /// The inspector dump: the decoded MBFile keys for one
    /// file, as log lines. This is how the first real iOS 27
    /// backup answers the manifest question — the dump goes
    /// to the Log (print, [FullBackup] prefix) and is shown
    /// in the UI. It also records the observed keys into the
    /// schema record.
    static func inspectFileBlob(backupDir: URL, entry: FullBackupFileEntry) -> String {
        var lines: [String] = []
        lines.append("[FullBackup] inspector: \(entry.domain)/\(entry.relativePath)")
        lines.append("[FullBackup] inspector: fileID \(entry.fileID) flags \(entry.flags) blob \(entry.blobSize) bytes")
        guard let blob = fileBlob(backupDir: backupDir, fileID: entry.fileID) else {
            lines.append("[FullBackup] inspector: no file blob row for \(entry.fileID)")
            return lines.joined(separator: "\n")
        }
        lines.append("[FullBackup] inspector: file blob \(blob.count) bytes")
        if let decoded = decodeFileBlob(blob) {
            for key in decoded.keys.sorted() {
                lines.append("[FullBackup] inspector: \(key) = \(decoded[key]!)")
            }
            var schema = FullBackupManifestSchema.current
            schema.recordInspectorDump(
                udid: backupDir.lastPathComponent,
                observedKeys: Array(decoded.keys),
                template: decoded,
                mbdxPresent: FileManager.default.fileExists(atPath: backupDir.appendingPathComponent("Manifest.mbdx").path),
                mbdxHeaderHex: mbdxHeaderHex(backupDir: backupDir)
            )
            schema.save()
        } else {
            lines.append("[FullBackup] inspector: file blob did not decode as an MBFile archive")
        }
        let dump = lines.joined(separator: "\n")
        print(dump)
        return dump
    }

    /// First 16 bytes of Manifest.mbdx as hex, for the
    /// schema record. Nil when the backup has no mbdx (the
    /// fixture has none).
    static func mbdxHeaderHex(backupDir: URL) -> String? {
        let url = backupDir.appendingPathComponent("Manifest.mbdx")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return data.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let raw = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: UnsafeRawPointer(raw).assumingMemoryBound(to: CChar.self))
    }
}

struct FullBackupManifestError: Error {
    let message: String
}

// MARK: - Manifest schema record (inspector observations)
//
// The schema record holds what the inspector has OBSERVED
// in a dumped Manifest.db row: the MBFile keys, the Size
// key name, and the template values (Mode, ProtectionClass,
// UserID, GroupID) used when adding a file. It is a record,
// not a gate — commits no longer wait on it. Template
// values recorded here are preferred; when none are
// recorded, addFile derives them from the first row of the
// same backup's Manifest.db instead of guessing.

struct FullBackupManifestSchema: Codable {
    /// MBFile keys seen in the last inspector dump.
    var observedFileBlobKeys: [String] = []
    /// The Size key name once observed ("Size"). Nil until
    /// a dump has recorded it.
    var sizeKey: String? = nil
    /// Template values for add-file, taken from a dumped
    /// row — never guessed. Nil until a dump recorded them
    /// or addFile derived them from the backup itself.
    var templateMode: Int? = nil
    var templateProtectionClass: Int? = nil
    var templateUserID: Int? = nil
    var templateGroupID: Int? = nil
    /// Manifest.mbdx as observed in the dumped backup.
    var mbdxPresent: Bool? = nil
    var mbdxHeaderHex: String? = nil
    var recordedUDID: String? = nil
    var recordedDate: Date? = nil

    /// The 10 MBFile keys the fixture (and the documented
    /// format) carry. A real dump should show all of them;
    /// the inspector output is checked against this set by
    /// eye, not by code.
    static let expectedFileBlobKeys: Set<String> = [
        "Birth", "GroupID", "InodeNumber", "LastModified",
        "LastStatusChange", "Mode", "ProtectionClass",
        "RelativePath", "Size", "UserID",
    ]

    private static let defaultsKey = "wt.fullBackup.manifestSchema"

    static var current: FullBackupManifestSchema {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let schema = try? JSONDecoder().decode(FullBackupManifestSchema.self, from: data) else {
            return FullBackupManifestSchema()
        }
        return schema
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    /// Record one inspector dump. Sets the observed keys,
    /// the Size key name, and the add-file template values
    /// from the dumped row.
    mutating func recordInspectorDump(udid: String, observedKeys: [String], template: [String: Any], mbdxPresent: Bool, mbdxHeaderHex: String?) {
        observedFileBlobKeys = observedKeys.sorted()
        if observedKeys.contains("Size") { sizeKey = "Size" }
        recordTemplateValues(from: template)
        self.mbdxPresent = mbdxPresent
        self.mbdxHeaderHex = mbdxHeaderHex
        recordedUDID = udid
        recordedDate = Date()
    }

    /// Record add-file template values from a decoded
    /// MBFile blob dict (Mode, ProtectionClass, UserID,
    /// GroupID). Values already recorded are kept when the
    /// new dict lacks them.
    mutating func recordTemplateValues(from template: [String: Any]) {
        if let mode = (template["Mode"] as? NSNumber)?.intValue { templateMode = mode }
        if let protClass = (template["ProtectionClass"] as? NSNumber)?.intValue { templateProtectionClass = protClass }
        if let uid = (template["UserID"] as? NSNumber)?.intValue { templateUserID = uid }
        if let gid = (template["GroupID"] as? NSNumber)?.intValue { templateGroupID = gid }
    }

    /// True when all four add-file template values are
    /// recorded.
    var hasTemplateValues: Bool {
        templateMode != nil && templateProtectionClass != nil
            && templateUserID != nil && templateGroupID != nil
    }
}

// MARK: - Manifest writer (Phase 2 commit)
//
// Updates ONLY the Size field of the edited file's MBFile
// blob in Manifest.db. fileID, domain, relativePath and
// flags are never changed, and no hash field is written —
// the MBFile blob has none. The blob file on disk must
// already hold the edited bytes (the PlistEditor saved
// them); this commit only syncs the manifest's Size to the
// new byte count. Commits are real: the edited backup is
// ready to restore once committed.
//
// Hard rules:
//  * Refuses unless the backup dir is the EDITED duplicate
//    ("<UDID>-edited") — the pristine backup is never
//    written, by any path.
//  * When Manifest.mbdx exists, it is rebuilt in the
//    documented legacy layout after a successful DB write;
//    a rebuild failure is reported honestly (see below).
//  * The DB update runs in a transaction; any failure rolls
//    back and nothing is written.

enum FullBackupManifestWriter {

    /// Sync Manifest.db's Size for `fileID` to the blob
    /// file's current byte count, in the EDITED duplicate.
    static func commitEditedBlob(backupDir: URL, fileID: String) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to write the manifest of a pristine backup — edits commit only into the edited duplicate."))
        }
        let blobURL = backupDir.appendingPathComponent(fileID)
        guard let blobData = try? Data(contentsOf: blobURL) else {
            return .failure(FullBackupManifestError(message: "The edited blob file is missing from the edited copy — nothing was committed."))
        }
        let newSize = blobData.count
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")
        let mbdxExists = FileManager.default.fileExists(atPath: mbdxURL.path)

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was committed."))
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 5000)

        func exec(_ sql: String) -> Bool {
            sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
        }
        guard exec("BEGIN IMMEDIATE") else {
            return .failure(FullBackupManifestError(message: "Manifest.db transaction could not start — nothing was committed."))
        }
        // Read the current file blob, re-encode it as an
        // MBFile archive with ONLY Size changed.
        var newBlob: Data?
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT file FROM Files WHERE fileID = ?", -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) == SQLITE_ROW,
               sqlite3_column_type(stmt, 0) == SQLITE_BLOB,
               let bytes = sqlite3_column_blob(stmt, 0) {
                let old = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0)))
                newBlob = reencodeFileBlobWithSize(old, newSize: newSize)
            }
        }
        guard let newBlob else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db row for this file could not be re-encoded with the new Size — nothing was committed."))
        }
        var update: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "UPDATE Files SET file = ? WHERE fileID = ?", -1, &update, nil) == SQLITE_OK,
              let update else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db update could not be prepared — nothing was committed."))
        }
        defer { sqlite3_finalize(update) }
        newBlob.withUnsafeBytes { ptr in
            sqlite3_bind_blob(update, 1, ptr.baseAddress, Int32(newBlob.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        sqlite3_bind_text(update, 2, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(update) == SQLITE_DONE, sqlite3_changes(handle) == 1 else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db update did not change exactly one row — nothing was committed."))
        }
        guard exec("COMMIT") else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db transaction could not commit — nothing was committed."))
        }
        print("[FullBackup] Manifest.db Size updated for \(fileID): \(newSize) bytes")

        if mbdxExists {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "Manifest.db was updated, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Manifest.db updated: Size is now \(newSize) bytes for this file. The edited backup is ready to restore.")
    }

    /// Add a new file to the EDITED duplicate: write the
    /// blob, then insert a Files row whose MBFile archive is
    /// built from template values (Mode, ProtectionClass,
    /// UserID, GroupID). fileID is SHA-1 of
    /// "domain-relativePath".
    ///
    /// Template values come from the recorded schema first.
    /// When the schema record has none, they are derived
    /// from the FIRST row of this same backup's Manifest.db
    /// (its decoded `file` blob) and recorded into the
    /// schema — never guessed. An empty manifest fails
    /// honestly.
    static func addFile(backupDir: URL, domain: String, relativePath: String, data: Data) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to add a file to a pristine backup — files are added only to the edited duplicate."))
        }
        var schema = FullBackupManifestSchema.current
        if !schema.hasTemplateValues {
            guard let derived = deriveTemplateValues(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "This backup's Manifest.db has no readable rows to derive the new file's template values (Mode, ProtectionClass, UserID, GroupID) from — nothing was added."))
            }
            schema.recordTemplateValues(from: derived)
            schema.save()
            print("[FullBackup] add-file template values derived from the first row of this backup's Manifest.db")
        }
        guard let mode = schema.templateMode,
              let protClass = schema.templateProtectionClass,
              let uid = schema.templateUserID,
              let gid = schema.templateGroupID else {
            return .failure(FullBackupManifestError(message: "No template values (Mode, ProtectionClass, UserID, GroupID) could be found or derived for the new file — nothing was added."))
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let blobURL = backupDir.appendingPathComponent(fileID)
        guard !FileManager.default.fileExists(atPath: blobURL.path) else {
            return .failure(FullBackupManifestError(message: "A file already exists at \(domain)/\(relativePath) in this backup."))
        }
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 5000)

        // Next inode: one past the highest InodeNumber in
        // the manifest (read from the decoded blobs).
        var maxInode: Int64 = 0
        var scan: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT file FROM Files", -1, &scan, nil) == SQLITE_OK, let scan {
            defer { sqlite3_finalize(scan) }
            while sqlite3_step(scan) == SQLITE_ROW,
                  sqlite3_column_type(scan, 0) == SQLITE_BLOB,
                  let bytes = sqlite3_column_blob(scan, 0) {
                let blob = Data(bytes: bytes, count: Int(sqlite3_column_bytes(scan, 0)))
                if let decoded = FullBackupManifestReader.decodeFileBlob(blob),
                   let inode = (decoded["InodeNumber"] as? NSNumber)?.int64Value {
                    maxInode = max(maxInode, inode)
                }
            }
        }

        let now = Date()
        let record: [String: Any] = [
            "Birth": now,
            "GroupID": NSNumber(value: gid),
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": now,
            "LastStatusChange": now,
            "Mode": NSNumber(value: mode),
            "ProtectionClass": NSNumber(value: protClass),
            "RelativePath": relativePath,
            "Size": NSNumber(value: data.count),
            "UserID": NSNumber(value: uid),
        ]
        guard let archive = archiveMBFile(record) else {
            return .failure(FullBackupManifestError(message: "The new file's manifest record could not be built — nothing was added."))
        }
        do {
            try data.write(to: blobURL, options: .atomic)
        } catch {
            return .failure(FullBackupManifestError(message: "The new file's blob could not be written — nothing was added."))
        }
        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, 1, ?)", -1, &insert, nil) == SQLITE_OK,
              let insert else {
            try? FileManager.default.removeItem(at: blobURL)
            return .failure(FullBackupManifestError(message: "The Manifest.db insert could not be prepared — nothing was added."))
        }
        defer { sqlite3_finalize(insert) }
        sqlite3_bind_text(insert, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 2, domain, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 3, relativePath, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        archive.withUnsafeBytes { ptr in
            sqlite3_bind_blob(insert, 4, ptr.baseAddress, Int32(archive.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard sqlite3_step(insert) == SQLITE_DONE else {
            try? FileManager.default.removeItem(at: blobURL)
            return .failure(FullBackupManifestError(message: "The Manifest.db insert failed — nothing was added."))
        }
        print("[FullBackup] added \(domain)/\(relativePath) as \(fileID) (\(data.count) bytes)")
        if FileManager.default.fileExists(atPath: mbdxURL.path) {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "The file was added, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Added \(domain)/\(relativePath) (\(data.count) bytes) to the edited backup.")
    }

    /// Add a new DIRECTORY to the EDITED duplicate: insert
    /// a Files row whose MBFile archive is built from
    /// template values (ProtectionClass, UserID, GroupID),
    /// with Mode overridden to 0o40755 and Size 0. No blob
    /// file is written — a directory has no content.
    /// fileID is SHA-1 of "domain-relativePath".
    ///
    /// flags is 2 (directory) per the fixture's documented
    /// convention (1=file, 2=directory, 4=symlink): a
    /// flags=1 row would tell the device this is a file.
    ///
    /// Template values come from the recorded schema first.
    /// When the schema record has none, they are derived
    /// from the FIRST row of this same backup's Manifest.db
    /// (its decoded `file` blob) and recorded into the
    /// schema — never guessed. An empty manifest fails
    /// honestly.
    static func addFolder(backupDir: URL, domain: String, relativePath: String) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to add a folder to a pristine backup — folders are added only to the edited duplicate."))
        }
        var schema = FullBackupManifestSchema.current
        if !schema.hasTemplateValues {
            guard let derived = deriveTemplateValues(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "This backup's Manifest.db has no readable rows to derive the new folder's template values (Mode, ProtectionClass, UserID, GroupID) from — nothing was added."))
            }
            schema.recordTemplateValues(from: derived)
            schema.save()
            print("[FullBackup] add-folder template values derived from the first row of this backup's Manifest.db")
        }
        guard let protClass = schema.templateProtectionClass,
              let uid = schema.templateUserID,
              let gid = schema.templateGroupID else {
            return .failure(FullBackupManifestError(message: "No template values (ProtectionClass, UserID, GroupID) could be found or derived for the new folder — nothing was added."))
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 5000)

        // A directory has no blob file on disk, so the
        // duplicate check is a row lookup instead of the
        // blob-exists check addFile uses: fail when a row
        // with this fileID already exists.
        var existing: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT 1 FROM Files WHERE fileID = ?", -1, &existing, nil) == SQLITE_OK,
              let existing else {
            return .failure(FullBackupManifestError(message: "The Manifest.db duplicate check could not be prepared — nothing was added."))
        }
        defer { sqlite3_finalize(existing) }
        sqlite3_bind_text(existing, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        if sqlite3_step(existing) == SQLITE_ROW {
            return .failure(FullBackupManifestError(message: "A file or folder already exists at \(domain)/\(relativePath) in this backup."))
        }

        // Next inode: one past the highest InodeNumber in
        // the manifest (read from the decoded blobs).
        var maxInode: Int64 = 0
        var scan: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT file FROM Files", -1, &scan, nil) == SQLITE_OK, let scan {
            defer { sqlite3_finalize(scan) }
            while sqlite3_step(scan) == SQLITE_ROW,
                  sqlite3_column_type(scan, 0) == SQLITE_BLOB,
                  let bytes = sqlite3_column_blob(scan, 0) {
                let blob = Data(bytes: bytes, count: Int(sqlite3_column_bytes(scan, 0)))
                if let decoded = FullBackupManifestReader.decodeFileBlob(blob),
                   let inode = (decoded["InodeNumber"] as? NSNumber)?.int64Value {
                    maxInode = max(maxInode, inode)
                }
            }
        }

        let now = Date()
        let record: [String: Any] = [
            "Birth": now,
            "GroupID": NSNumber(value: gid),
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": now,
            "LastStatusChange": now,
            "Mode": NSNumber(value: 0o40755),
            "ProtectionClass": NSNumber(value: protClass),
            "RelativePath": relativePath,
            "Size": NSNumber(value: 0),
            "UserID": NSNumber(value: uid),
        ]
        guard let archive = archiveMBFile(record) else {
            return .failure(FullBackupManifestError(message: "The new folder's manifest record could not be built — nothing was added."))
        }
        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, 2, ?)", -1, &insert, nil) == SQLITE_OK,
              let insert else {
            return .failure(FullBackupManifestError(message: "The Manifest.db insert could not be prepared — nothing was added."))
        }
        defer { sqlite3_finalize(insert) }
        sqlite3_bind_text(insert, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 2, domain, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 3, relativePath, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        archive.withUnsafeBytes { ptr in
            sqlite3_bind_blob(insert, 4, ptr.baseAddress, Int32(archive.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard sqlite3_step(insert) == SQLITE_DONE else {
            return .failure(FullBackupManifestError(message: "The Manifest.db insert failed — nothing was added."))
        }
        print("[FullBackup] added folder \(domain)/\(relativePath) as \(fileID)")
        if FileManager.default.fileExists(atPath: mbdxURL.path) {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "The folder was added, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Created \(domain)/\(relativePath) in the edited backup.")
    }

    /// Derive add-file template values from the FIRST row
    /// of this backup's Manifest.db: decode its `file` blob
    /// and read Mode, ProtectionClass, UserID, GroupID.
    /// Returns nil when the manifest is empty, the row
    /// cannot be read or decoded, or any value is missing.
    /// The returned dict is in the same shape
    /// recordTemplateValues expects.
    ///
    /// Query-free: the first row comes from the direct
    /// reader (same (domain, relativePath) order as the old
    /// ORDER BY ... LIMIT 1) and its blob from the direct
    /// targeted lookup — the old SELECT is deleted.
    static func deriveTemplateValues(backupDir: URL) -> [String: Any]? {
        guard let first = try? FullBackupManifestReader.listFiles(backupDir: backupDir).first,
              let blob = FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: first.fileID),
              let decoded = FullBackupManifestReader.decodeFileBlob(blob),
              decoded["Mode"] != nil,
              decoded["ProtectionClass"] != nil,
              decoded["UserID"] != nil,
              decoded["GroupID"] != nil else { return nil }
        return decoded
    }

    // MARK: - MBFile (re-)encoding

    /// Re-encode an MBFile `file` blob with ONLY its Size
    /// changed. The blob is an NSKeyedArchiver archive of
    /// the private MBFile class, so it is unarchived with
    /// MBFile mapped onto NSDictionary and re-archived with
    /// the NSDictionary class name set back to MBFile.
    /// Every other key (Mode, ProtectionClass, timestamps,
    /// IDs) passes through untouched.
    static func reencodeFileBlobWithSize(_ blob: Data, newSize: Int) -> Data? {
        guard let decoded = FullBackupManifestReader.decodeFileBlob(blob) else { return nil }
        var record = decoded
        record["Size"] = NSNumber(value: newSize)
        return archiveMBFile(record)
    }

    /// Archive a flat MBFile key dict as an NSKeyedArchiver
    /// blob whose root class is MBFile.
    static func archiveMBFile(_ record: [String: Any]) -> Data? {
        let dict = record as NSDictionary
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName("MBFile", for: NSDictionary.self)
        archiver.encode(dict, forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    // MARK: - Manifest.mbdx rebuild
    //
    // Layout used: the documented legacy mbdx framing —
    // 6-byte header ("mbdx" + 0x02 0x00), 4-byte big-endian
    // record count, then one 26-byte entry per file: the
    // 20-byte fileID, a 4-byte big-endian offset of the row
    // in Manifest.db, and a 2-byte big-endian Mode. This
    // layout is documented for the pre-iOS-10 mbdx (index
    // into Manifest.mbdb); whether the modern mbdx (index
    // into Manifest.db) still uses it is UNVERIFIED. The
    // writer attempts the rebuild after every successful DB
    // write when an mbdx exists, and reports honestly when
    // the rebuild fails — only the restore test on a real
    // iOS 27 backup proves the device accepts it.

    static func rebuildMbdx(backupDir: URL) -> Bool {
        let dbURL = backupDir.appendingPathComponent("Manifest.db")
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")
        guard let dbData = try? Data(contentsOf: dbURL) else { return false }
        let entries: [FullBackupFileEntry]
        do {
            entries = try FullBackupManifestReader.listFiles(backupDir: backupDir)
        } catch {
            return false
        }
        var out = Data()
        out.append(contentsOf: [0x6d, 0x62, 0x64, 0x78, 0x02, 0x00]) // "mbdx" + version 2
        var count = UInt32(entries.count).bigEndian
        out.append(Data(bytes: &count, count: 4))
        for entry in entries {
            guard let blob = FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: entry.fileID),
                  let decoded = FullBackupManifestReader.decodeFileBlob(blob),
                  let mode = (decoded["Mode"] as? NSNumber)?.uint16Value else {
                print("[FullBackup] mbdx rebuild: Mode unreadable for \(entry.fileID)")
                return false
            }
            // Offset of the row in Manifest.db: the byte
            // offset of the fileID text in the DB file.
            let needle = Data(entry.fileID.utf8)
            guard let range = dbData.range(of: needle) else {
                print("[FullBackup] mbdx rebuild: \(entry.fileID) not found in Manifest.db bytes")
                return false
            }
            guard let idBytes = hexToBytes(entry.fileID), idBytes.count == 20 else { return false }
            out.append(contentsOf: idBytes)
            var offset = UInt32(range.lowerBound).bigEndian
            out.append(Data(bytes: &offset, count: 4))
            var modeBE = mode.bigEndian
            out.append(Data(bytes: &modeBE, count: 2))
        }
        do {
            try out.write(to: mbdxURL, options: .atomic)
        } catch {
            print("[FullBackup] mbdx rebuild: write failed: \(error)")
            return false
        }
        print("[FullBackup] Manifest.mbdx rebuilt (\(entries.count) entries)")
        return true
    }

    private static func hexToBytes(_ hex: String) -> [UInt8]? {
        guard hex.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }
}

// MARK: - Modified-backup detection
//
// Compares an edited duplicate's manifest rows against the
// pristine backup's. This is what decides whether a backup
// counts as MODIFIED — and only a modified backup may ever
// be restored (user hard rule 2026-12-02). A raw backup has
// no differences and is never restorable.

struct FullBackupModifiedFile: Identifiable {
    let fileID: String
    let domain: String
    let relativePath: String
    let isAdded: Bool
    let newSize: Int64

    var id: String { fileID }
}

enum FullBackupModifiedFiles {

    /// Files that differ between the edited duplicate and
    /// the pristine backup, sorted by domain then path.
    /// A fileID present only in the edited manifest is an
    /// addition (isAdded=true); a row whose raw `file` blob
    /// bytes differ is an edit. newSize comes from the
    /// edited row's decoded Size field, falling back to the
    /// blob file's byte length on disk. Returns [] when
    /// there is no edited copy or no differences.
    static func modifiedFiles(pristineDir: URL, editedDir: URL) -> [FullBackupModifiedFile] {
        guard let editedBlobs = FullBackupManifestReader.rawFileBlobs(backupDir: editedDir),
              let pristineBlobs = FullBackupManifestReader.rawFileBlobs(backupDir: pristineDir),
              let editedEntries = try? FullBackupManifestReader.listFiles(backupDir: editedDir) else {
            return []
        }
        var out: [FullBackupModifiedFile] = []
        for entry in editedEntries {
            guard let editedBlob = editedBlobs[entry.fileID] else { continue }
            if let pristineBlob = pristineBlobs[entry.fileID] {
                guard editedBlob != pristineBlob else { continue }
                out.append(FullBackupModifiedFile(
                    fileID: entry.fileID,
                    domain: entry.domain,
                    relativePath: entry.relativePath,
                    isAdded: false,
                    newSize: newSizeForEditedBlob(editedBlob, editedDir: editedDir, fileID: entry.fileID)
                ))
            } else {
                out.append(FullBackupModifiedFile(
                    fileID: entry.fileID,
                    domain: entry.domain,
                    relativePath: entry.relativePath,
                    isAdded: true,
                    newSize: newSizeForEditedBlob(editedBlob, editedDir: editedDir, fileID: entry.fileID)
                ))
            }
        }
        return out.sorted { ($0.domain, $0.relativePath) < ($1.domain, $1.relativePath) }
    }

    /// The new size for an edited/added file: the decoded
    /// Size field of its edited manifest row, falling back
    /// to the blob file's byte length on disk.
    private static func newSizeForEditedBlob(_ editedBlob: Data, editedDir: URL, fileID: String) -> Int64 {
        if let decoded = FullBackupManifestReader.decodeFileBlob(editedBlob),
           let size = (decoded["Size"] as? NSNumber)?.int64Value {
            return size
        }
        let blobURL = editedDir.appendingPathComponent(fileID)
        if let size = (try? FileManager.default.attributesOfItem(atPath: blobURL.path))?[.size] as? NSNumber {
            return size.int64Value
        }
        return 0
    }
}
