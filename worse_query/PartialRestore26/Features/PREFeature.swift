// PREFeature.swift — PartialRestoreEngine (ported into WorkTweaks,
// worse_query/PartialRestore26/ — WorkTweaks port adaptation: the
// protocol is Sendable so the sync bridge can carry a feature across
// the detached task. All conforming types are value types.)
//
// A feature is a pure function: current on-device file contents in,
// sparse-backup file payloads out. No UI, no transport, no side effects
// in this layer — the engine (PREEngine) owns Apply.
//
// MERGE RULE (the important one): a feature never writes a plist from
// scratch when the device already has one. It merges into the CURRENT
// file contents (the saved copy passed in by the caller — the engine
// never fetches from the device). Writing a fresh plist would
// silently delete every other key in that file.

import Foundation

/// Domains used by the six features.
enum PREDomain {
    /// /var/db/... — system daemons (owner 0/0).
    static let database = "DatabaseDomain"
    /// /var/Managed Preferences/... (owner 501/501).
    static let managedPreferences = "ManagedPreferencesDomain"
    /// /var/mobile/... Home (owner 501/501).
    static let home = "HomeDomain"
}

protocol PREFeature: Sendable {
    /// Stable id, e.g. "disable-thermal".
    var id: String { get }
    /// Honest user-facing name. Never overstates what the feature does.
    var displayName: String { get }
    /// True when the feature is risky (thermal off, OTA blocked, ...).
    var isRisky: Bool { get }
    /// One-line honest description of the effect.
    var effectDescription: String { get }
    /// The (domain, relativePath) pairs this feature reads/merges.
    /// The caller passes their saved contents (or absence record)
    /// before Apply; an empty list means the feature only creates
    /// new files.
    var touchedPaths: [(domain: String, relativePath: String)] { get }

    /// Build the payload files for this feature.
    /// `currentFiles` maps relativePath → saved file data (absent
    /// when the file does not exist on the device).
    /// Throws PREError.featureNotApplicable when there is nothing to do.
    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile]
}

/// Helpers for merging one plist change into current file contents.
enum PREPlistFile {

    /// Parse current plist data (binary or XML) into a dictionary.
    /// Returns [:] when there is no current file.
    static func dictionary(from data: Data?) throws -> [String: Any] {
        guard let data else { return [:] }
        let object = try PropertyListSerialization.propertyList(
            from: data, options: [], format: nil)
        guard let dict = object as? [String: Any] else {
            throw PREError.backupBuildFailed("current file is not a plist dictionary")
        }
        return dict
    }

    /// Serialize a dictionary as a binary plist (the on-disk format).
    static func data(from dict: [String: Any]) throws -> Data {
        do {
            return try PropertyListSerialization.data(
                fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw PREError.backupBuildFailed("cannot encode plist: \(error)")
        }
    }
}
