// WSMBFileBlob.swift — WorkTweaks
//
// The bytes of a backup 3.3 file record: the NSKeyedArchiver `MBFile`
// blob that goes in a `Files` row, plus the data-protection extended
// attribute the restore daemon expects.
//
// Ported from the reference engine's MBFileBlob.swift (measured
// against a known-good device backup — over 4000 `AppDomain-*` file
// rows — not from folklore). The key facts the old engine got wrong:
//   - `Mode` must be an `Int`, never a `UInt32`: NSCoder has no
//     UInt32 overload, so a UInt32 is boxed as an object reference
//     and every integer read on the device raises — answered with
//     MBErrorDomain/205 "Invalid file type: 00".
//   - `InodeNumber` is present on EVERY device row (4000/4000);
//     `Digest` is present on exactly 11 domains (HomeDomain,
//     SystemPreferencesDomain, ManagedPreferencesDomain,
//     DatabaseDomain, RootDomain, …) and equals sha1(payload) —
//     a row the device cannot match to its payload is answered
//     with MBErrorDomain/205 "Manifest references files not in
//     backup". The old engine wrote no Digest at all.
//   - `RelativePath` and `LastStatusChange` were missing from the
//     old engine's record entirely.
//   - Timestamps are epoch Ints, never 0: the device never writes
//     0 for Birth / LastModified / LastStatusChange.

import CryptoKit
import Foundation

/// Permission bits for a synthetic record (measured: mode is
/// `0o100644` for 3283 of 4000 file rows; every directory row is
/// `0o40755`).
let WS_MODE_FILE_DEFAULT: UInt16 = 0o644
let WS_MODE_DIR_DEFAULT: UInt16 = 0o755

/// The data-protection class the device puts on each kind of row
/// (measured: 3283/4000 file rows are class 3, 133 are class 4 —
/// not one is 0 — while every directory row is 0).
let WS_PROTECTION_CLASS_FILE: Int = 3
let WS_PROTECTION_CLASS_DIR: Int = 0

/// The class the device puts on a **system-container** file row — 4,
/// the minority value among `AppDomain-*` rows but what the device
/// writes for the file class the system-plist injector delivers.
let WS_PROTECTION_CLASS_SYSTEM_FILE: Int = 4

/// The `MBFile` object graph the device decodes out of a `Files` row's
/// `file` blob. The `@objc` name is load-bearing: `NSKeyedArchiver`
/// writes the class name into the archive and the device-side parser
/// looks for `MBFile` literally.
@objc(MBFile) private class WSMBFileArchiver: NSObject, NSCoding {
    var relativePath: String = ""

    /// An `Int`, never a `UInt32` — see the file header. A boxed
    /// number makes every `decodeInteger`-family read raise on the
    /// device, and the restore is answered with
    /// MBErrorDomain/205 "Invalid file type: 00".
    var mode: Int = 0

    var size: Int = 0
    var userID: Int = 501
    var groupID: Int = 501
    var protectionClass: Int = 0
    var birth: Int = 0
    var lastModified: Int = 0
    var lastStatusChange: Int = 0
    var flags: Int = 0
    var inodeNumber: Int = 0
    /// The SHA-1 of the payload — on the row classes the device
    /// stamps one on (see `WSTweakRowProfile.carriesDigest`).
    var digest: Data?
    var extendedAttributes: Data?

    override init() { super.init() }

    required init?(coder: NSCoder) { super.init() }

    func encode(with coder: NSCoder) {
        coder.encode(birth, forKey: "Birth")
        coder.encode(lastModified, forKey: "LastModified")
        coder.encode(lastStatusChange, forKey: "LastStatusChange")
        coder.encode(flags, forKey: "Flags")
        coder.encode(groupID, forKey: "GroupID")
        coder.encode(userID, forKey: "UserID")
        coder.encode(mode, forKey: "Mode")
        coder.encode(protectionClass, forKey: "ProtectionClass")
        coder.encode(size, forKey: "Size")
        coder.encode(relativePath, forKey: "RelativePath")
        // Unconditional, directories included: the device never omits it.
        coder.encode(inodeNumber, forKey: "InodeNumber")
        if let digest { coder.encode(digest, forKey: "Digest") }
        if let ea = extendedAttributes { coder.encode(ea, forKey: "ExtendedAttributes") }
    }
}

/// Build the archived `MBFile` blob for one manifest row.
///
/// `mode` is an `Int` because the archived field has to come out as
/// an inline integer. Callers compose it as
/// `Int(WS_MODE_FILE_DEFAULT) | Int(S_IFREG)`.
///
/// `timestamp` seeds all three time fields. The device never writes 0
/// for any of them, so neither does this.
///
/// `digest` is nil for the row classes the device writes no digest on.
func wsBuildMBFileBlob(relativePath: String, mode: Int, size: Int,
                       userID: Int = 501, groupID: Int = 501, protectionClass: Int = 0,
                       inodeNumber: Int = 0,
                       timestamp: Int = Int(Date().timeIntervalSince1970),
                       digest: Data? = nil,
                       extendedAttributes: Data? = nil) -> Data {
    let obj = WSMBFileArchiver()
    obj.relativePath = relativePath
    obj.mode = mode
    obj.size = size
    obj.userID = userID
    obj.groupID = groupID
    obj.protectionClass = protectionClass
    obj.birth = timestamp
    obj.lastModified = timestamp
    obj.lastStatusChange = timestamp
    obj.inodeNumber = inodeNumber
    obj.digest = digest
    obj.extendedAttributes = extendedAttributes
    NSKeyedArchiver.setClassName("MBFile", for: WSMBFileArchiver.self)
    return try! NSKeyedArchiver.archivedData(withRootObject: obj, requiringSecureCoding: false)
}

/// The `Digest` a file row declares: SHA-1 of the payload bytes.
/// On every device row that carries a `Digest` it equals
/// `sha1(<payload>)` exactly.
func wsPayloadDigest(_ contents: Data) -> Data {
    Data(Insecure.SHA1.hash(data: contents))
}

/// The `com.apple.dataprotection.policy.exception-applied-by`
/// attribute. `publisher` is a parameter because the device does not
/// use one value everywhere: a `ManagedPreferencesDomain` row says
/// `com.apple.BackupAgent2`, a HomeDomain `.GlobalPreferences.plist`
/// says `com.apple.cfprefsd`, an app-container row says
/// `com.apple.containermanagerd_system`.
func wsBuildDataprotectionExtendedAttributes(
    publisher: String = "com.apple.containermanagerd_system"
) -> Data {
    let ea: [String: Any] = [
        "com.apple.dataprotection.policy.exception-applied-by":
            Data(publisher.utf8)
    ]
    return (try? PropertyListSerialization.data(fromPropertyList: ea, format: .binary, options: 0)) ?? Data()
}

/// The `MBFile` keys an archived `file` blob actually carries, sorted.
func wsMBFileBlobKeys(_ data: Data) -> String {
    guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
          let dict = obj as? [String: Any] else {
        return "<not a plist>"
    }
    guard let objects = dict["$objects"] as? [Any] else {
        return dict.keys.sorted().joined(separator: ",")
    }
    var keys: Set<String> = []
    for entry in objects {
        guard let entry = entry as? [String: Any] else { continue }
        for key in entry.keys where !key.hasPrefix("$") { keys.insert(key) }
    }
    return keys.sorted().joined(separator: ",")
}

/// The `MBFile` object dict inside an archived blob.
private func wsMBFileBlobObject(_ data: Data) -> [String: Any]? {
    guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
          let dict = obj as? [String: Any],
          let objects = dict["$objects"] as? [Any] else {
        return nil
    }
    for entry in objects {
        guard let entry = entry as? [String: Any],
              entry["Birth"] != nil || entry["Mode"] != nil else { continue }
        return entry
    }
    return nil
}

/// The `Mode` the device comes away with, or nil when it cannot read
/// one — the failing shape (a reference instead of an inline number).
func wsMBFileBlobMode(_ data: Data) -> Int? {
    (wsMBFileBlobObject(data)?["Mode"] as? NSNumber)?.intValue
}

/// The `InodeNumber` a row's blob claims, or nil when it carries none.
func wsMBFileBlobInode(_ data: Data) -> Int? {
    (wsMBFileBlobObject(data)?["InodeNumber"] as? NSNumber)?.intValue
}

/// How a blob's values are *encoded*, not just which keys they are
/// under: the `Mode` a reader comes away with (`UNREADABLE` when it
/// is a reference), and which keys hold references at all.
/// `RelativePath` / `ExtendedAttributes` / `Digest` are legitimately
/// references — they are real objects; a *scalar* field appearing in
/// this list is the bug.
func wsMBFileBlobShape(_ data: Data) -> String {
    guard let entry = wsMBFileBlobObject(data) else { return "<no object dict>" }
    var references: [String] = []
    for key in entry.keys.sorted() where !key.hasPrefix("$") {
        if entry[key] is NSNumber { continue }
        references.append(key)
    }
    let mode = (entry["Mode"] as? NSNumber)?.intValue
    return "mode=\(mode.map(String.init) ?? "UNREADABLE") "
        + "reference-valued keys=[\(references.joined(separator: ","))]"
}
