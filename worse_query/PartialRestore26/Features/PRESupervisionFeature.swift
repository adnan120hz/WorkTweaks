// PRESupervisionFeature.swift — PartialRestoreEngine
//
// Show / Delete Supervision TEXT.
//
// Mechanism (verified against Nugget, HEAD 26e0c50):
//   src/tweaks/tweak_loader.py:261 — TweakID.SBShowSupervisionTextOnLockScreen:
//       BasicPlistTweak(FileLocation.springboard,
//                       "SBShowSupervisionTextOnLockScreen")  (default value true)
//   src/tweaks/basic_plist_locations.py — springboard =
//       "/var/Managed Preferences/mobile/com.apple.springboard.plist"
//   Backup-domain equivalent: ManagedPreferencesDomain,
//       relativePath "mobile/com.apple.springboard.plist", owner 501/501.
//
// HONEST LABELING (part of the spec): this only SHOWS supervision text
// on the Lock Screen. It does NOT supervise the phone — real supervision
// is lockdownd IsSupervised / a configuration profile, a different
// mechanism entirely. The display name is "Show supervision text" and
// the code never writes "Supervise this iPhone" anywhere.

import Foundation

enum PRESupervisionFeature {
    static let domain = PREDomain.managedPreferences
    static let relativePath = "mobile/com.apple.springboard.plist"
    static let key = "SBShowSupervisionTextOnLockScreen"
}

/// Show supervision text on the Lock Screen.
struct PREShowSupervisionFeature: PREFeature {
    let id = "show-supervision"
    let displayName = "Show supervision text"
    let isRisky = false
    let effectDescription =
        "Shows supervision text on the Lock Screen. This only DISPLAYS " +
        "the text — the phone is NOT actually supervised."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: PRESupervisionFeature.domain, relativePath: PRESupervisionFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        var dict = try PREPlistFile.dictionary(from: currentFiles[PRESupervisionFeature.relativePath])
        dict[PRESupervisionFeature.key] = true
        return [PREBackupFile(
            domain: PRESupervisionFeature.domain,
            relativePath: PRESupervisionFeature.relativePath,
            data: try PREPlistFile.data(from: dict),
            userID: 501, groupID: 501, mode: 0o100644
        )]
    }
}

/// Delete supervision text — exact reverse: DELETE the key.
struct PREDeleteSupervisionFeature: PREFeature {
    let id = "delete-supervision"
    let displayName = "Delete supervision text"
    let isRisky = false
    let effectDescription =
        "Removes the supervision text from the Lock Screen. This only " +
        "removes the displayed text — it does not unsupervise a phone " +
        "that is truly supervised."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: PRESupervisionFeature.domain, relativePath: PRESupervisionFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        guard let current = currentFiles[PRESupervisionFeature.relativePath] else {
            throw PREError.featureNotApplicable(
                "com.apple.springboard.plist not present — no supervision text to delete")
        }
        var dict = try PREPlistFile.dictionary(from: current)
        guard dict[PRESupervisionFeature.key] != nil else {
            throw PREError.featureNotApplicable(
                "SBShowSupervisionTextOnLockScreen is not set — no supervision text to delete")
        }
        dict.removeValue(forKey: PRESupervisionFeature.key)
        return [PREBackupFile(
            domain: PRESupervisionFeature.domain,
            relativePath: PRESupervisionFeature.relativePath,
            data: try PREPlistFile.data(from: dict),
            userID: 501, groupID: 501, mode: 0o100644
        )]
    }
}
