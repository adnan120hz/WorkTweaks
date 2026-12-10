// PREThermalFeature.swift — PartialRestoreEngine
//
// Disable / Enable Thermal.
//
// Mechanism (verified against Nugget, HEAD 26e0c50):
//   src/tweaks/daemons_tweak.py:4  — thermalmonitord = ["com.apple.thermalmonitord"]
//   src/tweaks/basic_plist_locations.py — disabledDaemons =
//       "/var/db/com.apple.xpc.launchd/disabled.plist"
//   Backup-domain equivalent: DatabaseDomain,
//       relativePath "com.apple.xpc.launchd/disabled.plist", owner 0/0.
//   Writing com.apple.thermalmonitord = true DISABLES the daemon.
//   Removing the key re-enables it. Reboot required.
//
// DIFFERENCE FROM NUGGET (deliberate): Nugget's Daemons tweak writes
// its whole value dict, including six built-in daemon defaults
// (magicswitchd, otpaird, dhcp6d, bootpd, ftp-proxy-embedded=false,
// relevanced). This engine writes ONLY the thermal key and merges it
// into the device's current file — it never touches unrelated daemons.

import Foundation

enum PREThermalFeature {
    static let domain = PREDomain.database
    static let relativePath = "com.apple.xpc.launchd/disabled.plist"
    static let key = "com.apple.thermalmonitord"
}

/// Disable Thermal — add com.apple.thermalmonitord = true.
struct PREDisableThermalFeature: PREFeature {
    let id = "disable-thermal"
    let displayName = "Disable Thermal"
    let isRisky = true
    let effectDescription =
        "Turns off the thermal monitor daemon. Thermal protection is OFF: " +
        "the phone can overheat without throttling. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: PREThermalFeature.domain, relativePath: PREThermalFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        var dict = try PREPlistFile.dictionary(from: currentFiles[PREThermalFeature.relativePath])
        dict[PREThermalFeature.key] = true
        return [PREBackupFile(
            domain: PREThermalFeature.domain,
            relativePath: PREThermalFeature.relativePath,
            data: try PREPlistFile.data(from: dict),
            userID: 0, groupID: 0, mode: 0o100644
        )]
    }
}

/// Enable Thermal — exact reverse: DELETE the key this feature added.
/// Never implemented as writing a new plist.
struct PREEnableThermalFeature: PREFeature {
    let id = "enable-thermal"
    let displayName = "Enable Thermal"
    let isRisky = false
    let effectDescription =
        "Removes com.apple.thermalmonitord from disabled.plist, turning " +
        "the thermal monitor daemon back on. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: PREThermalFeature.domain, relativePath: PREThermalFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        guard let current = currentFiles[PREThermalFeature.relativePath] else {
            throw PREError.featureNotApplicable(
                "disabled.plist not present on device — thermal is already on")
        }
        var dict = try PREPlistFile.dictionary(from: current)
        guard dict[PREThermalFeature.key] != nil else {
            throw PREError.featureNotApplicable(
                "com.apple.thermalmonitord is not in disabled.plist — thermal is already on")
        }
        dict.removeValue(forKey: PREThermalFeature.key)
        return [PREBackupFile(
            domain: PREThermalFeature.domain,
            relativePath: PREThermalFeature.relativePath,
            data: try PREPlistFile.data(from: dict),
            userID: 0, groupID: 0, mode: 0o100644
        )]
    }
}
