// IconPackCredit.swift
//
// Credit, description and license notice for the iOS 18 icon pack feature.
// Text only — no UI. The strings here are the English source strings,
// shown through `wtLang.tr(...)`. Delivery changed 2026-12-13: the
// WebClips are written directly through a hotd0g / Facet grant, no
// longer through a partial restore, so no description may claim a
// restore. Requirements (iCloud Drive sync on, paid developer
// certificate with matching bundle ID, Siri entitlement) are stated
// in the menu itself (IconPackWarningCard) and in the Log.
//
// Source: catwithabaloon/iOS-18-icon-pack
// https://github.com/catwithabaloon/iOS-18-icon-pack
//
// The icons are bundled from the pack's Beta release
// (IOS.18.Icons.Light.zip): 35 PNGs named by bundle ID at 1024x1024
// (com.apple.camera.png was 1024x1021 and was padded to square — see
// BUILD-NOTES-ICONPACK.md §2). The pack's 2.0 release (60x60 numbered
// PNGs, no app mapping) is NOT bundled.
//
// Honest provenance note: the artwork itself is Apple's. The author
// extracted the icons from a jailbroken iPhone 13 with Filza and
// redistributes them under GPL-3.0. WorkTweaks is AGPL-3.0; GPLv3 §13
// permits combining GPL-3.0 code/material into an AGPL-3.0 work, which
// is the same combination already used for the other GPL components
// (worse_query, iOS-18-icon-pack) credited in License & Credits.

import Foundation

/// Credit + description + license text for the iOS 18 icon pack.
/// All strings are plain English source strings. UI code must pass them
/// through `wtLang.tr(...)` (see BUILD-NOTES-ICONPACK.md §6 for the exact
/// keys) — do NOT display these raw strings in the UI.
enum IconPackCredit {

    /// Short credit line, shown in the icon-pack menu and in License & Credits.
    static let creditLine =
        "iOS 18 icon pack — by catwithabaloon"

    /// Author / source link.
    static let authorURL = "https://github.com/catwithabaloon/iOS-18-icon-pack"

    /// License of the icon pack.
    static let license = "GPL-3.0"

    /// One-line description of the feature for the menu.
    static let featureDescription =
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks."

    /// Longer description shown at the top of the icon-pack menu.
    static let menuDescription =
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen. Your original apps stay installed — the bookmarks open the same apps with the new icons."

    /// Honest provenance note, shown under the description.
    static let provenanceNote =
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license."

    /// License line for LicenseView.swift (see PATCHES-ICONPACK.md §1).
    static let licenseLine =
        "iOS 18 icon pack — catwithabaloon — GPL-3.0"

    /// Subscribers-only message for the menu lock card and the
    /// Apply-button guard (Plus/Pro replaced Premium).
    static let premiumOnlyMessage = "The iOS 18 icon pack is for subscribers only — there is no free use."

    /// Full credit block for License & Credits (title + detail).
    static let licenseDetail =
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0."
}
