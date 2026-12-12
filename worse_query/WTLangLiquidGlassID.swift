import Foundation

// MARK: - Liquid Glass toggle strings (Indonesian)
//
// Toggle in Sandbox settings (SandboxView.swift) that turns
// the Liquid Glass card surface off. English needs no table
// — the key is the string; this dict carries the Indonesian
// values, merged into the "id" table in WTLang.swift (same
// pattern as newStringsWorkFileID). Other languages fall
// back to English until translated.

extension WTStrings {
    static let newStringsLiquidGlassID: [String: String] = [
        "Liquid Glass": "Liquid Glass",
        "Turn off to use plain solid cards instead of Liquid Glass.": "Matikan untuk memakai kartu polos solid sebagai ganti Liquid Glass.",
    ]
}
