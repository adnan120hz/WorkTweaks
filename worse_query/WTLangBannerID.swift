import Foundation

// MARK: - Banner + Supported-via-hotd0g strings (2026-12-12, updated 2026-12-13)
//
// Indonesian additions for the Sandbox support label and the
// iOS 27.3 beta 2 / beta 3 / RC status label (SupportInfo.swift,
// SandboxView.swift, SharedUI.swift SupportedReleaseRow).
// 2026-12-13: the label changed from "Potential Supported" to
// "Supported via hotd0g" — Status Bar customization now runs
// on those builds through the hotd0g grant (iOS 17–27.3 RC),
// partial restore runs and WorkFile App Data may work, while
// the Tweaks menu stays locked (worse_query patched there and
// not routed through hotd0g). The old English keys are kept
// below with updated Indonesian values because SharedUI.swift
// still emits "Potential Supported — Partial Restore, App Data
// May Work" for those rows; its English text needs the same
// update in SharedUI (owned by the parallel glow/animation
// worker this round — flagged in the handoff).
//
// English is the lookup key, as everywhere in WTStrings; the
// other 18 non-English languages fall back to English until
// translated (tr() returns the key when missing — WTLang.swift).
// Merged into the Indonesian table in WTStrings.table
// (newStringsBannerID). No project.pbxproj change needed
// (synchronized root group).

extension WTStrings {
    static let newStringsBannerID: [String: String] = [
        "Supported via hotd0g": "Didukung via hotd0g",
        "Supported via hotd0g — Status Bar, Partial Restore; Tweaks Locked": "Didukung via hotd0g — Status Bar, Partial Restore; Tweaks Terkunci",
        "Supported via hotd0g: iOS 27.3 beta 2, beta 3 and RC — Status Bar via hotd0g, partial restore; Tweaks locked": "Didukung via hotd0g: iOS 27.3 beta 2, beta 3, dan RC — Status Bar via hotd0g, partial restore; Tweaks terkunci",
        "Partially Supported: iOS 17, 18 and 26 — App Data, Airlift & Status Bar via hotd0g": "Didukung Sebagian: iOS 17, 18, dan 26 — App Data, Airlift & Status Bar via hotd0g",
        "Full support: iOS 27.0 beta 1–27.3 beta 1": "Dukungan penuh: iOS 27.0 beta 1–27.3 beta 1",
        // Legacy keys still emitted elsewhere; values updated to
        // the 2026-12-13 meaning so Indonesian never shows the
        // stale "potential" wording.
        "Potential Supported": "Didukung via hotd0g",
        "Potential Supported iOS • %@": "Didukung via hotd0g iOS • %@",
        "Potential Supported — Partial Restore, App Data May Work": "Didukung via hotd0g — Status Bar, Partial Restore; Tweaks Terkunci",
        "Partially Supported: iOS 17, 18 and 26 — App Data & Airlift": "Didukung Sebagian: iOS 17, 18, dan 26 — App Data, Airlift & Status Bar via hotd0g",
        "Potential Supported: iOS 27.3 beta 2, beta 3 and RC — partial restore, App Data may work": "Didukung via hotd0g: iOS 27.3 beta 2, beta 3, dan RC — Status Bar via hotd0g, partial restore; Tweaks terkunci",
        // License & Credits copy updated 2026-12-13.
        "The sandbox escape behind Status Bar customization (VoiceShortcuts bookmark scope grant), supporting iOS 17 to 27.3 RC — including versions where worse_query is patched.": "Sandbox escape di balik kustomisasi Status Bar (grant scope bookmark VoiceShortcuts), mendukung iOS 17 sampai 27.3 RC — termasuk versi tempat worse_query sudah di-patch.",
        "WorkTweaks only opens on the builds listed above: the app checks your device's build at launch, and any other build gets the \"not supported\" screen instead of the app. On iOS 17, iOS 18 and iOS 26 support is partial (App Data, Airlift and Status Bar via hotd0g). On iOS 27.3 beta 2, beta 3 and RC, Status Bar is supported via hotd0g and partial restore runs, but the Tweaks menu stays locked because worse_query is patched there. Developed and tested on iOS 27.0.1 (24A446).": "WorkTweaks hanya terbuka di build yang terdaftar di atas: aplikasi mengecek build perangkatmu saat dibuka, dan build lain akan mendapat layar \"not supported\" sebagai gantinya. Di iOS 17, iOS 18, dan iOS 26 dukungannya sebagian (App Data, Airlift, dan Status Bar via hotd0g). Di iOS 27.3 beta 2, beta 3, dan RC, Status Bar didukung via hotd0g dan partial restore bisa jalan, tapi menu Tweaks tetap terkunci karena worse_query sudah di-patch di sana. Dikembangkan dan diuji di iOS 27.0.1 (24A446).",
    ]
}
