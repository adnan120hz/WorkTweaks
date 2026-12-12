import Foundation

// MARK: - Status Bar silent icon via hotd0g strings (Indonesian)
//
// Separate Status Bar menu in Sandbox (WTStatusBarView.swift,
// not in Tweaks — user correction 2026-12-13). Apply/Remove
// show only when the wt.hotd0gEnabled flag is on. English needs no table — the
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
        "Status Bar": "Status Bar",
        "Add the silent icon to the Status Bar automatically via hotd0g.": "Tambahkan ikon silent ke Status Bar otomatis via hotd0g.",
        "This is separate from the Tweaks menu. It makes the same one-character MobileGestalt change as the manual silent icon guide, but writes it through the hotd0g grant, which is prepared for iOS 27.3 where the old escape is patched.": "Ini terpisah dari menu Tweaks. Perubahannya sama seperti panduan ikon silent manual (satu karakter di MobileGestalt), tapi ditulis lewat grant hotd0g yang disiapkan untuk iOS 27.3, tempat escape lama sudah di-patch.",
        "Not enabled yet. This feature is prepared for iOS 27.3 and stays off until the hotd0g write path is proven on a device. The manual silent icon guide in Tweaks still works.": "Belum diaktifkan. Fitur ini disiapkan untuk iOS 27.3 dan tetap mati sampai jalur tulis hotd0g terbukti di device. Panduan ikon silent manual di Tweaks tetap bisa dipakai.",
    ]
}
