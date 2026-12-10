// PREIconPackFeature.swift — PartialRestoreEngine
//
// iOS 18 Icon — install iOS 18-style icons as WebClips (Custom Icons).
//
// Mechanism (WebClip Info.plist keys verified from Cowabunga Lite's
// ThemingManager.makeInfoPlist — 15 keys, no URL key, targeting through
// ApplicationBundleIdentifier):
//   ApplicationBundleIdentifier, ApplicationBundleVersion (=1),
//   ClassicMode, ConfigurationIsManaged, ContentMode
//   ("UIWebClipContentModeRecommended"), FullScreen, IconIsPrecomposed,
//   IconIsScreenShotBased, IgnoreManifestScope, IsAppClip, Orientations
//   (=0), ScenelessBackgroundLaunch, Title, WebClipStatusBarStyle
//   ("UIWebClipStatusBarStyleDefault"), RemovalDisallowed.
// Folder: "Cowabunga_<bundleID>,<displayName>.webclip" under
//   HomeDomain / Library/WebClips/, containing Info.plist + icon.png.
// icon.png is used AS-IS, never resized. Display names are sanitized
// ("," and "/" become a space) because "," separates the bundle ID from
// the display name in the folder name. Later entries win on duplicate
// bundle IDs.
//
// ASSET REALITY — read this before expecting feature 5 to work:
// The catwithabaloon release 2.0 ZIP (iOS.18.App.Icons.by.catwithabaloon.zip,
// 1,019,567 bytes, SHA-256 d79bc1f9f68c5a4cddc1e188d74d745d93bc4563499f2cd5762d6aabf3d182e5)
// does NOT contain what the brief assumed:
//   - NO Light/ / Dark/ / Tinted/ folders; NO Dark/phone.png; NO names.
//   - 203 files are numbered "App Icon-1.png" … "App Icon-203.png"
//     plus 3 extras, flat in one folder, with NO per-app mapping.
//   - 204 of the 206 PNGs are 60x60 THUMBNAILS, not 1024x1024 icons
//     (only one file is 1024x1024). They cannot be used as-is at icon
//     resolution without upscaling.
//   - The 68/68/67 split is only an UNVERIFIED pixel inference
//     (#1–68 light, #69–136 dark, #137–203 tinted); nothing labels it.
// Consequence: the WebClip mechanism below is complete, but the
// number→app MAPPING is empty by design. No mapping is invented.
// Feature 5 is device-testable only after the mapping is resolved —
// either by visually identifying the 203 thumbnails, or by using the
// Beta pack (files named by bundle ID at 1024x1024) as the icon source.
// The original icons are hidden to the App Library or a folder; the
// WebClips replace them on the Home Screen. NOT via MobileGestalt:
// on stock iOS 27 built-in icons cannot be replaced (they live in the
// signed app bundle; there is no classic-icon toggle).

import Foundation

/// One app icon: which app it opens, what it is called, which pack file.
/// The mapping is DATA, not code — it must come from a verified source.
struct PREIconMapping {
    var bundleID: String
    var displayName: String
    /// File name inside the icon pack directory, e.g. "App Icon-42.png".
    var iconFileName: String
}

/// The 2.0 pack's real layout, as inspected from the release ZIP.
enum PREIconPackLayout {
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

enum PREWebClip {
    static let domain = PREDomain.home
    static let webClipsPath = "Library/WebClips"

    /// Build one .webclip folder (Info.plist + icon.png) as backup files.
    /// WorkTweaks port adaptation: the folder name uses the SANITIZED
    /// display name ("," and "/" break the folder-name split), but the
    /// Title inside Info.plist keeps the RAW display name — exactly like
    /// WorkTweaks' own WebClipIconPack.infoPlistData. hideDisplayNames
    /// ("") and asAppClips are the menu's two Cowabunga toggles.
    static func files(mapping: PREIconMapping, iconData: Data,
                      hideDisplayNames: Bool = false, asAppClips: Bool = false) throws -> [PREBackupFile] {
        let safeName = sanitize(mapping.displayName)
        let folder = "\(webClipsPath)/Cowabunga_\(mapping.bundleID),\(safeName).webclip"
        let infoPlist = try infoPlistData(displayName: mapping.displayName, bundleID: mapping.bundleID,
                                          hideDisplayNames: hideDisplayNames, asAppClips: asAppClips)
        return [
            PREBackupFile(domain: domain, relativePath: "\(folder)/Info.plist",
                          data: infoPlist, userID: 501, groupID: 501, mode: 0o100644),
            PREBackupFile(domain: domain, relativePath: "\(folder)/icon.png",
                          data: iconData, userID: 501, groupID: 501, mode: 0o100644),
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
            throw PREError.backupBuildFailed("cannot encode WebClip Info.plist: \(error)")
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
struct PREIconPackFeature: PREFeature {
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
    var mappings: [(mapping: PREIconMapping, iconData: Data)]
    /// The menu's two Cowabunga toggles. WorkTweaks port adaptation:
    /// the standalone engine has no toggles; WorkTweaks' icon-pack
    /// menu does ("Hide Display Names", "As App Clips").
    var hideDisplayNames = false
    var asAppClips = false

    func payloads(currentFiles: [String: Data]) throws -> [PREBackupFile] {
        guard !mappings.isEmpty else {
            throw PREError.featureNotApplicable(
                "no verified icon→app mapping — the 2.0 pack has no mapping; " +
                "resolve it (visual identification or the Beta pack) first")
        }
        // Deduplicate by bundle ID; later entries win.
        var byBundleID: [String: (PREIconMapping, Data)] = [:]
        for entry in mappings {
            byBundleID[entry.mapping.bundleID] = (entry.mapping, entry.iconData)
        }
        var files: [PREBackupFile] = []
        for (_, entry) in byBundleID.sorted(by: { $0.key < $1.key }) {
            files += try PREWebClip.files(mapping: entry.0, iconData: entry.1,
                                          hideDisplayNames: hideDisplayNames, asAppClips: asAppClips)
        }
        return files
    }
}
