// WSProtectiveBackup.swift — WorkTweaks
//
// The protective keep-set: what the filtered backup keeps, and what
// the manifest prune keeps.
//
// Ported from the reference engine's ProtectiveBackup.swift. Two
// predicates, in two different coordinate systems, that must agree:
//
//   - The *mid-stream* filter (Rust, `protective_keep`) matches
//     device-side upload names while the backup is streaming.
//   - `keepsRow` matches (domain, relativePath) rows in the
//     `Manifest.db` the device uploaded — it drives the prune.
//
// A file the filter kept but the prune drops is wasted work; a file
// the filter drained but the prune keeps is a restore failure
// (MBErrorDomain/205), so the two predicates are written to match.
//
// WorkTweaks extension (not in the reference's keep-set): the six
// features' own files are ALSO kept, so the engine can merge into
// the device's current content instead of writing a fresh file
// blindly: DatabaseDomain's disabled.plist, ManagedPreferencesDomain's
// springboard + MobileAsset plists, and the HomeDomain WebClips tree
// plus the managed-preference mirrors. Those domains are small
// preference files — no media — so keeping them whole costs nothing.

import Foundation

/// The protective keep-set.
enum WSProtectiveBackup {
    /// The free-space floor for the protective pull: 5 GB of free
    /// space on the backup volume. The pull only ever writes the
    /// keep-set (a few hundred MB at most), so 5 GB is a wide
    /// margin; below it the device may still refuse to start.
    static let requiredFreeSpaceBytes: Int64 = 5 * 1024 * 1024 * 1024

    /// Throw when the backup volume has less than the floor free.
    static func requireFreeSpace() throws {
        let values = try? WSPaths.workRoot.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        let free = Int64(values?.volumeAvailableCapacity ?? 0)
        guard free >= requiredFreeSpaceBytes else {
            throw WSError("Not enough free space for the backup pull: "
                + "\(free / 1024 / 1024) MB free, need at least "
                + "\(requiredFreeSpaceBytes / 1024 / 1024 / 1024) GB. "
                + "Free some space on this iPhone and try again.")
        }
    }

    /// Backup metadata files, always preserved.
    private static let metadataFiles: Set<String> = [
        "Info.plist", "Manifest.plist", "Manifest.db",
        "Manifest.db-shm", "Manifest.db-wal", "Status.plist",
    ]

    /// Whole domains the keep-set preserves.
    private static let wholeDomains: Set<String> = [
        "SystemPreferencesDomain", "MessagesDomain", "CameraRollDomain",
    ]

    /// HomeDomain prefixes the keep-set preserves.
    private static let homePrefixes: [String] = [
        "Library/Accounts",
        "Library/ConfigurationProfiles",
        "Library/Preferences",
        "Library/SpringBoard",
        "Library/ControlCenter",
        "Library/Shortcuts",
        "Library/WebClips",
        "Library/WebApp",
        "Library/WebKit/WebsiteData",
        "Library/AddressBook",
    ]

    /// HomeDomain prefixes the keep-set always drops.
    private static let homeSkips: [String] = [
        "Library/SpringBoard/statusBarOverrides",
        "Library/SpringBoard/StatusBarOverrides.archive",
    ]

    /// Domains the six features write to, kept whole so the engine
    /// can merge into the device's current content (WorkTweaks
    /// extension — see the file header).
    private static let featureDomains: Set<String> = [
        "DatabaseDomain", "ManagedPreferencesDomain",
    ]

    /// Strip iOS 27's `b/<n>/` or `.b/<n>/` root so the same rules
    /// apply to the raw tree layout.
    private static func stripIos27Root(_ name: String) -> String {
        for prefix in ["b", ".b"] {
            if let rest = name.stripPrefix(prefix + "/") {
                if let slash = rest.firstIndex(of: "/") {
                    let seg = rest[..<slash]
                    if Int(seg) != nil {
                        return String(rest[rest.index(after: slash)...])
                    }
                }
            }
        }
        return name
    }

    private static func treeMatch(_ name: String, _ trees: [String]) -> Bool {
        let stripped = stripIos27Root(name)
        return trees.contains { stripped == $0 || stripped.hasPrefix($0 + "/") }
    }

    /// The mid-stream predicate, in manifest coordinates: whether a
    /// (domain, relativePath) row survives the prune.
    ///
    /// `isProtectiveEntry` and this differ by exactly one rule:
    /// this also skips `keychain-backup.plist` and
    /// `.GlobalPreferences.plist` everywhere — the device never
    /// restores a foreign keychain, and the global preferences file
    /// is never a tweak target.
    static func keepsRow(domain: String, relativePath: String) -> Bool {
        if relativePath == "keychain-backup.plist"
            || relativePath == ".GlobalPreferences.plist" { return false }
        // Keep the six features' own files (WorkTweaks extension).
        if featureDomains.contains(domain) { return true }
        if domain == "HomeDomain" {
            if homeSkips.contains(where: { relativePath.hasPrefix($0) }) { return false }
            if homePrefixes.contains(where: { relativePath.hasPrefix($0) }) { return true }
            return false
        }
        if wholeDomains.contains(domain) { return true }
        // Domain-root rows for the whole domains above.
        if relativePath.isEmpty
            && (domain == "SystemPreferencesDomain" || domain == "MessagesDomain") { return true }
        return false
    }

    /// The mid-stream predicate, in upload-name coordinates: whether
    /// a device-side upload name is kept while the backup streams.
    /// (The Rust filter is the live implementation of this predicate;
    /// this twin exists so the Swift side can reason about the same
    /// names, and so the two stay in sync in one read.)
    static func isProtectiveFile(deviceName: String) -> Bool {
        if metadataFiles.contains((deviceName as NSString).lastPathComponent) { return true }
        if domainMatch(deviceName, "SystemPreferencesDomain")
            || domainMatch(deviceName, "MessagesDomain") { return true }
        if treeMatch(deviceName, ["Library/Messages", "Library/SMS", "Library/MessagesMetaData"]) {
            return true
        }
        if homePrefixes.contains(where: { pathMatch(deviceName, $0) }) { return true }
        // WorkTweaks extension: the six features' own files.
        if domainMatch(deviceName, "DatabaseDomain")
            || domainMatch(deviceName, "ManagedPreferencesDomain") { return true }
        if pathMatch(deviceName, "Library/WebClips") { return true }
        return false
    }

    private static func domainMatch(_ name: String, _ domain: String) -> Bool {
        name == domain || name.hasPrefix(domain + "/")
    }

    private static func pathMatch(_ name: String, _ path: String) -> Bool {
        if name == path || name.hasPrefix(path + "/") { return true }
        if name == "HomeDomain/" + path || name.hasPrefix("HomeDomain/" + path + "/") { return true }
        return treeMatch(name, [path])
    }
}

private extension String {
    func stripPrefix(_ prefix: String) -> String? {
        guard hasPrefix(prefix) else { return nil }
        return String(dropFirst(prefix.count))
    }
}
