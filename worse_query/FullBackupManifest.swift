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
    /// store the raw file bytes under this name.
    static func blobURL(backupDir: URL, fileID: String) -> URL {
        backupDir.appendingPathComponent(fileID)
    }

    /// Decode an MBFile `file` blob into its flat key/value
    /// dict (Birth, GroupID, InodeNumber, LastModified,
    /// LastStatusChange, Mode, ProtectionClass, RelativePath,
    /// Size, UserID).
    ///
    /// The blob is an NSKeyedArchiver binary plist whose
    /// root object is an MBFile: a FLAT dict of those keys.
    /// It is parsed directly with PropertyListSerialization
    /// and the $top.root UID is resolved against $objects
    /// (the same resolution dump_manifest_row.py does).
    ///
    /// The old decode mapped MBFile onto NSDictionary via
    /// NSKeyedUnarchiver — that reads ONLY NS.keys /
    /// NS.objects, which a real MBFile archive does not
    /// have, so every device-written row decoded to an
    /// EMPTY dict and deriveTemplateValues always failed.
    /// This parser reads both shapes: the flat dict real
    /// backups write, and the NS.keys/NS.objects form
    /// archiveMBFile() itself writes (so rows the app
    /// added can be read back too). A blob whose root is
    /// not a dict, or that is not a plist at all, returns
    /// nil — never a partial or guessed dict.
    static func decodeFileBlob(_ blob: Data) -> [String: Any]? {
        guard let plist = try? PropertyListSerialization.propertyList(from: blob, options: [], format: nil) as? [String: Any],
              let objects = plist["$objects"] as? [Any],
              let top = plist["$top"] as? [String: Any],
              let rootIndex = uidIndex(top["root"]),
              rootIndex >= 0, rootIndex < objects.count,
              let root = resolve(objects[rootIndex], objects: objects) as? [String: Any] else {
            print("[FullBackup] MBFile decode failed: not an NSKeyedArchiver plist with a $top.root dict")
            return nil
        }
        // App-written rows (archiveMBFile) store the
        // entries under NS.keys / NS.objects instead of
        // flat keys — unfold those into the same flat dict.
        if let keys = resolve(root["NS.keys"], objects: objects) as? [Any],
           let values = resolve(root["NS.objects"], objects: objects) as? [Any],
           keys.count == values.count {
            var out: [String: Any] = [:]
            for (key, value) in zip(keys, values) {
                guard let key = key as? String else { continue }
                if let resolved = resolve(value, objects: objects) { out[key] = resolved }
            }
            return out
        }
        var out: [String: Any] = [:]
        for (key, value) in root where !key.hasPrefix("$") {
            if let resolved = resolve(value, objects: objects) { out[key] = resolved }
        }
        return out
    }

    /// The $objects index of a UID reference, or nil when
    /// the value is not a reference. PropertyListSerialization
    /// surfaces UID references as _NSKeyedArchiverUID objects
    /// (private class, both Apple and Linux Foundation);
    /// their index is the stored `value` property, which has
    /// no public accessor, so it is read via Mirror (first
    /// integer child). Plain plist values (String, Date,
    /// Data, Array, Dictionary, NSNumber) are never
    /// references — except a UID masquerading as a number,
    /// which the "UID" type-name check catches first.
    private static func uidIndex(_ value: Any?) -> Int? {
        guard let value else { return nil }
        if value is String || value is Date || value is Data
            || value is [Any] || value is [String: Any] { return nil }
        let mirror = Mirror(reflecting: value)
        if String(describing: mirror.subjectType).contains("UID") {
            return firstIntChild(mirror)
        }
        if value is NSNumber { return nil }
        // Any other object type carrying an integer is
        // treated as a reference — the only such objects in
        // an NSKeyedArchiver plist are UID references.
        return firstIntChild(mirror)
    }

    /// First integer-valued stored property, if any.
    private static func firstIntChild(_ mirror: Mirror) -> Int? {
        for child in mirror.children {
            if let n = child.value as? UInt32 { return Int(n) }
            if let n = child.value as? Int { return n }
            if let n = child.value as? UInt64, n <= UInt64(Int.max) { return Int(n) }
        }
        return nil
    }

    /// Resolve one $objects entry: a UID reference becomes
    /// its target (recursively), arrays/dicts resolve
    /// element-wise, scalars pass through. Returns nil when
    /// a reference is out of range or the nesting is too
    /// deep — the caller treats that as an undecodable blob.
    private static func resolve(_ value: Any?, objects: [Any], depth: Int = 0) -> Any? {
        guard let value, depth < 32 else { return nil }
        if let index = uidIndex(value) {
            guard index >= 0, index < objects.count else { return nil }
            return resolve(objects[index], objects: objects, depth: depth + 1)
        }
        if let array = value as? [Any] {
            var out: [Any] = []
            for element in array {
                guard let resolved = resolve(element, objects: objects, depth: depth + 1) else { return nil }
                out.append(resolved)
            }
            return out
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, element) in dict where key != "$class" {
                if let resolved = resolve(element, objects: objects, depth: depth + 1) { out[key] = resolved }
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
    /// never changes decoding. The step it is built to
    /// test: uidIndex reads the $top.root UID's integer
    /// via Mirror — that works on Linux Swift (Swift UID
    /// class, visible stored property) but on Darwin the
    /// UID object is an ObjC/CF class whose ivars Mirror
    /// cannot see, so the guard would fail at $top.root
    /// for every real blob.
    private static func diagnoseFileBlob(_ blob: Data) -> [String] {
        var out: [String] = []
        out.append("[FullBackup] diag: blob first 32 bytes hex: \(blob.prefix(32).map { String(format: "%02x", $0) }.joined())")
        out.append("[FullBackup] diag: blob base64: \(blob.base64EncodedString())")
        guard let plist = try? PropertyListSerialization.propertyList(from: blob, options: [], format: nil) else {
            out.append("[FullBackup] diag: blob did NOT parse as a plist")
            return out
        }
        guard let dict = plist as? [String: Any] else {
            out.append("[FullBackup] diag: plist parsed but top level is \(String(describing: type(of: plist))), not a dict")
            return out
        }
        out.append("[FullBackup] diag: plist top-level keys: \(dict.keys.sorted().joined(separator: ", "))")
        guard let objects = dict["$objects"] as? [Any] else {
            out.append("[FullBackup] diag: no $objects array")
            return out
        }
        out.append("[FullBackup] diag: $objects count: \(objects.count)")
        guard let top = dict["$top"] as? [String: Any] else {
            out.append("[FullBackup] diag: no $top dict")
            return out
        }
        out.append("[FullBackup] diag: $top keys: \(top.keys.sorted().joined(separator: ", "))")
        guard let rootValue = top["root"] else {
            out.append("[FullBackup] diag: $top has no root key")
            return out
        }
        out.append("[FullBackup] diag: $top.root type: \(String(describing: type(of: rootValue)))")
        let mirror = Mirror(reflecting: rootValue)
        let children = Array(mirror.children)
        out.append("[FullBackup] diag: $top.root Mirror children: \(children.count)")
        if children.isEmpty {
            out.append("[FullBackup] diag: $top.root Mirror children values: (none)")
        } else {
            let desc = children.map { "\(String(describing: $0.label ?? "?"))=\(String(describing: type(of: $0.value))):\(String(describing: $0.value))" }.joined(separator: ", ")
            out.append("[FullBackup] diag: $top.root Mirror children values: \(desc)")
        }
        guard let rootIndex = uidIndex(rootValue) else {
            out.append("[FullBackup] diag: $top.root did NOT resolve to a UID index (uidIndex nil)")
            return out
        }
        out.append("[FullBackup] diag: $top.root UID index: \(rootIndex) (objects count \(objects.count))")
        guard rootIndex >= 0, rootIndex < objects.count else {
            out.append("[FullBackup] diag: root UID index out of range")
            return out
        }
        let rootObject = objects[rootIndex]
        out.append("[FullBackup] diag: root object type: \(String(describing: type(of: rootObject)))")
        if let rootDict = resolve(rootObject, objects: objects) as? [String: Any] {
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
        let template: FullBackupTemplate
        switch resolveTemplateValues(backupDir: backupDir) {
        case .success(let resolved): template = resolved
        case .failure(let error): return .failure(error)
        }
        let fileID = FullBackupHash.fileID(domain: domain, relativePath: relativePath)
        let blobURL = backupDir.appendingPathComponent(fileID)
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
            if let handle { sqlite3_close(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 5000)

        // Next inode: one past the highest InodeNumber in
        // the manifest (maxInodeNumber — one query-free walk;
        // it fails honestly when no row yields an inode).
        let maxInode: Int64
        switch maxInodeNumber(backupDir: backupDir) {
        case .success(let value): maxInode = value
        case .failure(let error): return .failure(error)
        }

        let now = Date()
        let record: [String: Any] = [
            "Birth": now,
            "GroupID": template.groupID.plistValue,
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": now,
            "LastStatusChange": now,
            "Mode": NSNumber(value: template.mode),
            "ProtectionClass": NSNumber(value: template.protectionClass),
            "RelativePath": relativePath,
            "Size": NSNumber(value: data.count),
            "UserID": template.userID.plistValue,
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
            if let handle { sqlite3_close(handle) }
            return .failure(FullBackupManifestError(message: "Manifest.db in the edited copy could not be opened for writing — nothing was added."))
        }
        defer { sqlite3_close(handle) }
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

        let now = Date()
        let record: [String: Any] = [
            "Birth": now,
            "GroupID": template.groupID.plistValue,
            "InodeNumber": NSNumber(value: maxInode + 1),
            "LastModified": now,
            "LastStatusChange": now,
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
        let now = Date()
        record["LastModified"] = now
        record["LastStatusChange"] = now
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

    /// Archive a flat MBFile key dict as an NSKeyedArchiver
    /// blob whose root class is MBFile, in the flat-key form
    /// the device itself writes (see MBFileRecord). The old
    /// implementation archived an NSDictionary with its
    /// class name set to MBFile, which writes NS.keys /
    /// NS.objects — a form the device's MBFile decoder
    /// cannot read. Rows written by this function (Save,
    /// Add File, Create Folder) now use the flat form.
    static func archiveMBFile(_ record: [String: Any]) -> Data? {
        let mbfile = MBFileRecord(values: record)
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
        let blobURL = editedDir.appendingPathComponent(fileID)
        if let size = (try? FileManager.default.attributesOfItem(atPath: blobURL.path))?[.size] as? NSNumber {
            return size.int64Value
        }
        return 0
    }
}
