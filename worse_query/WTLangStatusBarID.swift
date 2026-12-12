import Foundation

// MARK: - Status Bar silent icon via hotd0g strings (Indonesian)
//
// Apply/Remove section of SilentIconGuideCard
// (MobileGestaltPlistView.swift), shown only when the
// wt.hotd0gEnabled flag is on. English needs no table — the
// key is the string; this dict carries the Indonesian values,
// merged into the "id" table in WTLang.swift (same pattern as
// newStringsLiquidGlassID). Other languages fall back to
// English until translated. The manual guide steps stay
// English by the user's order (plist editor rule).

extension WTStrings {
    static let newStringsStatusBarID: [String: String] = [
        "Apply via hotd0g": "Terapkan via hotd0g",
        "Remove via hotd0g": "Hapus via hotd0g",
        "hotd0g is on: apply the silent icon automatically instead of editing line 101 by hand. A backup is made first. Restart required.": "hotd0g aktif: terapkan ikon silent otomatis tanpa edit line 101 manual. Backup dibuat dulu. Perlu restart.",
        "Checking status…": "Mengecek status…",
        "Silent icon: on": "Ikon silent: aktif",
        "Silent icon: off": "Ikon silent: nonaktif",
        "Silent icon: unknown": "Ikon silent: tidak diketahui",
    ]
}
