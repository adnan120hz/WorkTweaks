// WSManifestStore.swift — WorkTweaks
//
// The single owner of a backup's `Manifest.db` (backup 3.3 schema).
//
// Ported from the reference engine's ManifestStore.swift. Every
// mutation of the manifest — pruning it to what is on disk, inserting
// an injected file row — goes through here, which is what makes the
// fileID rule and the schema checkable in one read.
//
// The restore manifest uses the `Files` table
// (fileID, domain, relativePath, flags, file). The `ManifestEntry` +
// `Properties` schema is only the HOST-written placeholder the
// device reads during a backup pull (see WSHostManifests) — the
// device's own `Files`-shaped database replaces it when it uploads
// one. A reader that fails with "no such table: Files" is holding
// the placeholder, not the device's database.

import CryptoKit
import Foundation
import SQLite3

/// The backup 3.3 manifest schema, in one place.
enum WSManifestSchema {
    static let insertOrReplaceRow =
        "INSERT OR REPLACE INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, ?, ?)"
}

/// The single owner of a backup's `Manifest.db`.
struct WSManifestStore {
    /// `<backupRoot>/<udid>/` — the directory holding Manifest.db and the shards.
    let deviceDir: URL

    init(deviceDir: URL) {
        self.deviceDir = deviceDir
    }

    var dbPath: String {
        deviceDir.appendingPathComponent("Manifest.db").path
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: dbPath)
    }

    /// The number of rows in the `Files` table. Returns 0 — rather
    /// than throwing — when the database is absent or is the
    /// host-written placeholder (which has no `Files` table).
    func rowCount() -> Int {
        guard let db = try? open() else { return 0 }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM Files", -1, &stmt, nil) == SQLITE_OK else {
            return 0
        }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    /// Delete every `Files` row of one domain and return how many were removed.
    func dropRows(domain: String) -> Int {
        guard let db = try? open() else { return 0 }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "DELETE FROM Files WHERE domain = ?", -1, &stmt, nil) == SQLITE_OK else {
            return 0
        }
        sqlite3_bind_text(stmt, 1, domain, -1, WS_SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return 0 }
        return Int(sqlite3_changes(db))
    }

    /// The fileID of a manifest row: `sha1("<domain>-<relativePath>")`
    /// in hex. This is the join between the database and the payload
    /// tree — the payload for a row lives at
    /// `<deviceDir>/<fileID.prefix(2)>/<fileID>` — so it must be
    /// byte-identical everywhere.
    static func fileID(domain: String, relativePath: String) -> String {
        sha1Hex("\(domain)-\(relativePath)")
    }

    /// Payload path for a row, i.e. the shard layout the device expects.
    func payloadURL(forFileID fileID: String) -> URL {
        deviceDir.appendingPathComponent(String(fileID.prefix(2)), isDirectory: true)
            .appendingPathComponent(fileID)
    }

    /// SHA-1 in lowercase hex.
    static func sha1Hex(_ value: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02hhx", $0) }.joined()
    }

    // MARK: - Opening

    /// Open the manifest, or throw if the file is not there.
    private func open() throws -> OpaquePointer {
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            throw WSError("Failed to open Manifest.db at \(dbPath)")
        }
        return db
    }

    // MARK: - Writing rows

    /// Insert (or replace) one file row.
    func upsert(fileID: String, domain: String, relativePath: String,
                flags: Int32, blob: Data) throws {
        let db = try open()
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, WSManifestSchema.insertOrReplaceRow, -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            throw WSError("Manifest.db: failed to prepare INSERT for \(domain)/\(relativePath)")
        }
        defer { sqlite3_finalize(stmt) }

        fileID.withCString { cID in
            domain.withCString { cDom in
                relativePath.withCString { cRel in
                    sqlite3_bind_text(stmt, 1, cID, -1, WS_SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 2, cDom, -1, WS_SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 3, cRel, -1, WS_SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 4, flags)
                    _ = blob.withUnsafeBytes { ptr in
                        sqlite3_bind_blob(stmt, 5, ptr.baseAddress, Int32(blob.count),
                                          WS_SQLITE_TRANSIENT)
                    }
                }
            }
        }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw WSError("Manifest.db: INSERT for \(domain)/\(relativePath) failed with code \(rc)")
        }
    }

    // MARK: - Reading rows

    /// One row of the manifest, for a caller that needs to find a file in the backup.
    struct Row {
        let fileID: String
        let domain: String
        let relativePath: String
        /// Where the payload lives — nil when the file is not on disk,
        /// which is a state the device answers with MBErrorDomain/205.
        let payload: URL?
    }

    /// The tables this manifest actually has. The file at `Manifest.db`
    /// is **not always** the schema a reader expects.
    var tableNames: [String] {
        guard let db = try? open() else { return [] }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type = 'table'",
                                 -1, &stmt, nil) == SQLITE_OK else { return [] }
        var names: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let text = sqlite3_column_text(stmt, 0) { names.append(String(cString: text)) }
        }
        return names.sorted()
    }

    /// Rows whose `relativePath` matches a SQL `LIKE` pattern, longest path first.
    func rows(relativePathLike pattern: String) throws -> [Row] {
        let db = try open()
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT fileID, domain, relativePath FROM Files "
                                     + "WHERE relativePath LIKE ? ORDER BY relativePath DESC",
                                 -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw WSError("Manifest.db has no readable Files table "
                + "(tables present: \(tableNames.isEmpty ? "none" : tableNames.joined(separator: ", "))). "
                + "That is the host-written placeholder, not the database the device uploads.")
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, pattern, -1, WS_SQLITE_TRANSIENT)

        var rows: [Row] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idText = sqlite3_column_text(stmt, 0),
                  let domainText = sqlite3_column_text(stmt, 1),
                  let pathText = sqlite3_column_text(stmt, 2) else { continue }
            let fileID = String(cString: idText)
            let url = payloadURL(forFileID: fileID)
            rows.append(Row(fileID: fileID,
                            domain: String(cString: domainText),
                            relativePath: String(cString: pathText),
                            payload: FileManager.default.fileExists(atPath: url.path) ? url : nil))
        }
        return rows
    }

    /// Every payload in the backup, whatever the manifest says.
    /// Both layouts: the sqlite one (iOS 27) uses the `fileID` shard
    /// tree, while the legacy MBDB one (iOS 26) leaves payloads flat
    /// in `deviceDir`.
    func payloadFiles() -> [URL] {
        let fm = FileManager.default
        let metadata = Set(["Info.plist", "Manifest.plist", "Manifest.db", "Manifest.db-shm",
                            "Manifest.db-wal", "Status.plist", "Manifest.mbdb"])
        guard let entries = try? fm.contentsOfDirectory(at: deviceDir,
                                                        includingPropertiesForKeys: [.isDirectoryKey])
        else { return [] }
        var files: [URL] = []
        for entry in entries {
            let name = entry.lastPathComponent
            if entry.hasDirectoryPath {
                if name.count == 2 {
                    let contents = (try? fm.contentsOfDirectory(
                        at: entry, includingPropertiesForKeys: nil)) ?? []
                    files.append(contentsOf: contents.filter { !$0.hasDirectoryPath })
                }
            } else if !metadata.contains(name) {
                files.append(entry)
            }
        }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: - Pruning

    /// What `pruneToDiskState()` did, for the log line.
    struct PruneReport {
        let rows: Int
        let kept: Int
        let missingPayloads: Int
        let orphansRemoved: Int
        let keptFlags: String

        var outsideKeepSet: Int { rows - kept - missingPayloads }

        var logLine: String {
            var line = "Pruned Manifest.db: \(kept) of \(rows) row(s) kept "
                + "(\(missingPayloads) named by the keep-set but payload-less, "
                + "\(outsideKeepSet) outside the keep-set), "
                + "\(orphansRemoved) orphan payload file(s) removed."
            line += " Kept rows by flags: \(keptFlags)."
            if missingPayloads > 0 {
                line += " A payload-less row is what the device reports as MBErrorDomain/205."
            }
            return line
        }
    }

    /// Prune the manifest in place: delete rows for files not present
    /// on disk, remove orphan payload files, and clean empty shard
    /// directories. Returns nil when there was no Manifest.db to prune.
    ///
    /// This is the second half of the filtered-backup contract. The
    /// device records every payload it uploaded in the Manifest.db it
    /// sends — including the ones the host filter drained — and the
    /// mid-stream filter's stand-ins are gone by now (removed right
    /// after the exchange), so those rows are exactly the
    /// "payload missing on disk" set this drops.
    @discardableResult
    func pruneToDiskState(log: (String) -> Void = { _ in }) -> PruneReport? {
        guard exists else {
            log("Prune Manifest.db: no Manifest.db at \(dbPath) — skipped")
            return nil
        }
        guard let db = try? open() else {
            log("Prune Manifest.db: could not open \(dbPath) — skipped")
            return nil
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        var keepIDs: [String] = []
        var rowCount = 0
        var payloadLess = 0
        var payloadLessSample: [String] = []
        var keptFlags: [Int32: Int] = [:]

        guard sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK else {
            log("Prune Manifest.db: could not begin a transaction — skipped")
            return nil
        }
        var committed = false
        defer {
            if !committed {
                sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
                log("Prune Manifest.db: rolled back — the manifest is untouched")
            }
        }

        // Phase 1: apply the keep-set to every row.
        if sqlite3_prepare_v2(db, "SELECT fileID, domain, relativePath, flags FROM Files",
                              -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let cID = sqlite3_column_text(stmt, 0) else { continue }
                rowCount += 1
                let fileID = String(cString: cID)
                let domain = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let relPath = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
                let flags = sqlite3_column_int(stmt, 3)

                guard WSProtectiveBackup.keepsRow(domain: domain, relativePath: relPath) else {
                    continue
                }

                // Only regular files carry a `<aa>/<fileID>` payload, so
                // only they are subject to the payload test. A directory
                // row (2) must survive without a payload — "dropping them
                // makes the restore agent fail with renameatx ENOENT" —
                // and a symlink row (4) has no payload by definition.
                if flags == 1,
                   !FileManager.default.fileExists(atPath: payloadURL(forFileID: fileID).path) {
                    payloadLess += 1
                    if payloadLessSample.count < 5 {
                        payloadLessSample.append("\(domain)/\(relPath)")
                    }
                    continue
                }
                keepIDs.append(fileID)
                keptFlags[flags, default: 0] += 1
            }
        }

        if payloadLess > 0 {
            log("Prune: dropping \(payloadLess) row(s) the keep-set named but that have no "
                + "payload on disk (e.g. \(payloadLessSample.joined(separator: ", "))) — a file row "
                + "without a payload is what the device reports as MBErrorDomain/205")
        }

        // Phase 2: rewrite the table against the keep set.
        guard sqlite3_exec(db,
                           "CREATE TEMP TABLE IF NOT EXISTS _keep (fileID TEXT)",
                           nil, nil, nil) == SQLITE_OK else {
            log("Prune Manifest.db: could not create the keep table — skipped")
            return nil
        }

        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO _keep (fileID) VALUES (?)", -1, &insert, nil) == SQLITE_OK,
              let insert else {
            log("Prune Manifest.db: could not prepare the keep insert — skipped")
            return nil
        }
        for fid in keepIDs {
            sqlite3_reset(insert)
            sqlite3_clear_bindings(insert)
            _ = fid.withCString { sqlite3_bind_text(insert, 1, $0, -1, WS_SQLITE_TRANSIENT) }
            sqlite3_step(insert)
        }
        sqlite3_finalize(insert)

        guard sqlite3_exec(db, "DELETE FROM Files WHERE fileID NOT IN (SELECT fileID FROM _keep)",
                           nil, nil, nil) == SQLITE_OK else {
            log("Prune Manifest.db: the row rewrite failed — skipped")
            return nil
        }
        sqlite3_exec(db, "DROP TABLE _keep", nil, nil, nil)

        guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else {
            log("Prune Manifest.db: commit failed — skipped")
            return nil
        }
        committed = true

        let orphansRemoved = removeOrphanPayloads(keepIDs: Set(keepIDs))

        let histogram = keptFlags.sorted { $0.key < $1.key }
            .map { "\($0.key)×\($0.value)" }
            .joined(separator: " ")
        let report = PruneReport(rows: rowCount, kept: keepIDs.count,
                                 missingPayloads: payloadLess,
                                 orphansRemoved: orphansRemoved,
                                 keptFlags: histogram.isEmpty ? "(none)" : histogram)
        log(report.logLine)
        return report
    }

    /// What `auditAgainstDisk()` found, for the log line and the
    /// restore gate.
    struct AuditReport {
        let fileRows: Int
        let dirRows: Int
        let symlinkRows: Int
        let missingPayloads: Int
        let bloblessRows: Int
        let unreadableModes: Int

        var isConsistent: Bool {
            missingPayloads == 0 && bloblessRows == 0 && unreadableModes == 0
        }

        var logLine: String {
            let verdict = isConsistent
                ? "consistent"
                : "INCONSISTENT — the device cannot restore these rows"
            var line = "pre-restore audit: \(fileRows) file row(s), \(dirRows) directory row(s), "
                + "\(symlinkRows) symlink row(s), \(missingPayloads) missing their payload, "
                + "\(bloblessRows) with an empty file blob, \(unreadableModes) with an unreadable Mode "
                + "— \(verdict)"
            if missingPayloads > 0, let firstMissing {
                line += " (first payload-less: \(firstMissing))"
            }
            if bloblessRows > 0, let firstBlobless {
                line += " (first blob-less: \(firstBlobless))"
            }
            if unreadableModes > 0, let firstUnreadable {
                line += " (first unreadable Mode: \(firstUnreadable))"
            }
            return line
        }

        private let firstMissing: String?
        private let firstBlobless: String?
        private let firstUnreadable: String?

        init(fileRows: Int, dirRows: Int, symlinkRows: Int, missingPayloads: Int,
             bloblessRows: Int, unreadableModes: Int,
             firstMissing: String?, firstBlobless: String?, firstUnreadable: String?) {
            self.fileRows = fileRows
            self.dirRows = dirRows
            self.symlinkRows = symlinkRows
            self.missingPayloads = missingPayloads
            self.bloblessRows = bloblessRows
            self.unreadableModes = unreadableModes
            self.firstMissing = firstMissing
            self.firstBlobless = firstBlobless
            self.firstUnreadable = firstUnreadable
        }
    }

    /// One line describing exactly what the host is about to hand the
    /// device. `missingPayloads` is the number that matters: non-zero
    /// means the host is offering the device rows it cannot fulfil.
    /// Directory rows (`flags == 2`) and symlink rows (`flags == 4`)
    /// have no payload by definition and are counted separately.
    func auditAgainstDisk() -> AuditReport? {
        guard exists, let db = try? open() else {
            return nil
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db, "SELECT fileID, flags, (file IS NULL OR length(file) = 0), file FROM Files",
            -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        var fileRows = 0
        var dirRows = 0
        var symlinkRows = 0
        var missingPayloads = 0
        var bloblessRows = 0
        var unreadableModes = 0
        var firstMissing: String?
        var firstBlobless: String?
        var firstUnreadable: String?
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let cID = sqlite3_column_text(stmt, 0) else { continue }
            let fileID = String(cString: cID)
            let flags = sqlite3_column_int(stmt, 1)
            if sqlite3_column_int(stmt, 2) != 0 {
                bloblessRows += 1
                if firstBlobless == nil { firstBlobless = fileID }
                continue
            }
            let count = sqlite3_column_bytes(stmt, 3)
            guard count > 0, let raw = sqlite3_column_blob(stmt, 3) else { continue }
            // A `Mode` that is an object reference rather than an inline
            // number makes `decodeIntegerForKey:` raise on the device,
            // which answers "Invalid file type: 00". Checked here so the
            // log names it instead of leaving a 205 to be interpreted.
            if wsMBFileBlobMode(Data(bytes: raw, count: Int(count))) == nil {
                unreadableModes += 1
                if firstUnreadable == nil { firstUnreadable = fileID }
            }
            if flags == 2 {
                dirRows += 1
                continue
            }
            if flags == 4 {
                symlinkRows += 1
                continue
            }
            fileRows += 1
            if !FileManager.default.fileExists(atPath: payloadURL(forFileID: fileID).path) {
                missingPayloads += 1
                if firstMissing == nil { firstMissing = fileID }
            }
        }

        return AuditReport(fileRows: fileRows, dirRows: dirRows, symlinkRows: symlinkRows,
                           missingPayloads: missingPayloads, bloblessRows: bloblessRows,
                           unreadableModes: unreadableModes,
                           firstMissing: firstMissing, firstBlobless: firstBlobless,
                           firstUnreadable: firstUnreadable)
    }

    /// The largest `InodeNumber` any row in this manifest claims, or 0.
    /// The restore agent deduplicates by inode, so a synthetic row must
    /// not reuse one the manifest already claims — the injector counts
    /// up from this value.
    func maxInode() -> Int {
        guard exists, let db = try? open() else { return 0 }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT file FROM Files WHERE file IS NOT NULL",
                                 -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        var highest = 0
        while sqlite3_step(stmt) == SQLITE_ROW {
            let count = sqlite3_column_bytes(stmt, 0)
            guard count > 0, let raw = sqlite3_column_blob(stmt, 0) else { continue }
            if let inode = wsMBFileBlobInode(Data(bytes: raw, count: Int(count))) {
                highest = max(highest, inode)
            }
        }
        return highest
    }

    /// Phase 3: remove payload files that no keep row references.
    private func removeOrphanPayloads(keepIDs: Set<String>) -> Int {
        let fm = FileManager.default
        var removed = 0
        guard let shards = try? fm.contentsOfDirectory(atPath: deviceDir.path) else { return 0 }
        for shard in shards {
            let shardDir = deviceDir.appendingPathComponent(shard)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: shardDir.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            if let payloads = try? fm.contentsOfDirectory(atPath: shardDir.path) {
                for payload in payloads where !keepIDs.contains(payload) {
                    try? fm.removeItem(at: shardDir.appendingPathComponent(payload))
                    removed += 1
                }
            }
            if let remaining = try? fm.contentsOfDirectory(atPath: shardDir.path), remaining.isEmpty {
                try? fm.removeItem(at: shardDir)
            }
        }
        return removed
    }
}
