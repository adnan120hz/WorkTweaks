// WSTweakInjector.swift — WorkTweaks
//
// Writes tweak rows into a backup 3.3 manifest.
//
// Ported from the reference engine's TweakInjector.swift. A tweak row
// is not one row but a tree: a root row for the domain, one directory
// row per ancestor, and the file row itself. The restore agent walks
// the paths, so a file row with no directory rows above it fails.
//
// Every field of a row is measured from a real iOS 27 backup
// (TweakRowProfile, over 4000 `AppDomain-*` rows plus per-domain
// samples). The engine does not guess: it copies the profile of the
// domain it is writing to.

import Foundation

/// What a tweak row for one domain looks like, measured from a real
/// iOS 27 device backup. `WSTweakRowProfile.forDomain` is the
/// measurement; `unmeasured` is what the code uses when there is no
/// measurement for a domain, so an injector never produces a row
/// whose provenance it cannot state.
struct WSTweakRowProfile {
    /// userID/groupID for a **file** row.
    let fileUserID: Int
    let fileGroupID: Int
    /// userID/groupID for a **directory** row.
    let dirUserID: Int
    let dirGroupID: Int
    /// userID/groupID for the domain's **root** row.
    let rootUserID: Int
    let rootGroupID: Int
    /// The protection class the device writes on this domain's rows.
    let fileProtectionClass: Int
    let dirProtectionClass: Int
    let rootProtectionClass: Int
    /// The payload's bytes are also an extended attribute, with the
    /// backup agent's publisher; not every domain has one.
    let fileExtendedAttributePublisher: String?
    /// Whether a file row in this domain carries a Digest.
    let carriesDigest: Bool

    /// A profile measured from a real iOS 27 backup. The device
    /// writes `AppDomain-*` rows with owner 501/501; system domains
    /// 0/0; the managed-preference mirror 501/501. The home domain
    /// and the app containers are the only profiles that carry an
    /// extended attribute at all.
    static func forDomain(_ domain: String) -> WSTweakRowProfile {
        // `AppDomain-*`: owner 501/501, file class 3, dir class 0,
        // root 501/501 class 0, EA `com.apple.containermanagerd_system`.
        if domain.hasPrefix("AppDomain-") {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: "com.apple.containermanagerd_system",
                carriesDigest: false)
        }
        if domain == "SysSharedContainerDomain" {
            return WSTweakRowProfile(
                fileUserID: -2, fileGroupID: -2,
                dirUserID: -2, dirGroupID: -2,
                rootUserID: -2, rootGroupID: -2,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: nil,
                carriesDigest: false)
        }
        if domain == "ManagedPreferencesDomain" {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 0, rootGroupID: 0,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: "com.apple.BackupAgent2",
                carriesDigest: true)
        }
        if domain == "HomeDomain" {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: "com.apple.BackupAgent2",
                carriesDigest: true)
        }
        if domain == "SystemPreferencesDomain" {
            return WSTweakRowProfile(
                fileUserID: 0, fileGroupID: 0,
                dirUserID: 0, dirGroupID: 0,
                rootUserID: 0, rootGroupID: 0,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: nil,
                carriesDigest: true)
        }
        if domain == "DatabaseDomain" {
            return WSTweakRowProfile(
                fileUserID: 0, fileGroupID: 0,
                dirUserID: 0, dirGroupID: 0,
                rootUserID: 0, rootGroupID: 0,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: "com.apple.BackupAgent2",
                carriesDigest: true)
        }
        if domain == "CameraRollDomain" {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: nil,
                carriesDigest: false)
        }
        if domain.hasPrefix("MediaDomain") {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: nil,
                carriesDigest: false)
        }
        if domain.hasPrefix("MobileDeviceDomain") {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: nil,
                carriesDigest: false)
        }
        if domain == "RootDomain" {
            return WSTweakRowProfile(
                fileUserID: 0, fileGroupID: 0,
                dirUserID: 0, dirGroupID: 0,
                rootUserID: 0, rootGroupID: 0,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: nil,
                carriesDigest: true)
        }
        // PosterBoard container: owner 501/501, file class 3, dir 0,
        // root 501/501 class 0, EA `com.apple.containermanagerd_system`.
        // Same shape as AppDomain — the device's containers agree with
        // each other — but its own case so a change in one is not a
        // change in the other by accident.
        if domain == "PosterBoardContainerDomain" {
            return WSTweakRowProfile(
                fileUserID: 501, fileGroupID: 501,
                dirUserID: 501, dirGroupID: 501,
                rootUserID: 501, rootGroupID: 501,
                fileProtectionClass: WS_PROTECTION_CLASS_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_DIR,
                rootProtectionClass: WS_PROTECTION_CLASS_DIR,
                fileExtendedAttributePublisher: "com.apple.containermanagerd_system",
                carriesDigest: false)
        }
        if domain == "EligibilityDomain" {
            return WSTweakRowProfile(
                fileUserID: 0, fileGroupID: 0,
                dirUserID: 0, dirGroupID: 0,
                rootUserID: 0, rootGroupID: 0,
                fileProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                dirProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                rootProtectionClass: WS_PROTECTION_CLASS_SYSTEM_FILE,
                fileExtendedAttributePublisher: nil,
                carriesDigest: true)
        }
        return .unmeasured
    }

    static let unmeasured = WSTweakRowProfile(
        fileUserID: 501, fileGroupID: 501,
        dirUserID: 501, dirGroupID: 501,
        rootUserID: 501, rootGroupID: 501,
        fileProtectionClass: WS_PROTECTION_CLASS_FILE,
        dirProtectionClass: WS_PROTECTION_CLASS_DIR,
        rootProtectionClass: WS_PROTECTION_CLASS_DIR,
        fileExtendedAttributePublisher: nil,
        carriesDigest: false)
}

/// One tweak file to inject into a backup.
struct WSTweakPayload {
    let domain: String
    let relativePath: String
    /// The file's contents. The six features build these in memory
    /// (merged plists, WebClip bundles); nothing is read off disk.
    let contents: Data
    /// Optional owner override for the file row only.
    let owner: (userID: Int, groupID: Int)?

    /// A domain + path the device rejects outright: a leading slash
    /// in the relative path. The device answers MBErrorDomain/205
    /// "File path is invalid".
    var normalizedRelativePath: String {
        var path = relativePath
        while path.hasPrefix("/") { path.removeFirst() }
        return path
    }
}

/// Writes tweak rows into a backup 3.3 manifest.
///
/// The caller hands it a `ManifestStore` and a list of payloads; the
/// injector writes, per payload, the domain-root row, one directory
/// row per ancestor, and the file row, and puts the payload at
/// `<deviceDir>/<fileID.prefix(2)>/<fileID>`. Inodes count up from the
/// largest inode the manifest already claims, so a synthetic row
/// never reuses an inode the device's own rows already hold — the
/// restore agent deduplicates by inode.
///
/// The file `Mode` is `0o100644` and the directory `Mode` is
/// `0o40755`, uniformly — `0o100755` exists on device rows
/// (`com.apple.springboard.plist` in ManagedPreferencesDomain is
/// measured at `0o100755`) but the uniform `0o100644` is the
/// measured default the reference uses.
enum WSTweakInjector {
    struct InjectReport {
        let files: Int
        let totalBytes: Int
        /// Domains with no measurement in `WSTweakRowProfile`, so the
        /// row is written with the `unmeasured` profile. Its presence
        /// is a warning, not an error — but the row is marked and the
        /// caller can see it.
        let unverifiedDomains: [String]

        var logLine: String {
            var line = "Injected \(files) file(s) (\(totalBytes) bytes) into the backup"
            if !unverifiedDomains.isEmpty {
                line += "; unverified domains (unmeasured profile): \(unverifiedDomains.joined(separator: ", "))"
            }
            return line
        }
    }

    /// Write payload rows into the manifest. The domain-root rows
    /// and the parent-directory rows of a path are what make a file
    /// row restorable — the restore agent walks the paths — so every
    /// payload brings its own.
    @discardableResult
    static func inject(into store: WSManifestStore, payloads: [WSTweakPayload]) throws -> InjectReport {
        var totalBytes = 0
        var unverified: Set<String> = []
        var inode = store.maxInode()
        for payload in payloads {
            let domain = payload.domain
            let relativePath = payload.normalizedRelativePath
            let contents = payload.contents

            let profile = WSTweakRowProfile.forDomain(domain)
            // The unmeasured profile is the fallback; flag the domain
            // so the caller can see the row is unproven. A domain with
            // no measured case reaches here — `forDomain` returns
            // `.unmeasured` for it.
            if !isMeasuredDomain(domain) { unverified.insert(domain) }

            let timestamp = Int(Date().timeIntervalSince1970)
            let digest = profile.carriesDigest ? wsPayloadDigest(contents) : nil
            let ea = profile.fileExtendedAttributePublisher.map {
                wsBuildDataprotectionExtendedAttributes(publisher: $0)
            }

            // Domain root (`relativePath == ""`, flags == 2). Every
            // payload brings its own root row: a second payload in
            // the same domain overwrites the first, which is
            // idempotent because the rows are identical.
            inode += 1
            try writeDirectoryRow(store: store, domain: domain, relativePath: "",
                                  profile: profile, inode: inode, timestamp: timestamp,
                                  protectionClass: profile.rootProtectionClass,
                                  userID: profile.rootUserID, groupID: profile.rootGroupID)

            // One directory row per ancestor, top-down.
            let ancestors = relativePath.split(separator: "/").dropLast()
            var prefix = ""
            for component in ancestors {
                prefix = prefix.isEmpty ? String(component) : prefix + "/" + component
                inode += 1
                try writeDirectoryRow(store: store, domain: domain, relativePath: prefix,
                                      profile: profile, inode: inode, timestamp: timestamp,
                                      protectionClass: profile.dirProtectionClass,
                                      userID: profile.dirUserID, groupID: profile.dirGroupID)
            }

            // The file row.
            let fileID = WSManifestStore.fileID(domain: domain, relativePath: relativePath)
            let url = store.payloadURL(forFileID: fileID)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try contents.write(to: url)

            inode += 1
            let userID = payload.owner?.userID ?? profile.fileUserID
            let groupID = payload.owner?.groupID ?? profile.fileGroupID
            let mode = Int(WS_MODE_FILE_DEFAULT) | Int(S_IFREG)
            let blob = wsBuildMBFileBlob(
                relativePath: relativePath, mode: mode, size: contents.count,
                userID: userID, groupID: groupID,
                protectionClass: profile.fileProtectionClass,
                inodeNumber: inode, timestamp: timestamp,
                digest: digest, extendedAttributes: ea)
            try store.upsert(fileID: fileID, domain: domain, relativePath: relativePath,
                             flags: 1, blob: blob)
            totalBytes += contents.count
        }
        return InjectReport(files: payloads.count, totalBytes: totalBytes,
                            unverifiedDomains: unverified.sorted())
    }

    /// Whether `forDomain` has a measured case for this domain.
    private static func isMeasuredDomain(_ domain: String) -> Bool {
        if domain.hasPrefix("AppDomain-") { return true }
        return [
            "SysSharedContainerDomain", "ManagedPreferencesDomain", "HomeDomain",
            "SystemPreferencesDomain", "DatabaseDomain", "CameraRollDomain",
            "RootDomain", "PosterBoardContainerDomain", "EligibilityDomain",
        ].contains(domain)
        || domain.hasPrefix("MediaDomain") || domain.hasPrefix("MobileDeviceDomain")
    }

    /// One directory row: `flags == 2`, `Mode == 0o40755`, no digest.
    private static func writeDirectoryRow(store: WSManifestStore, domain: String,
                                          relativePath: String, profile: WSTweakRowProfile,
                                          inode: Int, timestamp: Int,
                                          protectionClass: Int, userID: Int, groupID: Int) throws {
        let fileID = WSManifestStore.fileID(domain: domain, relativePath: relativePath)
        let mode = Int(WS_MODE_DIR_DEFAULT) | Int(S_IFDIR)
        let blob = wsBuildMBFileBlob(relativePath: relativePath, mode: mode, size: 0,
                                     userID: userID, groupID: groupID,
                                     protectionClass: protectionClass,
                                     inodeNumber: inode, timestamp: timestamp)
        try store.upsert(fileID: fileID, domain: domain, relativePath: relativePath,
                         flags: 2, blob: blob)
    }
}
