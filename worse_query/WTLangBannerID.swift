import Foundation

// MARK: - Banner + Potential Supported strings (2026-12-12)
//
// Indonesian additions for the slideable Sandbox banner
// (SandboxView.swift) and the "Potential Supported" status
// label for iOS 27.3 beta 2 / beta 3 / RC (SupportInfo.swift,
// SharedUI.swift SupportedReleaseRow). English is the lookup
// key, as everywhere in WTStrings; the other 18 non-English
// languages fall back to English until translated
// (tr() returns the key when missing — WTLang.swift).
//
// REGISTRATION (coordinator): merge this dict into the
// Indonesian table in WTStrings.table, new wins on overlap,
// e.g.:
//   "id": id.merging(newStringsID) { _, new in new }
//       .merging(newStrings2ID) { _, new in new }
//       ...
//       .merging(newStringsBannerID) { _, new in new },
// No project.pbxproj change needed (synchronized root group).

extension WTStrings {
    static let newStringsBannerID: [String: String] = [
        "Potential Supported": "Berpotensi Didukung",
        "Potential Supported iOS • %@": "Berpotensi Didukung iOS • %@",
        "Potential Supported — Partial Restore, App Data May Work": "Berpotensi Didukung — Partial Restore, App Data Mungkin Bisa Bekerja",
        "Full support: iOS 27.0 beta 1–27.3 beta 1": "Dukungan penuh: iOS 27.0 beta 1–27.3 beta 1",
        "Partially Supported: iOS 17, 18 and 26 — App Data & Airlift": "Didukung Sebagian: iOS 17, 18, dan 26 — App Data & Airlift",
        "Potential Supported: iOS 27.3 beta 2, beta 3 and RC — partial restore, App Data may work": "Berpotensi Didukung: iOS 27.3 beta 2, beta 3, dan RC — partial restore, App Data mungkin bisa bekerja",
    ]
}
