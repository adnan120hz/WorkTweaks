import Foundation

// MARK: - Status Bar customization via hotd0g strings (Indonesian)
//
// Separate Status Bar menu in Sandbox (WTStatusBarView.swift,
// not in Tweaks). Backend is the Facet system (huamidev):
// archive-only on iOS >= 27, classic struct below; Apply
// auto-resprings, Remove deletes the override files and on
// iOS >= 27 needs an immediate reboot without respringing.
// The requirements card (iCloud Drive sync ON + paid
// developer certificate + bundle ID == certificate App ID +
// Siri entitlement) always shows in the menu itself.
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
        "Supports iOS 17 to 27.3 RC via hotd0g. This is separate from the Tweaks menu. A backup of the originals is made first, and every write is verified. Apply resprings automatically to show the change.": "Mendukung iOS 17 sampai 27.3 RC via hotd0g. Ini terpisah dari menu Tweaks. Backup file aslinya dibuat dulu, dan setiap penulisan diverifikasi. Apply langsung respring otomatis untuk melihat perubahannya.",
        "This iOS version is outside the hotd0g range (iOS 17 to 27.3 RC), so Status Bar customization is not available here.": "Versi iOS ini di luar rentang hotd0g (iOS 17 sampai 27.3 RC), jadi kustomisasi Status Bar tidak tersedia di sini.",
        "Requirements": "Syarat",
        "Status Bar needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement. Without these, Apply may write the file but the status bar will not change.": "Status Bar butuh: sinkronisasi iCloud Drive AKTIF (Pengaturan > nama kamu > iCloud > Drive), sertifikat developer berbayar, bundle ID aplikasi sama dengan App ID sertifikat, dan entitlement Siri. Tanpa itu, Apply mungkin tetap menulis file tapi status bar tidak akan berubah.",
        "This menu always opens. The check below shows what the app can verify; a paid certificate and the iCloud Drive sync switch cannot be read by the app, so check those yourself.": "Menu ini selalu bisa dibuka. Cek di bawah menunjukkan yang bisa diverifikasi aplikasi; sertifikat berbayar dan saklar sinkronisasi iCloud Drive tidak bisa dibaca aplikasi, jadi cek sendiri ya.",
        "yes": "ya",
        "no": "tidak",
        "unknown": "tidak diketahui",
        "Bundle ID matches certificate: %@": "Bundle ID cocok dengan sertifikat: %@",
        "Siri entitlement: %@": "Entitlement Siri: %@",
        "iCloud account signed in: %@": "Akun iCloud masuk: %@",
        "Bundle ID: %@": "Bundle ID: %@",
        "Certificate App ID: %@": "App ID sertifikat: %@",
        "Service badge (Primary)": "Badge layanan (Utama)",
        "Service badge (Secondary)": "Badge layanan (Sekunder)",
        "Service badge (max 8)": "Badge layanan (maks 8)",
        "Secondary service badge (max 8)": "Badge layanan sekunder (maks 8)",
        "Badge, signal bars and network label can also apply without a carrier name. A line with no bars or network choice uses the defaults: 4 bars and 5G.": "Badge, bar sinyal, dan label jaringan juga bisa diterapkan tanpa nama operator. Jalur tanpa pilihan bar atau jaringan memakai bawaan: 4 bar dan 5G.",
        "Wi-Fi bars": "Bar Wi-Fi",
        "Wi-Fi bars: %d": "Bar Wi-Fi: %d",
        "Sets how many bars are drawn. Static — it does not follow the real signal. Wi-Fi bars apply on iOS 27 and above.": "Mengatur berapa bar yang digambar. Statis — tidak mengikuti sinyal asli. Bar Wi-Fi berlaku di iOS 27 ke atas.",
        "Hide Rotation Lock icon": "Sembunyikan ikon Kunci Rotasi",
        "Hide Silent Bell icon": "Sembunyikan ikon Lonceng Senyap",
        "Hide Focus icon": "Sembunyikan ikon Fokus",
        "Hide Bluetooth icon": "Sembunyikan ikon Bluetooth",
        "Hide WiFi icon": "Sembunyikan ikon WiFi",
        "Hide Cellular (signal + carrier)": "Sembunyikan Seluler (sinyal + operator)",
        "Hide Battery icon": "Sembunyikan ikon Baterai",
        "Hide Clock": "Sembunyikan Jam",
        "Hide Status Bar (all items)": "Sembunyikan Status Bar (semua item)",
        "On iOS 27 and above, icons hide through disabled archive entries. Hide WiFi, Cellular, Battery and Clock use the same method but are not proven on a device yet. There is no whole-bar switch, so Hide Status Bar disables every known item. A hide wins over the same item's override.": "Di iOS 27 ke atas, ikon disembunyikan lewat entri arsip yang dinonaktifkan. Sembunyikan WiFi, Seluler, Baterai, dan Jam memakai cara yang sama tapi belum terbukti di perangkat. Tidak ada saklar satu bar penuh, jadi Sembunyikan Status Bar menonaktifkan semua item yang dikenal. Hide menang atas override item yang sama.",
        "Below iOS 27 only WiFi, Cellular and Hide Status Bar apply, through the classic item overrides. Partial — some icons may still show.": "Di bawah iOS 27 hanya WiFi, Seluler, dan Sembunyikan Status Bar yang berlaku, lewat override item klasik. Sebagian — beberapa ikon mungkin masih tampil.",
        "Don't change": "Jangan diubah",
        "Show": "Tampilkan",
        "Hide": "Sembunyikan",
        "Shown battery percentage": "Persentase baterai yang ditampilkan",
        "Battery value: %d": "Nilai baterai: %d",
        "Show/Hide sets SBShowBatteryPercentage in com.apple.springboard.plist. The shown value replaces the battery percentage on iOS 27 and above. Static — it does not follow the real battery.": "Tampilkan/Sembunyikan mengatur SBShowBatteryPercentage di com.apple.springboard.plist. Nilai yang ditampilkan mengganti persentase baterai di iOS 27 ke atas. Statis — tidak mengikuti baterai asli.",
        "Remove Status Bar": "Hapus Status Bar",
        "Apply resprings automatically. Remove deletes the override files — on iOS 27 and above, reboot immediately after Remove and do not respring, or the old override comes back. If the hotd0g token is not read-write, Apply refuses and says so in the Log instead of claiming success.": "Apply langsung respring otomatis. Hapus akan menghapus file override — di iOS 27 ke atas, langsung reboot setelah Hapus dan jangan respring, atau override lama akan kembali. Kalau token hotd0g tidak read-write, Terapkan akan menolak dan mengatakannya di Log, bukan mengaku berhasil.",
        "Reboot now — do not respring": "Reboot sekarang — jangan respring",
        "Status Bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd.": "Arsip Status Bar sudah dihapus. Langsung reboot perangkat kamu tanpa respring — respring membuat SpringBoard menulis override lama kembali dari systemstatusd.",
        "Checking status…": "Mengecek status…",
        "Status Bar: unknown": "Status Bar: tidak diketahui",
        "Overrides: present": "Override: ada",
        "Overrides: none": "Override: tidak ada",
        "Battery percentage: on": "Persentase baterai: aktif",
        "Battery percentage: off": "Persentase baterai: nonaktif",
        "Status Bar": "Status Bar",
        "Respringing…": "Respring…",
        "Carrier in archive: %@": "Operator di arsip: %@",
        "Clock Text": "Teks Jam",
        "Custom clock text": "Teks jam kustom",
        "Clock text (max 64)": "Teks jam (maks 64)",
        "Replaces the status bar clock with your text or emoji. On iOS 27 and above it is written to the archive; below iOS 27 to the classic file. Hide Clock wins over this text.": "Mengganti jam di status bar dengan teks atau emoji kamu. Di iOS 27 ke atas ditulis ke arsip; di bawah iOS 27 ke file klasik. Sembunyikan Jam menang atas teks ini.",
        "Clock: %@": "Jam: %@",
        "Hidden items: %d": "Item tersembunyi: %d",
    ]
}

// MARK: - Introducing hotd0g requirements (2026-12-13)
//
// Indonesian for the WelcomeView Features-page Status Bar
// row + requirements card and the new credit rows. Merged
// into the "id" table in WTLang.swift; other languages
// fall back to English.

extension WTStrings {
    static let newStringsIntroHotd0gID: [String: String] = [
        "Custom carrier, clock, bars and hidden icons — requires iCloud Drive Sync ON and a paid developer certificate.":
            "Carrier, jam, sinyal, dan ikon tersembunyi kustom — wajib Sync iCloud Drive NYALA dan sertifikat developer berbayar.",
        "Status Bar & iOS 18 Icon — Requirements":
            "Status Bar & iOS 18 Icon — Syarat",
        "These features use the hotd0g escape. They require iCloud Drive Sync turned ON (Settings → your name → iCloud → iCloud Drive → Sync this iPhone) and the app signed with a paid developer certificate whose bundle ID matches the app. With a free certificate, or iCloud Drive off, they will not work.":
            "Fitur ini memakai escape hotd0g. Wajib Sync iCloud Drive NYALA (Settings → nama kamu → iCloud → iCloud Drive → Sync this iPhone) dan aplikasi ditandatangani sertifikat developer berbayar yang bundle ID-nya sama dengan aplikasi. Pakai sertifikat gratis, atau iCloud Drive mati, fitur ini tidak akan jalan.",
        "The Status Bar system: the StatusBarOverrides archive encoding and hotd0g grant flow behind Status Bar customization and the iOS 18 Icon delivery.":
            "Sistem Status Bar: encoding archive StatusBarOverrides dan alur grant hotd0g di balik kustomisasi Status Bar dan pengiriman iOS 18 Icon.",
        "The Status Bar system: archive encoding and hotd0g grant flow.":
            "Sistem Status Bar: encoding archive dan alur grant hotd0g.",
        "Told us the missing requirement: iCloud Drive Sync must be ON for the hotd0g Status Bar features to work.":
            "Memberi tahu syarat yang hilang: Sync iCloud Drive wajib NYALA agar fitur Status Bar hotd0g bisa jalan.",
        "Told us iCloud Drive Sync must be ON for the hotd0g Status Bar features.":
            "Memberi tahu Sync iCloud Drive wajib NYALA untuk fitur Status Bar hotd0g.",
        "The sandbox escape behind Status Bar customization and iOS 18 Icon delivery.":
            "Sandbox escape di balik kustomisasi Status Bar dan pengiriman iOS 18 Icon.",
    ]
}
