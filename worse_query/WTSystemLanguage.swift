// WTSystemLanguage.swift — "System" language choice (v7.0, 20 languages)
//
// Resolves the iOS system language (Locale.preferredLanguages,
// the user's ordered preference list) to the WorkTweaks
// language table that best matches it. Pure function: no
// UserDefaults, no side effects, never returns .system.
//
// Resolution order, per system tag, first match wins:
//   1. Exact full-tag match against a WTLanguage raw value
//      ("zh-HK" -> zhHK, "ms-BN" -> msBN, "en-SG" -> enSG,
//      "pt-BR" -> ptBR, ...). Tags are compared
//      case-insensitively; "-" and "_" are both accepted.
//   2. Language + script: "zh-Hant" (any region) -> zhHK
//      (Traditional), "zh-Hans" -> zhHans (Simplified).
//      This is what catches "zh-Hant-HK" / "zh-Hant-TW".
//   3. Language + region, Chinese only: "zh-TW" / "zh-MO"
//      -> zhHK, "zh-CN" / "zh-SG" / "zh-MY" -> zhHans.
//   4. Base language: "id" ("in" is the legacy alias) -> id,
//      "vi" -> vi, "ru" -> ru, "ar" -> ar, "es" -> es,
//      "fr" -> fr, "eu" -> eu, "ms" -> ms, "fa" -> fa,
//      "ro" -> ro, "ur" -> ur, "ko" -> koKP, "pt" -> ptBR,
//      "en" -> enUS.
//      - "ko" -> koKP and "pt" -> ptBR are approximations:
//        koKP is the only Korean table and ptBR the only
//        Portuguese table. "en" -> enUS is deliberate: the
//        en-SG / en-PG / en-NG tables are exact-match only,
//        so "en-GB" / "en-AU" / ... use main English.
//      - "eu" maps only on the exact tag "eu"; Basque
//        confirmed by the user 2026-12-10 as a European
//        language.
//   5. Bare "zh" (no script, no region) -> zhHans:
//      Simplified is the main Chinese table.
// Tags are tried in preferredLanguages order; a tag with no
// match is skipped and the next preference is tried. If
// nothing matches, the fallback is .enUS (English, the main
// language) — never a crash, never an empty UI.
//
// DEPENDENCY: this file uses the 11 new WTLanguage cases
// from PATCHES-B (eu, ms, msBN, enSG, fa, ro, ur, zhHK,
// enPG, enNG, koKP) and the .system case from
// PATCHES-SYSTEMLANG. Apply PATCHES-B first, then
// PATCHES-SYSTEMLANG; CI is the syntax check (no swiftc
// on this machine).

import Foundation

enum WTSystemLanguage {

    /// Resolve the system language to a concrete WorkTweaks
    /// language. Defaults to the live iOS preference list.
    /// The `preferredLanguages` parameter exists so the
    /// resolution can be unit-tested with fixed lists.
    static func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> WTLanguage {
        for tag in preferredLanguages {
            if let match = match(tag) { return match }
        }
        return .enUS
    }

    // MARK: - Private

    /// One tag -> one language, or nil when the tag has no
    /// WorkTweaks table. Never returns .system.
    private static func match(_ tag: String) -> WTLanguage? {
        let parts = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let rawLanguage = parts.first, !rawLanguage.isEmpty else { return nil }
        let language = rawLanguage.lowercased()
        // Script: the 4-letter subtag ("Hant", "Hans").
        // Region: the 2-letter (or 3-digit) subtag after it.
        var script: String?
        var region: String?
        for part in parts.dropFirst() {
            if part.count == 4, script == nil, part.allSatisfy({ $0.isLetter }) {
                script = part.capitalized
            } else if (part.count == 2 || part.count == 3), region == nil {
                region = part.uppercased()
            }
        }
        // Canonical full tag, e.g. "zh-Hant-HK", "pt-BR".
        var canonical = language
        if let script { canonical += "-\(script)" }
        if let region { canonical += "-\(region)" }

        // 1. Exact full-tag match (case-insensitive).
        for candidate in WTLanguage.allCases where candidate != .system {
            if candidate.rawValue.lowercased() == canonical.lowercased() {
                return candidate
            }
        }

        // 2. Language + script (Chinese only).
        if language == "zh" {
            if script == "Hant" { return .zhHK }
            if script == "Hans" { return .zhHans }
            // 3. Language + region (Chinese only).
            if region == "TW" || region == "MO" { return .zhHK }
            if region == "CN" || region == "SG" || region == "MY" { return .zhHans }
        }

        // 4. Base language. "in" is the legacy ISO code for
        // Indonesian (iOS now reports "id").
        switch language {
        case "id", "in": return .id
        case "vi": return .vi
        case "ru": return .ru
        case "ar": return .ar
        case "es": return .es
        case "fr": return .fr
        case "eu": return .eu
        case "ms": return .ms
        case "fa": return .fa
        case "ro": return .ro
        case "ur": return .ur
        case "ko": return .koKP
        case "pt": return .ptBR
        case "en": return .enUS
        case "zh": return .zhHans
        default: return nil
        }
    }
}
