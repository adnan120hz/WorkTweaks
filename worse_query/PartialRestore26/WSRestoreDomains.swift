// WSRestoreDomains.swift — WorkTweaks
//
// The domain gate for the iOS 27 partial restore, ported from the
// WorkSlop package's IOS27PartialRestore.validate.
//
// A partial restore writes files in place — it must never be handed
// a domain whose restore replaces a whole subtree on the device, or
// a domain the tweak compiler never emits. Refuse by default.

import Foundation

enum WSRestoreDomains {
    /// From the firmware's own `Domains.plist` remove-on-restore
    /// lists: `CameraRollDomain` removes `Media/Photos` (plus
    /// PhotoData caches / sharing / Sync subtrees) on restore,
    /// `HealthDomain` removes the whole `Health` subtree, and
    /// `MediaDomain` is in the same remove-list family. Restoring
    /// any of them is subtree replacement, not a file write.
    static let bannedDomains: Set<String> = [
        "CameraRollDomain",
        "MediaDomain",
        "HealthDomain",
    ]

    /// The domains the feature payloads actually use, and the only
    /// domains this method will restore: `ManagedPreferencesDomain`
    /// (supervision, OTA), `HomeDomain` (WebClip, mirrors),
    /// `DatabaseDomain` (daemon `disabled.plist`), and the
    /// configuration-profiles shared container.
    static let allowedDomains: Set<String> = [
        "ManagedPreferencesDomain",
        "HomeDomain",
        "DatabaseDomain",
        "SysSharedContainerDomain-systemgroup.com.apple.configurationprofiles",
    ]

    /// Refuse a payload set this method must not restore. Throws
    /// naming the domain and the payload, so the Log says exactly
    /// which file was refused. Checks, in order: the three-name ban
    /// (defence in depth, own message), the PosterBoard refusal,
    /// then the whitelist — an unknown domain is refused by default.
    static func validate(_ payloads: [WSTweakPayload]) throws {
        for payload in payloads {
            if bannedDomains.contains(payload.domain) {
                throw WSError(
                    "partial restore refuses \(payload.domain)/\(payload.normalizedRelativePath): "
                    + "\(payload.domain) is banned — restoring it replaces a whole "
                    + "subtree on the device (its firmware remove-on-restore list), "
                    + "it does not just write this file.")
            }
            if payload.domain.hasPrefix("AppDomain-") {
                throw WSError(
                    "partial restore refuses \(payload.domain)/\(payload.normalizedRelativePath): "
                    + "\(payload.domain) is a PosterBoard payload, and PosterBoard "
                    + "on top of an MBDB branch on an iOS 27 device is unproven.")
            }
            if !allowedDomains.contains(payload.domain) {
                throw WSError(
                    "partial restore refuses \(payload.domain)/\(payload.normalizedRelativePath): "
                    + "\(payload.domain) is not a domain this method restores, "
                    + "so it cannot vouch for what restoring it would do.")
            }
        }
    }
}
