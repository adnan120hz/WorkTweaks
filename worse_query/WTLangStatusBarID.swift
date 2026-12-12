import Foundation

// MARK: - Status Bar customization via hotd0g strings (Indonesian)
//
// Separate Status Bar menu in Sandbox (WTStatusBarView.swift,
// not in Tweaks). Status-bar customization — carrier name,
// service badge, signal bars, network label, hide icons,
// battery percentage — live via hotd0g on iOS 17–27.3 RC
// (user order + correction 2026-12-13; this is NOT the silent
// icon, whose manual guide stays in Tweaks only).
//
// Most option labels reuse the v6.1 Status Bar strings already
// translated in WTLang.swift / WTLang20.swift (Custom Carrier
// Name, Signal Bars, Network Type Label, Hide Status Bar
// Icons, Battery Percentage, Apply Status Bar, …). This dict
// carries only the new copy, merged into the "id" table in
// WTLang.swift (same pattern as newStringsLiquidGlassID).
// English needs no table — the key is the string. Other
// languages fall back to English for the new strings until
// translated.

extension WTStrings {
    static let newStringsStatusBarID: [String: String] = [
        "Customize the Status Bar: carrier name, service badge, signal bars, network label, hidden icons, battery percentage and clock text.": "Kustomisasi Status Bar: nama operator, badge layanan, bar sinyal, label jaringan, ikon tersembunyi, persentase baterai, dan teks jam.",
        "Supports iOS 17 to 27.3 RC via hotd0g. This is separate from the Tweaks menu. A backup of the originals is made first, and every write is verified. Respring or restart to see the change.": "Mendukung iOS 17 sampai 27.3 RC via hotd0g. Ini terpisah dari menu Tweaks. Backup file aslinya dibuat dulu, dan setiap penulisan diverifikasi. Respring atau restart untuk melihat perubahannya.",
        "This iOS version is outside the hotd0g range (iOS 17 to 27.3 RC), so Status Bar customization is not available here.": "Versi iOS ini di luar rentang hotd0g (iOS 17 sampai 27.3 RC), jadi kustomisasi Status Bar tidak tersedia di sini.",
        "Service badge (Primary)": "Badge layanan (Utama)",
        "Service badge (Secondary)": "Badge layanan (Sekunder)",
        "Service badge (max 8)": "Badge layanan (maks 8)",
        "Secondary service badge (max 8)": "Badge layanan sekunder (maks 8)",
        "Badge, signal bars and network label are stored on the same entry as the carrier name, so they need that line's carrier name turned on too.": "Badge, bar sinyal, dan label jaringan disimpan di entri yang sama dengan nama operator, jadi nama operator jalur itu harus diaktifkan juga.",
        "Don't change": "Jangan diubah",
        "Show": "Tampilkan",
        "Hide": "Sembunyikan",
        "Remove Status Bar": "Hapus Status Bar",
        "Remove restores the backed-up originals. If the hotd0g token is not read-write, Apply refuses and says so in the Log instead of claiming success.": "Hapus akan memulihkan file asli dari backup. Kalau token hotd0g tidak read-write, Terapkan akan menolak dan mengatakannya di Log, bukan mengaku berhasil.",
        "Checking status…": "Mengecek status…",
        "Status Bar: unknown": "Status Bar: tidak diketahui",
        "Overrides: present": "Override: ada",
        "Overrides: none": "Override: tidak ada",
        "Battery percentage: on": "Persentase baterai: aktif",
        "Battery percentage: off": "Persentase baterai: nonaktif",
        "Status Bar": "Status Bar",
        "Status Bar Updated": "Status Bar Diperbarui",
        "SpringBoard reads the Status Bar archive when it starts — respring now to see the change.": "SpringBoard membaca arsip Status Bar saat mulai — respring sekarang untuk melihat perubahannya.",
        "Carrier in archive: %@": "Operator di arsip: %@",
        "Clock Text": "Teks Jam",
        "Custom clock text": "Teks jam kustom",
        "Clock text (max 64)": "Teks jam (maks 64)",
        "Replaces the status bar clock with your text or emoji. Written to the classic statusBarOverrides file and merged with any existing overrides, on iOS 17 to 27.3 RC. Remove clears only the clock flag.": "Mengganti jam di status bar dengan teks atau emoji kamu. Ditulis ke file klasik statusBarOverrides dan digabung dengan override yang sudah ada, di iOS 17 sampai 27.3 RC. Hapus hanya membersihkan flag jam-nya.",
        "Clock: %@": "Jam: %@",
        "Hide WiFi icon": "Sembunyikan ikon WiFi",
        "Hide Cellular (signal + carrier)": "Sembunyikan Seluler (sinyal + operator)",
        "Hide Status Bar (all items)": "Sembunyikan Status Bar (semua item)",
        "WiFi, Cellular and Status Bar hide through the classic statusBarOverrides item overrides. There is no whole-bar switch, so Hide Status Bar hides every known item (clock, signal, carrier, WiFi, battery and the rest). Turning a hide off takes effect on Remove. Partial — some icons may still show.": "WiFi, Seluler, dan Status Bar disembunyikan lewat override item klasik statusBarOverrides. Tidak ada saklar satu bar penuh, jadi Sembunyikan Status Bar menyembunyikan semua item yang dikenal (jam, sinyal, operator, WiFi, baterai, dan lainnya). Mematikan hide berlaku saat Hapus. Sebagian — beberapa ikon mungkin masih tampil.",
        "Hidden items: %d": "Item tersembunyi: %d",
    ]
}
