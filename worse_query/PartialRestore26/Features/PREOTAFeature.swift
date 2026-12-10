// PREOTAFeature.swift — PartialRestoreEngine
//
// Block OTA Updates (Nugget: DisableOTAFile).
//
// Mechanism (verified against Nugget, HEAD 26e0c50):
//   src/tweaks/tweak_names.py:115 — DisableOTAFile = auto(), listed under
//       the "# risky" section; src/tweaks/tweak_loader.py:425 —
//       AdvancedPlistTweak(FileLocation.ota, {...7 keys...}, is_risky=True)
//   src/tweaks/basic_plist_locations.py — ota =
//       "/var/Managed Preferences/mobile/com.apple.MobileAsset.plist"
//   Backup-domain equivalent: ManagedPreferencesDomain,
//       relativePath "com.apple.MobileAsset.plist", owner 501/501.
//
// HONEST NAMING (part of the spec): what is implemented here is BLOCKING
// OTA updates — redirecting the update check to the tvOS developer seed
// so no update is ever offered. It is NOT a time-based delay: Nugget has
// no "delay N days". A real delay would be EnforcedSoftwareUpdateDelay,
// which needs supervised mode and is a different mechanism. The feature
// is therefore named "Block OTA Updates", marked risky, and the code
// never claims a delay.

import Foundation

enum PREOTAFeature {
    static let domain = PREDomain.managedPreferences
    static let relativePath = "com.apple.MobileAsset.plist"
    static let seedURL = "https://mesu.apple.com/assets/tvOS16DeveloperSeed"
    /// Full audience UUID (the brief's "---8559-cbe22f5bc1a6" is its tail).
    static let assetAudience = "65254ac3-f331-4c19-8559-cbe22f5bc1a6"

    /// The exact 7 keys Nugget writes.
    static var blockedValues: [String: Any] {
        [
            "MobileAssetServerURL-com.apple.MobileAsset.MobileSoftwareUpdate.UpdateBrain": seedURL,
            "MobileAssetSUAllowOSVersionChange": false,
            "MobileAssetSUAllowSameVersionFullReplacement": false,
            "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdate": seedURL,
            "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdateBrain": seedURL,
            "MobileAssetServerURL-com.apple.MobileAsset.SoftwareUpdate": seedURL,
            "MobileAssetAssetAudience": assetAudience,
        ]
    }
}

/// Block OTA updates by redirecting the update check to the tvOS seed.
struct PREBlockOTAFeature: PREFeature {
    let id = "block-ota"
    let displayName = "Block OTA Updates"
    let isRisky = true
    let effectDescription =
        "Blocks over-the-air updates: the update check is redirected to " +
        "the tvOS developer seed, so no iOS update is ever offered. " +
        "This is a BLOCK, not a time delay. Risky — Nugget marks it risky."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: PREOTAFeature.domain, relativePath: PREOTAFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        var dict = try PREPlistFile.dictionary(from: currentFiles[PREOTAFeature.relativePath])
        for (key, value) in PREOTAFeature.blockedValues {
            dict[key] = value
        }
        return [PREBackupFile(
            domain: PREOTAFeature.domain,
            relativePath: PREOTAFeature.relativePath,
            data: try PREPlistFile.data(from: dict),
            userID: 501, groupID: 501, mode: 0o100644
        )]
    }
}
