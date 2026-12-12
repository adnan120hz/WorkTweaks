// WTLangRound2.swift — WorkTweaks round-2 string additions
//
// GENERATED FILE — do not hand-edit. Source data: translation JSONs
// in /tmp/wt-r2/ (translations.json, keys.json). Regenerate with
// /tmp/wt-r2/gen_swift.py if the JSONs change.
// See thermal-di-build-2/BUILD-NOTES-TRANSLATIONS.md for coverage,
// validation results, and the flagged items.
//
// WHAT THIS FILE IS (59 English keys, from 11 parts):
//  - Show Supervision Mode (PATCHES-A.md §7): 9 keys
//  - WebClip icon pack (BUILD-NOTES-WEBCLIP.md §6 / PATCHES-WEBCLIP.md §6): 12 keys
//  - Deploy Package File Subscriptions (BUILD-NOTES-DEPLOY.md §6): 6 keys
//  - System language (BUILD-NOTES-SYSTEMLANG.md §6): 2 keys
//  - Icon-pack credit (BUILD-NOTES-ICONPACK.md §6): 6 keys
//  - Fix round 2 (2026-12-10): 5 keys — Disable Thermal IC warning +
//    Disable Supervision Mode (added by hand-edit; /tmp/wt-r2 generator
//    source was not present in this worktree).
//  - Disable OTA (fix round 3, 2026-12-10, builder D): 9 keys —
//    added by script /tmp/add_ota_strings.py (same hand-edit
//    situation as fix round 2).
//  - Fix round 4, item 5 (2026-12-10, builder D): 2 keys —
//    "Visit the WorkTweaks website first to read the
//    tutorials." + "WorkTweaks Website" (website-first +
//    TikTok card) — added by hand-edit, same situation as
//    fix round 2/3. In the same 13 tables as the OTA keys;
//    fa + ur fall back to English there, as do en-SG /
//    en-PG / en-NG and eu (unresolved).
//  - Fix round 4 (2026-12-10, builder E): 2 keys — manual-restart
//    notice + photo-backup-only-on-iOS-27 note. Indonesian only;
//    the other 17 non-English languages fall back to English
//    (tr() returns the key when missing — WTLang.swift).
//  - Share Log (fix round 4, 2026-12-10, builder G): 1 key —
//    Log tab share button (added by hand-edit; same hand-edit
//    situation as fix round 2). Translated in all 15 tables.
//  - Fix round 4 item 20 (2026-12-10, builder L): 5 keys —
//    Battery footer without the false "iOS 27 reads fully"
//    sentence + Jetsam About/footer (osanalytics store,
//    DiagnosticLogs not openable) + Cache Cleaner "emptied"
//    result lines. 13 tables (id, vi, ru, zh-Hans, ar, pt-BR,
//    es, fr, ms, ms-BN, ro, zh-HK, ko-KP); fa + ur + eu +
//    en-SG/en-PG/en-NG fall back to English for these 5 keys
//    (same precedent as the Disable OTA keys in fa/ur).
//
// COVERAGE:
//  - 13 non-English languages x 57 keys each (id, vi, ru, zh-Hans, ar,
//    pt-BR, es, fr, ms, ms-BN, ro, zh-HK, ko-KP); fa + ur now at 39
//    keys — the 9 Disable OTA keys, the 2 fix-round-4 item-5 keys
//    and the 5 item-20 keys fall back to English there; Share Log
//    is translated in fa + ur.
//  - 2 keys are NOT in this file because they already exist, translated,
//    in every table (verified by parsing WTLang.swift + WTLang20.swift):
//      "%d selected" and "System" — reusing the existing values,
//    not duplicated. (Round-1 convention: 38 = 42 minus 4 already present.)
//  - en-SG / en-PG / en-NG: 1 British-spelling override each — only the
//    icon-artwork key differs ("license" -> "licence"); every other
//    round-2 key is identical in British English. All other keys fall
//    back to English, which is the correct string for these languages.
//  - ms-BN is a verbatim copy of ms (standard Malay). Needs a
//    Brunei-speaker check (round-1 assumption, BUILD-NOTES-B.md §7.3).
//
// ⚠️ "Eu" is UNRESOLVED — NO eu entries in this file. The Basque table
// in WTLang20.swift is a guess awaiting the user's word on what "Eu"
// means. Do NOT add eu translations as confirmed until he says so.
// (The task brief listed "19 confirmed languages" but named 18:
// 8 existing + 7 new non-English + 3 English variants. eu is the
// 19th only if confirmed — it is not, so 18 languages are covered here.)
//
// RULES HONOURED:
//  - CacheExtra and Mobile Gestalt.plist stay English (no translations here).
//  - Proper nouns never translated: WorkTweaks, Sandbox, MobileGestalt,
//    Nugget, Cowabunga Lite, catwithabaloon, leminlimez, bundle IDs, file
//    paths, GPL-3.0, Premium, Thermal, Dynamic Island, Local Dev VPN,
//    WebClip, App Clips. "Deploy Package" follows each table's existing
//    rendering (e.g. id "Deploy Paket", ms "Deploy Pakej",
//    zh-Hans "部署安装包", zh-HK "部署套件", vi "Triển khai gói").
//  - %@ / %d placeholders kept in the same order in every translation
//    (validated by the generator; a mismatch fails the build of this file).
//    (No round-2 key carries a placeholder except "%d selected", which
//    is excluded as already translated — see above.)
//  - "Supervision" follows each table's existing rendering (id "Supervisi",
//    ms "Penyeliaan", fa "نظارت", ro "Supraveghere", ur "نگرانی",
//    zh-HK "監管", ko-KP "감독"), except zh-Hans, which uses 监管 —
//    Apple's term for a supervised device — while the existing
//    "Supervision" key in the zh-Hans table reads 监督. Flagged in
//    BUILD-NOTES-TRANSLATIONS.md §4; the user should confirm which
//    form he wants everywhere.
//  - fa uses Persian digits in literal numbers (e.g. "۳۵" for 35),
//    per BUILD-NOTES-B.md §7.6; %d placeholders kept as-is.
//  - ko-KP uses standard Korean; North-specific vocabulary NOT applied
//    (BUILD-NOTES-B.md §7.4).
//
// REGISTRATION (see thermal-di-build-2/PATCHES-TRANSLATIONS.md):
//  - Merge each newStrings2XX dict into its table at registration,
//    new wins on overlap, e.g.:
//      "id": id.merging(newStringsID).merging(newStrings2ID) { _, new in new },
//    and the round-1 full tables the same way, e.g.:
//      "ms": ms.merging(newStrings2Ms) { _, new in new },
//  - Merge the 3 British additions into the round-1 override tables, e.g.:
//      "en-SG": enSG.merging(enSG2) { _, new in new },
//  - No project.pbxproj change needed (synchronized root group).

import Foundation

// MARK: - Round-2 additions (38 keys per language, + 9 Disable OTA
// keys + 4 fix-round-4 keys in 13 tables, + 1 Share Log key in
// 15 tables, + 5 item-20 keys in 13 tables — see header)
//
// Merge each dict into its table at registration (see PATCHES-TRANSLATIONS.md).

extension WTStrings {
    // Round-2 strings for Indonesian — 57 keys
    static let newStrings2ID: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 dari paket Beta catwithabaloon/iOS-18-icon-pack. Artwork adalah milik Apple, diekstrak oleh penulis dari iPhone 13 yang sudah di-jailbreak dengan Filza dan didistribusikan ulang di bawah GPL-3.0.",
        "After applying, restart your iPhone manually — a respring is not enough.": "Setelah menerapkan, restart iPhone Anda secara manual — respring saja tidak cukup.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandai bookmark sebagai App Clips, bukan WebClips.",
        "Backup OTA State": "Cadangan Status OTA",
        "Beta Tester": "Penguji Beta",
        "Deselect all": "Batalkan semua pilihan",
        "Disable OTA": "Nonaktifkan OTA",
        "Disable OTA is locked": "Nonaktifkan OTA terkunci",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikuti bahasa yang diatur di Pengaturan iOS. Kembali ke bahasa Inggris jika bahasa sistem Anda tidak didukung.",
        "Hide Display Names": "Sembunyikan Nama Tampilan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN dihapus dari App Store pada 10 Desember 2026. Jika kamu pernah mengunduhnya, unduh ulang dari pembelianmu. Jika belum, build sendiri dari GitHub — itu butuh akun Apple Developer berbayar.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Metode oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tidak perlu mencadangkan foto atau video untuk fitur ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Belum ada paket langganan — paket game dan kamera baru akan muncul di sini saat sudah siap.",
        "OTA backup complete": "Cadangan OTA selesai",
        "OTA backup required to unlock": "Cadangan OTA diperlukan untuk membuka kunci",
        "OTA backup saves your current software-update state so it can be restored later.": "Cadangan OTA menyimpan status pembaruan perangkat lunak Anda saat ini agar dapat dipulihkan nanti.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Panas berlebih buruk untuk IC (chip) dan dapat merusaknya secara permanen.",
        "Photo backup is only required on iOS 27.": "Backup foto hanya diperlukan di iOS 27.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Paket khusus Premium — tweak game dan kamera. Pelanggan dapat menginstalnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Menghapus ikon bertema belum tersedia — perlu diuji di perangkat terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Ganti ikon aplikasi di layar utama Anda dengan set ikon iOS 18, diterapkan sebagai bookmark WebClip melalui partial restore.",
        "Saving OTA backup…": "Menyimpan cadangan OTA…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi yang akan diberi tema.",
        "Share Log": "Bagikan Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Menghentikan iPhone Anda menemukan dan mengunduh pembaruan perangkat lunak iOS baru.",
        "Success": "Sukses",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme pemberian tema ikon WebClip yang digunakan oleh paket ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Paket ikon iOS 18 hanya untuk Premium — tidak ada penggunaan gratis.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Artwork ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon dari iPhone 13 yang sudah di-jailbreak dengan Filza dan didistribusikan ulang di bawah lisensi GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Paket-paket ini hanya untuk pelanggan Premium. Dapatkan langganan untuk menginstalnya.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Paket ini berisi 35 ikon aplikasi iOS 18, satu per aplikasi, diterapkan sebagai bookmark WebClip di Layar Utama Anda melalui partial restore. Aplikasi asli Anda tetap terpasang — bookmark membuka aplikasi yang sama dengan ikon baru.",
        "Visit the WorkTweaks website first to read the tutorials.": "Kunjungi situs web WorkTweaks dulu untuk membaca tutorialnya.",
        "WorkTweaks Website": "Situs Web WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Status pembaruan perangkat lunak asli Anda dicadangkan terlebih dahulu, agar dapat dipulihkan nanti.",
        "iOS 18 Icon Pack": "Paket Ikon iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Hanya-baca: powerlog di-clone ke folder temp aplikasi ini dan diperiksa di sana. Tidak ada yang pernah ditulis ke database sistem.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash menampilkan laporan yang ditulis iOS saat mematikan aplikasi karena memori (Jetsam, bug_type 298), saat aplikasi crash (309), atau saat watchdog / kernel panic (210). Buka laporan untuk melihat penyebabnya, bagikan file lengkapnya, atau bersihkan semua laporan untuk mengosongkan ruang. Di iOS 17 dan yang lebih baru, laporan crash (bug_type 309) berada di penyimpanan osanalytics sistem. Event Jetsam disimpan di DiagnosticLogs, yang tidak bisa dibuka oleh escape ini, jadi daftar ini mungkin tidak mencakup semuanya.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Hanya file .ips / .crash / .panic yang tercantum yang akan dihapus. Foldernya sendiri tetap ada, dan tidak ada yang lain yang disentuh.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d item dihapus, %d dikosongkan, %d tidak dapat dibersihkan (sedang digunakan atau dilindungi).",
        "%d item(s) removed, %d emptied.": "%d item dihapus, %d dikosongkan.",
        "10× Deploy Package via Airlift": "10× Deploy Paket via Airlift",
        "20× Deploy Package via normal": "20× Deploy Paket via normal",
        "3× Disable Thermal": "3× Disable Thermal",
        "3× iOS 18 Icon": "3× Ikon iOS 18",
        "%@ active — thank you!": "%@ aktif — terima kasih!",
        "%@ activated — thank you!": "%@ diaktifkan — terima kasih!",
        "Adnan verifies your payment himself — max 1x24 hours — then sends you 1 code.": "Adnan memeriksa pembayaranmu sendiri — maks. 1x24 jam — lalu mengirim 1 kode.",
        "Airlift deploys left: %d": "Deploy Airlift tersisa: %d",
        "Airlift deploys left: %d of 12": "Deploy Airlift tersisa: %d dari 12",
        "Already paid?": "Sudah bayar?",
        "Code bound to %@": "Kode terikat ke %@",
        "Plus repo — Deploy packages, game and camera tweaks. Plus and Pro subscribers can install them.": "Repo Plus — Deploy Paket, tweak game dan kamera. Pelanggan Plus dan Pro dapat menginstalnya.",
        "Plus repo is for Plus and Pro subscribers only.": "Repo Plus hanya untuk pelanggan Plus dan Pro.",
        "The Plus repo is for Plus and Pro subscribers only. Get a subscription to install them.": "Repo Plus hanya untuk pelanggan Plus dan Pro. Dapatkan langganan untuk menginstalnya.",
        "Deploy via normal needs a Plus or Pro subscription.": "Deploy via normal butuh langganan Plus atau Pro.",
        "Disable Thermal is free 1 time. Plus gives 3 more uses; Pro is unlimited.": "Disable Thermal gratis 1 kali. Plus memberi 3 kali lagi; Pro tanpa batas.",
        "Do you Want Subscriptions And Get All Feature Without limit?": "Mau Berlangganan dan Mendapatkan Semua Fitur Tanpa Batas?",
        "Get Plus": "Dapatkan Plus",
        "Get Pro": "Dapatkan Pro",
        "Google Sign-In": "Google Sign-In",
        "If the code does not work, or payment is stuck, chat Adnan — send your Gmail and transfer proof.": "Jika kode tidak berfungsi, atau pembayaran bermasalah, chat Adnan — kirim Gmail dan bukti transfermu.",
        "Install": "Instal",
        "Installed — find it under My Packages in App Data → Deploy Package.": "Terinstal — cari di Paket Saya di Data App → Deploy Paket.",
        "Installing…": "Menginstal…",
        "Invalid redeem code — check the code and that you signed in with the Gmail you paid with, then try again.": "Kode redeem tidak valid — periksa kodenya dan pastikan kamu masuk dengan Gmail yang kamu pakai untuk membayar, lalu coba lagi.",
        "Normal deploys left: %d of 20": "Deploy normal tersisa: %d dari 20",
        "Not Work? Chat here": "Tidak Berfungsi? Chat di sini",
        "Only normal iPhones can use this feature": "Hanya iPhone normal yang boleh pakai fitur ini",
        "Open App Data": "Buka Data App",
        "Open the repo": "Buka repo",
        "Partially Supported — Only Partial Restore": "Didukung Sebagian — Hanya Partial Restore",
        "Plus and Pro unlock everything — pick a plan, or skip for now.": "Plus dan Pro membuka semua fitur — pilih paket, atau lewati dulu.",
        "Plus-only repo — 28 Deploy packages": "Repo khusus Plus — 28 Deploy Paket",
        "Pro-only repo — 50 Deploy packages": "Repo khusus Pro — 50 Deploy Paket",
        "Send your transfer proof and sender name to Adnan — he will send your code.": "Kirim bukti transfer dan nama pengirim ke Adnan — dia akan mengirim kodemu.",
        "Sign in with Google": "Masuk dengan Google",
        "Sign in with Google first — the code only works for the Gmail it was issued to.": "Masuk dengan Google dulu — kode hanya berfungsi untuk Gmail yang dituju saat diterbitkan.",
        "Sign in with the Gmail you paid with — your code is bound to that Gmail.": "Masuk dengan Gmail yang kamu pakai untuk membayar — kodemu terikat ke Gmail itu.",
        "Sign out": "Keluar",
        "Signed in as": "Masuk sebagai",
        "Subscription": "Langganan",
        "Tap a plan to open Get Subscriptions.": "Ketuk paket untuk membuka Dapatkan Langganan.",
        "The iOS 18 icon pack is for subscribers only — there is no free use.": "Paket ikon iOS 18 hanya untuk pelanggan — tidak ada penggunaan gratis.",
        "Unlimited Deploy Package via Airlift": "Deploy Paket via Airlift tanpa batas",
        "Unlimited Deploy Package via normal": "Deploy Paket via normal tanpa batas",
        "Unlimited Disable Thermal": "Disable Thermal tanpa batas",
        "Unlimited iOS 18 Icon": "Ikon iOS 18 tanpa batas",
        "View the subscription intro again": "Lihat lagi intro langganan",
        "You already have a higher tier than this code.": "Kamu sudah punya tier yang lebih tinggi dari kode ini.",
        "You are not subscribed yet.": "Anda belum berlangganan.",
        "You can open this again anytime from Get Subscriptions.": "Kamu bisa membuka ini lagi kapan saja dari Dapatkan Langganan.",
        "You have used all your iOS 18 Icon uses. Upgrade to Pro for unlimited use.": "Kamu sudah memakai semua jatah Ikon iOS 18. Upgrade ke Pro untuk penggunaan tanpa batas.",
        "You've used your 2 free Deploy via Airlift uses — get a subscription to keep deploying.": "Kamu sudah memakai 2 kali Deploy gratis via Airlift — berlangganan untuk lanjut deploy.",
        "Your subscription": "Langganan Anda",
        "Pro Repo": "Repo Pro",
        "Pro-only Deploy packages — game and camera tweaks bundled inside the app. Pro subscribers can install them.": "Deploy Paket khusus Pro — tweak game dan kamera yang sudah ada di dalam app. Pelanggan Pro dapat menginstalnya.",
        "These packages are for Pro subscribers only. Get a subscription to install them.": "Paket-paket ini hanya untuk pelanggan Pro. Dapatkan langganan untuk menginstalnya.",
        "Pro-only Deploy packages are for Pro subscribers only.": "Deploy Paket khusus Pro hanya untuk pelanggan Pro.",
        "No Pro packages yet — new Pro packages will appear here when they are ready.": "Belum ada paket Pro — paket Pro baru akan muncul di sini saat sudah siap.",
    ]

    // Daemons feature strings (v9.0, 2026-12-12, hand-edit,
    // same situation as the keys above). Indonesian
    // only; the other 18 non-English languages fall back to
    // English (tr() returns the key when missing).
    static let newStrings4ID: [String: String] = [
        "v8.0 Feature": "Fitur v8.0",
        "v9.0 Feature": "Fitur v9.0",
        "Daemons is locked": "Daemons terkunci",
        "Bigger battery saving": "Hemat baterai lebih terasa",
        "Safe — small saving": "Aman — hematnya kecil",
        "Plus/Pro subscribers only": "Khusus pelanggan Plus/Pro",
        "Plus limit used — Pro is unlimited": "Jatah Plus habis — Pro tanpa batas",
        "Disable background daemons to save battery — dozens of tweaks, one switch each.": "Nonaktifkan daemon latar belakang untuk menghemat baterai — puluhan tweak, satu sakelar untuk masing-masing.",
        "The daemons you switch on stop running in the background, so they stop using battery. Your thermal and OTA settings are kept when this applies.": "Daemon yang kamu nyalakan berhenti berjalan di latar belakang, jadi berhenti memakai baterai. Pengaturan thermal dan OTA kamu tetap dipertahankan saat ini diterapkan.",
        "Daemons is free 1 time. Plus gives 3 more uses; Pro is unlimited.": "Daemons gratis 1 kali. Plus memberi 3 kali lagi; Pro tanpa batas.",
        "The bigger-saving daemons are for Plus and Pro. Plus gives 2 applies; Pro is unlimited.": "Daemon hemat besar khusus Plus dan Pro. Plus memberi 2 kali apply; Pro tanpa batas.",
    ]

    // Download-on-install package strings (2026-12-12,
    // hand-edit, same situation as the Daemons keys above).
    // The deploy-package zips left the app bundle; they
    // download on install through the package endpoint.
    // Indonesian only; the other 18 non-English languages
    // fall back to English (tr() returns the key when
    // missing).
    static let newStrings5ID: [String: String] = [
        "Packages by Adnan.120hz — tap one to install it into its app. Packages download when you install them.": "Paket oleh Adnan.120hz — ketuk untuk menginstalnya ke app-nya. Paket diunduh saat kamu menginstalnya.",
        "No packages could be loaded.": "Tidak ada paket yang bisa dimuat.",
        "Pro-only Deploy packages — game and camera tweaks. Pro subscribers can install them.": "Deploy Paket khusus Pro — tweak game dan kamera. Pelanggan Pro dapat menginstalnya.",
        "This package downloads when you install or deploy it — it is not stored in the app.": "Paket ini diunduh saat kamu menginstal atau men-deploy-nya — tidak disimpan di dalam app.",
        "Download Package": "Unduh Paket",
        "Downloading… %d%%": "Mengunduh… %d%%",
        "No internet connection. Connect to the internet and try again.": "Tidak ada koneksi internet. Sambungkan ke internet lalu coba lagi.",
        "Your subscription code was rejected. Check your subscription and try again.": "Kode langgananmu ditolak. Periksa langgananmu lalu coba lagi.",
        "This package needs a higher subscription tier. Check your subscription and try again.": "Paket ini butuh tingkat langganan yang lebih tinggi. Periksa langgananmu lalu coba lagi.",
        "This package could not be found on the server.": "Paket ini tidak ditemukan di server.",
        "The server could not provide this package. Try again later.": "Server tidak bisa memberikan paket ini. Coba lagi nanti.",
    ]

    // Community repository strings (2026-12-12, hand-edit,
    // same situation as the download-on-install keys above).
    // Live list from the package-builder web; 7 free
    // installs, temporary code for unlimited. Indonesian
    // only; the other 18 non-English languages fall back
    // to English.
    static let newStrings6ID: [String: String] = [
        "Community": "Komunitas",
        "Packages made by the community on the WorkTweaks package builder — tap one to install it into its app. Packages download when you install them.": "Paket buatan komunitas di package builder WorkTweaks — ketuk untuk menginstalnya ke app-nya. Paket diunduh saat kamu menginstalnya.",
        "Community installs left: %d of 7": "Sisa instalasi Komunitas: %d dari 7",
        "Unlimited Community installs unlocked": "Instalasi Komunitas tanpa batas terbuka",
        "Unlimited code": "Kode unlimited",
        "Unlock": "Buka",
        "That code is not correct.": "Kode itu tidak benar.",
        "Loading community packages…": "Memuat paket komunitas…",
        "No community packages yet": "Belum ada paket komunitas",
        "by %@": "oleh %@",
        "Uploaded by": "Diunggah oleh",
        "Uploaded": "Diunggah",
        "Community install quota used up": "Kuota instalasi Komunitas habis",
        "You have used all 7 free Community installs. Enter the unlimited code in the Community menu to keep installing.": "Kamu sudah memakai semua 7 instalasi Komunitas gratis. Masukkan kode unlimited di menu Komunitas untuk lanjut menginstal.",
        "Community install quota used up — enter the unlimited code in the Community menu.": "Kuota instalasi Komunitas habis — masukkan kode unlimited di menu Komunitas.",
        // App Data listing on iOS 17/18 / 27.3 beta 2+ (2026-12-12):
        // containers list from the LS map, opening still needs
        // the escape.
        "On this iOS version containers can be listed but not opened — browsing needs iOS 26.0–27.3 beta 1. Deploy via Airlift still writes into them.": "Di versi iOS ini container bisa didaftar tapi tidak bisa dibuka — browsing butuh iOS 26.0–27.3 beta 1. Deploy via Airlift tetap bisa menulis ke dalamnya.",
    ]

    // Google Drive backup upload strings (2026-12-12).
    // Indonesian only; the other 18 non-English languages
    // fall back to English.
    static let newStrings7ID: [String: String] = [
        "Google Drive": "Google Drive",
        "Upload the backed-up photos and videos to the WorkTweaks Backup folder in your own Google Drive. The copies on this iPhone stay where they are.": "Unggah foto dan video yang sudah dicadangkan ke folder WorkTweaks Backup di Google Drive milikmu sendiri. Salinan di iPhone ini tetap di tempatnya.",
        "Google Drive is not configured yet.": "Google Drive belum dikonfigurasi.",
        "Sign in to Google Drive": "Masuk ke Google Drive",
        "Sign out of Google Drive": "Keluar dari Google Drive",
        "Upload to Google Drive": "Unggah ke Google Drive",
        "Uploading %d of %d (%d%%)": "Mengunggah %d dari %d (%d%%)",
        "Signed in to Google Drive.": "Sudah masuk ke Google Drive.",
        "Signed out of Google Drive.": "Sudah keluar dari Google Drive.",
        "Sign in to Google Drive first.": "Masuk ke Google Drive dulu.",
        "Google sign-in expired or was revoked. Sign in again.": "Login Google kedaluwarsa atau dicabut. Masuk lagi.",
        "Google sign-in was cancelled.": "Login Google dibatalkan.",
        "Your Google Drive is full. Free up space and try again.": "Google Drive kamu penuh. Kosongkan ruang lalu coba lagi.",
        "Network error: %@": "Error jaringan: %@",
        "Upload cancelled.": "Unggahan dibatalkan.",
        "Uploaded %d file(s) to Google Drive, %d already there.": "Mengunggah %d file ke Google Drive, %d sudah ada di sana.",
    ]

    // Community marketplace repositories (2026-12-12).
    // Indonesian only; other languages fall back to English.
    static let newStrings8ID: [String: String] = [
        "Repositories made by the community — open one to install its packages. Packages download when you install them.": "Repository buatan komunitas — buka salah satu untuk install package-nya. Package diunduh saat kamu install.",
        "Loading community repositories…": "Memuat repository komunitas…",
        "No community repositories yet": "Belum ada repository komunitas",
        "%d packages": "%d package",
        "%d paid": "%d berbayar",
        "Loading packages…": "Memuat package…",
        "No packages in this repository yet": "Belum ada package di repository ini",
        "Free": "Gratis",
        "Paid": "Berbayar",
        "PosterBoard (.tindes)": "PosterBoard (.tindes)",
        "This is a paid package (%@). Buying from the seller is coming soon — it cannot be installed from here yet.": "Ini package berbayar (%@). Beli dari penjualnya segera hadir — belum bisa diinstall dari sini.",
        "This is a paid package. Buying from the seller is coming soon — it cannot be installed from here yet.": "Ini package berbayar. Beli dari penjualnya segera hadir — belum bisa diinstall dari sini.",
        "Download the .tindes file, then save it to Files or open it with your PosterBoard tool.": "Unduh file .tindes-nya, lalu simpan ke Files atau buka dengan tool PosterBoard kamu.",
        "Download .tindes": "Unduh .tindes",
        "Manage / Delete my repository": "Kelola / Hapus repository saya",
        "Delete your own packages or repository on the web — sign in with the Google account that uploaded them.": "Hapus package atau repository milikmu di web — masuk dengan akun Google yang mengunggahnya.",
    ]

    // Round-2 strings for Vietnamese — 57 keys
    static let newStrings2Vi: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 biểu tượng ứng dụng iOS 18 từ gói Beta của catwithabaloon/iOS-18-icon-pack. Ảnh là của Apple, được tác giả trích xuất từ iPhone 13 đã jailbreak bằng Filza và phân phối lại theo GPL-3.0.",
        "As App Clips": "Dưới dạng App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Dưới dạng App Clips đánh dấu các dấu trang là App Clips thay vì WebClips.",
        "Backup OTA State": "Sao lưu trạng thái OTA",
        "Beta Tester": "Người thử nghiệm Beta",
        "Deploy Package File Subscriptions": "Đăng ký File Triển khai gói",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Đăng ký File Triển khai gói chỉ dành cho Premium — người đăng ký nhận mọi gói game và camera mới.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Đăng ký File Triển khai gói chỉ dành cho người đăng ký Premium.",
        "Deselect all": "Bỏ chọn tất cả",
        "Disable OTA": "Tắt OTA",
        "Disable OTA is locked": "Tắt OTA đã bị khóa",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Theo ngôn ngữ đã đặt trong Cài đặt iOS. Quay lại tiếng Anh khi ngôn ngữ hệ thống của bạn không được hỗ trợ.",
        "Hide Display Names": "Ẩn Tên Hiển thị",
        "Icons by catwithabaloon — GPL-3.0": "Biểu tượng của catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN đã bị gỡ khỏi App Store vào ngày 10 tháng 12 năm 2026. Nếu bạn đã tải xuống trước đây, hãy tải lại từ mục đã mua. Nếu chưa, hãy tự build từ GitHub — việc đó cần tài khoản Apple Developer trả phí.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Phương pháp của Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Không cần sao lưu ảnh hoặc video cho tính năng này.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Chưa có gói đăng ký nào — các gói game và camera mới sẽ xuất hiện ở đây khi sẵn sàng.",
        "OTA backup complete": "Đã sao lưu OTA xong",
        "OTA backup required to unlock": "Cần sao lưu OTA để mở khóa",
        "OTA backup saves your current software-update state so it can be restored later.": "Bản sao lưu OTA lưu trạng thái cập nhật phần mềm hiện tại của bạn để có thể khôi phục sau.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Quá nhiệt có hại cho IC (con chip) và có thể làm hỏng nó vĩnh viễn.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Các gói Triển khai chỉ dành cho Premium — tinh chỉnh game và camera. Người đăng ký có thể cài đặt chúng.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Chưa thể gỡ các biểu tượng đã áp dụng chủ đề — cần kiểm tra trên thiết bị trước.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Thay biểu tượng ứng dụng trên màn hình chính bằng bộ biểu tượng iOS 18, áp dụng dưới dạng dấu trang WebClip qua khôi phục một phần.",
        "Saving OTA backup…": "Đang lưu bản sao lưu OTA…",
        "Select all": "Chọn tất cả",
        "Select the apps to theme.": "Chọn ứng dụng để áp dụng chủ đề.",
        "Share Log": "Chia sẻ nhật ký",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Ngăn iPhone của bạn tìm và tải xuống các bản cập nhật phần mềm iOS mới.",
        "Success": "Thành công",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Cơ chế áp dụng chủ đề biểu tượng WebClip được dùng bởi gói biểu tượng iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Gói biểu tượng iOS 18 chỉ dành cho Premium — không có lượt dùng miễn phí.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Ảnh biểu tượng là của Apple. Các biểu tượng được trích xuất bởi catwithabaloon từ iPhone 13 đã jailbreak bằng Filza và được phân phối lại theo giấy phép GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Các gói này chỉ dành cho người đăng ký Premium. Hãy đăng ký để cài đặt chúng.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Gói này chứa 35 biểu tượng ứng dụng iOS 18, mỗi ứng dụng một biểu tượng, áp dụng dưới dạng dấu trang WebClip trên Màn hình chính của bạn qua khôi phục một phần. Các ứng dụng gốc vẫn được cài đặt — các dấu trang mở cùng ứng dụng đó với biểu tượng mới.",
        "Visit the WorkTweaks website first to read the tutorials.": "Hãy truy cập trang web WorkTweaks trước để đọc các hướng dẫn.",
        "WorkTweaks Website": "Trang web WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Trạng thái cập nhật phần mềm gốc của bạn được sao lưu trước, để có thể khôi phục sau.",
        "iOS 18 Icon Pack": "Gói Biểu tượng iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Chỉ đọc: powerlog được sao chép vào thư mục tạm của ứng dụng này và kiểm tra tại đó. Không bao giờ ghi gì vào cơ sở dữ liệu hệ thống.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash liệt kê các báo cáo iOS ghi khi tắt ứng dụng do bộ nhớ (Jetsam, bug_type 298), khi ứng dụng gặp sự cố (309), hoặc khi watchdog / kernel panic (210). Mở một báo cáo để xem lý do, chia sẻ toàn bộ tệp, hoặc dọn tất cả báo cáo để giải phóng dung lượng. Trên iOS 17 trở lên, báo cáo sự cố (bug_type 309) nằm trong kho osanalytics của hệ thống. Các sự kiện Jetsam được lưu trong DiagnosticLogs, mà sandbox escape không thể mở, vì vậy danh sách này có thể không bao gồm chúng.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Chỉ các tệp .ips / .crash / .panic được liệt kê mới bị xóa. Bản thân các thư mục được giữ lại, và không có gì khác bị chạm tới.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d mục đã xóa, %d đã làm trống, %d không thể dọn (đang dùng hoặc được bảo vệ).",
        "%d item(s) removed, %d emptied.": "%d mục đã xóa, %d đã làm trống.",
    ]

    // Round-2 strings for Russian — 57 keys
    static let newStrings2Ru: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 значков приложений iOS 18 из бета-пакета catwithabaloon/iOS-18-icon-pack. Значки принадлежат Apple, автор извлёк их из iPhone 13 с джейлбрейком с помощью Filza; распространяются по GPL-3.0.",
        "As App Clips": "Как App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Как App Clips» помечает закладки как App Clips, а не WebClips.",
        "Backup OTA State": "Резервная копия состояния OTA",
        "Beta Tester": "Бета-тестер",
        "Deploy Package File Subscriptions": "Подписки на файлы Deploy-пакетов",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Подписки на файлы Deploy-пакетов — только для Premium: подписчики получают каждый новый пакет для игр и камеры.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Подписки на файлы Deploy-пакетов только для подписчиков Premium.",
        "Deselect all": "Снять выбор",
        "Disable OTA": "Отключить OTA",
        "Disable OTA is locked": "«Отключить OTA» заблокировано",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Использовать язык, выбранный в настройках iOS. Если язык системы не поддерживается, используется английский.",
        "Hide Display Names": "Скрыть отображаемые имена",
        "Icons by catwithabaloon — GPL-3.0": "Значки от catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN удалён из App Store 10 декабря 2026 года. Если вы скачивали его раньше, скачайте снова из своих покупок. Если нет — соберите его сами из GitHub, для этого нужна платная учётная запись Apple Developer.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Метод от Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Для этой функции не нужно создавать резервную копию фото или видео.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Подписок на пакеты пока нет — новые пакеты для игр и камеры появятся здесь, когда будут готовы.",
        "OTA backup complete": "Резервная копия OTA готова",
        "OTA backup required to unlock": "Для разблокировки нужна резервная копия OTA",
        "OTA backup saves your current software-update state so it can be restored later.": "Резервная копия OTA сохраняет текущее состояние обновлений ПО, чтобы его можно было восстановить позже.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Перегрев вреден для микросхемы (чипа) и может необратимо её повредить.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy-пакеты только для Premium — твики для игр и камеры. Подписчики могут их устанавливать.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Удаление оформленных значков пока недоступно — сначала нужен тест на устройстве.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Замените значки приложений на экране «Домой» набором значков iOS 18: они применяются как закладки WebClip через частичное восстановление.",
        "Saving OTA backup…": "Сохранение резервной копии OTA…",
        "Select all": "Выбрать все",
        "Select the apps to theme.": "Выберите приложения для оформления.",
        "Share Log": "Поделиться журналом",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Не даёт вашему iPhone находить и загружать новые обновления ПО iOS.",
        "Success": "Успех",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Механизм оформления значков WebClip, используемый пакетом значков iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Пакет значков iOS 18 только для Premium — бесплатного использования нет.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Значки принадлежат Apple. Они извлечены catwithabaloon из iPhone 13 с джейлбрейком с помощью Filza и распространяются по лицензии GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Эти пакеты только для подписчиков Premium. Оформите подписку, чтобы установить их.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Этот пакет содержит 35 значков приложений iOS 18 — по одному на приложение. Они применяются как закладки WebClip на экране «Домой» через частичное восстановление. Ваши приложения остаются установленными — закладки открывают те же приложения с новыми значками.",
        "Visit the WorkTweaks website first to read the tutorials.": "Сначала зайдите на сайт WorkTweaks и прочитайте руководства.",
        "WorkTweaks Website": "Сайт WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Исходное состояние обновлений ПО сначала сохраняется в резервную копию, чтобы его можно было восстановить позже.",
        "iOS 18 Icon Pack": "Пакет значков iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Только для чтения: powerlog копируется во временную папку этого приложения и проверяется там. В системную базу данных ничего никогда не записывается.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "«Jetsam & Crash» показывает отчёты, которые iOS записывает, когда завершает приложение из-за памяти (Jetsam, bug_type 298), когда приложение падает (309) или при watchdog / панике ядра (210). Откройте отчёт, чтобы узнать причину, поделитесь полным файлом или удалите все отчёты, чтобы освободить место. Начиная с iOS 17 отчёты о падениях (bug_type 309) хранятся в системном хранилище osanalytics. События Jetsam хранятся в DiagnosticLogs, которое sandbox escape открыть не может, поэтому их может не быть в списке.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Удаляются только перечисленные файлы .ips / .crash / .panic. Сами папки сохраняются, и больше ничего не затрагивается.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d эл. удалено, %d очищено, %d не удалось очистить (используется или защищено).",
        "%d item(s) removed, %d emptied.": "%d эл. удалено, %d очищено.",
    ]

    // Round-2 strings for Chinese (Simplified) — 57 keys
    static let newStrings2ZhHans: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 个 iOS 18 应用图标，来自 catwithabaloon/iOS-18-icon-pack 的 Beta 包。artwork 归 Apple 所有，由作者使用 Filza 从一台已越狱的 iPhone 13 中提取，并依据 GPL-3.0 重新分发。",
        "As App Clips": "作为 App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "“作为 App Clips”会将书签标记为 App Clips，而不是 WebClips。",
        "Backup OTA State": "备份 OTA 状态",
        "Beta Tester": "Beta 测试员",
        "Deploy Package File Subscriptions": "部署安装包文件订阅",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "部署安装包文件订阅仅限 Premium——订阅者可获得每一个新的游戏和相机套装。",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "部署安装包文件订阅仅供 Premium 订阅者使用。",
        "Deselect all": "取消全选",
        "Disable OTA": "关闭 OTA",
        "Disable OTA is locked": "关闭 OTA 已锁定",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "跟随在 iOS 设置中设定的语言。当您的系统语言不受支持时，将回退到英文。",
        "Hide Display Names": "隐藏显示名称",
        "Icons by catwithabaloon — GPL-3.0": "图标由 catwithabaloon 提供 — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN 已于 2026 年 12 月 10 日从 App Store 下架。如果你以前下载过，请从你的已购项目中重新下载。否则请自行从 GitHub 构建——这需要付费的 Apple Developer 账号。",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "方法来自 Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "此功能不需要备份照片或视频。",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "暂无订阅套装——新的游戏和相机套装准备就绪后会在此处显示。",
        "OTA backup complete": "OTA 备份完成",
        "OTA backup required to unlock": "需要 OTA 备份才能解锁",
        "OTA backup saves your current software-update state so it can be restored later.": "OTA 备份会保存您当前的软件更新状态，以便日后恢复。",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "过热对 IC（芯片）有害，并可能造成永久性损坏。",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 专属部署安装包——游戏与相机优化。订阅者可以安装它们。",
        "Removing the themed icons is not available yet — it needs a device test first.": "尚无法移除已更换主题的图标——需要先在设备上测试。",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "将主屏幕上的应用图标替换为 iOS 18 图标集，通过部分恢复以 WebClip 书签的形式应用。",
        "Saving OTA backup…": "正在保存 OTA 备份…",
        "Select all": "全选",
        "Select the apps to theme.": "选择要更换主题的应用。",
        "Share Log": "分享日志",
        "Stops your iPhone from finding and downloading new iOS software updates.": "阻止您的 iPhone 查找和下载新的 iOS 软件更新。",
        "Success": "成功",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 图标包使用的 WebClip 图标主题机制（HomeDomain Library/WebClips/*.webclip，Info.plist + icon.png）。",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 图标包仅限 Premium——没有免费使用机会。",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "图标 artwork 归 Apple 所有。这些图标由 catwithabaloon 使用 Filza 从一台已越狱的 iPhone 13 中提取，并依据 GPL-3.0 许可证重新分发。",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "这些套装仅供 Premium 订阅者使用。请订阅后安装。",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "此包包含 35 个 iOS 18 应用图标，每个应用一个，通过部分恢复以 WebClip 书签的形式应用到您的主屏幕。您的原始应用仍会保留——书签会以新图标打开相同的应用。",
        "Visit the WorkTweaks website first to read the tutorials.": "先访问 WorkTweaks 网站阅读教程。",
        "WorkTweaks Website": "WorkTweaks 网站",
        "Your original software-update state is backed up first, so it can be restored later.": "系统会先备份您原始的软件更新状态，以便日后恢复。",
        "iOS 18 Icon Pack": "iOS 18 图标包",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "只读：powerlog 会被克隆到此应用的临时文件夹中并在其中检查。绝不会向系统数据库写入任何内容。",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam 与崩溃列表显示 iOS 在因内存终止应用（Jetsam，bug_type 298）、应用崩溃（309）或看门狗/内核恐慌（210）时写入的报告。打开报告查看原因，分享完整文件，或清理全部报告以释放空间。在 iOS 17 及更高版本中，崩溃报告（bug_type 309）位于系统 osanalytics 存储中。Jetsam 事件保存在 DiagnosticLogs 中，沙盒逃逸无法打开，因此本列表可能不包含它们。",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "仅删除所列出的 .ips / .crash / .panic 文件。文件夹本身会保留，不会动其他任何内容。",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "已删除 %d 项，已清空 %d 项，%d 项无法清除（正在使用或受保护）。",
        "%d item(s) removed, %d emptied.": "已删除 %d 项，已清空 %d 项。",
    ]

    // Round-2 strings for Arabic — 57 keys
    static let newStrings2Ar: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 أيقونة لتطبيقات iOS 18 من حزمة Beta الخاصة بـ catwithabaloon/iOS-18-icon-pack. العمل الفني ملك لـ Apple، وقد استخرجه المؤلف من iPhone 13 مكسور الحماية باستخدام Filza، ويعاد توزيعه بموجب GPL-3.0.",
        "As App Clips": "كـ App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "خيار «كـ App Clips» يميز الإشارات المرجعية كـ App Clips بدلا من WebClips.",
        "Backup OTA State": "نسخ حالة OTA احتياطيًا",
        "Beta Tester": "مختبِر بيتا",
        "Deploy Package File Subscriptions": "اشتراكات ملفات نشر الحزمة",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "اشتراكات ملفات نشر الحزمة خاصة بـ Premium فقط — يحصل المشتركون على كل حزمة ألعاب وكاميرا جديدة.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "اشتراكات ملفات نشر الحزمة لمشتركي Premium فقط.",
        "Deselect all": "إلغاء تحديد الكل",
        "Disable OTA": "تعطيل OTA",
        "Disable OTA is locked": "تعطيل OTA مقفل",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "اتبع اللغة المعينة في إعدادات iOS. ويتم الرجوع إلى الإنجليزية عندما تكون لغة نظامك غير مدعومة.",
        "Hide Display Names": "إخفاء أسماء العرض",
        "Icons by catwithabaloon — GPL-3.0": "الأيقونات من catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "تمت إزالة Local Dev VPN من App Store في 10 ديسمبر 2026. إذا كنت قد نزّلته من قبل، فأعد تنزيله من مشترياتك. وإلا، فقم ببنائه بنفسك من GitHub — فهذا يتطلب حساب Apple Developer مدفوع.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "الطريقة من Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "لا حاجة لنسخ الصور أو الفيديوهات احتياطيا لهذه الميزة.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "لا توجد حزم اشتراك بعد — ستظهر حزم الألعاب والكاميرا الجديدة هنا عندما تكون جاهزة.",
        "OTA backup complete": "اكتمل نسخ OTA احتياطيًا",
        "OTA backup required to unlock": "يلزم نسخ OTA احتياطيًا لإلغاء القفل",
        "OTA backup saves your current software-update state so it can be restored later.": "يحفظ نسخ OTA احتياطيًا حالة تحديث البرامج الحالية حتى يمكن استعادتها لاحقًا.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "ارتفاع الحرارة ضار بالشريحة (IC) وقد يؤدي إلى تلفها بشكل دائم.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "حزم نشر خاصة بـ Premium — تعديلات الألعاب والكاميرا. ويمكن للمشتركين تثبيتها.",
        "Removing the themed icons is not available yet — it needs a device test first.": "إزالة الأيقونات ذات السمات غير متاحة بعد — يلزم اختبارها على الجهاز أولا.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "استبدل أيقونات التطبيقات على الشاشة الرئيسية بمجموعة أيقونات iOS 18، وتطبق كإشارات مرجعية WebClip عبر استعادة جزئية.",
        "Saving OTA backup…": "جارٍ حفظ نسخ OTA احتياطيًا…",
        "Select all": "تحديد الكل",
        "Select the apps to theme.": "حدد التطبيقات التي تريد تغيير سماتها.",
        "Share Log": "مشاركة السجل",
        "Stops your iPhone from finding and downloading new iOS software updates.": "يمنع iPhone الخاص بك من العثور على تحديثات برامج iOS الجديدة وتنزيلها.",
        "Success": "نجاح",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "آلية سمات أيقونات WebClip التي تستخدمها حزمة أيقونات iOS 18 (HomeDomain Library/WebClips/*.webclip، Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "حزمة أيقونات iOS 18 خاصة بـ Premium فقط — ولا يوجد استخدام مجاني.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "العمل الفني للأيقونات ملك لـ Apple. وقد استخرج catwithabaloon هذه الأيقونات من iPhone 13 مكسور الحماية باستخدام Filza، ويعاد توزيعها بموجب ترخيص GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "هذه الحزم لمشتركي Premium فقط. احصل على اشتراك لتثبيتها.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "تحتوي هذه الحزمة على 35 أيقونة لتطبيقات iOS 18، أيقونة لكل تطبيق، وتطبق كإشارات مرجعية WebClip على الشاشة الرئيسية عبر استعادة جزئية. تبقى تطبيقاتك الأصلية مثبتة — وتفتح الإشارات المرجعية التطبيقات نفسها بالأيقونات الجديدة.",
        "Visit the WorkTweaks website first to read the tutorials.": "تفضل بزيارة موقع WorkTweaks أولاً لقراءة الدروس.",
        "WorkTweaks Website": "موقع WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "يتم نسخ حالة تحديث البرامج الأصلية احتياطيًا أولاً، حتى يمكن استعادتها لاحقًا.",
        "iOS 18 Icon Pack": "حزمة أيقونات iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "للقراءة فقط: يُستنسخ powerlog إلى مجلد temp الخاص بهذا التطبيق ويُفحص هناك. ولا يُكتب أي شيء أبدا في قاعدة بيانات النظام.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "تعرض «Jetsam & Crash» التقارير التي يكتبها iOS عندما يُنهي تطبيقا بسبب الذاكرة (Jetsam، bug_type 298)، أو عند تعطل تطبيق (309)، أو عند watchdog / kernel panic (210). افتح تقريرا لمعرفة السبب، أو شارك الملف الكامل، أو امسح كل التقارير لتحرير مساحة. في iOS 17 والإصدارات الأحدث، توجد تقارير التعطل (bug_type 309) في مخزن osanalytics الخاص بالنظام. أما أحداث Jetsam فتُحفظ في DiagnosticLogs، الذي لا يمكن لتجاوز الحماية فتحه، لذا قد لا تشملها هذه القائمة.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "لا تُحذف أبدا إلا ملفات .ips / .crash / .panic المدرجة. أما المجلدات نفسها فتُحفظ، ولا يُمس أي شيء آخر.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "تمت إزالة %d عنصر، وتم إفراغ %d، وتعذر مسح %d (قيد الاستخدام أو محمي).",
        "%d item(s) removed, %d emptied.": "تمت إزالة %d عنصر، وتم إفراغ %d.",
    ]

    // Round-2 strings for Brazilian Portuguese — 57 keys
    static let newStrings2PtBR: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ícones de apps do iOS 18 do pacote Beta de catwithabaloon/iOS-18-icon-pack. A arte é da Apple, extraída pelo autor de um iPhone 13 com jailbreak usando o Filza e redistribuída sob a GPL-3.0.",
        "As App Clips": "Como App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Como App Clips» marca os favoritos como App Clips em vez de WebClips.",
        "Backup OTA State": "Backup do estado OTA",
        "Beta Tester": "Testador Beta",
        "Deploy Package File Subscriptions": "Assinaturas de Arquivos de Pacotes Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Assinaturas de Arquivos de Pacotes Deploy são exclusivas do Premium — assinantes recebem cada novo pacote de jogos e câmera.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Assinaturas de Arquivos de Pacotes Deploy são apenas para assinantes Premium.",
        "Deselect all": "Desmarcar tudo",
        "Disable OTA": "Desativar OTA",
        "Disable OTA is locked": "Desativar OTA bloqueado",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Segue o idioma definido nos Ajustes do iOS. Volta para o inglês quando o idioma do seu sistema não é suportado.",
        "Hide Display Names": "Ocultar Nomes de Exibição",
        "Icons by catwithabaloon — GPL-3.0": "Ícones por catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "O Local Dev VPN foi removido da App Store em 10 de dezembro de 2026. Se você já o baixou antes, baixe-o novamente das suas compras. Caso contrário, compile-o você mesmo a partir do GitHub — isso exige uma conta paga do Apple Developer.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Método por Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Não é necessário fazer backup de fotos ou vídeos para este recurso.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Ainda não há pacotes de assinatura — novos pacotes de jogos e câmera aparecerão aqui quando estiverem prontos.",
        "OTA backup complete": "Backup OTA concluído",
        "OTA backup required to unlock": "É necessário um backup OTA para desbloquear",
        "OTA backup saves your current software-update state so it can be restored later.": "O backup OTA salva o estado atual da atualização de software para poder ser restaurado depois.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "O superaquecimento faz mal ao CI (o chip) e pode danificá-lo permanentemente.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Pacotes Deploy exclusivos do Premium — ajustes de jogos e câmera. Assinantes podem instalá-los.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Remover os ícones com tema ainda não está disponível — é preciso testar no dispositivo primeiro.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Substitua os ícones dos apps da tela inicial pelo conjunto de ícones do iOS 18, aplicados como favoritos WebClip por meio de uma restauração parcial.",
        "Saving OTA backup…": "Salvando backup OTA…",
        "Select all": "Selecionar tudo",
        "Select the apps to theme.": "Selecione os apps para aplicar o tema.",
        "Share Log": "Compartilhar Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Impede o iPhone de encontrar e baixar novas atualizações de software do iOS.",
        "Success": "Sucesso",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "O mecanismo de temas de ícones WebClip usado pelo pacote de ícones do iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "O pacote de ícones do iOS 18 é exclusivo do Premium — não há uso gratuito.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "A arte dos ícones é da Apple. Os ícones foram extraídos por catwithabaloon de um iPhone 13 com jailbreak usando o Filza e são redistribuídos sob a licença GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Estes pacotes são apenas para assinantes Premium. Obtenha uma assinatura para instalá-los.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Este pacote contém 35 ícones de apps do iOS 18, um por app, aplicados como favoritos WebClip na sua Tela de Início por meio de uma restauração parcial. Seus apps originais continuam instalados — os favoritos abrem os mesmos apps com os novos ícones.",
        "Visit the WorkTweaks website first to read the tutorials.": "Visite o site do WorkTweaks primeiro para ler os tutoriais.",
        "WorkTweaks Website": "Site do WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Seu estado original de atualização de software é copiado primeiro, para poder ser restaurado depois.",
        "iOS 18 Icon Pack": "Pacote de Ícones do iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Somente leitura: o powerlog é clonado para a pasta temporária deste app e inspecionado lá. Nada é escrito no banco de dados do sistema.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash lista os relatórios que o iOS escreve quando encerra um app por memória (Jetsam, bug_type 298), quando um app trava (309) ou em um watchdog / kernel panic (210). Abra um relatório para ver o motivo, compartilhe o arquivo completo ou limpe todos os relatórios para liberar espaço. No iOS 17 e posteriores, os relatórios de travamento (bug_type 309) ficam no armazenamento osanalytics do sistema. Os eventos Jetsam ficam em DiagnosticLogs, que este sandbox escape não consegue abrir, por isso esta lista pode não incluí-los.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Somente os arquivos .ips / .crash / .panic listados são apagados. As pastas em si são mantidas, e nada mais é tocado.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d item(ns) removido(s), %d esvaziado(s), %d não pôde(ram) ser limpo(s) (em uso ou protegido).",
        "%d item(s) removed, %d emptied.": "%d item(ns) removido(s), %d esvaziado(s).",
    ]

    // Round-2 strings for Spanish — 57 keys
    static let newStrings2Es: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 iconos de apps de iOS 18 del paquete Beta de catwithabaloon/iOS-18-icon-pack. El arte es de Apple, extraído por el autor de un iPhone 13 con jailbreak usando Filza y redistribuido bajo la GPL-3.0.",
        "As App Clips": "Como App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Como App Clips» marca los marcadores como App Clips en lugar de WebClips.",
        "Backup OTA State": "Copia de seguridad del estado OTA",
        "Beta Tester": "Probador Beta",
        "Deploy Package File Subscriptions": "Suscripciones de archivos de paquetes Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Las suscripciones de archivos de paquetes Deploy son solo para Premium — los suscriptores reciben cada nuevo paquete de juegos y cámara.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Las suscripciones de archivos de paquetes Deploy son solo para suscriptores Premium.",
        "Deselect all": "Deseleccionar todo",
        "Disable OTA": "Desactivar OTA",
        "Disable OTA is locked": "Desactivar OTA está bloqueado",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Sigue el idioma configurado en Ajustes de iOS. Vuelve al inglés cuando el idioma de tu sistema no es compatible.",
        "Hide Display Names": "Ocultar nombres visibles",
        "Icons by catwithabaloon — GPL-3.0": "Iconos por catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN se eliminó de la App Store el 10 de diciembre de 2026. Si ya lo descargaste antes, vuelve a descargarlo desde tus compras. Si no, compílalo tú mismo desde GitHub: eso requiere una cuenta de pago de Apple Developer.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Método por Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "No es necesario hacer una copia de seguridad de fotos o videos para esta función.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Aún no hay paquetes de suscripción — los nuevos paquetes de juegos y cámara aparecerán aquí cuando estén listos.",
        "OTA backup complete": "Copia de seguridad OTA completada",
        "OTA backup required to unlock": "Se necesita una copia de seguridad OTA para desbloquear",
        "OTA backup saves your current software-update state so it can be restored later.": "La copia de seguridad OTA guarda tu estado actual de actualización de software para poder restaurarlo después.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "El sobrecalentamiento es malo para el CI (el chip) y puede dañarlo permanentemente.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Paquetes Deploy solo para Premium — ajustes de juegos y cámara. Los suscriptores pueden instalarlos.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Eliminar los iconos con tema aún no está disponible — primero hay que probarlo en el dispositivo.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Reemplaza los iconos de las apps de tu pantalla de inicio con el conjunto de iconos de iOS 18, aplicados como marcadores WebClip mediante una restauración parcial.",
        "Saving OTA backup…": "Guardando copia de seguridad OTA…",
        "Select all": "Seleccionar todo",
        "Select the apps to theme.": "Selecciona las apps a las que aplicar el tema.",
        "Share Log": "Compartir Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Evita que el iPhone busque y descargue nuevas actualizaciones de software de iOS.",
        "Success": "Éxito",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "El mecanismo de temas de iconos WebClip que usa el paquete de iconos de iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "El paquete de iconos de iOS 18 es solo para Premium — no hay uso gratuito.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "El arte de los iconos es de Apple. Los iconos fueron extraídos por catwithabaloon de un iPhone 13 con jailbreak usando Filza y se redistribuyen bajo la licencia GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Estos paquetes son solo para suscriptores Premium. Consigue una suscripción para instalarlos.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Este paquete contiene 35 iconos de apps de iOS 18, uno por app, aplicados como marcadores WebClip en tu pantalla de inicio mediante una restauración parcial. Tus apps originales siguen instaladas — los marcadores abren las mismas apps con los nuevos iconos.",
        "Visit the WorkTweaks website first to read the tutorials.": "Visita primero el sitio web de WorkTweaks para leer los tutoriales.",
        "WorkTweaks Website": "Sitio web de WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Primero se hace una copia de seguridad de tu estado original de actualización de software, para poder restaurarlo después.",
        "iOS 18 Icon Pack": "Paquete de iconos de iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Solo lectura: el powerlog se clona en la carpeta temporal de esta app y se inspecciona allí. Nunca se escribe nada en la base de datos del sistema.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam y Crash muestra los informes que iOS escribe cuando cierra una app por memoria (Jetsam, bug_type 298), cuando una app falla (309) o en un watchdog / kernel panic (210). Abre un informe para ver el motivo, comparte el archivo completo o limpia todos los informes para liberar espacio. En iOS 17 y posteriores, los informes de fallos (bug_type 309) están en el almacén osanalytics del sistema. Los eventos Jetsam están en DiagnosticLogs, que este sandbox escape no puede abrir, por lo que es posible que esta lista no los incluya.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Solo se eliminan los archivos .ips / .crash / .panic listados. Las carpetas en sí se conservan y no se toca nada más.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d elemento(s) eliminado(s), %d vaciado(s), %d no se pudo(eron) limpiar (en uso o protegido).",
        "%d item(s) removed, %d emptied.": "%d elemento(s) eliminado(s), %d vaciado(s).",
    ]

    // Round-2 strings for French — 57 keys
    static let newStrings2Fr: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 icônes d'apps iOS 18 du pack Bêta de catwithabaloon/iOS-18-icon-pack. Les visuels appartiennent à Apple, extraits par l'auteur d'un iPhone 13 jailbreaké avec Filza et redistribués sous GPL-3.0.",
        "As App Clips": "En tant qu'App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "« En tant qu'App Clips » marque les signets comme App Clips au lieu de WebClips.",
        "Backup OTA State": "Sauvegarde de l'état OTA",
        "Beta Tester": "Bêta-testeur",
        "Deploy Package File Subscriptions": "Abonnements aux fichiers de paquets Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Les abonnements aux fichiers de paquets Deploy sont réservés à Premium — les abonnés reçoivent chaque nouveau paquet de jeux et d'appareil photo.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Les abonnements aux fichiers de paquets Deploy sont réservés aux abonnés Premium.",
        "Deselect all": "Tout désélectionner",
        "Disable OTA": "Désactiver OTA",
        "Disable OTA is locked": "Désactiver OTA est verrouillé",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Suit la langue définie dans les Réglages iOS. Revient à l'anglais lorsque la langue de votre système n'est pas prise en charge.",
        "Hide Display Names": "Masquer les noms affichés",
        "Icons by catwithabaloon — GPL-3.0": "Icônes par catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN a été retiré de l'App Store le 10 décembre 2026. Si vous l'aviez déjà téléchargé, retéléchargez-le depuis vos achats. Sinon, compilez-le vous-même depuis GitHub — cela nécessite un compte Apple Developer payant.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Méthode par Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Aucune sauvegarde de photos ou de vidéos n'est nécessaire pour cette fonctionnalité.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Aucun paquet d'abonnement pour l'instant — les nouveaux paquets de jeux et d'appareil photo apparaîtront ici dès qu'ils seront prêts.",
        "OTA backup complete": "Sauvegarde OTA terminée",
        "OTA backup required to unlock": "Une sauvegarde OTA est nécessaire pour déverrouiller",
        "OTA backup saves your current software-update state so it can be restored later.": "La sauvegarde OTA enregistre votre état actuel des mises à jour logicielles pour pouvoir le restaurer plus tard.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "La surchauffe est mauvaise pour le circuit intégré (la puce) et peut l'endommager définitivement.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Paquets Deploy réservés à Premium — tweaks de jeux et d'appareil photo. Les abonnés peuvent les installer.",
        "Removing the themed icons is not available yet — it needs a device test first.": "La suppression des icônes personnalisées n'est pas encore disponible — il faut d'abord un test sur l'appareil.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Remplacez les icônes d'apps de votre écran d'accueil par le jeu d'icônes iOS 18, appliquées sous forme de signets WebClip via une restauration partielle.",
        "Saving OTA backup…": "Enregistrement de la sauvegarde OTA…",
        "Select all": "Tout sélectionner",
        "Select the apps to theme.": "Sélectionnez les apps à personnaliser.",
        "Share Log": "Partager le Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Empêche votre iPhone de trouver et de télécharger les nouvelles mises à jour logicielles iOS.",
        "Success": "Succès",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Le mécanisme de personnalisation des icônes WebClip utilisé par le pack d'icônes iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Le pack d'icônes iOS 18 est réservé à Premium — aucune utilisation gratuite.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Les visuels des icônes appartiennent à Apple. Les icônes ont été extraites par catwithabaloon d'un iPhone 13 jailbreaké avec Filza et sont redistribuées sous licence GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Ces paquets sont réservés aux abonnés Premium. Obtenez un abonnement pour les installer.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Ce pack contient 35 icônes d'apps iOS 18, une par app, appliquées sous forme de signets WebClip sur votre écran d'accueil via une restauration partielle. Vos apps d'origine restent installées — les signets ouvrent les mêmes apps avec les nouvelles icônes.",
        "Visit the WorkTweaks website first to read the tutorials.": "Visitez d'abord le site web WorkTweaks pour lire les tutoriels.",
        "WorkTweaks Website": "Site web WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Votre état d'origine des mises à jour logicielles est d'abord sauvegardé, pour pouvoir être restauré plus tard.",
        "iOS 18 Icon Pack": "Pack d'icônes iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Lecture seule : le powerlog est cloné dans le dossier temporaire de cette app et inspecté là. Rien n'est jamais écrit dans la base de données système.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash liste les rapports qu'iOS écrit lorsqu'il ferme une app pour manque de mémoire (Jetsam, bug_type 298), lorsqu'une app plante (309) ou en cas de watchdog / kernel panic (210). Ouvrez un rapport pour voir la cause, partagez le fichier complet ou nettoyez tous les rapports pour libérer de l'espace. Sous iOS 17 et versions ultérieures, les rapports de plantage (bug_type 309) se trouvent dans le stockage osanalytics du système. Les événements Jetsam sont conservés dans DiagnosticLogs, que ce sandbox escape ne peut pas ouvrir, donc cette liste peut ne pas les inclure.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Seuls les fichiers .ips / .crash / .panic listés sont supprimés. Les dossiers eux-mêmes sont conservés, et rien d'autre n'est touché.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d élément(s) supprimé(s), %d vidé(s), %d n'a (n'ont) pas pu être nettoyé(s) (en cours d'utilisation ou protégé).",
        "%d item(s) removed, %d emptied.": "%d élément(s) supprimé(s), %d vidé(s).",
    ]

    // Round-2 strings for Malay (Malaysia) — 57 keys
    static let newStrings2Ms: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 daripada pek Beta catwithabaloon/iOS-18-icon-pack. Karya seni adalah milik Apple, diekstrak oleh penulis daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah GPL-3.0.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandakan penanda buku sebagai App Clips dan bukan WebClips.",
        "Backup OTA State": "Sandaran Keadaan OTA",
        "Beta Tester": "Penguji Beta",
        "Deploy Package File Subscriptions": "Langganan Fail Deploy Pakej",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Langganan Fail Deploy Pakej adalah khusus Premium — pelanggan mendapat setiap pakej permainan dan kamera baharu.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Langganan Fail Deploy Pakej hanya untuk pelanggan Premium.",
        "Deselect all": "Nyahpilih semua",
        "Disable OTA": "Nyahaktifkan OTA",
        "Disable OTA is locked": "Nyahaktifkan OTA dikunci",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikut bahasa yang ditetapkan dalam Tetapan iOS. Kembali ke bahasa Inggeris apabila bahasa sistem anda tidak disokong.",
        "Hide Display Names": "Sembunyikan Nama Paparan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN telah dialih keluar dari App Store pada 10 Disember 2026. Jika anda pernah memuat turunnya, muat turun semula dari pembelian anda. Jika tidak, bina sendiri dari GitHub — itu memerlukan akaun Apple Developer berbayar.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Kaedah oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tiada sandaran foto atau video diperlukan untuk ciri ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Tiada pakej langganan lagi — pakej permainan dan kamera baharu akan muncul di sini apabila sudah sedia.",
        "OTA backup complete": "Sandaran OTA selesai",
        "OTA backup required to unlock": "Sandaran OTA diperlukan untuk membuka kunci",
        "OTA backup saves your current software-update state so it can be restored later.": "Sandaran OTA menyimpan keadaan kemas kini perisian semasa anda supaya ia dapat dipulihkan kemudian.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Pemanasan berlebihan tidak baik untuk IC (cip) dan boleh merosakkannya secara kekal.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Pakej khusus Premium — tweak permainan dan kamera. Pelanggan boleh memasangnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Membuang ikon bertema belum tersedia — ia memerlukan ujian peranti terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Gantikan ikon aplikasi pada skrin utama anda dengan set ikon iOS 18, digunakan sebagai penanda buku WebClip melalui pemulihan separa.",
        "Saving OTA backup…": "Menyimpan sandaran OTA…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi untuk diberikan tema.",
        "Share Log": "Kongsi Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Menghentikan iPhone anda daripada mencari dan memuat turun kemas kini perisian iOS baharu.",
        "Success": "Berjaya",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme tema ikon WebClip yang digunakan oleh pek ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pek ikon iOS 18 adalah khusus Premium — tiada penggunaan percuma.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Karya seni ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah lesen GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Pakej-pakej ini hanya untuk pelanggan Premium. Dapatkan langganan untuk memasangnya.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Pek ini mengandungi 35 ikon aplikasi iOS 18, satu untuk setiap aplikasi, digunakan sebagai penanda buku WebClip pada Skrin Utama anda melalui pemulihan separa. Aplikasi asal anda kekal dipasang — penanda buku membuka aplikasi yang sama dengan ikon baharu.",
        "Visit the WorkTweaks website first to read the tutorials.": "Lawati laman web WorkTweaks dahulu untuk membaca tutorial.",
        "WorkTweaks Website": "Laman Web WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Keadaan kemas kini perisian asal anda disandarkan dahulu, supaya ia dapat dipulihkan kemudian.",
        "iOS 18 Icon Pack": "Pek Ikon iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Baca sahaja: powerlog diklon ke folder temp aplikasi ini dan diperiksa di sana. Tiada apa-apa yang ditulis ke pangkalan data sistem.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash menyenaraikan laporan yang ditulis oleh iOS apabila ia menamatkan aplikasi kerana memori (Jetsam, bug_type 298), apabila aplikasi ranap (309), atau semasa watchdog / kernel panic (210). Buka laporan untuk melihat sebabnya, kongsi fail penuh, atau bersihkan semua laporan untuk mengosongkan ruang. Pada iOS 17 dan yang lebih baharu, laporan ranap (bug_type 309) berada dalam storan osanalytics sistem. Peristiwa Jetsam disimpan dalam DiagnosticLogs, yang tidak dapat dibuka oleh sandbox escape ini, jadi senarai ini mungkin tidak merangkuminya.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Hanya fail .ips / .crash / .panic yang disenaraikan sahaja dipadamkan. Folder itu sendiri dikekalkan, dan tiada apa-apa lagi disentuh.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d item dialih keluar, %d dikosongkan, %d tidak dapat dibersihkan (sedang digunakan atau dilindungi).",
        "%d item(s) removed, %d emptied.": "%d item dialih keluar, %d dikosongkan.",
    ]

    // Round-2 strings for Malay (Brunei) — verbatim copy of ms — 57 keys
    static let newStrings2MsBN: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 daripada pek Beta catwithabaloon/iOS-18-icon-pack. Karya seni adalah milik Apple, diekstrak oleh penulis daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah GPL-3.0.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandakan penanda buku sebagai App Clips dan bukan WebClips.",
        "Backup OTA State": "Sandaran Keadaan OTA",
        "Beta Tester": "Penguji Beta",
        "Deploy Package File Subscriptions": "Langganan Fail Deploy Pakej",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Langganan Fail Deploy Pakej adalah khusus Premium — pelanggan mendapat setiap pakej permainan dan kamera baharu.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Langganan Fail Deploy Pakej hanya untuk pelanggan Premium.",
        "Deselect all": "Nyahpilih semua",
        "Disable OTA": "Nyahaktifkan OTA",
        "Disable OTA is locked": "Nyahaktifkan OTA dikunci",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikut bahasa yang ditetapkan dalam Tetapan iOS. Kembali ke bahasa Inggeris apabila bahasa sistem anda tidak disokong.",
        "Hide Display Names": "Sembunyikan Nama Paparan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN telah dialih keluar dari App Store pada 10 Disember 2026. Jika anda pernah memuat turunnya, muat turun semula dari pembelian anda. Jika tidak, bina sendiri dari GitHub — itu memerlukan akaun Apple Developer berbayar.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Kaedah oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tiada sandaran foto atau video diperlukan untuk ciri ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Tiada pakej langganan lagi — pakej permainan dan kamera baharu akan muncul di sini apabila sudah sedia.",
        "OTA backup complete": "Sandaran OTA selesai",
        "OTA backup required to unlock": "Sandaran OTA diperlukan untuk membuka kunci",
        "OTA backup saves your current software-update state so it can be restored later.": "Sandaran OTA menyimpan keadaan kemas kini perisian semasa anda supaya ia dapat dipulihkan kemudian.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Pemanasan berlebihan tidak baik untuk IC (cip) dan boleh merosakkannya secara kekal.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Pakej khusus Premium — tweak permainan dan kamera. Pelanggan boleh memasangnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Membuang ikon bertema belum tersedia — ia memerlukan ujian peranti terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Gantikan ikon aplikasi pada skrin utama anda dengan set ikon iOS 18, digunakan sebagai penanda buku WebClip melalui pemulihan separa.",
        "Saving OTA backup…": "Menyimpan sandaran OTA…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi untuk diberikan tema.",
        "Share Log": "Kongsi Log",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Menghentikan iPhone anda daripada mencari dan memuat turun kemas kini perisian iOS baharu.",
        "Success": "Berjaya",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme tema ikon WebClip yang digunakan oleh pek ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pek ikon iOS 18 adalah khusus Premium — tiada penggunaan percuma.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Karya seni ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah lesen GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Pakej-pakej ini hanya untuk pelanggan Premium. Dapatkan langganan untuk memasangnya.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Pek ini mengandungi 35 ikon aplikasi iOS 18, satu untuk setiap aplikasi, digunakan sebagai penanda buku WebClip pada Skrin Utama anda melalui pemulihan separa. Aplikasi asal anda kekal dipasang — penanda buku membuka aplikasi yang sama dengan ikon baharu.",
        "Visit the WorkTweaks website first to read the tutorials.": "Lawati laman web WorkTweaks dahulu untuk membaca tutorial.",
        "WorkTweaks Website": "Laman Web WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Keadaan kemas kini perisian asal anda disandarkan dahulu, supaya ia dapat dipulihkan kemudian.",
        "iOS 18 Icon Pack": "Pek Ikon iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Baca sahaja: powerlog diklon ke folder temp aplikasi ini dan diperiksa di sana. Tiada apa-apa yang ditulis ke pangkalan data sistem.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash menyenaraikan laporan yang ditulis oleh iOS apabila ia menamatkan aplikasi kerana memori (Jetsam, bug_type 298), apabila aplikasi ranap (309), atau semasa watchdog / kernel panic (210). Buka laporan untuk melihat sebabnya, kongsi fail penuh, atau bersihkan semua laporan untuk mengosongkan ruang. Pada iOS 17 dan yang lebih baharu, laporan ranap (bug_type 309) berada dalam storan osanalytics sistem. Peristiwa Jetsam disimpan dalam DiagnosticLogs, yang tidak dapat dibuka oleh sandbox escape ini, jadi senarai ini mungkin tidak merangkuminya.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Hanya fail .ips / .crash / .panic yang disenaraikan sahaja dipadamkan. Folder itu sendiri dikekalkan, dan tiada apa-apa lagi disentuh.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d item dialih keluar, %d dikosongkan, %d tidak dapat dibersihkan (sedang digunakan atau dilindungi).",
        "%d item(s) removed, %d emptied.": "%d item dialih keluar, %d dikosongkan.",
    ]

    // Round-2 strings for Persian (Iran) — 39 keys
    static let newStrings2Fa: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "۳۵ آیکون برنامه iOS 18 از بسته Beta در catwithabaloon/iOS-18-icon-pack. آثار هنری متعلق به Apple است، توسط نویسنده از یک iPhone 13 جیلبریک‌شده با Filza استخراج شده و تحت GPL-3.0 بازنشر می‌شود.",
        "As App Clips": "به‌عنوان App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«به‌عنوان App Clips» بوکمارک‌ها را به‌جای WebClips به‌عنوان App Clips علامت می‌زند.",
        "Beta Tester": "آزمایش‌کننده بتا",
        "Deploy Package File Subscriptions": "اشتراک‌های فایل Deploy بسته",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "اشتراک‌های فایل Deploy بسته فقط برای Premium است — مشترکان هر بسته جدید بازی و دوربین را دریافت می‌کنند.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "اشتراک‌های فایل Deploy بسته فقط برای مشترکان Premium است.",
        "Deselect all": "لغو انتخاب همه",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "از زبانی که در تنظیمات iOS تعیین شده است پیروی می‌کند. وقتی زبان سیستم شما پشتیبانی نمی‌شود به انگلیسی برمی‌گردد.",
        "Hide Display Names": "پنهان کردن نام‌های نمایشی",
        "Icons by catwithabaloon — GPL-3.0": "آیکون‌ها از catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN در ۱۰ دسامبر ۲۰۲۶ از App Store حذف شد. اگر قبلاً آن را دانلود کرده‌اید، دوباره از خریدهای خود دانلود کنید. در غیر این صورت، خودتان آن را از GitHub بسازید — این کار به حساب پولی Apple Developer نیاز دارد.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "روش Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "برای این قابلیت نیازی به پشتیبان‌گیری از عکس یا ویدیو نیست.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "هنوز بسته اشتراکی وجود ندارد — بسته‌های جدید بازی و دوربین وقتی آماده شوند اینجا ظاهر می‌شوند.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "داغ شدن بیش از حد برای آی‌سی (تراشه) مضر است و می‌تواند برای همیشه به آن آسیب بزند.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "بسته‌های Deploy فقط برای Premium — توییک‌های بازی و دوربین. مشترکان می‌توانند آن‌ها را نصب کنند.",
        "Removing the themed icons is not available yet — it needs a device test first.": "حذف آیکون‌های تم‌دار هنوز در دسترس نیست — اول به آزمایش روی دستگاه نیاز است.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "آیکون‌های برنامه را در صفحه اصلی خود با مجموعه آیکون iOS 18 جایگزین کنید، که از طریق بازیابی جزئی به‌صورت بوکمارک WebClip اعمال می‌شوند.",
        "Select all": "انتخاب همه",
        "Select the apps to theme.": "برنامه‌هایی را که می‌خواهید تم بدهید انتخاب کنید.",
        "Share Log": "اشتراک‌گذاری گزارش",
        "Success": "موفقیت",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "مکانیزم تم آیکون WebClip که بسته آیکون iOS 18 از آن استفاده می‌کند (HomeDomain Library/WebClips/*.webclip، Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "بسته آیکون iOS 18 فقط برای Premium است — استفاده رایگان ندارد.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "آثار هنری آیکون‌ها متعلق به Apple است. این آیکون‌ها توسط catwithabaloon از یک iPhone 13 جیلبریک‌شده با Filza استخراج شده‌اند و تحت مجوز GPL-3.0 بازنشر می‌شوند.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "این بسته‌ها فقط برای مشترکان Premium است. برای نصب آن‌ها اشتراک بگیرید.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "این بسته شامل ۳۵ آیکون برنامه iOS 18 است، برای هر برنامه یک آیکون، که از طریق بازیابی جزئی به‌صورت بوکمارک WebClip در صفحه اصلی شما اعمال می‌شوند. برنامه‌های اصلی شما نصب باقی می‌مانند — بوکمارک‌ها همان برنامه‌ها را با آیکون‌های جدید باز می‌کنند.",
        "iOS 18 Icon Pack": "بسته آیکون iOS 18",
    ]

    // Round-2 strings for Romanian — 57 keys
    static let newStrings2Ro: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 de pictograme de aplicații iOS 18 din pachetul Beta catwithabaloon/iOS-18-icon-pack. Grafica aparține Apple, extrasă de autor dintr-un iPhone 13 cu jailbreak, folosind Filza, și redistribuită sub GPL-3.0.",
        "As App Clips": "Ca App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Ca App Clips» marchează marcajele ca App Clips în loc de WebClips.",
        "Backup OTA State": "Copie de rezervă a stării OTA",
        "Beta Tester": "Tester Beta",
        "Deploy Package File Subscriptions": "Abonamente la fișiere de pachete Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Abonamentele la fișiere de pachete Deploy sunt doar pentru Premium — abonații primesc fiecare pachet nou de jocuri și cameră.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Abonamentele la fișiere de pachete Deploy sunt doar pentru abonații Premium.",
        "Deselect all": "Deselectează tot",
        "Disable OTA": "Dezactivează OTA",
        "Disable OTA is locked": "Dezactivarea OTA este blocată",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Urmărește limba setată în Configurările iOS. Revine la engleză când limba sistemului tău nu este acceptată.",
        "Hide Display Names": "Ascunde numele afișate",
        "Icons by catwithabaloon — GPL-3.0": "Pictograme de catwithabaloon — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN a fost eliminat din App Store pe 10 decembrie 2026. Dacă l-ai descărcat înainte, descarcă-l din nou din achizițiile tale. În caz contrar, compilează-l singur din GitHub — este nevoie de un cont Apple Developer plătit.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Metodă de Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Nu este nevoie de o copie de rezervă pentru fotografii sau videoclipuri pentru această funcție.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Încă nu există pachete de abonament — pachetele noi de jocuri și cameră vor apărea aici când vor fi gata.",
        "OTA backup complete": "Copia de rezervă OTA a fost finalizată",
        "OTA backup required to unlock": "Este necesară o copie de rezervă OTA pentru deblocare",
        "OTA backup saves your current software-update state so it can be restored later.": "Copia de rezervă OTA salvează starea actuală a actualizărilor software, pentru a putea fi restaurată ulterior.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "Supraîncălzirea dăunează circuitului integrat (cipului) și îl poate deteriora permanent.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Pachete Deploy doar pentru Premium — tweak-uri pentru jocuri și cameră. Abonații le pot instala.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Eliminarea pictogramelor cu temă nu este încă disponibilă — este nevoie mai întâi de un test pe dispozitiv.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Înlocuiește pictogramele aplicațiilor de pe ecranul principal cu setul de pictograme iOS 18, aplicate ca marcaje WebClip printr-o restaurare parțială.",
        "Saving OTA backup…": "Se salvează copia de rezervă OTA…",
        "Select all": "Selectează tot",
        "Select the apps to theme.": "Selectează aplicațiile cărora să le aplici tema.",
        "Share Log": "Partajează jurnalul",
        "Stops your iPhone from finding and downloading new iOS software updates.": "Împiedică iPhone-ul să găsească și să descarce noi actualizări software iOS.",
        "Success": "Succes",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mecanismul de teme pentru pictograme WebClip folosit de pachetul de pictograme iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pachetul de pictograme iOS 18 este doar pentru Premium — fără utilizare gratuită.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Grafica pictogramelor aparține Apple. Pictogramele au fost extrase de catwithabaloon dintr-un iPhone 13 cu jailbreak, folosind Filza, și sunt redistribuite sub licența GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Aceste pachete sunt doar pentru abonații Premium. Obține un abonament pentru a le instala.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Acest pachet conține 35 de pictograme de aplicații iOS 18, câte una pentru fiecare aplicație, aplicate ca marcaje WebClip pe ecranul principal printr-o restaurare parțială. Aplicațiile tale originale rămân instalate — marcajele deschid aceleași aplicații cu pictogramele noi.",
        "Visit the WorkTweaks website first to read the tutorials.": "Vizitează mai întâi site-ul WorkTweaks pentru a citi tutorialele.",
        "WorkTweaks Website": "Site-ul WorkTweaks",
        "Your original software-update state is backed up first, so it can be restored later.": "Starea inițială a actualizărilor software este copiată mai întâi, pentru a putea fi restaurată ulterior.",
        "iOS 18 Icon Pack": "Pachet de pictograme iOS 18",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "Doar citire: powerlog-ul este clonat în folderul temporar al acestei aplicații și inspectat acolo. Nu se scrie niciodată nimic în baza de date a sistemului.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam & Crash listează rapoartele pe care iOS le scrie când închide o aplicație din lipsă de memorie (Jetsam, bug_type 298), când o aplicație se blochează (309) sau la un watchdog / kernel panic (210). Deschide un raport ca să vezi motivul, distribuie fișierul complet sau curăță toate rapoartele pentru a elibera spațiu. Pe iOS 17 și versiunile ulterioare, rapoartele de blocare (bug_type 309) se află în stocarea osanalytics a sistemului. Evenimentele Jetsam sunt păstrate în DiagnosticLogs, pe care acest sandbox escape nu îl poate deschide, deci este posibil ca această listă să nu le includă.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "Sunt șterse doar fișierele .ips / .crash / .panic listate. Folderele în sine sunt păstrate și nimic altceva nu este atins.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d element(e) eliminat(e), %d golit(e), %d nu a(u) putut fi curățat(e) (în uz sau protejat).",
        "%d item(s) removed, %d emptied.": "%d element(e) eliminat(e), %d golit(e).",
    ]

    // Round-2 strings for Urdu (Pakistan) — 39 keys
    static let newStrings2Ur: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "catwithabaloon/iOS-18-icon-pack کے Beta پیک سے 35 iOS 18 ایپ آئیکنز۔ آرٹ ورک Apple کا ہے، مصنف نے اسے Filza کے ساتھ جیل بریک شدہ iPhone 13 سے نکالا ہے اور GPL-3.0 کے تحت دوبارہ تقسیم کیا جاتا ہے۔",
        "As App Clips": "App Clips کے طور پر",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "App Clips کے طور پر بک مارکس کو WebClips کے بجائے App Clips کے طور پر نشان زد کرتا ہے۔",
        "Beta Tester": "بیٹا ٹیسٹر",
        "Deploy Package File Subscriptions": "Deploy پیکیج فائل سبسکرپشنز",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Deploy پیکیج فائل سبسکرپشنز صرف Premium کے لیے ہیں — سبسکرائبرز کو ہر نیا گیم اور کیمرہ پیکج ملتا ہے۔",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Deploy پیکیج فائل سبسکرپشنز صرف Premium سبسکرائبرز کے لیے ہیں۔",
        "Deselect all": "سب غیر منتخب کریں",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "iOS سیٹنگز میں مقرر کردہ زبان کی پیروی کرتا ہے۔ جب آپ کی سسٹم زبان سپورٹ نہیں ہوتی تو انگریزی پر واپس آ جاتا ہے۔",
        "Hide Display Names": "ڈسپلے نام چھپائیں",
        "Icons by catwithabaloon — GPL-3.0": "catwithabaloon کے آئیکنز — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN کو 10 دسمبر 2026 کو App Store سے ہٹا دیا گیا۔ اگر آپ نے اسے پہلے ڈاؤن لوڈ کیا تھا، تو اسے اپنی خریداریوں سے دوبارہ ڈاؤن لوڈ کریں۔ ورنہ، اسے خود GitHub سے بنائیں — اس کے لیے ادا شدہ Apple Developer اکاؤنٹ درکار ہے۔",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Cowabunga Lite کا طریقہ (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "اس فیچر کے لیے فوٹو یا ویڈیو بیک اپ کی ضرورت نہیں ہے۔",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "ابھی کوئی سبسکرپشن پیکج نہیں ہے — نئے گیم اور کیمرہ پیکجز تیار ہوتے ہی یہاں نظر آئیں گے۔",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "زیادہ گرم ہونا آئی سی (چپ) کے لیے نقصان دہ ہے اور اسے مستقل طور پر خراب کر سکتا ہے۔",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium کے لیے خصوصی Deploy پیکیجز — گیم اور کیمرہ ٹویکس۔ سبسکرائبرز انہیں انسٹال کر سکتے ہیں۔",
        "Removing the themed icons is not available yet — it needs a device test first.": "تھیم والے آئیکنز ہٹانا ابھی دستیاب نہیں ہے — پہلے ڈیوائس ٹیسٹ ضروری ہے۔",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "اپنی ہوم اسکرین پر ایپ آئیکنز کو iOS 18 آئیکن سیٹ سے بدلیں، جو جزوی ریسٹور کے ذریعے WebClip بک مارکس کے طور پر لگائے جاتے ہیں۔",
        "Select all": "سب منتخب کریں",
        "Select the apps to theme.": "وہ ایپس منتخب کریں جن پر تھیم لگانی ہے۔",
        "Share Log": "لاگ شیئر کریں",
        "Success": "کامیابی",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 آئیکن پیک میں استعمال ہونے والا WebClip آئیکن تھیمنگ میکانزم (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png)۔",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 آئیکن پیک صرف Premium کے لیے ہے — کوئی مفت استعمال نہیں ہے۔",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "آئیکن آرٹ ورک Apple کا ہے۔ یہ آئیکنز catwithabaloon نے Filza کے ساتھ جیل بریک شدہ iPhone 13 سے نکالے ہیں اور GPL-3.0 لائسنس کے تحت دوبارہ تقسیم کیے جاتے ہیں۔",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "یہ پیکجز صرف Premium سبسکرائبرز کے لیے ہیں۔ انہیں انسٹال کرنے کے لیے سبسکرپشن حاصل کریں۔",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "اس پیک میں 35 iOS 18 ایپ آئیکنز ہیں، ہر ایپ کے لیے ایک، جو جزوی ریسٹور کے ذریعے آپ کی ہوم اسکرین پر WebClip بک مارکس کے طور پر لگائے جاتے ہیں۔ آپ کی اصل ایپس انسٹال رہتی ہیں — بک مارکس وہی ایپس نئے آئیکنز کے ساتھ کھولتے ہیں۔",
        "iOS 18 Icon Pack": "iOS 18 آئیکن پیک",
    ]

    // Round-2 strings for Chinese Traditional (Hong Kong) — 57 keys
    static let newStrings2ZhHK: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 個 iOS 18 App 圖示，來自 catwithabaloon/iOS-18-icon-pack 的 Beta 包。artwork 歸 Apple 所有，由作者使用 Filza 從一部已越獄的 iPhone 13 中提取，並依據 GPL-3.0 重新分發。",
        "As App Clips": "作為 App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "「作為 App Clips」會將書籤標記為 App Clips，而不是 WebClips。",
        "Backup OTA State": "備份 OTA 狀態",
        "Beta Tester": "Beta 測試員",
        "Deploy Package File Subscriptions": "部署套件檔案訂閱",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "部署套件檔案訂閱僅限 Premium——訂閱者可獲得每一個新的遊戲和相機套裝。",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "部署套件檔案訂閱僅供 Premium 訂閱者使用。",
        "Deselect all": "取消全選",
        "Disable OTA": "關閉 OTA",
        "Disable OTA is locked": "關閉 OTA 已鎖定",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "跟隨在 iOS 設定中設定的語言。當您的系統語言不受支援時，將返回英文。",
        "Hide Display Names": "隱藏顯示名稱",
        "Icons by catwithabaloon — GPL-3.0": "圖示由 catwithabaloon 提供 — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN 已於 2026 年 12 月 10 日從 App Store 下架。如果你以前下載過，請從你的已購項目中重新下載。否則請自行從 GitHub 構建——這需要付費的 Apple Developer 帳號。",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "方法來自 Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "此功能不需要備份相片或影片。",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "暫無訂閱套裝——新的遊戲和相機套裝準備就緒後會在此處顯示。",
        "OTA backup complete": "OTA 備份完成",
        "OTA backup required to unlock": "需要 OTA 備份才能解鎖",
        "OTA backup saves your current software-update state so it can be restored later.": "OTA 備份會儲存你目前的軟件更新狀態，以便日後還原。",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "過熱對 IC（晶片）有害，並可能造成永久性損壞。",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 專屬部署套件——遊戲與相機優化。訂閱者可以安裝它們。",
        "Removing the themed icons is not available yet — it needs a device test first.": "尚無法移除已更換主題的圖示——需要先在裝置上測試。",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "將主畫面上的 App 圖示更換為 iOS 18 圖示集，透過部分還原以 WebClip 書籤的形式套用。",
        "Saving OTA backup…": "正在儲存 OTA 備份…",
        "Select all": "全選",
        "Select the apps to theme.": "選擇要更換主題的 App。",
        "Share Log": "分享記錄",
        "Stops your iPhone from finding and downloading new iOS software updates.": "阻止你的 iPhone 尋找並下載新的 iOS 軟件更新。",
        "Success": "成功",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 圖示包使用的 WebClip 圖示主題機制（HomeDomain Library/WebClips/*.webclip，Info.plist + icon.png）。",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 圖示包僅限 Premium——沒有免費使用機會。",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "圖示 artwork 歸 Apple 所有。這些圖示由 catwithabaloon 使用 Filza 從一部已越獄的 iPhone 13 中提取，並依據 GPL-3.0 授權重新分發。",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "這些套裝僅供 Premium 訂閱者使用。請訂閱後安裝。",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "此包包含 35 個 iOS 18 App 圖示，每個 App 一個，透過部分還原以 WebClip 書籤的形式套用到您的主畫面。您的原始 App 仍會保留——書籤會以新圖示開啟相同的 App。",
        "Visit the WorkTweaks website first to read the tutorials.": "先去 WorkTweaks 網站睇吓教學。",
        "WorkTweaks Website": "WorkTweaks 網站",
        "Your original software-update state is backed up first, so it can be restored later.": "系統會先備份你原本的軟件更新狀態，以便日後還原。",
        "iOS 18 Icon Pack": "iOS 18 圖示包",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "唯讀：powerlog 會被複製到此 App 的暫存資料夾中並在其中檢查。絕不會向系統資料庫寫入任何內容。",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam 與當機列表顯示 iOS 在因記憶體終止 App（Jetsam，bug_type 298）、App 當機（309）或看門狗／核心恐慌（210）時寫入的報告。開啟報告查看原因，分享完整檔案，或清理全部報告以釋放空間。在 iOS 17 及更高版本中，當機報告（bug_type 309）位於系統 osanalytics 儲存空間。Jetsam 事件保存在 DiagnosticLogs 中，沙箱逃逸無法開啟，因此本列表可能不包含它們。",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "僅刪除所列出的 .ips / .crash / .panic 檔案。資料夾本身會保留，不會動其他任何內容。",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "已刪除 %d 項，已清空 %d 項，%d 項無法清除（正在使用或受保護）。",
        "%d item(s) removed, %d emptied.": "已刪除 %d 項，已清空 %d 項。",
    ]

    // Round-2 strings for Korean (North Korea, standard Korean) — 57 keys
    static let newStrings2KoKP: [String: String] = [

        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "catwithabaloon/iOS-18-icon-pack 베타 팩의 iOS 18 앱 아이콘 35개. 아트워크는 Apple의 것이며, 작성자가 Filza를 사용해 탈옥된 iPhone 13에서 추출했고 GPL-3.0에 따라 재배포됩니다.",
        "As App Clips": "App Clips로",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "App Clips로 설정하면 책갈피가 WebClips가 아닌 App Clips로 표시됩니다.",
        "Backup OTA State": "OTA 상태 백업",
        "Beta Tester": "베타 테스터",
        "Deploy Package File Subscriptions": "Deploy 패키지 파일 구독",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Deploy 패키지 파일 구독은 Premium 전용입니다 — 구독자는 모든 새 게임 및 카메라 패키지를 받습니다.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Deploy 패키지 파일 구독은 Premium 구독자 전용입니다.",
        "Deselect all": "모두 선택 해제",
        "Disable OTA": "OTA 끄기",
        "Disable OTA is locked": "OTA 끄기가 잠겨 있습니다",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "iOS 설정에 지정된 언어를 따릅니다. 시스템 언어가 지원되지 않으면 영어로 돌아갑니다.",
        "Hide Display Names": "표시 이름 숨기기",
        "Icons by catwithabaloon — GPL-3.0": "catwithabaloon 아이콘 — GPL-3.0",
        "Local Dev VPN was removed from the App Store on 10 December 2026. If you downloaded it before, redownload it from your purchases. Otherwise, build it yourself from GitHub — that needs a paid Apple Developer account.": "Local Dev VPN은 2026년 12월 10일에 App Store에서 삭제되었습니다. 이전에 다운로드한 적이 있다면 구매 내역에서 다시 다운로드하세요. 그렇지 않으면 GitHub에서 직접 빌드하세요 — 유료 Apple Developer 계정이 필요합니다.",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Cowabunga Lite (leminlimez) 방식 — GPL-3.0",
        "No photo or video backup is needed for this feature.": "이 기능에는 사진 또는 비디오 백업이 필요하지 않습니다.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "아직 구독 패키지가 없습니다 — 새 게임 및 카메라 패키지가 준비되면 여기에 표시됩니다.",
        "OTA backup complete": "OTA 백업 완료",
        "OTA backup required to unlock": "잠금을 해제하려면 OTA 백업이 필요합니다",
        "OTA backup saves your current software-update state so it can be restored later.": "OTA 백업은 나중에 복원할 수 있도록 현재 소프트웨어 업데이트 상태를 저장합니다.",
        "Overheating is bad for the IC (the chip) and can damage it permanently.": "과열은 IC(칩)에 해로우며 영구적으로 손상시킬 수 있습니다.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 전용 Deploy 패키지 — 게임 및 카메라 트윅. 구독자는 설치할 수 있습니다.",
        "Removing the themed icons is not available yet — it needs a device test first.": "테마가 적용된 아이콘 제거는 아직 사용할 수 없습니다 — 먼저 기기 테스트가 필요합니다.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "홈 화면의 앱 아이콘을 iOS 18 아이콘 세트로 교체합니다. 부분 복원을 통해 WebClip 책갈피로 적용됩니다.",
        "Saving OTA backup…": "OTA 백업 저장 중…",
        "Select all": "모두 선택",
        "Select the apps to theme.": "테마를 적용할 앱을 선택하세요.",
        "Share Log": "로그 공유",
        "Stops your iPhone from finding and downloading new iOS software updates.": "iPhone이 새로운 iOS 소프트웨어 업데이트를 찾고 다운로드하지 못하도록 합니다.",
        "Success": "성공",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 아이콘 팩에서 사용하는 WebClip 아이콘 테마 메커니즘(HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 아이콘 팩은 Premium 전용입니다 — 무료 사용이 없습니다.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "아이콘 아트워크는 Apple의 것입니다. 이 아이콘은 catwithabaloon이 Filza를 사용해 탈옥된 iPhone 13에서 추출했으며 GPL-3.0 라이선스에 따라 재배포됩니다.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "이 패키지는 Premium 구독자 전용입니다. 설치하려면 구독하세요.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "이 팩에는 35개의 iOS 18 앱 아이콘이 포함되어 있으며, 앱당 하나씩 부분 복원을 통해 홈 화면에 WebClip 책갈피로 적용됩니다. 원래 앱은 그대로 설치되어 있습니다 — 책갈피는 새 아이콘으로 같은 앱을 엽니다.",
        "Visit the WorkTweaks website first to read the tutorials.": "먼저 WorkTweaks 웹사이트를 방문하여 튜토리얼을 읽어보세요.",
        "WorkTweaks Website": "WorkTweaks 웹사이트",
        "Your original software-update state is backed up first, so it can be restored later.": "원래 소프트웨어 업데이트 상태를 먼저 백업하므로 나중에 복원할 수 있습니다.",
        "iOS 18 Icon Pack": "iOS 18 아이콘 팩",
        "Read-only: the powerlog is cloned into this app's temp folder and inspected there. Nothing is ever written to the system database.": "읽기 전용: powerlog은 이 앱의 임시 폴더에 복제되어 그곳에서 검사됩니다. 시스템 데이터베이스에는 아무것도 기록되지 않습니다.",
        "Jetsam & Crash lists the reports iOS writes when it kills an app for memory (Jetsam, bug_type 298), when an app crashes (309), or on a watchdog / kernel panic (210). Open a report to see why it died, share the full file, or clean all reports to free space. On iOS 17 and later, crash reports (bug_type 309) live in the system osanalytics store. Jetsam events are filed in DiagnosticLogs, which this escape cannot open, so this list may not include them.": "Jetsam 및 충돌은 iOS가 메모리 부족으로 앱을 종료할 때(Jetsam, bug_type 298), 앱이 충돌할 때(309), 또는 워치독/커널 패닉(210) 시 작성하는 보고서를 나열합니다. 보고서를 열어 원인을 확인하거나, 전체 파일을 공유하거나, 모든 보고서를 정리하여 공간을 확보하십시오. iOS 17 이상에서는 충돌 보고서(bug_type 309)가 시스템 osanalytics 저장소에 있습니다. Jetsam 이벤트는 DiagnosticLogs에 저장되며 이 샌드박스 탈출은 이를 열 수 없으므로 이 목록에 포함되지 않을 수 있습니다.",
        "Only the listed .ips / .crash / .panic files are ever deleted. The folders themselves are kept, and nothing else is touched.": "나열된 .ips / .crash / .panic 파일만 삭제됩니다. 폴더 자체는 유지되며 다른 것은 건드리지 않습니다.",
        "%d item(s) removed, %d emptied, %d could not be cleared (in use or protected).": "%d개 항목 삭제됨, %d개 비워짐, %d개를 지울 수 없음(사용 중이거나 보호됨).",
        "%d item(s) removed, %d emptied.": "%d개 항목 삭제됨, %d개 비워짐.",
    ]

    // Round-2 British-spelling addition for English (en-SG) — 1 key
    static let enSG2: [String: String] = [
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 licence.",
    ]

    // Round-2 British-spelling addition for English (en-PG) — 1 key
    static let enPG2: [String: String] = [
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 licence.",
    ]

    // Round-2 British-spelling addition for English (en-NG) — 1 key
    static let enNG2: [String: String] = [
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 licence.",
    ]

}
