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
// READ PATH IS QUERY-FREE (2026-12-03, completed
// 2026-12-04): listFiles, fileBlob, deriveTemplateValues
// AND rawFileBlobs parse the SQLite file format directly
// (FullBackupManifestDirectReader) — no SQL text, no
// sqlite3_prepare anywhere on a read path. The only SQL
// left in this file is the WRITE path (commitEditedBlob /
// addFile / addFolder), which needs transactions. The last
// read-path SQL was rawFileBlobs (modified detection): its
// `SELECT fileID, file FROM Files` is the same prepare
// class that failed on a real finished backup while the
// open succeeded, and a prepare failure there returned nil
// — so modifiedFiles silently returned [] and the Restore
// menu showed nothing after a successful Save. The
// query-free replacement throws the specific manifest
// error instead of returning nil.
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
    /// fileID, read in ONE direct-reader walk. Used by the
    /// modified-backup comparison so a 100k-file backup is
    /// not re-opened per row.
    ///
    /// Query-free: the blobs come from
    /// FullBackupManifestDirectReader.enumerateFileBlobs —
    /// no SQL text, no sqlite3_prepare. The old SQL
    /// `SELECT fileID, file FROM Files` is deleted, not
    /// patched: on a real finished backup that prepare
    /// failed while the open succeeded, and the nil it
    /// returned made modifiedFiles silently report [] —
    /// the Restore menu showed nothing after a successful
    /// Save. This version throws the specific manifest
    /// error instead, so the caller can report it.
    static func rawFileBlobs(backupDir: URL) throws -> [String: Data] {
        var out: [String: Data] = [:]
        try FullBackupManifestDirectReader.enumerateFileBlobs(backupDir: backupDir) { fileID, blob in
            out[fileID] = blob
        }
        return out
    }

    /// The blob file on disk, by fileID. Unencrypted backups
    /// store the raw file bytes under the first 2 fileID
    /// chars (<dir>/<xx>/<fileID>) — that is the layout the
    /// device itself writes, and the path it requests at
    /// restore. A flat <dir>/<fileID> path is never found by
    /// the device (DL_CODE_ERROR_LOCAL -> "Multi status" ->
    /// restore fails), so every blob path in this feature
    /// goes through this helper.
    static func blobURL(backupDir: URL, fileID: String) -> URL {
        backupDir
            .appendingPathComponent(String(fileID.prefix(2)))
            .appendingPathComponent(fileID)
    }

    /// Decode an MBFile `file` blob into its flat key/value
    /// dict (Birth, GroupID, InodeNumber, LastModified,
    /// LastStatusChange, Mode, ProtectionClass, RelativePath,
    /// Size, UserID).
    ///
    /// The blob is an NSKeyedArchiver binary plist whose
    /// root object is an MBFile: a FLAT dict of those keys.
    /// It is parsed from the raw bplist bytes (BplistReader)
    /// — the UID integer is read from the marker bytes,
    /// never from Foundation's UID objects, so it works on
    /// iOS where the UID is __NSCFType and Mirror cannot
    /// see its ivars. UIDs resolve against the $objects
    /// array (resolveArchive).
    ///
    /// The old decode mapped MBFile onto NSDictionary via
    /// NSKeyedUnarchiver — that reads ONLY NS.keys /
    /// NS.objects, which a real MBFile archive does not
    /// have, so every device-written row decoded to an
    /// EMPTY dict and deriveTemplateValues always failed.
    /// The next decode parsed with PropertyListSerialization
    /// and read the UID via Mirror — that works on Linux
    /// Swift but on iOS the UID is __NSCFType with 0
    /// Mirror children, so the guard failed at $top.root
    /// for every real blob (proven by the on-device
    /// diagnostic on a healthy 433-byte blob).
    /// This parser reads both shapes: the flat dict real
    /// backups write, and the NS.keys/NS.objects form
    /// archiveMBFile() itself writes (so rows the app
    /// added can be read back too). A blob whose root is
    /// not a dict, or that is not a plist at all, returns
    /// nil — never a partial or guessed dict.
    static func decodeFileBlob(_ blob: Data) -> [String: Any]? {
        guard let reader = BplistReader(data: blob),
              let top = reader.object(at: reader.topObject) as? [String: Any],
              let objects = top["$objects"] as? [Any],
              let topRef = top["$top"] as? [String: Any],
              let root = resolveArchive(topRef["root"], objects: objects) as? [String: Any] else {
            print("[FullBackup] MBFile decode failed: not an NSKeyedArchiver plist with a $top.root dict")
            return nil
        }
        // App-written rows (archiveMBFile) store the
        // entries under NS.keys / NS.objects instead of
        // flat keys — unfold those into the same flat dict.
        // Values are already resolved by resolveArchive.
        if let keys = root["NS.keys"] as? [Any],
           let values = root["NS.objects"] as? [Any],
           keys.count == values.count {
            var out: [String: Any] = [:]
            for (key, value) in zip(keys, values) {
                guard let key = key as? String else { continue }
                out[key] = value
            }
            return out
        }
        var out: [String: Any] = [:]
        for (key, value) in root where !key.hasPrefix("$") {
            out[key] = value
        }
        return out
    }

    /// True when a decoded MBFile timestamp is already a
    /// plain integer (the device's own shape). A Date or an
    /// NSDate-dict converts (see the Writer's
    /// mbfileTimestampToUnixInt) but is NOT device-shaped —
    /// the strict pre-restore check rejects it. A bare
    /// double counts only when it is integral.
    static func isDeviceShapedTimestamp(_ value: Any?) -> Bool {
        guard let n = value as? NSNumber else { return false }
        return n.doubleValue == Double(n.int64Value)
    }

    /// Strict device-shape validation of one MBFile `file`
    /// blob: nil when the blob is exactly what the device
    /// itself would have written, else ALL reasons joined
    /// (not just the first — a restore refusal should name
    /// everything wrong with the row).
    /// Checks: parses as an NSKeyedArchiver plist with a
    /// $top.root dict whose class is MBFile; all 10 expected
    /// keys present; the three timestamps are plain integers
    /// (not NSDate objects / nested dicts — the shape the
    /// app wrote before the timestamp fix, which the
    /// device's decoder rejects at restore).
    /// This is the pre-restore gate: the lenient
    /// decodeFileBlob is for browsing, never for restore
    /// validation.
    static func validateFileBlobStrict(_ blob: Data) -> String? {
        guard let decoded = decodeFileBlob(blob) else {
            return "not an NSKeyedArchiver plist with a $top.root dict"
        }
        var reasons: [String] = []
        // Root class, from the raw parse: resolveArchive
        // strips "$class" from resolved dicts, so read it
        // from the $objects entry before resolving.
        if let reader = BplistReader(data: blob),
           let top = reader.object(at: reader.topObject) as? [String: Any],
           let objects = top["$objects"] as? [Any],
           let topRef = top["$top"] as? [String: Any],
           let uid = topRef["root"] as? BplistUID,
           uid.index >= 0, uid.index < objects.count,
           let rawRoot = objects[uid.index] as? [String: Any],
           let classUID = rawRoot["$class"] as? BplistUID,
           let classDict = resolveArchive(classUID, objects: objects) as? [String: Any],
           let classname = classDict["$classname"] as? String {
            if classname != "MBFile" {
                reasons.append("root class is \(classname), not MBFile")
            }
        } else {
            reasons.append("root object has no MBFile class")
        }
        let missing = FullBackupManifestSchema.expectedFileBlobKeys.subtracting(Set(decoded.keys))
        if !missing.isEmpty {
            reasons.append("missing keys: \(missing.sorted().joined(separator: ", "))")
        }
        for key in ["Birth", "LastModified", "LastStatusChange"] {
            if !isDeviceShapedTimestamp(decoded[key]) {
                reasons.append("\(key) is not a plain integer timestamp")
            }
        }
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// Raw bplist reader — parses the binary plist bytes
    /// directly and resolves UID references from the marker
    /// bytes, never from Foundation's UID objects.
    ///
    /// Why: decodeFileBlob used to resolve $top.root via
    /// PropertyListSerialization + Mirror on the UID object.
    /// On iOS the UID comes back as __NSCFType, whose ivars
    /// Mirror cannot see (0 children), so uidIndex always
    /// returned nil and EVERY real device blob failed to
    /// decode. Reading the UID integer from the raw marker
    /// bytes (0x80|n + big-endian integer) is deterministic
    /// on every platform. The Linux harness passed only
    /// because Linux Swift's UID class exposes a stored
    /// property to Mirror.
    ///
    /// UID semantics (proven on the real 433-byte blob): a
    /// UID value is an index into the archive's $objects
    /// ARRAY, not into the raw object table. In the real
    /// blob, $top.root is UID(1) and $objects is [raw 11,
    /// raw 12, raw 34, raw 35], so UID(1) is the MBFile
    /// dict at raw object 12 — while raw object 1 is the
    /// "$version" string. Treating the UID as a raw-table
    /// index resolves $top.root to "$version" and
    /// RelativePath UID(2) to "$archiver". The reader
    /// therefore leaves UID markers as BplistUID
    /// placeholders during the raw parse; decodeFileBlob
    /// resolves them against $objects via resolveArchive.
    private struct BplistReader {
        let data: Data
        let numObjects: Int
        let topObject: Int
        let offsets: [Int]
        let objectRefSize: Int

        init?(data: Data) {
            guard data.count >= 8 + 32 else { return nil }
            // Header must be "bplist00".
            guard data[0] == 0x62, data[1] == 0x70, data[2] == 0x6C, data[3] == 0x69,
                  data[4] == 0x73, data[5] == 0x74, data[6] == 0x30, data[7] == 0x30 else { return nil }
            // Trailer (last 32 bytes): 6 unused, offsetIntSize,
            // objectRefSize, numObjects, topObject, offsetTableOffset.
            // NOTE: Data(data.suffix(32)) — a raw suffix keeps the
            // original indices (401..<433), so indexing it at 6
            // would trap; copying re-bases to 0..<32.
            let trailer = Data(data.suffix(32))
            let offsetIntSize = Int(trailer[6])
            let refSize = Int(trailer[7])
            guard offsetIntSize >= 1, offsetIntSize <= 8, refSize >= 1, refSize <= 8 else { return nil }
            let num = Int(BplistReader.readUInt(trailer, at: 8, count: 8))
            let top = Int(BplistReader.readUInt(trailer, at: 16, count: 8))
            let tableOff = Int(BplistReader.readUInt(trailer, at: 24, count: 8))
            guard num > 0, top >= 0, top < num,
                  tableOff >= 0, tableOff + num * offsetIntSize <= data.count else { return nil }
            var offs: [Int] = []
            offs.reserveCapacity(num)
            for i in 0..<num {
                offs.append(Int(BplistReader.readUInt(data, at: tableOff + i * offsetIntSize, count: offsetIntSize)))
            }
            self.data = data
            self.numObjects = num
            self.topObject = top
            self.offsets = offs
            self.objectRefSize = refSize
        }

        /// Big-endian unsigned integer of `count` bytes at `at`.
        /// Callers must bounds-check first.
        static func readUInt(_ d: Data, at: Int, count: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in 0..<count { v = (v << 8) | UInt64(d[at + i]) }
            return v
        }

        private func readUInt(at: Int, count: Int) -> UInt64? {
            guard count >= 1, count <= 8, at >= 0, at + count <= data.count else { return nil }
            return BplistReader.readUInt(data, at: at, count: count)
        }

        /// The object at object-table index `index`, with raw
        /// references resolved but UID markers left as
        /// BplistUID placeholders (resolved later against
        /// $objects). Nil when the index is out of range, the
        /// bytes are malformed, or the nesting is too deep.
        func object(at index: Int, depth: Int = 0) -> Any? {
            guard index >= 0, index < numObjects, depth < 32 else { return nil }
            let offset = offsets[index]
            guard offset >= 0, offset < data.count else { return nil }
            return parse(at: offset, depth: depth)
        }

        /// (count, payloadOffset) for an object whose marker is
        /// at `offset` with low nibble `info`. A 0xF nibble
        /// means the count follows in an int object.
        private func countAndPayload(offset: Int, info: UInt8) -> (Int, Int)? {
            if info != 0xF {
                return (Int(info), offset + 1)
            }
            guard offset + 1 < data.count else { return nil }
            let intMarker = data[offset + 1]
            guard intMarker >> 4 == 0x1 else { return nil }
            let n = 1 << (intMarker & 0x0F)
            guard n <= 8, let v = readUInt(at: offset + 2, count: n), v <= UInt64(Int.max) else { return nil }
            return (Int(v), offset + 2 + n)
        }

        /// One object-reference (objectRefSize bytes, big-endian).
        private func ref(at: Int) -> Int? {
            guard let v = readUInt(at: at, count: objectRefSize), v <= UInt64(Int.max) else { return nil }
            return Int(v)
        }

        private func parse(at offset: Int, depth: Int) -> Any? {
            guard offset >= 0, offset < data.count, depth < 32 else { return nil }
            let marker = data[offset]
            let type = marker >> 4
            let info = marker & 0x0F
            switch type {
            case 0x0: // null / bool
                if marker == 0x09 { return true }
                if marker == 0x08 { return false }
                return nil // 0x00 null — no value; dict callers skip it
            case 0x1: // int, 2^info bytes, big-endian.
                // Foundation writes negative ints as 8-byte
                // two's complement and positive ints in the
                // minimal unsigned bytes (verified: 33188 ->
                // 2 bytes 81 a4, -32348 -> 8 bytes ff..81 a4).
                // So only 8-byte ints are signed; shorter ones
                // are unsigned magnitudes — sign-extending them
                // would misread every regular file's Mode 33188
                // as -32348.
                let n = 1 << info
                guard n <= 8, let v = readUInt(at: offset + 1, count: n) else { return nil }
                if n == 8 { return Int(Int64(bitPattern: v)) }
                return Int(v)
            case 0x2: // real, 4- or 8-byte IEEE754 big-endian
                let n = 1 << info
                guard (n == 4 || n == 8), let v = readUInt(at: offset + 1, count: n) else { return nil }
                if n == 4 { return Double(Float(bitPattern: UInt32(v))) }
                return Double(bitPattern: v)
            case 0x3: // date, 8-byte double seconds since 2001-01-01
                guard info == 0x3, let v = readUInt(at: offset + 1, count: 8) else { return nil }
                return Date(timeIntervalSinceReferenceDate: Double(bitPattern: v))
            case 0x4: // data
                guard let (count, payload) = countAndPayload(offset: offset, info: info),
                      payload + count <= data.count else { return nil }
                return data.subdata(in: payload..<(payload + count))
            case 0x5: // ASCII string
                guard let (count, payload) = countAndPayload(offset: offset, info: info),
                      payload + count <= data.count else { return nil }
                return String(bytes: data[payload..<(payload + count)], encoding: .ascii)
            case 0x6: // UTF-16BE string
                guard let (count, payload) = countAndPayload(offset: offset, info: info),
                      payload + count * 2 <= data.count else { return nil }
                var units: [UInt16] = []
                units.reserveCapacity(count)
                for i in 0..<count {
                    units.append((UInt16(data[payload + i * 2]) << 8) | UInt16(data[payload + i * 2 + 1]))
                }
                return String(utf16CodeUnits: units, count: units.count)
            case 0x8: // UID — info+1 bytes, big-endian integer.
                // The integer is an index into the archive's
                // $objects array, NOT into the raw object table
                // (see the BplistReader doc comment). It is left
                // as a placeholder; decodeFileBlob resolves it
                // against $objects via resolveArchive.
                let n = Int(info) + 1
                guard let v = readUInt(at: offset + 1, count: n), v <= UInt64(Int.max) else { return nil }
                return BplistUID(index: Int(v))
            case 0xA: // array of object references
                guard let (count, payload) = countAndPayload(offset: offset, info: info) else { return nil }
                var out: [Any] = []
                out.reserveCapacity(count)
                for i in 0..<count {
                    guard let r = ref(at: payload + i * objectRefSize),
                          let val = object(at: r, depth: depth + 1) else { return nil }
                    out.append(val)
                }
                return out
            case 0xD: // dict: count key refs, then count value refs
                guard let (count, payload) = countAndPayload(offset: offset, info: info) else { return nil }
                var out: [String: Any] = [:]
                for i in 0..<count {
                    guard let kr = ref(at: payload + i * objectRefSize),
                          let vr = ref(at: payload + (count + i) * objectRefSize),
                          let key = object(at: kr, depth: depth + 1) as? String else { continue }
                    if let val = object(at: vr, depth: depth + 1) { out[key] = val }
                }
                return out
            default:
                return nil
            }
        }
    }

    /// A UID reference as stored in the bplist bytes: an index
    /// into the archive's $objects array (see BplistReader).
    private struct BplistUID {
        let index: Int
    }

    /// Resolve BplistUID placeholders against the archive's
    /// $objects array (the already raw-parsed $objects value):
    /// a UID becomes its target (recursively), arrays/dicts
    /// resolve element-wise, scalars pass through. Returns nil
    /// when a UID index is out of range or the nesting is too
    /// deep — the caller treats that as an undecodable blob.
    private static func resolveArchive(_ value: Any?, objects: [Any], depth: Int = 0) -> Any? {
        guard let value, depth < 32 else { return nil }
        if let uid = value as? BplistUID {
            guard uid.index >= 0, uid.index < objects.count else { return nil }
            return resolveArchive(objects[uid.index], objects: objects, depth: depth + 1)
        }
        if let array = value as? [Any] {
            var out: [Any] = []
            for element in array {
                guard let resolved = resolveArchive(element, objects: objects, depth: depth + 1) else { return nil }
                out.append(resolved)
            }
            return out
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, element) in dict where key != "$class" {
                if let resolved = resolveArchive(element, objects: objects, depth: depth + 1) { out[key] = resolved }
            }
            return out
        }
        return value
    }

    /// Diagnosis-only trace of the decodeFileBlob guard
    /// chain, for the Manifest inspector. It re-runs each
    /// guard step and reports which one fails on a real
    /// device blob, plus the raw bytes (first-32 hex +
    /// full base64) so the archive format can be checked
    /// off-device. Read-only: never throws, never writes,
    /// never changes decoding. It traces the raw bplist
    /// parser (BplistReader + resolveArchive): the old
    /// Mirror-based UID trace is gone with the old decoder
    /// — the on-device diagnostic proved that step failed
    /// ($top.root type __NSCFType, Mirror children 0).
    private static func diagnoseFileBlob(_ blob: Data) -> [String] {
        var out: [String] = []
        out.append("[FullBackup] diag: blob first 32 bytes hex: \(blob.prefix(32).map { String(format: "%02x", $0) }.joined())")
        out.append("[FullBackup] diag: blob base64: \(blob.base64EncodedString())")
        guard let reader = BplistReader(data: blob) else {
            out.append("[FullBackup] diag: blob did NOT parse as a bplist (bad header/trailer)")
            return out
        }
        out.append("[FullBackup] diag: bplist objects: \(reader.numObjects), top object: \(reader.topObject)")
        guard let top = reader.object(at: reader.topObject) as? [String: Any] else {
            out.append("[FullBackup] diag: top object is not a dict")
            return out
        }
        out.append("[FullBackup] diag: plist top-level keys: \(top.keys.sorted().joined(separator: ", "))")
        guard let objects = top["$objects"] as? [Any] else {
            out.append("[FullBackup] diag: no $objects array")
            return out
        }
        out.append("[FullBackup] diag: $objects count: \(objects.count)")
        guard let topRef = top["$top"] as? [String: Any] else {
            out.append("[FullBackup] diag: no $top dict")
            return out
        }
        out.append("[FullBackup] diag: $top keys: \(topRef.keys.sorted().joined(separator: ", "))")
        guard let rootValue = topRef["root"] else {
            out.append("[FullBackup] diag: $top has no root key")
            return out
        }
        if let uid = rootValue as? BplistUID {
            out.append("[FullBackup] diag: $top.root UID index: \(uid.index) (objects count \(objects.count))")
        } else {
            out.append("[FullBackup] diag: $top.root is not a UID (type \(String(describing: type(of: rootValue))))")
        }
        if let rootDict = resolveArchive(rootValue, objects: objects) as? [String: Any] {
            out.append("[FullBackup] diag: root dict keys: \(rootDict.keys.sorted().joined(separator: ", "))")
        } else {
            out.append("[FullBackup] diag: root object did NOT resolve to a dict")
        }
        return out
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
        // Diagnosis-only: which decode step fails on a
        // real device blob, plus the raw bytes. Appended
        // after the existing lines, in both branches.
        lines.append(contentsOf: diagnoseFileBlob(blob))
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
// recorded, addFile/addFolder derive them by scanning this
// backup's Manifest.db rows instead of guessing.
//
// UserID/GroupID keep their ORIGINAL type: real backups
// store them as numbers (501) or as strings ("mobile") —
// a string stored as a number would write a different
// blob than the device wrote, so the schema stores them
// as FullBackupTemplateID (string or number), not Int.

/// A UserID/GroupID value as stored in a real MBFile blob:
/// a number (501) or a string ("mobile"). Encodes as a bare
/// JSON value, so a schema recorded by the old Int-only
/// build (e.g. `"templateUserID": 501`) still decodes — as
/// `.number(501)` — and keeps working.
enum FullBackupTemplateID: Codable, Equatable {
    case string(String)
    case number(Int64)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let n = try? container.decode(Int64.self) { self = .number(n); return }
        if let s = try? container.decode(String.self) { self = .string(s); return }
        throw DecodingError.typeMismatch(
            FullBackupTemplateID.self,
            DecodingError.Context(codingPath: decoder.codingPath,
                                  debugDescription: "Template ID is neither a number nor a string."))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        }
    }

    /// Extract from a decoded MBFile value: NSNumber or
    /// NSString. Anything else (missing, bool, date) is
    /// not a usable ID.
    static func from(_ value: Any?) -> FullBackupTemplateID? {
        if let number = value as? NSNumber { return .number(number.int64Value) }
        if let text = value as? NSString { return .string(text as String) }
        return nil
    }

    /// The plist value to write into a new row's MBFile
    /// record: a string stays a string, a number stays a
    /// number — the new row's blob carries the same types
    /// as the rows it was derived from.
    var plistValue: Any {
        switch self {
        case .string(let s): return s as NSString
        case .number(let n): return NSNumber(value: n)
        }
    }
}

/// The four template values a new row's MBFile record is
/// built from. Mode and ProtectionClass are always numbers;
/// UserID/GroupID keep their original type.
struct FullBackupTemplate {
    let mode: Int
    let protectionClass: Int
    let userID: FullBackupTemplateID
    let groupID: FullBackupTemplateID
}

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
    /// UserID/GroupID keep their original type (number or
    /// string — see FullBackupTemplateID). Old Int-only
    /// records decode as .number and keep working.
    var templateUserID: FullBackupTemplateID? = nil
    var templateGroupID: FullBackupTemplateID? = nil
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

    init() {}

    /// Tolerant decode: every field falls back to its
    /// default when the key is absent, so a schema recorded
    /// by an older build (fewer keys, or Int-only template
    /// IDs) still decodes and keeps working instead of
    /// failing the whole record. The synthesised init would
    /// require every non-optional key to be present.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        observedFileBlobKeys = try container.decodeIfPresent([String].self, forKey: .observedFileBlobKeys) ?? []
        sizeKey = try container.decodeIfPresent(String.self, forKey: .sizeKey) ?? nil
        templateMode = try container.decodeIfPresent(Int.self, forKey: .templateMode) ?? nil
        templateProtectionClass = try container.decodeIfPresent(Int.self, forKey: .templateProtectionClass) ?? nil
        templateUserID = try container.decodeIfPresent(FullBackupTemplateID.self, forKey: .templateUserID) ?? nil
        templateGroupID = try container.decodeIfPresent(FullBackupTemplateID.self, forKey: .templateGroupID) ?? nil
        mbdxPresent = try container.decodeIfPresent(Bool.self, forKey: .mbdxPresent) ?? nil
        mbdxHeaderHex = try container.decodeIfPresent(String.self, forKey: .mbdxHeaderHex) ?? nil
        recordedUDID = try container.decodeIfPresent(String.self, forKey: .recordedUDID) ?? nil
        recordedDate = try container.decodeIfPresent(Date.self, forKey: .recordedDate) ?? nil
    }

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
    /// new dict lacks them. Mode/ProtectionClass are
    /// numeric only; UserID/GroupID accept a number OR a
    /// string, and the original type is kept.
    mutating func recordTemplateValues(from template: [String: Any]) {
        if let mode = (template["Mode"] as? NSNumber)?.intValue { templateMode = mode }
        if let protClass = (template["ProtectionClass"] as? NSNumber)?.intValue { templateProtectionClass = protClass }
        if let uid = FullBackupTemplateID.from(template["UserID"]) { templateUserID = uid }
        if let gid = FullBackupTemplateID.from(template["GroupID"]) { templateGroupID = gid }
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
    /// The commit also stamps LastModified/LastStatusChange
    /// to the commit time (see reencodeFileBlobWithSize):
    /// a same-size edit changes no other manifest byte, so
    /// without the stamp modified detection would miss it.
    static func commitEditedBlob(backupDir: URL, fileID: String) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to write the manifest of a pristine backup — edits commit only into the edited duplicate."))
        }
        let blobURL = FullBackupManifestReader.blobURL(backupDir: backupDir, fileID: fileID)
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
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was committed."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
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
        var selectError: String? = nil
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
        } else {
            // The prepare itself failed: name the SQLite error
            // instead of a generic message (the old "Files query
            // failed" hid which failure it was).
            selectError = sqliteMessage(handle)
        }
        guard let newBlob else {
            _ = exec("ROLLBACK")
            if let selectError {
                return .failure(FullBackupManifestError(message: "The Manifest.db row for this file could not be read (\(selectError)) — nothing was committed."))
            }
            return .failure(FullBackupManifestError(message: "The Manifest.db row for this file could not be re-encoded with the new Size — nothing was committed."))
        }
        var update: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "UPDATE Files SET file = ? WHERE fileID = ?", -1, &update, nil) == SQLITE_OK,
              let update else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db update could not be prepared (\(sqliteMessage(handle))) — nothing was committed."))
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
    /// When the schema record has none, they are derived by
    /// scanning this same backup's Manifest.db rows
    /// (resolveTemplateValues) and recorded into the schema
    /// — never guessed. An empty manifest fails honestly.
    /// UserID/GroupID are written with their ORIGINAL type
    /// (string stays string, number stays number).
    static func addFile(backupDir: URL, domain: String, relativePath: String, data: Data) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to add a file to a pristine backup — files are added only to the edited duplicate."))
        }
        // Validation FIRST (2026-12-05 Add File fix): nothing
        // is written — no row, no blob — for content that
        // cannot be a real file. The tester added an empty
        // Global.plist (the paste failed silently and the
        // editor was empty) and the 0-byte row stuck in the
        // backup: Add File refused the path afterwards and
        // the app had no way to remove one file. An empty
        // file is refused here; a .plist must also parse as
        // a property list. The UI pre-checks the same
        // conditions, but this guard is load-bearing — the
        // writer never trusts its caller.
        guard !data.isEmpty else {
            return .failure(FullBackupManifestError(message: "The file is empty — choose a file with content first, then tap Add File. Nothing was added."))
        }
        if relativePath.lowercased().hasSuffix(".plist") {
            // A whitespace-only file is not a plist on any
            // platform. (Linux's parser leniently accepts it
            // — the harness caught this — so refuse it
            // explicitly instead of trusting the parser
            // alone.)
            let whitespaceOnly = data.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
            guard !whitespaceOnly else {
                return .failure(FullBackupManifestError(message: "The file is empty — choose a file with content first, then tap Add File. Nothing was added."))
            }
            do {
                _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            } catch {
                return .failure(FullBackupManifestError(message: "The file is not a valid property list (\(error.localizedDescription)) — nothing was added."))
            }
        }
        let template: FullBackupTemplate
        switch resolveTemplateValues(backupDir: backupDir) {
        case .success(let resolved): template = resolved
        case .failure(let error): return .failure(error)
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let blobURL = FullBackupManifestReader.blobURL(backupDir: backupDir, fileID: fileID)
        guard !FileManager.default.fileExists(atPath: blobURL.path) else {
            return .failure(FullBackupManifestError(message: "A file already exists at \(domain)/\(relativePath) in this backup."))
        }
        // A row may already exist without a blob file on disk
        // (e.g. a directory row at this path): the blob-exists
        // check above would miss it and the INSERT would fail
        // on the primary key. Check the row, not just the file.
        if FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: fileID) != nil {
            return .failure(FullBackupManifestError(message: "A file or folder already exists at \(domain)/\(relativePath) in this backup."))
        }
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
        sqlite3_busy_timeout(handle, 5000)

        // Next inode: one past the highest InodeNumber in
        // the manifest (maxInodeNumber — one query-free walk;
        // it fails honestly when no row yields an inode).
        let maxInode: Int64
        switch maxInodeNumber(backupDir: backupDir) {
        case .success(let value): maxInode = value
        case .failure(let error): return .failure(error)
        }

        // Timestamps are Unix-epoch INTEGERS — the exact
        // form the device itself writes (proven on Dima's
        // real 433-byte blob: Birth 1796304484). Writing
        // Date objects made NSKeyedArchiver store NSDate
        // objects ({"NS.time": ...}) instead, and the
        // device's MBFile decoder rejects the manifest at
        // restore for it (2026-12-05: restore failed 2
        // minutes in with a generic iOS error). Flags: 0
        // is what the device writes on every row.
        let unixNow = Int(Date().timeIntervalSince1970)
        let record: [String: Any] = [
            "Birth": NSNumber(value: unixNow),
            "Flags": NSNumber(value: 0),
            "GroupID": template.groupID.plistValue,
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": NSNumber(value: unixNow),
            "LastStatusChange": NSNumber(value: unixNow),
            "Mode": NSNumber(value: template.mode),
            "ProtectionClass": NSNumber(value: template.protectionClass),
            "RelativePath": relativePath,
            "Size": NSNumber(value: data.count),
            "UserID": template.userID.plistValue,
        ]
        guard let archive = archiveMBFile(record) else {
            return .failure(FullBackupManifestError(message: "The new file's manifest record could not be built — nothing was added."))
        }
        // The blob lives in its <xx/> subfolder; create it
        // first — the .atomic write below fails when the
        // parent dir does not exist.
        do {
            try FileManager.default.createDirectory(at: blobURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return .failure(FullBackupManifestError(message: "The new file's folder could not be created — nothing was added."))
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
            return .failure(FullBackupManifestError(message: "The Manifest.db insert could not be prepared (\(sqliteMessage(handle))) — nothing was added."))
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
            return .failure(FullBackupManifestError(message: "The Manifest.db insert failed (\(sqliteMessage(handle))) — nothing was added."))
        }
        print("[FullBackup] added \(domain)/\(relativePath) as \(fileID) (\(data.count) bytes)")
        if FileManager.default.fileExists(atPath: mbdxURL.path) {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "The file was added, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Added \(domain)/\(relativePath) (\(data.count) bytes) to the edited backup.")
    }

    /// Delete ONE file from the EDITED duplicate: remove its
    /// Files row, delete its blob file, rebuild Manifest.mbdx.
    /// The pristine backup is never touched — the `-edited`
    /// guard refuses any other dir, and the blob removed is
    /// the one inside this dir.
    ///
    /// Only file rows (flags 1) can be deleted. A directory
    /// row (flags 2) is refused honestly: deleting it would
    /// orphan its children rows. A missing blob file is
    /// tolerated (the row is the record — an empty Add File
    /// wrote a row whose blob never landed on disk) and the
    /// row is still deleted. After a delete, Add File accepts
    /// the same path again, so a bad add can be fixed without
    /// deleting the whole backup.
    static func deleteFile(backupDir: URL, domain: String, relativePath: String) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to delete a file from a pristine backup — files are deleted only from the edited duplicate."))
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let entries: [FullBackupFileEntry]
        do {
            entries = try FullBackupManifestReader.listFiles(backupDir: backupDir)
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "Manifest.db could not be listed, so the file could not be found — nothing was deleted."))
        }
        guard let entry = entries.first(where: { $0.fileID == fileID }) else {
            return .failure(FullBackupManifestError(message: "No file at \(domain)/\(relativePath) in this backup — nothing was deleted."))
        }
        guard entry.flags == 1 else {
            return .failure(FullBackupManifestError(message: "\(domain)/\(relativePath) is a folder, not a file — folders cannot be deleted. Nothing was deleted."))
        }
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")
        let mbdxExists = FileManager.default.fileExists(atPath: mbdxURL.path)

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was deleted."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
        sqlite3_busy_timeout(handle, 5000)

        var delete: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM Files WHERE fileID = ?", -1, &delete, nil) == SQLITE_OK,
              let delete else {
            return .failure(FullBackupManifestError(message: "The Manifest.db delete could not be prepared (\(sqliteMessage(handle))) — nothing was deleted."))
        }
        defer { sqlite3_finalize(delete) }
        sqlite3_bind_text(delete, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(delete) == SQLITE_DONE, sqlite3_changes(handle) == 1 else {
            return .failure(FullBackupManifestError(message: "The Manifest.db delete did not remove exactly one row — nothing was deleted."))
        }
        // The blob may already be missing (an empty Add File
        // wrote a row whose blob never landed); the row is
        // the record, so a missing blob does not fail the
        // delete.
        let blobURL = FullBackupManifestReader.blobURL(backupDir: backupDir, fileID: fileID)
        try? FileManager.default.removeItem(at: blobURL)
        print("[FullBackup] deleted \(domain)/\(relativePath) (\(fileID)) from the edited backup")
        if mbdxExists {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "The file was deleted, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Deleted \(domain)/\(relativePath) from the edited backup.")
    }

    /// Repair MBFile timestamps in the EDITED duplicate:
    /// scan every Files row; any row whose Birth /
    /// LastModified / LastStatusChange is not a plain int
    /// (the NSDate-object / nested-dict shape the app wrote
    /// before the timestamp fix) is re-encoded with
    /// Unix-epoch int timestamps + Flags: 0, and
    /// Manifest.mbdx is rebuilt. Rows already in device
    /// shape are untouched. The pristine backup is never
    /// touched — the -edited guard refuses any other dir.
    ///
    /// This is the only way to fix the folder row
    /// (Delete File refuses folders) and the only fix that
    /// does not need a full re-backup. A row that cannot be
    /// decoded at all fails the whole repair honestly
    /// (naming the fileID) — nothing is written then.
    static func repairTimestamps(backupDir: URL) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to repair the manifest of a pristine backup — repairs happen only in the edited duplicate."))
        }
        // Checkpoint the WAL first (listFiles does that) so
        // the walk below sees the committed manifest.
        do {
            _ = try FullBackupManifestReader.listFiles(backupDir: backupDir)
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "Manifest.db could not be read, so the timestamps could not be repaired — nothing was changed."))
        }
        // Classify first, write second: an undecodable row
        // fails the repair before anything is written.
        var toRepair: [(fileID: String, archive: Data)] = []
        var undecodable: [String] = []
        do {
            try FullBackupManifestDirectReader.enumerateFileBlobs(backupDir: backupDir) { fileID, blob in
                guard let decoded = FullBackupManifestReader.decodeFileBlob(blob) else {
                    undecodable.append(fileID)
                    return
                }
                let needsRepair = ["Birth", "LastModified", "LastStatusChange"].contains {
                    !FullBackupManifestReader.isDeviceShapedTimestamp(decoded[$0])
                } || decoded["Flags"] == nil
                guard needsRepair else { return }
                guard let archive = archiveMBFile(decoded) else {
                    undecodable.append(fileID)
                    return
                }
                toRepair.append((fileID: fileID, archive: archive))
            }
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "Manifest.db could not be read, so the timestamps could not be repaired — nothing was changed."))
        }
        guard undecodable.isEmpty else {
            let shown = undecodable.prefix(3).joined(separator: ", ")
            return .failure(FullBackupManifestError(message: "Could not repair: \(undecodable.count) manifest row(s) could not be decoded (\(shown)) — nothing was changed."))
        }
        guard !toRepair.isEmpty else {
            return .success("No rows needed repair — every timestamp is already a plain number.")
        }
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")
        let mbdxExists = FileManager.default.fileExists(atPath: mbdxURL.path)
        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was repaired."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
        sqlite3_busy_timeout(handle, 5000)
        func exec(_ sql: String) -> Bool {
            sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
        }
        guard exec("BEGIN IMMEDIATE") else {
            return .failure(FullBackupManifestError(message: "Manifest.db transaction could not start — nothing was repaired."))
        }
        var update: OpaquePointer?
        for row in toRepair {
            // Prepare per row (instead of reset + re-bind):
            // the harness's minimal sqlite3 header has no
            // sqlite3_reset, and re-preparing is equally
            // correct on iOS.
            guard sqlite3_prepare_v2(handle, "UPDATE Files SET file = ? WHERE fileID = ?", -1, &update, nil) == SQLITE_OK,
                  let update else {
                _ = exec("ROLLBACK")
                return .failure(FullBackupManifestError(message: "The Manifest.db update could not be prepared (\(sqliteMessage(handle))) — nothing was repaired."))
            }
            row.archive.withUnsafeBytes { ptr in
                sqlite3_bind_blob(update, 1, ptr.baseAddress, Int32(row.archive.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            sqlite3_bind_text(update, 2, row.fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            let stepped = sqlite3_step(update)
            let changed = sqlite3_changes(handle)
            sqlite3_finalize(update)
            guard stepped == SQLITE_DONE, changed == 1 else {
                _ = exec("ROLLBACK")
                return .failure(FullBackupManifestError(message: "The Manifest.db update for \(row.fileID) failed (\(sqliteMessage(handle))) — nothing was repaired."))
            }
        }
        guard exec("COMMIT") else {
            _ = exec("ROLLBACK")
            return .failure(FullBackupManifestError(message: "The Manifest.db transaction could not commit — nothing was repaired."))
        }
        print("[FullBackup] repaired timestamps on \(toRepair.count) manifest row(s)")
        if mbdxExists {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "Timestamps were repaired, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Repaired \(toRepair.count) manifest row(s) — timestamps are now plain numbers the iPhone accepts at restore.")
    }

    /// Generate the verified minimal Global.plist and add it
    /// as SystemPreferencesDomain/FeatureFlags/Global.plist in
    /// the EDITED duplicate — the same write path as Add File
    /// (validation, row, blob, mbdx rebuild). The content is
    /// the minimal 15-flag file (all Solarium Enabled: False),
    /// byte-identical to the verified file (sha256
    /// 428b223a015d336801975f99dba502384a917cefdc282f31a6347881a9e86025).
    /// Refuses honestly when the file already exists — delete
    /// it first (file detail -> Delete File), then generate
    /// again. Never overwrites silently.
    static func generateGlobalPlist(backupDir: URL) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to generate Global.plist into a pristine backup — files are added only to the edited duplicate."))
        }
        let domain = "SystemPreferencesDomain"
        let relativePath = "FeatureFlags/Global.plist"
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        // The specific refusal (not addFile's generic one):
        // the tester must delete the existing file first.
        if FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: fileID) != nil
            || FileManager.default.fileExists(atPath: FullBackupManifestReader.blobURL(backupDir: backupDir, fileID: fileID).path) {
            return .failure(FullBackupManifestError(message: "FeatureFlags/Global.plist already exists in this backup — delete it first (open the file and tap Delete File), then generate again. Nothing was changed."))
        }
        return addFile(backupDir: backupDir, domain: domain, relativePath: relativePath, data: generatedGlobalPlistData)
    }

    /// The verified minimal Global.plist, embedded verbatim
    /// (1,844 bytes, 15 flags, 10 domains — from the friend's
    /// iOS 26.6 file, True entries removed). The literal lines
    /// below sit at column 0 on purpose: a multi-line string
    /// literal keeps its lines exactly, so any indentation
    /// added here would change the bytes. The harness proves
    /// byte-identity against the file on disk (sha256).
    static let generatedGlobalPlistXML = """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AppleMediaServices</key>
	<dict>
		<key>Solarium</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>Contacts</key>
	<dict>
		<key>avatar_editor_swiftui</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
		<key>avatar_swiftui</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
		<key>contact_card_swiftui</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>DocumentCamera</key>
	<dict>
		<key>CaptureLiquidGlass</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>IconServices</key>
	<dict>
		<key>EnhancedGlass</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
		<key>SolariumCornerRadius</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>Mail</key>
	<dict>
		<key>SolariumSearch</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>Photos</key>
	<dict>
		<key>Lemonade</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
		<key>SolariumGridMagicPocket</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>PreferencesFramework</key>
	<dict>
		<key>ForcedRetailKioskMode</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>Sharing</key>
	<dict>
		<key>ShareSheetSolarium</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>SpringBoard</key>
	<dict>
		<key>SolariumElasticHUD</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
		<key>SwiftUITimeAnimation</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
	<key>SwiftUI</key>
	<dict>
		<key>Solarium</key>
		<dict>
			<key>Enabled</key>
			<false/>
		</dict>
	</dict>
</dict>
</plist>
"""

    /// The embedded Global.plist as bytes, byte-identical to
    /// the verified minimal file (the literal drops the file's
    /// trailing newline, so it is appended back here).
    static let generatedGlobalPlistData: Data = Data((generatedGlobalPlistXML + "\n").utf8)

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
    /// When the schema record has none, they are derived by
    /// scanning this same backup's Manifest.db rows
    /// (resolveTemplateValues) and recorded into the schema
    /// — never guessed. An empty manifest fails honestly.
    /// UserID/GroupID are written with their ORIGINAL type
    /// (string stays string, number stays number).
    static func addFolder(backupDir: URL, domain: String, relativePath: String) -> Result<String, FullBackupManifestError> {
        guard backupDir.lastPathComponent.hasSuffix("-edited") else {
            return .failure(FullBackupManifestError(message: "Refusing to add a folder to a pristine backup — folders are added only to the edited duplicate."))
        }
        let template: FullBackupTemplate
        switch resolveTemplateValues(backupDir: backupDir) {
        case .success(let resolved): template = resolved
        case .failure(let error): return .failure(error)
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let mbdxURL = backupDir.appendingPathComponent("Manifest.mbdx")

        let dbPath = backupDir.appendingPathComponent("Manifest.db").path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        guard dbPath.withCString({ sqlite3_open_v2($0, &handle, flags, nil) }) == SQLITE_OK,
              let handle else {
            if let handle { FullBackupManifestDirectReader.closeSQLite(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { FullBackupManifestDirectReader.closeSQLite(handle) }
        sqlite3_busy_timeout(handle, 5000)

        // A directory has no blob file on disk, so the
        // duplicate check is a row lookup instead of the
        // blob-exists check addFile uses: fail when a row
        // with this fileID already exists. Query-free
        // (2026-12-04 audit): the old SELECT 1 ... WHERE
        // fileID = ? prepare could fail the same way the
        // read-path SELECT did.
        if FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: fileID) != nil {
            return .failure(FullBackupManifestError(message: "A file or folder already exists at \(domain)/\(relativePath) in this backup."))
        }

        // Next inode: one past the highest InodeNumber in
        // the manifest (maxInodeNumber — one query-free walk;
        // it fails honestly when no row yields an inode).
        let maxInode: Int64
        switch maxInodeNumber(backupDir: backupDir) {
        case .success(let value): maxInode = value
        case .failure(let error): return .failure(error)
        }

        // Unix-epoch int timestamps + Flags: 0 — see
        // addFile: the device writes ints, never NSDate
        // objects, and the restore was refused for it.
        let unixNow = Int(Date().timeIntervalSince1970)
        let record: [String: Any] = [
            "Birth": NSNumber(value: unixNow),
            "Flags": NSNumber(value: 0),
            "GroupID": template.groupID.plistValue,
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": NSNumber(value: unixNow),
            "LastStatusChange": NSNumber(value: unixNow),
            "Mode": NSNumber(value: 0o40755),
            "ProtectionClass": NSNumber(value: template.protectionClass),
            "RelativePath": relativePath,
            "Size": NSNumber(value: 0),
            "UserID": template.userID.plistValue,
        ]
        guard let archive = archiveMBFile(record) else {
            return .failure(FullBackupManifestError(message: "The new folder's manifest record could not be built — nothing was added."))
        }
        var insert: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT INTO Files (fileID, domain, relativePath, flags, file) VALUES (?, ?, ?, 2, ?)", -1, &insert, nil) == SQLITE_OK,
              let insert else {
            return .failure(FullBackupManifestError(message: "The Manifest.db insert could not be prepared (\(sqliteMessage(handle))) — nothing was added."))
        }
        defer { sqlite3_finalize(insert) }
        sqlite3_bind_text(insert, 1, fileID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 2, domain, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(insert, 3, relativePath, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        archive.withUnsafeBytes { ptr in
            sqlite3_bind_blob(insert, 4, ptr.baseAddress, Int32(archive.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard sqlite3_step(insert) == SQLITE_DONE else {
            return .failure(FullBackupManifestError(message: "The Manifest.db insert failed (\(sqliteMessage(handle))) — nothing was added."))
        }
        print("[FullBackup] added folder \(domain)/\(relativePath) as \(fileID)")
        if FileManager.default.fileExists(atPath: mbdxURL.path) {
            guard rebuildMbdx(backupDir: backupDir) else {
                return .failure(FullBackupManifestError(message: "The folder was added, but Manifest.mbdx could not be rebuilt — re-duplicate from the pristine backup before editing again."))
            }
        }
        return .success("Created \(domain)/\(relativePath) in the edited backup.")
    }

    /// Shared template resolution for addFile/addFolder:
    /// the recorded schema's values when complete, else
    /// derived by scanning this backup's Manifest.db rows
    /// (deriveTemplateValues) and recorded into the schema.
    /// Never guesses. On failure the error names the step
    /// that actually failed.
    static func resolveTemplateValues(backupDir: URL) -> Result<FullBackupTemplate, FullBackupManifestError> {
        var schema = FullBackupManifestSchema.current
        if schema.hasTemplateValues,
           let mode = schema.templateMode,
           let protClass = schema.templateProtectionClass,
           let uid = schema.templateUserID,
           let gid = schema.templateGroupID {
            return .success(FullBackupTemplate(mode: mode, protectionClass: protClass, userID: uid, groupID: gid))
        }
        switch deriveTemplateValues(backupDir: backupDir) {
        case .success(let template):
            schema.templateMode = template.mode
            schema.templateProtectionClass = template.protectionClass
            schema.templateUserID = template.userID
            schema.templateGroupID = template.groupID
            schema.save()
            return .success(template)
        case .failure(let error):
            return .failure(error)
        }
    }

    /// Derive add-file template values by scanning this
    /// backup's Manifest.db rows in listFiles order until
    /// one yields all four values (Mode, ProtectionClass,
    /// UserID, GroupID). At most `maxRows` rows are tried;
    /// rows whose blob is missing or cannot be decoded are
    /// skipped and counted, not fatal. A file row
    /// (flags 1) is preferred — a directory row is only a
    /// fallback — so a new FILE never inherits a directory
    /// Mode (0o40755) from the first row. Returns a
    /// specific failure naming the step that failed:
    /// empty manifest, no row decoded, or rows decoded but
    /// without usable (numeric Mode/ProtectionClass,
    /// number-or-string UserID/GroupID) values.
    ///
    /// Query-free: rows come from the direct reader (same
    /// (domain, relativePath) order as the old ORDER BY
    /// ... LIMIT 1) and each blob from the direct targeted
    /// lookup — the old SELECT is deleted.
    static func deriveTemplateValues(backupDir: URL, maxRows: Int = 50) -> Result<FullBackupTemplate, FullBackupManifestError> {
        let entries: [FullBackupFileEntry]
        do {
            entries = try FullBackupManifestReader.listFiles(backupDir: backupDir)
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "Manifest.db could not be listed, so the new file's template values (Mode, ProtectionClass, UserID, GroupID) could not be derived — nothing was added."))
        }
        guard !entries.isEmpty else {
            return .failure(FullBackupManifestError(message: "No readable rows — the manifest is empty, so there is nothing to derive the new file's template values (Mode, ProtectionClass, UserID, GroupID) from. Nothing was added."))
        }
        let candidates = Array(entries.prefix(maxRows))
        var tried = 0
        var decodedCount = 0
        var fallback: FullBackupTemplate? = nil
        for entry in candidates {
            tried += 1
            guard let blob = FullBackupManifestReader.fileBlob(backupDir: backupDir, fileID: entry.fileID),
                  let decoded = FullBackupManifestReader.decodeFileBlob(blob) else { continue }
            decodedCount += 1
            guard let mode = (decoded["Mode"] as? NSNumber)?.intValue,
                  let protClass = (decoded["ProtectionClass"] as? NSNumber)?.intValue,
                  let uid = FullBackupTemplateID.from(decoded["UserID"]),
                  let gid = FullBackupTemplateID.from(decoded["GroupID"]) else { continue }
            let template = FullBackupTemplate(mode: mode, protectionClass: protClass, userID: uid, groupID: gid)
            if entry.flags == 1 {
                print("[FullBackup] template values derived from \(entry.domain)/\(entry.relativePath) (row \(tried) of \(entries.count))")
                return .success(template)
            }
            if fallback == nil { fallback = template }
        }
        if let fallback {
            print("[FullBackup] template values derived from a directory row — no file row yielded values in the first \(tried) rows")
            return .success(fallback)
        }
        if decodedCount == 0 {
            return .failure(FullBackupManifestError(message: "Could not decode any of the first \(tried) rows of this backup's Manifest.db — none decoded as MBFile records, so the new file's template values (Mode, ProtectionClass, UserID, GroupID) could not be derived. Nothing was added."))
        }
        return .failure(FullBackupManifestError(message: "The first \(tried) rows of this backup's Manifest.db do not carry usable template values — UserID/GroupID are not numbers or strings in this backup, or Mode/ProtectionClass are missing. Nothing was added."))
    }

    /// Highest InodeNumber in this backup's manifest, from
    /// one query-free direct-reader walk. Fails honestly
    /// when no row yields an inode (unreadable manifest, or
    /// no row decoding with an InodeNumber) instead of
    /// defaulting to 0 — a default of 0 would hand the new
    /// file InodeNumber 1, which is wrong on a real backup.
    /// Depends on the corrected decodeFileBlob: until it
    /// lands, real blobs decode to an empty dict and this
    /// fails honestly instead of writing a colliding inode.
    static func maxInodeNumber(backupDir: URL) -> Result<Int64, FullBackupManifestError> {
        var maxInode: Int64? = nil
        do {
            try FullBackupManifestDirectReader.enumerateFileBlobs(backupDir: backupDir) { _, blob in
                guard let decoded = FullBackupManifestReader.decodeFileBlob(blob),
                      let inode = (decoded["InodeNumber"] as? NSNumber)?.int64Value else { return }
                maxInode = max(maxInode ?? inode, inode)
            }
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "Manifest.db could not be read, so the new file's InodeNumber could not be determined — nothing was added."))
        }
        guard let maxInode else {
            return .failure(FullBackupManifestError(message: "No row in this backup's Manifest.db decoded with an InodeNumber — nothing was added."))
        }
        return .success(maxInode)
    }

    /// The SQLite error string for the last failure on
    /// this handle, so a write-path failure names the real
    /// cause instead of a generic message (the old "Files
    /// query failed" hid which failure it was).
    static func sqliteMessage(_ handle: OpaquePointer?) -> String {
        guard let handle, let raw = sqlite3_errmsg(handle) else { return "unknown SQLite error" }
        return String(cString: raw)
    }

    // MARK: - MBFile (re-)encoding

    /// Re-encode an MBFile `file` blob with its Size changed
    /// to the new byte count — and its LastModified /
    /// LastStatusChange stamped to the commit time. The
    /// stamp is load-bearing, not cosmetic: a same-size edit
    /// (a boolean flip in a binary plist — the Liquid Glass
    /// edit) changes no Size and no other manifest byte, so
    /// modified detection (which compares manifest blobs)
    /// would miss it and the Restore menu would stay empty.
    /// Stamping the commit time makes every committed Save
    /// visible as a manifest difference; it is also
    /// semantically correct — the file WAS modified now.
    /// Every other key (Mode, ProtectionClass, IDs,
    /// RelativePath, InodeNumber, Birth) passes through
    /// untouched — including a string GroupID/UserID, which
    /// stays a string.
    static func reencodeFileBlobWithSize(_ blob: Data, newSize: Int) -> Data? {
        guard let decoded = FullBackupManifestReader.decodeFileBlob(blob) else { return nil }
        // Guard (2026-12-04 audit): refuse to re-encode a
        // record that is missing expected MBFile keys. The
        // old NSDictionary-mapping decode returned an EMPTY
        // dict for every device-written blob, and re-encoding
        // that empty dict wrote a 1-key MBFile record —
        // silently destroying Mode, ProtectionClass,
        // RelativePath, the IDs and the timestamps while
        // reporting success. A partial decode must fail
        // honestly here instead of corrupting the row.
        let missing = FullBackupManifestSchema.expectedFileBlobKeys.subtracting(Set(decoded.keys))
        guard missing.isEmpty else {
            print("[FullBackup] re-encode refused: decoded MBFile record is missing \(missing.sorted())")
            return nil
        }
        var record = decoded
        record["Size"] = NSNumber(value: newSize)
        // Stamp as Unix-epoch ints (see addFile): the old
        // code stamped Date objects, which archive as
        // NSDate objects the device's decoder rejects.
        let unixNow = Int(Date().timeIntervalSince1970)
        record["LastModified"] = NSNumber(value: unixNow)
        record["LastStatusChange"] = NSNumber(value: unixNow)
        return archiveMBFile(record)
    }

    /// The MBFile record as a real NSCoding class, so
    /// archiveMBFile writes the FLAT-key form the device
    /// writes — not the NSDictionary NS.keys/NS.objects
    /// form. A real MBFile archive is a custom-class object
    /// whose $objects entry is a flat dict (Birth, GroupID,
    /// Mode, ...); NSDictionary's keyed encoding writes
    /// NS.keys/NS.objects instead, and the device's real
    /// MBFile decoder reads flat keys only — it finds
    /// nothing in an NSDictionary-form archive. Archiving
    /// this class (with its class name set to "MBFile")
    /// produces the flat form: the same shape
    /// decodeFileBlob parses from device-written blobs.
    /// The app reads blobs through decodeFileBlob's direct
    /// bplist parser, never through this class — the
    /// init(coder:) exists because NSCoding requires it.
    /// @objc(MBFile) gives the nested class the stable Objective-C
    /// name NSCoding archiving requires (the compiler rejects a
    /// nested Swift class with an unstable name); it is also the
    /// name already written into archives by setClassName below.
    @objc(MBFile)
    final class MBFileRecord: NSObject, NSCoding {
        let values: [String: Any]

        init(values: [String: Any]) {
            self.values = values
            super.init()
        }

        required init?(coder: NSCoder) {
            var values: [String: Any] = [:]
            for key in FullBackupManifestSchema.expectedFileBlobKeys {
                guard let value = coder.decodeObject(forKey: key) else { continue }
                values[key] = value
            }
            guard !values.isEmpty else { return nil }
            self.values = values
            super.init()
        }

        func encode(with coder: NSCoder) {
            for (key, value) in values {
                coder.encode(value, forKey: key)
            }
        }
    }

    /// Convert an MBFile timestamp value to a Unix-epoch
    /// int (the form the device itself writes), or nil when
    /// it cannot be interpreted.
    ///
    /// Device-written rows store Birth / LastModified /
    /// LastStatusChange as plain integers (Unix seconds).
    /// Rows the app wrote before the timestamp fix store
    /// them as NSDate objects — which decodeFileBlob
    /// resolves to a dict {"NS.time": <Cocoa seconds>} —
    /// or, after a re-encode, as a nested NSDictionary
    /// {"NS.keys": ["NS.time"], "NS.objects": [...]}. A
    /// bare Date (bplist 0x33 marker) converts directly.
    /// NS.time counts seconds since 2001-01-01 (Cocoa
    /// reference date); Unix epoch is 978,307,200 seconds
    /// later.
    static func mbfileTimestampToUnixInt(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber:
            return n.intValue
        case let date as Date:
            return Int(date.timeIntervalSince1970)
        case let dict as [String: Any]:
            // NSDate archived by NSKeyedArchiver.
            if let nsTime = (dict["NS.time"] as? NSNumber)?.doubleValue {
                return Int(nsTime + 978_307_200)
            }
            // Degraded nested-dict form (an NSDictionary
            // re-encoded from a decoded NSDate dict).
            if let keys = dict["NS.keys"] as? [Any],
               let objects = dict["NS.objects"] as? [Any],
               keys.count == objects.count,
               let idx = keys.firstIndex(where: { ($0 as? String) == "NS.time" }),
               let nsTime = (objects[idx] as? NSNumber)?.doubleValue {
                return Int(nsTime + 978_307_200)
            }
            return nil
        default:
            return nil
        }
    }

    /// Normalize an MBFile record to the device's own shape
    /// before archiving: the three timestamps become
    /// Unix-epoch ints, and a missing Flags becomes 0 (the
    /// device always writes Flags: 0). A timestamp that
    /// cannot be interpreted is stamped with the current
    /// time (and logged) — a record reaching archiveMBFile
    /// must never carry a dict / Date timestamp into the
    /// manifest again.
    static func normalizedMBFileRecord(_ record: [String: Any]) -> [String: Any] {
        var out = record
        let unixNow = Int(Date().timeIntervalSince1970)
        for key in ["Birth", "LastModified", "LastStatusChange"] {
            if let unix = mbfileTimestampToUnixInt(out[key]) {
                out[key] = NSNumber(value: unix)
            } else {
                print("[FullBackup] timestamp \(key) could not be interpreted (\(String(describing: out[key]))) — stamping now")
                out[key] = NSNumber(value: unixNow)
            }
        }
        if out["Flags"] == nil {
            out["Flags"] = NSNumber(value: 0)
        }
        return out
    }

    /// Archive a flat MBFile key dict as an NSKeyedArchiver
    /// blob whose root class is MBFile, in the flat-key form
    /// the device itself writes (see MBFileRecord). The old
    /// implementation archived an NSDictionary with its
    /// class name set to MBFile, which writes NS.keys /
    /// NS.objects — a form the device's MBFile decoder
    /// cannot read. Rows written by this function (Save,
    /// Add File, Create Folder) now use the flat form.
    static func archiveMBFile(_ record: [String: Any]) -> Data? {
        let mbfile = MBFileRecord(values: normalizedMBFileRecord(record))
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName("MBFile", for: MBFileRecord.self)
        archiver.encode(mbfile, forKey: NSKeyedArchiveRootObjectKey)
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
        // ONE direct-reader walk for every row's Mode
        // (2026-12-04 audit): the old code called fileBlob()
        // per entry, and fileBlob re-reads the whole DB file
        // per call — 45,814 full walks for a 45,814-row
        // backup on every Save / Add / Create Folder when an
        // mbdx exists. The walk collects Mode per fileID; the
        // listFiles order above is kept for the entry order.
        var modes: [String: UInt16] = [:]
        do {
            try FullBackupManifestDirectReader.enumerateFileBlobs(backupDir: backupDir) { fileID, blob in
                guard let decoded = FullBackupManifestReader.decodeFileBlob(blob),
                      let mode = (decoded["Mode"] as? NSNumber)?.uint16Value else { return }
                modes[fileID] = mode
            }
        } catch {
            return false
        }
        var out = Data()
        out.append(contentsOf: [0x6d, 0x62, 0x64, 0x78, 0x02, 0x00]) // "mbdx" + version 2
        var count = UInt32(entries.count).bigEndian
        out.append(Data(bytes: &count, count: 4))
        for entry in entries {
            guard let mode = modes[entry.fileID] else {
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
    /// there is no edited copy or no differences — and also
    /// when a manifest cannot be READ, because the view body
    /// calls this on every evaluation and must never throw.
    /// Use modifiedFilesResult when the caller needs to tell
    /// "no changes" apart from "could not read": the
    /// pre-restore checks use it, so an unreadable manifest
    /// is reported honestly instead of as "no saved changes".
    static func modifiedFiles(pristineDir: URL, editedDir: URL) -> [FullBackupModifiedFile] {
        (try? modifiedFilesResult(pristineDir: pristineDir, editedDir: editedDir).get()) ?? []
    }

    /// Same comparison, but the failure is reported: a
    /// manifest that cannot be read is an error, not "no
    /// modifications". Results are cached under an
    /// mtime+size key over both Manifest.db files (see
    /// cacheKey): the view body calls modifiedFiles on every
    /// evaluation — during a backup run that is every
    /// progress tick — and each uncached call re-reads both
    /// manifests fully (two ~45k-blob loads). Any committed
    /// Save / Add / Create Folder writes the edited
    /// Manifest.db and invalidates the key. Failures are not
    /// cached, so a transient read error retries next call.
    static func modifiedFilesResult(pristineDir: URL, editedDir: URL) -> Result<[FullBackupModifiedFile], FullBackupManifestError> {
        let key = cacheKey(pristineDir: pristineDir, editedDir: editedDir)
        if let key, let cached = cachedFiles(forKey: key) { return .success(cached) }
        let result = computeModifiedFiles(pristineDir: pristineDir, editedDir: editedDir)
        if let key, case .success(let files) = result {
            storeCachedFiles(files, forKey: key)
        }
        return result
    }

    private static func computeModifiedFiles(pristineDir: URL, editedDir: URL) -> Result<[FullBackupModifiedFile], FullBackupManifestError> {
        let editedBlobs: [String: Data]
        let pristineBlobs: [String: Data]
        let editedEntries: [FullBackupFileEntry]
        do {
            editedBlobs = try FullBackupManifestReader.rawFileBlobs(backupDir: editedDir)
            pristineBlobs = try FullBackupManifestReader.rawFileBlobs(backupDir: pristineDir)
            editedEntries = try FullBackupManifestReader.listFiles(backupDir: editedDir)
        } catch let error as FullBackupManifestError {
            return .failure(error)
        } catch {
            return .failure(FullBackupManifestError(message: "The backup manifests could not be compared — refusing to treat this backup as modified."))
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
        return .success(out.sorted { ($0.domain, $0.relativePath) < ($1.domain, $1.relativePath) })
    }

    // MARK: - mtime+size cache

    private static let cacheLock = NSLock()
    private static var cache: [String: [FullBackupModifiedFile]] = [:]

    /// "<pristine mtime>-<pristine size>|<edited mtime>-<edited size>".
    /// Nil when either Manifest.db is missing (no edited copy yet,
    /// or no backup at all) — then nothing is cached.
    private static func cacheKey(pristineDir: URL, editedDir: URL) -> String? {
        func fingerprint(_ dir: URL) -> String? {
            let url = dir.appendingPathComponent("Manifest.db")
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let date = values.contentModificationDate,
                  let size = values.fileSize else { return nil }
            return "\(date.timeIntervalSinceReferenceDate)-\(size)"
        }
        guard let p = fingerprint(pristineDir), let e = fingerprint(editedDir) else { return nil }
        return p + "|" + e
    }

    private static func cachedFiles(forKey key: String) -> [FullBackupModifiedFile]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache[key]
    }

    private static func storeCachedFiles(_ files: [FullBackupModifiedFile], forKey key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cache.count > 8 { cache.removeAll() }
        cache[key] = files
    }

    /// The new size for an edited/added file: the decoded
    /// Size field of its edited manifest row, falling back
    /// to the blob file's byte length on disk.
    private static func newSizeForEditedBlob(_ editedBlob: Data, editedDir: URL, fileID: String) -> Int64 {
        if let decoded = FullBackupManifestReader.decodeFileBlob(editedBlob),
           let size = (decoded["Size"] as? NSNumber)?.int64Value {
            return size
        }
        let blobURL = FullBackupManifestReader.blobURL(backupDir: editedDir, fileID: fileID)
        if let size = (try? FileManager.default.attributesOfItem(atPath: blobURL.path))?[.size] as? NSNumber {
            return size.int64Value
        }
        return 0
    }
}
