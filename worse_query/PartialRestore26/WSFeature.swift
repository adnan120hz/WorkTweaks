// WSFeature.swift — WorkTweaks
//
// The six features: what each one writes, and nothing else.
//
// A feature is a pure function: current on-device file contents in,
// backup payloads out. No UI, no transport, no side effects in this
// layer — the engine (WSRestoreEngine) owns Apply.
//
// MERGE RULE (the important one): a feature never writes a plist
// from scratch when the device already has one. It merges into the
// CURRENT file contents — but there is no backup pull any more
// (partial restore only, user order 2026-12-11), so the engine
// always passes an empty merge base and every feature builds from
// empty. Writing a fresh plist deletes every other key in that
// file — that is the known cost of the no-pull method, and the Log
// says so at Apply time.
//
// Two shapes follow the reference engine exactly:
//   * The daemon file (`disabled.plist`) is written WHOLE: every
//     allowed key `false`, enabled groups `true`
//     (`WSDaemonState.disabledPlist`). The reference engine
//     compiles all selections into one dict in a single run; this
//     app applies one feature per run, so the last-applied daemon
//     selections are remembered locally (`WSDaemonState`) and
//     merged into every daemon write.
//   * A delete writes the reference engine's reset null: a valid
//     EMPTY XML plist over the whole file (primary + mirror),
//     never a 0-byte file (those can crash SpringBoard at boot).
//     There is no key-level delete in the reference engine.
//
// Payloads are serialised as XML plists
// (`serialisePlist` in the reference engine), never binary.
//
// On iOS 27, a ManagedPreferencesDomain payload is ALSO written as a
// HomeDomain mirror (`Library/Preferences/<name>.plist`) — the
// reference engine's `TweakCompiler.merging` rule — merged into the
// mirror's own current contents the same way.

import Foundation

/// Domains used by the six features.
enum WSDomain {
    /// /var/db/... — system daemons (owner 0/0).
    static let database = "DatabaseDomain"
    /// /var/Managed Preferences/... (owner 501/501).
    static let managedPreferences = "ManagedPreferencesDomain"
    /// /var/mobile/... Home (owner 501/501).
    static let home = "HomeDomain"
}

protocol WSFeature: Sendable {
    /// Stable id, e.g. "disable-thermal".
    var id: String { get }
    /// Honest user-facing name. Never overstates what the feature does.
    var displayName: String { get }
    /// True when the feature is risky (thermal off, OTA blocked, ...).
    var isRisky: Bool { get }
    /// One-line honest description of the effect.
    var effectDescription: String { get }
    /// The (domain, relativePath) pairs this feature reads/merges.
    /// The caller passes their current contents before Apply; an
    /// empty list means the feature only creates new files.
    var touchedPaths: [(domain: String, relativePath: String)] { get }

    /// Build the payload files for this feature.
    /// `currentFiles` maps relativePath → current file data. There is
    /// no backup pull any more, so the engine always passes [:] and
    /// the feature builds from empty (fresh file, only its keys).
    /// `ios27` is true when the target is iOS 27+: only then
    /// is a ManagedPreferencesDomain payload also written as a
    /// HomeDomain mirror.
    /// Throws WSError.featureNotApplicable when there is nothing to do.
    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload]
}

/// Helpers for merging one plist change into current file contents.
enum WSPlistFile {
    /// Parse current plist data (binary or XML) into a dictionary.
    /// Returns [:] when there is no current file.
    static func dictionary(from data: Data?) throws -> [String: Any] {
        guard let data else { return [:] }
        let object = try PropertyListSerialization.propertyList(
            from: data, options: [], format: nil)
        guard let dict = object as? [String: Any] else {
            throw WSError("current file is not a plist dictionary")
        }
        return dict
    }

    /// Serialize a dictionary as an XML plist — the reference
    /// engine's `serialisePlist` (`plistlib.dumps`, XML). Never
    /// binary: the reference engine never writes one.
    static func data(from dict: [String: Any]) throws -> Data {
        do {
            return try PropertyListSerialization.data(
                fromPropertyList: dict, format: .xml, options: 0)
        } catch {
            throw WSError("cannot encode plist: \(error)")
        }
    }
}

/// The HomeDomain mirror of a ManagedPreferencesDomain path, per the
/// reference engine's `TweakCompiler.merging` rule: strip
/// `/var/Managed Preferences/`, strip optional `mobile/`, require
/// `.plist`, prefix `Library/Preferences/`.
///
///   "mobile/com.apple.springboard.plist"
///       → "Library/Preferences/com.apple.springboard.plist"
///   "com.apple.MobileAsset.plist"
///       → "Library/Preferences/com.apple.MobileAsset.plist"
func wsManagedPreferenceMirror(relativePath: String) -> String? {
    var path = relativePath
    if path.hasPrefix("/var/Managed Preferences/") {
        path = String(path.dropFirst("/var/Managed Preferences/".count))
    }
    if path.hasPrefix("mobile/") {
        path = String(path.dropFirst("mobile/".count))
    }
    guard path.hasSuffix(".plist") else { return nil }
    return "Library/Preferences/" + path
}

/// One ManagedPreferencesDomain payload, plus its HomeDomain mirror
/// when the target is iOS 27. The SAME transformation is applied to
/// the primary file's current contents and to the mirror file's own
/// current contents, so other keys in either file survive — and a
/// delete removes the key from BOTH files (a merge of the primary
/// dict into the mirror would leave the deleted key behind in the
/// mirror).
func wsPlistPayloads(domain: String, relativePath: String,
                     currentFiles: [String: Data], ios27: Bool,
                     owner: (userID: Int, groupID: Int)? = nil,
                     apply: (inout [String: Any]) -> Void) throws -> [WSTweakPayload] {
    var primary = try WSPlistFile.dictionary(from: currentFiles[relativePath])
    apply(&primary)
    let data = try WSPlistFile.data(from: primary)
    var payloads = [WSTweakPayload(domain: domain, relativePath: relativePath,
                                   contents: data, owner: owner)]
    guard ios27, domain == WSDomain.managedPreferences,
          let mirror = wsManagedPreferenceMirror(relativePath: relativePath) else {
        return payloads
    }
    var mirrorDict = try WSPlistFile.dictionary(from: currentFiles[mirror])
    apply(&mirrorDict)
    payloads.append(WSTweakPayload(domain: WSDomain.home, relativePath: mirror,
                                   contents: try WSPlistFile.data(from: mirrorDict),
                                   owner: (501, 501)))
    return payloads
}

// MARK: - Disable / Enable Thermal

enum WSThermalFeature {
    static let domain = WSDomain.database
    static let relativePath = "com.apple.xpc.launchd/disabled.plist"
}

/// Disable Thermal — the reference engine's daemon group
/// `thermalmonitord` ("Disrupts temperature monitoring; can cause
/// instability."). Mechanism: DatabaseDomain /
/// com.apple.xpc.launchd/disabled.plist, owner 0/0. The file is
/// written WHOLE — every allowed daemon key `false`, thermal
/// `true` — with the remembered OTA selection merged in, so
/// applying this never silently re-enables an OTA block applied
/// earlier. Reboot required.
struct WSDisableThermalFeature: WSFeature {
    let id = "disable-thermal"
    let displayName = "Disable Thermal"
    let isRisky = true
    let effectDescription =
        "Turns off the thermal monitor daemon. Thermal protection is OFF: " +
        "the phone can overheat without throttling. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: WSThermalFeature.domain, relativePath: WSThermalFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        let dict = WSDaemonState.disabledPlist(thermal: true, ota: WSDaemonState.otaOn, daemons: WSDaemonState.daemonsDisabled)
        return [WSTweakPayload(
            domain: WSThermalFeature.domain,
            relativePath: WSThermalFeature.relativePath,
            contents: try WSPlistFile.data(from: dict),
            owner: (0, 0)
        )]
    }
}

/// Enable Thermal — the reference engine's "not selected" shape:
/// the whole daemon dict with thermal `false` (and the remembered
/// OTA selection kept). Never a key delete — the reference engine
/// has no key-level delete, and with no merge base a delete guard
/// would always throw.
struct WSEnableThermalFeature: WSFeature {
    let id = "enable-thermal"
    let displayName = "Enable Thermal"
    let isRisky = false
    let effectDescription =
        "Turns the thermal monitor daemon back on. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: WSThermalFeature.domain, relativePath: WSThermalFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        let dict = WSDaemonState.disabledPlist(thermal: false, ota: WSDaemonState.otaOn, daemons: WSDaemonState.daemonsDisabled)
        return [WSTweakPayload(
            domain: WSThermalFeature.domain,
            relativePath: WSThermalFeature.relativePath,
            contents: try WSPlistFile.data(from: dict),
            owner: (0, 0)
        )]
    }
}

// MARK: - Disable Dynamic Island

/// Dynamic Island payload location, verified from Nugget
/// (leminlimez, AGPL-3.0): BasicPlistTweak
/// (FileLocation.springboard, "SBSuppressDynamicIslandCompletely"),
/// default value true, owner/group 501 — tweak_loader.py
/// (TweakID.HideDICompletely); basic_plist_locations.py:
/// "/var/Managed Preferences/mobile/com.apple.springboard.plist".
enum WSDynamicIslandFeature {
    static let domain = WSDomain.managedPreferences
    static let relativePath = "mobile/com.apple.springboard.plist"
    static let key = "SBSuppressDynamicIslandCompletely"
}

/// Disable Dynamic Island — sets SBSuppressDynamicIslandCompletely
/// on the springboard plist (primary + HomeDomain mirror on iOS 27,
/// the reference engine's `TweakCompiler.merging` rule — the same
/// shape as the other ManagedPreferencesDomain features). Payloads
/// are serialised as XML plists by wsPlistPayloads, never binary.
/// Applied through WSRestoreEngine.apply(feature:) — never the
/// legacy minimal-backup path (no al_device_udid).
struct WSDisableDynamicIslandFeature: WSFeature {
    let id = "disable-dynamic-island"
    let displayName = "Disable Dynamic Island"
    let isRisky = true
    let effectDescription =
        "Disables the Dynamic Island system completely — not just " +
        "hiding it. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        let primary = (domain: WSDynamicIslandFeature.domain,
                       relativePath: WSDynamicIslandFeature.relativePath)
        if let mirror = wsManagedPreferenceMirror(relativePath: WSDynamicIslandFeature.relativePath) {
            return [primary, (domain: WSDomain.home, relativePath: mirror)]
        }
        return [primary]
    }

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        try wsPlistPayloads(domain: WSDynamicIslandFeature.domain,
                            relativePath: WSDynamicIslandFeature.relativePath,
                            currentFiles: currentFiles, ios27: ios27, owner: (501, 501)) { dict in
            dict[WSDynamicIslandFeature.key] = true
        }
    }
}

// MARK: - Block OTA Updates

/// The OTA daemon group ("Disable OTA Update Services") from the
/// reference engine: four daemons in `disabled.plist`, owner 0/0.
/// The file is written WHOLE — every allowed daemon key `false`,
/// the four OTA labels `true` — with the remembered thermal
/// selection merged in, so applying this never silently
/// re-enables thermal applied earlier.
///
/// NOTE: this replaces the 7-key MobileAsset block (redirecting
/// the update check to the tvOS seed). That block is NOT in the
/// reference engine — it came from desktop Nugget — and the
/// user's order is a 100% port from the reference engine, whose
/// OTA mechanism is this daemon group.
enum WSOTAFeature {
    static let domain = WSDomain.database
    static let relativePath = "com.apple.xpc.launchd/disabled.plist"
}

/// Block OTA updates by disabling the OTA update service daemons.
///
/// HONEST NAMING: what is implemented here is BLOCKING OTA updates —
/// the update services never run, so no update is ever offered. It
/// is NOT a time-based delay: there is no "delay N days". A real
/// delay would be EnforcedSoftwareUpdateDelay, which needs
/// supervised mode and is a different mechanism.
struct WSBlockOTAFeature: WSFeature {
    let id = "block-ota"
    let displayName = "Block OTA Updates"
    let isRisky = true
    let effectDescription =
        "Blocks over-the-air updates: the OTA update service daemons " +
        "are disabled, so the iPhone never checks for or offers an " +
        "update. This is a BLOCK, not a time delay. Risky."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: WSOTAFeature.domain, relativePath: WSOTAFeature.relativePath)]
    }

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        let dict = WSDaemonState.disabledPlist(thermal: WSDaemonState.thermalOn, ota: true, daemons: WSDaemonState.daemonsDisabled)
        return [WSTweakPayload(
            domain: WSOTAFeature.domain,
            relativePath: WSOTAFeature.relativePath,
            contents: try WSPlistFile.data(from: dict),
            owner: (0, 0)
        )]
    }
}

// MARK: - Daemons (battery saving)

/// The Daemons feature writes the same daemon file as thermal
/// and OTA (DatabaseDomain /
/// com.apple.xpc.launchd/disabled.plist, owner 0/0), so it
/// shares their location constants' shape.
enum WSDaemonsFeatureLocation {
    static let domain = WSDomain.database
    static let relativePath = "com.apple.xpc.launchd/disabled.plist"
}

/// Daemons — per-daemon toggles (34 labels in two categories,
/// WSDaemonKeys.biggerSaving / safeSmallSaving) written into
/// `disabled.plist` to stop background daemons using battery.
/// The file is written WHOLE — all 124 keys (the 104 allowed
/// keys plus the 20 Daemons extra labels) `false`, the
/// selected daemons `true` — with the remembered thermal and
/// OTA selections merged in, so applying this never silently
/// undoes them, and their applies merge this selection back.
///
/// `disabledLabels` is the menu's current toggle state,
/// already entitlement-filtered by the menu (a non-subscriber
/// can never put a bigger-saving label in here — those
/// toggles are locked). On a successful Apply the engine
/// persists it as the remembered selection and counts the
/// bigger-saving quota when that selection changed
/// (WSRestoreEngine).
struct WSDaemonsFeature: WSFeature {
    let id = "daemons"
    let displayName = "Daemons"
    let isRisky = false
    let effectDescription =
        "Disables the selected background daemons so they stop " +
        "using battery. Requires a reboot."
    var touchedPaths: [(domain: String, relativePath: String)] {
        [(domain: WSDaemonsFeatureLocation.domain, relativePath: WSDaemonsFeatureLocation.relativePath)]
    }

    /// Labels to disable, from the menu's toggles.
    var disabledLabels: Set<String>

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        let dict = WSDaemonState.disabledPlist(
            thermal: WSDaemonState.thermalOn,
            ota: WSDaemonState.otaOn,
            daemons: disabledLabels)
        return [WSTweakPayload(
            domain: WSDaemonsFeatureLocation.domain,
            relativePath: WSDaemonsFeatureLocation.relativePath,
            contents: try WSPlistFile.data(from: dict),
            owner: (0, 0)
        )]
    }
}

// MARK: - iOS 18 Icon (WebClip)

/// One app icon: which app it opens, what it is called, which pack file.
/// The mapping is DATA, not code — it must come from a verified source.
struct WSIconMapping {
    var bundleID: String
    var displayName: String
    /// File name inside the icon pack directory, e.g. "App Icon-42.png".
    var iconFileName: String
}

/// The 2.0 pack's real layout, as inspected from the release ZIP.
enum WSIconPackLayout {
    static let releaseURL =
        "https://github.com/catwithabaloon/iOS-18-icon-pack/releases/download/2.0/iOS.18.App.Icons.by.catwithabaloon.zip"
    static let releaseSHA256 =
        "d79bc1f9f68c5a4cddc1e188d74d745d93bc4563499f2cd5762d6aabf3d182e5"
    static let numberedFileCount = 203
    /// UNVERIFIED pixel inference only — nothing in the ZIP labels these.
    static let inferredBlocks: [(name: String, range: ClosedRange<Int>)] = [
        ("Light", 1...68),
        ("Dark", 69...136),
        ("Tinted", 137...203),
    ]
    static func fileName(number: Int) -> String { "App Icon-\(number).png" }
}

enum WSWebClip {
    static let domain = WSDomain.home
    static let webClipsPath = "Library/WebClips"

    /// Build one .webclip folder (Info.plist + icon.png) as payloads.
    /// The folder name uses the SANITIZED display name ("," and "/"
    /// break the folder-name split), but the Title inside Info.plist
    /// keeps the RAW display name. hideDisplayNames ("") and
    /// asAppClips are the menu's two Cowabunga toggles.
    static func files(mapping: WSIconMapping, iconData: Data,
                      hideDisplayNames: Bool = false, asAppClips: Bool = false) throws -> [WSTweakPayload] {
        let safeName = sanitize(mapping.displayName)
        let folder = "\(webClipsPath)/Cowabunga_\(mapping.bundleID),\(safeName).webclip"
        let infoPlist = try infoPlistData(displayName: mapping.displayName, bundleID: mapping.bundleID,
                                          hideDisplayNames: hideDisplayNames, asAppClips: asAppClips)
        return [
            WSTweakPayload(domain: domain, relativePath: "\(folder)/Info.plist",
                           contents: infoPlist, owner: (501, 501)),
            WSTweakPayload(domain: domain, relativePath: "\(folder)/icon.png",
                           contents: iconData, owner: (501, 501)),
        ]
    }

    /// The 15 WebClip Info.plist keys (Cowabunga Lite). No URL key.
    static func infoPlistData(displayName: String, bundleID: String,
                              hideDisplayNames: Bool = false, asAppClips: Bool = false) throws -> Data {
        let info: [String: Any] = [
            "ApplicationBundleIdentifier": bundleID,
            "ApplicationBundleVersion": 1,
            "ClassicMode": false,
            "ConfigurationIsManaged": false,
            "ContentMode": "UIWebClipContentModeRecommended",
            "FullScreen": true,
            "IconIsPrecomposed": false,
            "IconIsScreenShotBased": false,
            "IgnoreManifestScope": false,
            "IsAppClip": asAppClips,
            "Orientations": 0,
            "ScenelessBackgroundLaunch": false,
            "Title": hideDisplayNames ? "" : displayName,
            "WebClipStatusBarStyle": "UIWebClipStatusBarStyleDefault",
            "RemovalDisallowed": false,
        ]
        do {
            return try PropertyListSerialization.data(
                fromPropertyList: info, format: .xml, options: 0)
        } catch {
            throw WSError("cannot encode WebClip Info.plist: \(error)")
        }
    }

    /// "," separates bundle ID from display name in the folder name, so
    /// display names must not contain "," or "/".
    static func sanitize(_ name: String) -> String {
        name.replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "/", with: " ")
    }
}

/// iOS 18 Icon — build WebClips for every mapping in `mappings`.
/// The caller supplies the mappings AND the icon data; the feature
/// itself invents no mapping. An empty mapping list is a no-op.
///
/// ASSET REALITY: the catwithabaloon 2.0 pack has no per-app mapping
/// (203 numbered 60×60 thumbnails, no names), so the mapping table
/// stays empty by design. The menu supplies the verified mapping
/// from the bundled Beta-pack assets (1024×1024, named by bundle ID).
struct WSIconPackFeature: WSFeature {
    let id = "ios18-icon-pack"
    let displayName = "iOS 18 Icon"
    let isRisky = false
    let effectDescription =
        "Installs iOS 18-style icons (Light / Dark / Tinted) as WebClips " +
        "on the Home Screen. Original icons move to the App Library or " +
        "a folder. Requires a verified icon→app mapping first."
    /// WebClips are new files; nothing is merged.
    var touchedPaths: [(domain: String, relativePath: String)] { [] }

    /// Mappings to install, with icon data per mapping.
    var mappings: [(mapping: WSIconMapping, iconData: Data)]
    /// The menu's two Cowabunga toggles.
    var hideDisplayNames = false
    var asAppClips = false

    func payloads(currentFiles: [String: Data], ios27: Bool) throws -> [WSTweakPayload] {
        guard !mappings.isEmpty else {
            throw WSError("no verified icon→app mapping — the 2.0 pack has no mapping; "
                + "resolve it (visual identification or the Beta pack) first")
        }
        // Deduplicate by bundle ID; later entries win.
        var byBundleID: [String: (WSIconMapping, Data)] = [:]
        for entry in mappings {
            byBundleID[entry.mapping.bundleID] = (entry.mapping, entry.iconData)
        }
        var files: [WSTweakPayload] = []
        for (_, entry) in byBundleID.sorted(by: { $0.key < $1.key }) {
            files += try WSWebClip.files(mapping: entry.0, iconData: entry.1,
                                         hideDisplayNames: hideDisplayNames, asAppClips: asAppClips)
        }
        return files
    }
}
