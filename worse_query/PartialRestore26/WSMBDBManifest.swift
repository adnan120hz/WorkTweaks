// WSMBDBManifest.swift — WorkTweaks
//
// The legacy backup manifest — the partial-restore method from the
// WorkSlop package (PartialMBDB / IOS27MBDBManifest, verbatim port).
// BOTH branches use it: iOS 26 and below, and iOS 27 too — the
// package's iOS 27 partial restore is this same legacy MBDB branch
// (iOS 26 host numbers, flat payloads, no Manifest.db), NOT a sqlite
// manifest. There is no device pull, no AFC backup, no backup
// session anywhere in this method: the backup is synthesized from
// nothing and the feature builds from empty.
//
// The header is the ASCII string `mbdb` followed by `0x05 0x00`.
// Every record is a sequence of length-prefixed byte strings and
// big-endian integers.

import CryptoKit
import Foundation

/// A legacy manifest record. Every number is written big-endian.
struct WSMBDBRecord {
    /// The backup domain (`DatabaseDomain`, `HomeDomain`, …).
    let domain: String
    /// The relative path of the file. Domain root is `""`.
    let filename: String
    /// The symlink target, or `""` for a plain file.
    let link: String
    /// SHA-1 of the payload, or empty for a directory row.
    let hash: Data
    /// Unused — the crypto key blob. Always empty.
    let key: Data
    /// The file's permissions (`S_IFREG`/`S_IFDIR` already OR'd in).
    let mode: UInt16
    /// The inode — random 8-byte value for a file row, 0 for a
    /// directory row.
    let inode: UInt64
    let userID: UInt32
    let groupID: UInt32
    let mtime: UInt32
    let atime: UInt32
    let ctime: UInt32
    let size: UInt64
    /// `4` for both file and directory rows. The MBDB flags byte
    /// is **not** the sqlite flags column.
    let flags: UInt8

    /// One record's bytes, big-endian.
    func encode() -> Data {
        var out = Data()
        let parts: [Data] = [
            Data(domain.utf8),
            Data(filename.utf8),
            Data(link.utf8),
            hash,
            key,
        ]
        for part in parts {
            let length = UInt16(part.count)
            out.append(contentsOf: [UInt8(length >> 8), UInt8(length & 0xff)])
            out.append(part)
        }
        func u16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xff)] }
        func u32(_ v: UInt32) -> [UInt8] {
            [UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
        }
        func u64(_ v: UInt64) -> [UInt8] {
            [UInt8(v >> 56), UInt8((v >> 48) & 0xff), UInt8((v >> 40) & 0xff), UInt8((v >> 32) & 0xff),
             UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
        }
        out.append(contentsOf: u16(mode))
        out.append(contentsOf: u64(inode))
        out.append(contentsOf: u32(userID))
        out.append(contentsOf: u32(groupID))
        out.append(contentsOf: u32(mtime))
        out.append(contentsOf: u32(atime))
        out.append(contentsOf: u32(ctime))
        out.append(contentsOf: u64(size))
        out.append(contentsOf: [flags])
        out.append(contentsOf: [UInt8(0)]) // property count
        return out
    }
}

/// The legacy manifest for one backup directory.
enum WSMBDBManifest {
    static let sIFREG: UInt16 = 0o100000
    static let sIFDIR: UInt16 = 0o040000
    static let sIFLNK: UInt16 = 0o120000

    /// The bytes of a whole manifest: header + records.
    static func encode(_ rows: [WSMBDBRecord]) -> Data {
        var out = Data()
        out.append(contentsOf: [0x6d, 0x62, 0x64, 0x62, 0x05, 0x00]) // "mbdb" 0x05 0x00
        for row in rows { out.append(row.encode()) }
        return out
    }

    /// The default permission mode for an injected file: `0o755`. The
    /// file row's mode ORs it with `S_IFREG` (`0o100755`); a directory
    /// row's ORs it with `S_IFDIR` (`0o040755`).
    static let defaultMode: UInt16 = 0o755

    /// A directory row for one domain path. The restore agent needs
    /// these — a file row with no directory row above it fails.
    static func directoryRow(domain: String, filename: String, timestamp: UInt32) -> WSMBDBRecord {
        WSMBDBRecord(domain: domain, filename: filename, link: "",
                     hash: Data(), key: Data(),
                     mode: defaultMode | sIFDIR, inode: 0,
                     userID: 0, groupID: 0,
                     mtime: timestamp, atime: timestamp, ctime: timestamp,
                     size: 0, flags: 4)
    }

    /// A file row for a payload, with its SHA-1 as the hash field and
    /// a random 8-byte inode unless the caller supplies one.
    static func fileRow(domain: String, filename: String, contents: Data,
                        owner: (userID: Int, groupID: Int)?, inode: UInt64? = nil,
                        timestamp: UInt32 = UInt32(Date().timeIntervalSince1970)) -> WSMBDBRecord {
        let userID = UInt32(owner?.userID ?? (domain.hasPrefix("DatabaseDomain") ? 0 : 501))
        let groupID = UInt32(owner?.groupID ?? (domain.hasPrefix("DatabaseDomain") ? 0 : 501))
        let fileInode = inode ?? UInt64.random(in: 0..<UInt64.max)
        let hash = Data(Insecure.SHA1.hash(data: contents))
        return WSMBDBRecord(domain: domain, filename: filename, link: "",
                            hash: hash, key: Data(),
                            mode: defaultMode | sIFREG, inode: fileInode,
                            userID: userID, groupID: groupID,
                            mtime: timestamp, atime: timestamp, ctime: timestamp,
                            size: UInt64(contents.count), flags: 4)
    }

    /// The name a payload is stored under: hex SHA-1 of
    /// `"domain-relativePath"`. The device reads the filename out of
    /// Manifest.mbdb, derives this same string, and requests
    /// `"<udid>/<fileID>"`.
    static func fileID(domain: String, relativePath: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data("\(domain)-\(relativePath)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The rows for a payload set: each payload's file, plus the
    /// domain root and every directory component above it. Directory
    /// rows are deduplicated across payloads (one row per
    /// domain+path) — the device's rename step needs those rows to
    /// exist, and dropping them fails with renameatx ENOENT.
    static func rows(for payloads: [WSTweakPayload]) -> [WSMBDBRecord] {
        let timestamp = UInt32(Date().timeIntervalSince1970)
        var rows: [WSMBDBRecord] = []
        var seen: Set<String> = []

        func addDirectory(domain: String, filename: String) {
            let key = "\(domain)/\(filename)"
            guard !seen.contains(key) else { return }
            seen.insert(key)
            rows.append(directoryRow(domain: domain, filename: filename, timestamp: timestamp))
        }

        for payload in payloads {
            let relativePath = payload.normalizedRelativePath
            addDirectory(domain: payload.domain, filename: "")
            var prefix = ""
            for component in relativePath.split(separator: "/").dropLast() {
                prefix = prefix.isEmpty ? String(component) : prefix + "/" + component
                addDirectory(domain: payload.domain, filename: prefix)
            }
        }
        for payload in payloads {
            rows.append(fileRow(domain: payload.domain, filename: payload.normalizedRelativePath,
                                contents: payload.contents, owner: payload.owner,
                                timestamp: timestamp))
        }
        return rows
    }
}
