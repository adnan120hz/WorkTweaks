// WTLangRound2.swift — WorkTweaks round-2 string additions
//
// GENERATED FILE — do not hand-edit. Source data: translation JSONs
// in /tmp/wt-r2/ (translations.json, keys.json). Regenerate with
// /tmp/wt-r2/gen_swift.py if the JSONs change.
// See thermal-di-build-2/BUILD-NOTES-TRANSLATIONS.md for coverage,
// validation results, and the flagged items.
//
// WHAT THIS FILE IS (35 English keys, from 5 parts):
//  - Show Supervision Mode (PATCHES-A.md §7): 9 keys
//  - WebClip icon pack (BUILD-NOTES-WEBCLIP.md §6 / PATCHES-WEBCLIP.md §6): 12 keys
//  - Deploy Package File Subscriptions (BUILD-NOTES-DEPLOY.md §6): 6 keys
//  - System language (BUILD-NOTES-SYSTEMLANG.md §6): 2 keys
//  - Icon-pack credit (BUILD-NOTES-ICONPACK.md §6): 6 keys
//
// COVERAGE:
//  - 15 non-English languages x 33 keys each (id, vi, ru, zh-Hans, ar,
//    pt-BR, es, fr, ms, ms-BN, fa, ro, ur, zh-HK, ko-KP).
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

// MARK: - Round-2 additions (33 keys per language)
//
// Merge each dict into its table at registration (see PATCHES-TRANSLATIONS.md).

extension WTStrings {
    // Round-2 strings for Indonesian — 33 keys
    static let newStrings2ID: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 dari paket Beta catwithabaloon/iOS-18-icon-pack. Artwork adalah milik Apple, diekstrak oleh penulis dari iPhone 13 yang sudah di-jailbreak dengan Filza dan didistribusikan ulang di bawah GPL-3.0.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandai bookmark sebagai App Clips, bukan WebClips.",
        "Backup Supervision State": "Cadangan Status Supervisi",
        "Deploy Package File Subscriptions": "Langganan File Deploy Paket",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Langganan File Deploy Paket khusus Premium — pelanggan mendapatkan setiap paket game dan kamera baru.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Langganan File Deploy Paket hanya untuk pelanggan Premium.",
        "Deselect all": "Batalkan semua pilihan",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikuti bahasa yang diatur di Pengaturan iOS. Kembali ke bahasa Inggris jika bahasa sistem Anda tidak didukung.",
        "Hide Display Names": "Sembunyikan Nama Tampilan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Metode oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tidak perlu mencadangkan foto atau video untuk fitur ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Belum ada paket langganan — paket game dan kamera baru akan muncul di sini saat sudah siap.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Paket khusus Premium — tweak game dan kamera. Pelanggan dapat menginstalnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Menghapus ikon bertema belum tersedia — perlu diuji di perangkat terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Ganti ikon aplikasi di layar utama Anda dengan set ikon iOS 18, diterapkan sebagai bookmark WebClip melalui partial restore.",
        "Saving supervision backup…": "Menyimpan cadangan supervisi…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi yang akan diberi tema.",
        "Show Supervision Mode": "Tampilkan Mode Supervisi",
        "Show Supervision Mode is locked": "Tampilkan Mode Supervisi terkunci",
        "Shows the supervision text on the Lock Screen.": "Menampilkan teks supervisi di Layar Kunci.",
        "Supervision backup complete": "Cadangan Supervisi selesai",
        "Supervision backup required to unlock": "Cadangan Supervisi diperlukan untuk membuka kunci",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Cadangan Supervisi menyimpan status Layar Kunci Anda saat ini agar dapat dipulihkan nanti.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme pemberian tema ikon WebClip yang digunakan oleh paket ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Paket ikon iOS 18 hanya untuk Premium — tidak ada penggunaan gratis.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Artwork ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon dari iPhone 13 yang sudah di-jailbreak dengan Filza dan didistribusikan ulang di bawah lisensi GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Paket-paket ini hanya untuk pelanggan Premium. Dapatkan langganan untuk menginstalnya.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Ini hanya menampilkan teks supervisi. Ini tidak membuat iPhone Anda masuk ke mode pengawasan.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Paket ini berisi 35 ikon aplikasi iOS 18, satu per aplikasi, diterapkan sebagai bookmark WebClip di Layar Utama Anda melalui partial restore. Aplikasi asli Anda tetap terpasang — bookmark membuka aplikasi yang sama dengan ikon baru.",
        "iOS 18 Icon Pack": "Paket Ikon iOS 18",
    ]

    // Round-2 strings for Vietnamese — 33 keys
    static let newStrings2Vi: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 biểu tượng ứng dụng iOS 18 từ gói Beta của catwithabaloon/iOS-18-icon-pack. Ảnh là của Apple, được tác giả trích xuất từ iPhone 13 đã jailbreak bằng Filza và phân phối lại theo GPL-3.0.",
        "As App Clips": "Dưới dạng App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Dưới dạng App Clips đánh dấu các dấu trang là App Clips thay vì WebClips.",
        "Backup Supervision State": "Sao lưu Trạng thái Giám sát",
        "Deploy Package File Subscriptions": "Đăng ký File Triển khai gói",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Đăng ký File Triển khai gói chỉ dành cho Premium — người đăng ký nhận mọi gói game và camera mới.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Đăng ký File Triển khai gói chỉ dành cho người đăng ký Premium.",
        "Deselect all": "Bỏ chọn tất cả",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Theo ngôn ngữ đã đặt trong Cài đặt iOS. Quay lại tiếng Anh khi ngôn ngữ hệ thống của bạn không được hỗ trợ.",
        "Hide Display Names": "Ẩn Tên Hiển thị",
        "Icons by catwithabaloon — GPL-3.0": "Biểu tượng của catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Phương pháp của Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Không cần sao lưu ảnh hoặc video cho tính năng này.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Chưa có gói đăng ký nào — các gói game và camera mới sẽ xuất hiện ở đây khi sẵn sàng.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Các gói Triển khai chỉ dành cho Premium — tinh chỉnh game và camera. Người đăng ký có thể cài đặt chúng.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Chưa thể gỡ các biểu tượng đã áp dụng chủ đề — cần kiểm tra trên thiết bị trước.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Thay biểu tượng ứng dụng trên màn hình chính bằng bộ biểu tượng iOS 18, áp dụng dưới dạng dấu trang WebClip qua khôi phục một phần.",
        "Saving supervision backup…": "Đang lưu bản sao lưu giám sát…",
        "Select all": "Chọn tất cả",
        "Select the apps to theme.": "Chọn ứng dụng để áp dụng chủ đề.",
        "Show Supervision Mode": "Hiển thị Chế độ Giám sát",
        "Show Supervision Mode is locked": "Hiển thị Chế độ Giám sát đã bị khóa",
        "Shows the supervision text on the Lock Screen.": "Hiển thị văn bản giám sát trên Màn hình khóa.",
        "Supervision backup complete": "Sao lưu Giám sát hoàn tất",
        "Supervision backup required to unlock": "Cần sao lưu Giám sát để mở khóa",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Sao lưu Giám sát lưu trạng thái Màn hình khóa hiện tại của bạn để có thể khôi phục lại sau.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Cơ chế áp dụng chủ đề biểu tượng WebClip được dùng bởi gói biểu tượng iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Gói biểu tượng iOS 18 chỉ dành cho Premium — không có lượt dùng miễn phí.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Ảnh biểu tượng là của Apple. Các biểu tượng được trích xuất bởi catwithabaloon từ iPhone 13 đã jailbreak bằng Filza và được phân phối lại theo giấy phép GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Các gói này chỉ dành cho người đăng ký Premium. Hãy đăng ký để cài đặt chúng.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Tính năng này chỉ hiển thị văn bản giám sát. Nó không đưa iPhone của bạn vào chế độ giám sát.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Gói này chứa 35 biểu tượng ứng dụng iOS 18, mỗi ứng dụng một biểu tượng, áp dụng dưới dạng dấu trang WebClip trên Màn hình chính của bạn qua khôi phục một phần. Các ứng dụng gốc vẫn được cài đặt — các dấu trang mở cùng ứng dụng đó với biểu tượng mới.",
        "iOS 18 Icon Pack": "Gói Biểu tượng iOS 18",
    ]

    // Round-2 strings for Russian — 33 keys
    static let newStrings2Ru: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 значков приложений iOS 18 из бета-пакета catwithabaloon/iOS-18-icon-pack. Значки принадлежат Apple, автор извлёк их из iPhone 13 с джейлбрейком с помощью Filza; распространяются по GPL-3.0.",
        "As App Clips": "Как App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Как App Clips» помечает закладки как App Clips, а не WebClips.",
        "Backup Supervision State": "Резервная копия состояния надзора",
        "Deploy Package File Subscriptions": "Подписки на файлы Deploy-пакетов",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Подписки на файлы Deploy-пакетов — только для Premium: подписчики получают каждый новый пакет для игр и камеры.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Подписки на файлы Deploy-пакетов только для подписчиков Premium.",
        "Deselect all": "Снять выбор",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Использовать язык, выбранный в настройках iOS. Если язык системы не поддерживается, используется английский.",
        "Hide Display Names": "Скрыть отображаемые имена",
        "Icons by catwithabaloon — GPL-3.0": "Значки от catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Метод от Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Для этой функции не нужно создавать резервную копию фото или видео.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Подписок на пакеты пока нет — новые пакеты для игр и камеры появятся здесь, когда будут готовы.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy-пакеты только для Premium — твики для игр и камеры. Подписчики могут их устанавливать.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Удаление оформленных значков пока недоступно — сначала нужен тест на устройстве.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Замените значки приложений на экране «Домой» набором значков iOS 18: они применяются как закладки WebClip через частичное восстановление.",
        "Saving supervision backup…": "Сохранение резервной копии надзора…",
        "Select all": "Выбрать все",
        "Select the apps to theme.": "Выберите приложения для оформления.",
        "Show Supervision Mode": "Показать режим надзора",
        "Show Supervision Mode is locked": "«Показать режим надзора» заблокировано",
        "Shows the supervision text on the Lock Screen.": "Показывает текст надзора на экране блокировки.",
        "Supervision backup complete": "Резервная копия надзора готова",
        "Supervision backup required to unlock": "Для разблокировки нужна резервная копия надзора",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Резервная копия надзора сохраняет текущее состояние экрана блокировки, чтобы его можно было восстановить позже.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Механизм оформления значков WebClip, используемый пакетом значков iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Пакет значков iOS 18 только для Premium — бесплатного использования нет.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Значки принадлежат Apple. Они извлечены catwithabaloon из iPhone 13 с джейлбрейком с помощью Filza и распространяются по лицензии GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Эти пакеты только для подписчиков Premium. Оформите подписку, чтобы установить их.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Показывается только текст надзора. iPhone не переводится в режим надзора.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Этот пакет содержит 35 значков приложений iOS 18 — по одному на приложение. Они применяются как закладки WebClip на экране «Домой» через частичное восстановление. Ваши приложения остаются установленными — закладки открывают те же приложения с новыми значками.",
        "iOS 18 Icon Pack": "Пакет значков iOS 18",
    ]

    // Round-2 strings for Chinese (Simplified) — 33 keys
    static let newStrings2ZhHans: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 个 iOS 18 应用图标，来自 catwithabaloon/iOS-18-icon-pack 的 Beta 包。artwork 归 Apple 所有，由作者使用 Filza 从一台已越狱的 iPhone 13 中提取，并依据 GPL-3.0 重新分发。",
        "As App Clips": "作为 App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "“作为 App Clips”会将书签标记为 App Clips，而不是 WebClips。",
        "Backup Supervision State": "备份监管状态",
        "Deploy Package File Subscriptions": "部署安装包文件订阅",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "部署安装包文件订阅仅限 Premium——订阅者可获得每一个新的游戏和相机套装。",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "部署安装包文件订阅仅供 Premium 订阅者使用。",
        "Deselect all": "取消全选",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "跟随在 iOS 设置中设定的语言。当您的系统语言不受支持时，将回退到英文。",
        "Hide Display Names": "隐藏显示名称",
        "Icons by catwithabaloon — GPL-3.0": "图标由 catwithabaloon 提供 — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "方法来自 Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "此功能不需要备份照片或视频。",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "暂无订阅套装——新的游戏和相机套装准备就绪后会在此处显示。",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 专属部署安装包——游戏与相机优化。订阅者可以安装它们。",
        "Removing the themed icons is not available yet — it needs a device test first.": "尚无法移除已更换主题的图标——需要先在设备上测试。",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "将主屏幕上的应用图标替换为 iOS 18 图标集，通过部分恢复以 WebClip 书签的形式应用。",
        "Saving supervision backup…": "正在保存监管备份…",
        "Select all": "全选",
        "Select the apps to theme.": "选择要更换主题的应用。",
        "Show Supervision Mode": "显示监管模式",
        "Show Supervision Mode is locked": "显示监管模式已锁定",
        "Shows the supervision text on the Lock Screen.": "在锁定屏幕上显示监管文本。",
        "Supervision backup complete": "监管备份已完成",
        "Supervision backup required to unlock": "解锁需要监管备份",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "监管备份会保存您当前的锁定屏幕状态，以便日后恢复。",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 图标包使用的 WebClip 图标主题机制（HomeDomain Library/WebClips/*.webclip，Info.plist + icon.png）。",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 图标包仅限 Premium——没有免费使用机会。",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "图标 artwork 归 Apple 所有。这些图标由 catwithabaloon 使用 Filza 从一台已越狱的 iPhone 13 中提取，并依据 GPL-3.0 许可证重新分发。",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "这些套装仅供 Premium 订阅者使用。请订阅后安装。",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "这只会显示监管文本，不会让您的 iPhone 进入受监管模式。",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "此包包含 35 个 iOS 18 应用图标，每个应用一个，通过部分恢复以 WebClip 书签的形式应用到您的主屏幕。您的原始应用仍会保留——书签会以新图标打开相同的应用。",
        "iOS 18 Icon Pack": "iOS 18 图标包",
    ]

    // Round-2 strings for Arabic — 33 keys
    static let newStrings2Ar: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 أيقونة لتطبيقات iOS 18 من حزمة Beta الخاصة بـ catwithabaloon/iOS-18-icon-pack. العمل الفني ملك لـ Apple، وقد استخرجه المؤلف من iPhone 13 مكسور الحماية باستخدام Filza، ويعاد توزيعه بموجب GPL-3.0.",
        "As App Clips": "كـ App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "خيار «كـ App Clips» يميز الإشارات المرجعية كـ App Clips بدلا من WebClips.",
        "Backup Supervision State": "نسخ حالة الإشراف احتياطيا",
        "Deploy Package File Subscriptions": "اشتراكات ملفات نشر الحزمة",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "اشتراكات ملفات نشر الحزمة خاصة بـ Premium فقط — يحصل المشتركون على كل حزمة ألعاب وكاميرا جديدة.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "اشتراكات ملفات نشر الحزمة لمشتركي Premium فقط.",
        "Deselect all": "إلغاء تحديد الكل",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "اتبع اللغة المعينة في إعدادات iOS. ويتم الرجوع إلى الإنجليزية عندما تكون لغة نظامك غير مدعومة.",
        "Hide Display Names": "إخفاء أسماء العرض",
        "Icons by catwithabaloon — GPL-3.0": "الأيقونات من catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "الطريقة من Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "لا حاجة لنسخ الصور أو الفيديوهات احتياطيا لهذه الميزة.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "لا توجد حزم اشتراك بعد — ستظهر حزم الألعاب والكاميرا الجديدة هنا عندما تكون جاهزة.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "حزم نشر خاصة بـ Premium — تعديلات الألعاب والكاميرا. ويمكن للمشتركين تثبيتها.",
        "Removing the themed icons is not available yet — it needs a device test first.": "إزالة الأيقونات ذات السمات غير متاحة بعد — يلزم اختبارها على الجهاز أولا.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "استبدل أيقونات التطبيقات على الشاشة الرئيسية بمجموعة أيقونات iOS 18، وتطبق كإشارات مرجعية WebClip عبر استعادة جزئية.",
        "Saving supervision backup…": "جار حفظ نسخة الإشراف الاحتياطية…",
        "Select all": "تحديد الكل",
        "Select the apps to theme.": "حدد التطبيقات التي تريد تغيير سماتها.",
        "Show Supervision Mode": "إظهار وضع الإشراف",
        "Show Supervision Mode is locked": "إظهار وضع الإشراف مقفل",
        "Shows the supervision text on the Lock Screen.": "يعرض نص الإشراف على شاشة القفل.",
        "Supervision backup complete": "اكتمل نسخ الإشراف الاحتياطي",
        "Supervision backup required to unlock": "يلزم نسخ الإشراف احتياطيا لفتح القفل",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "يحفظ نسخ الإشراف الاحتياطي حالة شاشة القفل الحالية لديك حتى يمكن استعادتها لاحقا.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "آلية سمات أيقونات WebClip التي تستخدمها حزمة أيقونات iOS 18 (HomeDomain Library/WebClips/*.webclip، Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "حزمة أيقونات iOS 18 خاصة بـ Premium فقط — ولا يوجد استخدام مجاني.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "العمل الفني للأيقونات ملك لـ Apple. وقد استخرج catwithabaloon هذه الأيقونات من iPhone 13 مكسور الحماية باستخدام Filza، ويعاد توزيعها بموجب ترخيص GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "هذه الحزم لمشتركي Premium فقط. احصل على اشتراك لتثبيتها.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "هذا يعرض نص الإشراف فقط. ولا يضع الآيفون الخاص بك في وضع خاضع للإشراف.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "تحتوي هذه الحزمة على 35 أيقونة لتطبيقات iOS 18، أيقونة لكل تطبيق، وتطبق كإشارات مرجعية WebClip على الشاشة الرئيسية عبر استعادة جزئية. تبقى تطبيقاتك الأصلية مثبتة — وتفتح الإشارات المرجعية التطبيقات نفسها بالأيقونات الجديدة.",
        "iOS 18 Icon Pack": "حزمة أيقونات iOS 18",
    ]

    // Round-2 strings for Brazilian Portuguese — 33 keys
    static let newStrings2PtBR: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ícones de apps do iOS 18 do pacote Beta de catwithabaloon/iOS-18-icon-pack. A arte é da Apple, extraída pelo autor de um iPhone 13 com jailbreak usando o Filza e redistribuída sob a GPL-3.0.",
        "As App Clips": "Como App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Como App Clips» marca os favoritos como App Clips em vez de WebClips.",
        "Backup Supervision State": "Backup do Estado de Supervisão",
        "Deploy Package File Subscriptions": "Assinaturas de Arquivos de Pacotes Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Assinaturas de Arquivos de Pacotes Deploy são exclusivas do Premium — assinantes recebem cada novo pacote de jogos e câmera.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Assinaturas de Arquivos de Pacotes Deploy são apenas para assinantes Premium.",
        "Deselect all": "Desmarcar tudo",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Segue o idioma definido nos Ajustes do iOS. Volta para o inglês quando o idioma do seu sistema não é suportado.",
        "Hide Display Names": "Ocultar Nomes de Exibição",
        "Icons by catwithabaloon — GPL-3.0": "Ícones por catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Método por Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Não é necessário fazer backup de fotos ou vídeos para este recurso.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Ainda não há pacotes de assinatura — novos pacotes de jogos e câmera aparecerão aqui quando estiverem prontos.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Pacotes Deploy exclusivos do Premium — ajustes de jogos e câmera. Assinantes podem instalá-los.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Remover os ícones com tema ainda não está disponível — é preciso testar no dispositivo primeiro.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Substitua os ícones dos apps da tela inicial pelo conjunto de ícones do iOS 18, aplicados como favoritos WebClip por meio de uma restauração parcial.",
        "Saving supervision backup…": "Salvando backup de supervisão…",
        "Select all": "Selecionar tudo",
        "Select the apps to theme.": "Selecione os apps para aplicar o tema.",
        "Show Supervision Mode": "Mostrar Modo de Supervisão",
        "Show Supervision Mode is locked": "Mostrar Modo de Supervisão está bloqueado",
        "Shows the supervision text on the Lock Screen.": "Mostra o texto de supervisão na Tela de Bloqueio.",
        "Supervision backup complete": "Backup de Supervisão concluído",
        "Supervision backup required to unlock": "É necessário o backup de Supervisão para desbloquear",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "O backup de Supervisão salva o estado atual da sua Tela de Bloqueio para que possa ser restaurado depois.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "O mecanismo de temas de ícones WebClip usado pelo pacote de ícones do iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "O pacote de ícones do iOS 18 é exclusivo do Premium — não há uso gratuito.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "A arte dos ícones é da Apple. Os ícones foram extraídos por catwithabaloon de um iPhone 13 com jailbreak usando o Filza e são redistribuídos sob a licença GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Estes pacotes são apenas para assinantes Premium. Obtenha uma assinatura para instalá-los.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Isso apenas mostra o texto de supervisão. Não coloca seu iPhone em modo supervisionado.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Este pacote contém 35 ícones de apps do iOS 18, um por app, aplicados como favoritos WebClip na sua Tela de Início por meio de uma restauração parcial. Seus apps originais continuam instalados — os favoritos abrem os mesmos apps com os novos ícones.",
        "iOS 18 Icon Pack": "Pacote de Ícones do iOS 18",
    ]

    // Round-2 strings for Spanish — 33 keys
    static let newStrings2Es: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 iconos de apps de iOS 18 del paquete Beta de catwithabaloon/iOS-18-icon-pack. El arte es de Apple, extraído por el autor de un iPhone 13 con jailbreak usando Filza y redistribuido bajo la GPL-3.0.",
        "As App Clips": "Como App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Como App Clips» marca los marcadores como App Clips en lugar de WebClips.",
        "Backup Supervision State": "Copia de seguridad del estado de supervisión",
        "Deploy Package File Subscriptions": "Suscripciones de archivos de paquetes Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Las suscripciones de archivos de paquetes Deploy son solo para Premium — los suscriptores reciben cada nuevo paquete de juegos y cámara.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Las suscripciones de archivos de paquetes Deploy son solo para suscriptores Premium.",
        "Deselect all": "Deseleccionar todo",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Sigue el idioma configurado en Ajustes de iOS. Vuelve al inglés cuando el idioma de tu sistema no es compatible.",
        "Hide Display Names": "Ocultar nombres visibles",
        "Icons by catwithabaloon — GPL-3.0": "Iconos por catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Método por Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "No es necesario hacer una copia de seguridad de fotos o videos para esta función.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Aún no hay paquetes de suscripción — los nuevos paquetes de juegos y cámara aparecerán aquí cuando estén listos.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Paquetes Deploy solo para Premium — ajustes de juegos y cámara. Los suscriptores pueden instalarlos.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Eliminar los iconos con tema aún no está disponible — primero hay que probarlo en el dispositivo.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Reemplaza los iconos de las apps de tu pantalla de inicio con el conjunto de iconos de iOS 18, aplicados como marcadores WebClip mediante una restauración parcial.",
        "Saving supervision backup…": "Guardando copia de seguridad de supervisión…",
        "Select all": "Seleccionar todo",
        "Select the apps to theme.": "Selecciona las apps a las que aplicar el tema.",
        "Show Supervision Mode": "Mostrar el modo de supervisión",
        "Show Supervision Mode is locked": "Mostrar el modo de supervisión está bloqueado",
        "Shows the supervision text on the Lock Screen.": "Muestra el texto de supervisión en la pantalla de bloqueo.",
        "Supervision backup complete": "Copia de seguridad de supervisión completada",
        "Supervision backup required to unlock": "Se necesita la copia de seguridad de supervisión para desbloquear",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "La copia de seguridad de supervisión guarda el estado actual de tu pantalla de bloqueo para poder restaurarlo más tarde.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "El mecanismo de temas de iconos WebClip que usa el paquete de iconos de iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "El paquete de iconos de iOS 18 es solo para Premium — no hay uso gratuito.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "El arte de los iconos es de Apple. Los iconos fueron extraídos por catwithabaloon de un iPhone 13 con jailbreak usando Filza y se redistribuyen bajo la licencia GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Estos paquetes son solo para suscriptores Premium. Consigue una suscripción para instalarlos.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Esto solo muestra el texto de supervisión. No pone tu iPhone en modo supervisado.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Este paquete contiene 35 iconos de apps de iOS 18, uno por app, aplicados como marcadores WebClip en tu pantalla de inicio mediante una restauración parcial. Tus apps originales siguen instaladas — los marcadores abren las mismas apps con los nuevos iconos.",
        "iOS 18 Icon Pack": "Paquete de iconos de iOS 18",
    ]

    // Round-2 strings for French — 33 keys
    static let newStrings2Fr: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 icônes d'apps iOS 18 du pack Bêta de catwithabaloon/iOS-18-icon-pack. Les visuels appartiennent à Apple, extraits par l'auteur d'un iPhone 13 jailbreaké avec Filza et redistribués sous GPL-3.0.",
        "As App Clips": "En tant qu'App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "« En tant qu'App Clips » marque les signets comme App Clips au lieu de WebClips.",
        "Backup Supervision State": "Sauvegarde de l'état de supervision",
        "Deploy Package File Subscriptions": "Abonnements aux fichiers de paquets Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Les abonnements aux fichiers de paquets Deploy sont réservés à Premium — les abonnés reçoivent chaque nouveau paquet de jeux et d'appareil photo.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Les abonnements aux fichiers de paquets Deploy sont réservés aux abonnés Premium.",
        "Deselect all": "Tout désélectionner",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Suit la langue définie dans les Réglages iOS. Revient à l'anglais lorsque la langue de votre système n'est pas prise en charge.",
        "Hide Display Names": "Masquer les noms affichés",
        "Icons by catwithabaloon — GPL-3.0": "Icônes par catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Méthode par Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Aucune sauvegarde de photos ou de vidéos n'est nécessaire pour cette fonctionnalité.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Aucun paquet d'abonnement pour l'instant — les nouveaux paquets de jeux et d'appareil photo apparaîtront ici dès qu'ils seront prêts.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Paquets Deploy réservés à Premium — tweaks de jeux et d'appareil photo. Les abonnés peuvent les installer.",
        "Removing the themed icons is not available yet — it needs a device test first.": "La suppression des icônes personnalisées n'est pas encore disponible — il faut d'abord un test sur l'appareil.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Remplacez les icônes d'apps de votre écran d'accueil par le jeu d'icônes iOS 18, appliquées sous forme de signets WebClip via une restauration partielle.",
        "Saving supervision backup…": "Enregistrement de la sauvegarde de supervision…",
        "Select all": "Tout sélectionner",
        "Select the apps to theme.": "Sélectionnez les apps à personnaliser.",
        "Show Supervision Mode": "Afficher le mode Supervision",
        "Show Supervision Mode is locked": "Afficher le mode Supervision est verrouillé",
        "Shows the supervision text on the Lock Screen.": "Affiche le texte de supervision sur l'écran de verrouillage.",
        "Supervision backup complete": "Sauvegarde de supervision terminée",
        "Supervision backup required to unlock": "La sauvegarde de supervision est requise pour déverrouiller",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "La sauvegarde de supervision enregistre l'état actuel de votre écran de verrouillage pour pouvoir le restaurer plus tard.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Le mécanisme de personnalisation des icônes WebClip utilisé par le pack d'icônes iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Le pack d'icônes iOS 18 est réservé à Premium — aucune utilisation gratuite.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Les visuels des icônes appartiennent à Apple. Les icônes ont été extraites par catwithabaloon d'un iPhone 13 jailbreaké avec Filza et sont redistribuées sous licence GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Ces paquets sont réservés aux abonnés Premium. Obtenez un abonnement pour les installer.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Cela affiche uniquement le texte de supervision. Cela ne met pas votre iPhone en mode supervisé.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Ce pack contient 35 icônes d'apps iOS 18, une par app, appliquées sous forme de signets WebClip sur votre écran d'accueil via une restauration partielle. Vos apps d'origine restent installées — les signets ouvrent les mêmes apps avec les nouvelles icônes.",
        "iOS 18 Icon Pack": "Pack d'icônes iOS 18",
    ]

    // Round-2 strings for Malay (Malaysia) — 33 keys
    static let newStrings2Ms: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 daripada pek Beta catwithabaloon/iOS-18-icon-pack. Karya seni adalah milik Apple, diekstrak oleh penulis daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah GPL-3.0.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandakan penanda buku sebagai App Clips dan bukan WebClips.",
        "Backup Supervision State": "Sandaran Keadaan Penyeliaan",
        "Deploy Package File Subscriptions": "Langganan Fail Deploy Pakej",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Langganan Fail Deploy Pakej adalah khusus Premium — pelanggan mendapat setiap pakej permainan dan kamera baharu.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Langganan Fail Deploy Pakej hanya untuk pelanggan Premium.",
        "Deselect all": "Nyahpilih semua",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikut bahasa yang ditetapkan dalam Tetapan iOS. Kembali ke bahasa Inggeris apabila bahasa sistem anda tidak disokong.",
        "Hide Display Names": "Sembunyikan Nama Paparan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Kaedah oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tiada sandaran foto atau video diperlukan untuk ciri ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Tiada pakej langganan lagi — pakej permainan dan kamera baharu akan muncul di sini apabila sudah sedia.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Pakej khusus Premium — tweak permainan dan kamera. Pelanggan boleh memasangnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Membuang ikon bertema belum tersedia — ia memerlukan ujian peranti terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Gantikan ikon aplikasi pada skrin utama anda dengan set ikon iOS 18, digunakan sebagai penanda buku WebClip melalui pemulihan separa.",
        "Saving supervision backup…": "Menyimpan sandaran penyeliaan…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi untuk diberikan tema.",
        "Show Supervision Mode": "Tunjukkan Mod Penyeliaan",
        "Show Supervision Mode is locked": "Tunjukkan Mod Penyeliaan dikunci",
        "Shows the supervision text on the Lock Screen.": "Menunjukkan teks penyeliaan pada Skrin Kunci.",
        "Supervision backup complete": "Sandaran Penyeliaan selesai",
        "Supervision backup required to unlock": "Sandaran Penyeliaan diperlukan untuk membuka kunci",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Sandaran Penyeliaan menyimpan keadaan Skrin Kunci semasa anda supaya ia dapat dipulihkan kemudian.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme tema ikon WebClip yang digunakan oleh pek ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pek ikon iOS 18 adalah khusus Premium — tiada penggunaan percuma.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Karya seni ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah lesen GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Pakej-pakej ini hanya untuk pelanggan Premium. Dapatkan langganan untuk memasangnya.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Ini hanya menunjukkan teks penyeliaan. Ia tidak meletakkan iPhone anda dalam mod yang diselia.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Pek ini mengandungi 35 ikon aplikasi iOS 18, satu untuk setiap aplikasi, digunakan sebagai penanda buku WebClip pada Skrin Utama anda melalui pemulihan separa. Aplikasi asal anda kekal dipasang — penanda buku membuka aplikasi yang sama dengan ikon baharu.",
        "iOS 18 Icon Pack": "Pek Ikon iOS 18",
    ]

    // Round-2 strings for Malay (Brunei) — verbatim copy of ms — 33 keys
    static let newStrings2MsBN: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 ikon aplikasi iOS 18 daripada pek Beta catwithabaloon/iOS-18-icon-pack. Karya seni adalah milik Apple, diekstrak oleh penulis daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah GPL-3.0.",
        "As App Clips": "Sebagai App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "Sebagai App Clips menandakan penanda buku sebagai App Clips dan bukan WebClips.",
        "Backup Supervision State": "Sandaran Keadaan Penyeliaan",
        "Deploy Package File Subscriptions": "Langganan Fail Deploy Pakej",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Langganan Fail Deploy Pakej adalah khusus Premium — pelanggan mendapat setiap pakej permainan dan kamera baharu.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Langganan Fail Deploy Pakej hanya untuk pelanggan Premium.",
        "Deselect all": "Nyahpilih semua",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Ikut bahasa yang ditetapkan dalam Tetapan iOS. Kembali ke bahasa Inggeris apabila bahasa sistem anda tidak disokong.",
        "Hide Display Names": "Sembunyikan Nama Paparan",
        "Icons by catwithabaloon — GPL-3.0": "Ikon oleh catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Kaedah oleh Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Tiada sandaran foto atau video diperlukan untuk ciri ini.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Tiada pakej langganan lagi — pakej permainan dan kamera baharu akan muncul di sini apabila sudah sedia.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Deploy Pakej khusus Premium — tweak permainan dan kamera. Pelanggan boleh memasangnya.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Membuang ikon bertema belum tersedia — ia memerlukan ujian peranti terlebih dahulu.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Gantikan ikon aplikasi pada skrin utama anda dengan set ikon iOS 18, digunakan sebagai penanda buku WebClip melalui pemulihan separa.",
        "Saving supervision backup…": "Menyimpan sandaran penyeliaan…",
        "Select all": "Pilih semua",
        "Select the apps to theme.": "Pilih aplikasi untuk diberikan tema.",
        "Show Supervision Mode": "Tunjukkan Mod Penyeliaan",
        "Show Supervision Mode is locked": "Tunjukkan Mod Penyeliaan dikunci",
        "Shows the supervision text on the Lock Screen.": "Menunjukkan teks penyeliaan pada Skrin Kunci.",
        "Supervision backup complete": "Sandaran Penyeliaan selesai",
        "Supervision backup required to unlock": "Sandaran Penyeliaan diperlukan untuk membuka kunci",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Sandaran Penyeliaan menyimpan keadaan Skrin Kunci semasa anda supaya ia dapat dipulihkan kemudian.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mekanisme tema ikon WebClip yang digunakan oleh pek ikon iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pek ikon iOS 18 adalah khusus Premium — tiada penggunaan percuma.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Karya seni ikon adalah milik Apple. Ikon-ikon ini diekstrak oleh catwithabaloon daripada iPhone 13 yang telah di-jailbreak dengan Filza dan diedarkan semula di bawah lesen GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Pakej-pakej ini hanya untuk pelanggan Premium. Dapatkan langganan untuk memasangnya.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Ini hanya menunjukkan teks penyeliaan. Ia tidak meletakkan iPhone anda dalam mod yang diselia.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Pek ini mengandungi 35 ikon aplikasi iOS 18, satu untuk setiap aplikasi, digunakan sebagai penanda buku WebClip pada Skrin Utama anda melalui pemulihan separa. Aplikasi asal anda kekal dipasang — penanda buku membuka aplikasi yang sama dengan ikon baharu.",
        "iOS 18 Icon Pack": "Pek Ikon iOS 18",
    ]

    // Round-2 strings for Persian (Iran) — 33 keys
    static let newStrings2Fa: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "۳۵ آیکون برنامه iOS 18 از بسته Beta در catwithabaloon/iOS-18-icon-pack. آثار هنری متعلق به Apple است، توسط نویسنده از یک iPhone 13 جیلبریک‌شده با Filza استخراج شده و تحت GPL-3.0 بازنشر می‌شود.",
        "As App Clips": "به‌عنوان App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«به‌عنوان App Clips» بوکمارک‌ها را به‌جای WebClips به‌عنوان App Clips علامت می‌زند.",
        "Backup Supervision State": "پشتیبان‌گیری از وضعیت نظارت",
        "Deploy Package File Subscriptions": "اشتراک‌های فایل Deploy بسته",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "اشتراک‌های فایل Deploy بسته فقط برای Premium است — مشترکان هر بسته جدید بازی و دوربین را دریافت می‌کنند.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "اشتراک‌های فایل Deploy بسته فقط برای مشترکان Premium است.",
        "Deselect all": "لغو انتخاب همه",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "از زبانی که در تنظیمات iOS تعیین شده است پیروی می‌کند. وقتی زبان سیستم شما پشتیبانی نمی‌شود به انگلیسی برمی‌گردد.",
        "Hide Display Names": "پنهان کردن نام‌های نمایشی",
        "Icons by catwithabaloon — GPL-3.0": "آیکون‌ها از catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "روش Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "برای این قابلیت نیازی به پشتیبان‌گیری از عکس یا ویدیو نیست.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "هنوز بسته اشتراکی وجود ندارد — بسته‌های جدید بازی و دوربین وقتی آماده شوند اینجا ظاهر می‌شوند.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "بسته‌های Deploy فقط برای Premium — توییک‌های بازی و دوربین. مشترکان می‌توانند آن‌ها را نصب کنند.",
        "Removing the themed icons is not available yet — it needs a device test first.": "حذف آیکون‌های تم‌دار هنوز در دسترس نیست — اول به آزمایش روی دستگاه نیاز است.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "آیکون‌های برنامه را در صفحه اصلی خود با مجموعه آیکون iOS 18 جایگزین کنید، که از طریق بازیابی جزئی به‌صورت بوکمارک WebClip اعمال می‌شوند.",
        "Saving supervision backup…": "در حال ذخیره پشتیبان نظارت…",
        "Select all": "انتخاب همه",
        "Select the apps to theme.": "برنامه‌هایی را که می‌خواهید تم بدهید انتخاب کنید.",
        "Show Supervision Mode": "نمایش حالت نظارت",
        "Show Supervision Mode is locked": "نمایش حالت نظارت قفل است",
        "Shows the supervision text on the Lock Screen.": "متن نظارت را در صفحه قفل نشان می‌دهد.",
        "Supervision backup complete": "پشتیبان نظارت کامل شد",
        "Supervision backup required to unlock": "برای باز کردن قفل به پشتیبان نظارت نیاز است",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "پشتیبان نظارت وضعیت فعلی صفحه قفل شما را ذخیره می‌کند تا بعدا بتوان آن را بازیابی کرد.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "مکانیزم تم آیکون WebClip که بسته آیکون iOS 18 از آن استفاده می‌کند (HomeDomain Library/WebClips/*.webclip، Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "بسته آیکون iOS 18 فقط برای Premium است — استفاده رایگان ندارد.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "آثار هنری آیکون‌ها متعلق به Apple است. این آیکون‌ها توسط catwithabaloon از یک iPhone 13 جیلبریک‌شده با Filza استخراج شده‌اند و تحت مجوز GPL-3.0 بازنشر می‌شوند.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "این بسته‌ها فقط برای مشترکان Premium است. برای نصب آن‌ها اشتراک بگیرید.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "این فقط متن نظارت را نشان می‌دهد. آیفون شما را به حالت تحت نظارت نمی‌برد.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "این بسته شامل ۳۵ آیکون برنامه iOS 18 است، برای هر برنامه یک آیکون، که از طریق بازیابی جزئی به‌صورت بوکمارک WebClip در صفحه اصلی شما اعمال می‌شوند. برنامه‌های اصلی شما نصب باقی می‌مانند — بوکمارک‌ها همان برنامه‌ها را با آیکون‌های جدید باز می‌کنند.",
        "iOS 18 Icon Pack": "بسته آیکون iOS 18",
    ]

    // Round-2 strings for Romanian — 33 keys
    static let newStrings2Ro: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 de pictograme de aplicații iOS 18 din pachetul Beta catwithabaloon/iOS-18-icon-pack. Grafica aparține Apple, extrasă de autor dintr-un iPhone 13 cu jailbreak, folosind Filza, și redistribuită sub GPL-3.0.",
        "As App Clips": "Ca App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "«Ca App Clips» marchează marcajele ca App Clips în loc de WebClips.",
        "Backup Supervision State": "Copie de rezervă a stării de supraveghere",
        "Deploy Package File Subscriptions": "Abonamente la fișiere de pachete Deploy",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Abonamentele la fișiere de pachete Deploy sunt doar pentru Premium — abonații primesc fiecare pachet nou de jocuri și cameră.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Abonamentele la fișiere de pachete Deploy sunt doar pentru abonații Premium.",
        "Deselect all": "Deselectează tot",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "Urmărește limba setată în Configurările iOS. Revine la engleză când limba sistemului tău nu este acceptată.",
        "Hide Display Names": "Ascunde numele afișate",
        "Icons by catwithabaloon — GPL-3.0": "Pictograme de catwithabaloon — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Metodă de Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "Nu este nevoie de o copie de rezervă pentru fotografii sau videoclipuri pentru această funcție.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "Încă nu există pachete de abonament — pachetele noi de jocuri și cameră vor apărea aici când vor fi gata.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Pachete Deploy doar pentru Premium — tweak-uri pentru jocuri și cameră. Abonații le pot instala.",
        "Removing the themed icons is not available yet — it needs a device test first.": "Eliminarea pictogramelor cu temă nu este încă disponibilă — este nevoie mai întâi de un test pe dispozitiv.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "Înlocuiește pictogramele aplicațiilor de pe ecranul principal cu setul de pictograme iOS 18, aplicate ca marcaje WebClip printr-o restaurare parțială.",
        "Saving supervision backup…": "Se salvează copia de rezervă de supraveghere…",
        "Select all": "Selectează tot",
        "Select the apps to theme.": "Selectează aplicațiile cărora să le aplici tema.",
        "Show Supervision Mode": "Afișează modul Supraveghere",
        "Show Supervision Mode is locked": "Afișează modul Supraveghere este blocat",
        "Shows the supervision text on the Lock Screen.": "Afișează textul de supraveghere pe ecranul de blocare.",
        "Supervision backup complete": "Copie de rezervă de supraveghere completă",
        "Supervision backup required to unlock": "Este necesară copia de rezervă de supraveghere pentru deblocare",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "Copia de rezervă de supraveghere salvează starea actuală a ecranului de blocare, astfel încât să poată fi restaurată mai târziu.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "Mecanismul de teme pentru pictograme WebClip folosit de pachetul de pictograme iOS 18 (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "Pachetul de pictograme iOS 18 este doar pentru Premium — fără utilizare gratuită.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "Grafica pictogramelor aparține Apple. Pictogramele au fost extrase de catwithabaloon dintr-un iPhone 13 cu jailbreak, folosind Filza, și sunt redistribuite sub licența GPL-3.0.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "Aceste pachete sunt doar pentru abonații Premium. Obține un abonament pentru a le instala.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "Acesta arată doar textul de supraveghere. Nu pune iPhone-ul în modul supravegheat.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Acest pachet conține 35 de pictograme de aplicații iOS 18, câte una pentru fiecare aplicație, aplicate ca marcaje WebClip pe ecranul principal printr-o restaurare parțială. Aplicațiile tale originale rămân instalate — marcajele deschid aceleași aplicații cu pictogramele noi.",
        "iOS 18 Icon Pack": "Pachet de pictograme iOS 18",
    ]

    // Round-2 strings for Urdu (Pakistan) — 33 keys
    static let newStrings2Ur: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "catwithabaloon/iOS-18-icon-pack کے Beta پیک سے 35 iOS 18 ایپ آئیکنز۔ آرٹ ورک Apple کا ہے، مصنف نے اسے Filza کے ساتھ جیل بریک شدہ iPhone 13 سے نکالا ہے اور GPL-3.0 کے تحت دوبارہ تقسیم کیا جاتا ہے۔",
        "As App Clips": "App Clips کے طور پر",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "App Clips کے طور پر بک مارکس کو WebClips کے بجائے App Clips کے طور پر نشان زد کرتا ہے۔",
        "Backup Supervision State": "نگرانی حالت کا بیک اپ",
        "Deploy Package File Subscriptions": "Deploy پیکیج فائل سبسکرپشنز",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Deploy پیکیج فائل سبسکرپشنز صرف Premium کے لیے ہیں — سبسکرائبرز کو ہر نیا گیم اور کیمرہ پیکج ملتا ہے۔",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Deploy پیکیج فائل سبسکرپشنز صرف Premium سبسکرائبرز کے لیے ہیں۔",
        "Deselect all": "سب غیر منتخب کریں",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "iOS سیٹنگز میں مقرر کردہ زبان کی پیروی کرتا ہے۔ جب آپ کی سسٹم زبان سپورٹ نہیں ہوتی تو انگریزی پر واپس آ جاتا ہے۔",
        "Hide Display Names": "ڈسپلے نام چھپائیں",
        "Icons by catwithabaloon — GPL-3.0": "catwithabaloon کے آئیکنز — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Cowabunga Lite کا طریقہ (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "اس فیچر کے لیے فوٹو یا ویڈیو بیک اپ کی ضرورت نہیں ہے۔",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "ابھی کوئی سبسکرپشن پیکج نہیں ہے — نئے گیم اور کیمرہ پیکجز تیار ہوتے ہی یہاں نظر آئیں گے۔",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium کے لیے خصوصی Deploy پیکیجز — گیم اور کیمرہ ٹویکس۔ سبسکرائبرز انہیں انسٹال کر سکتے ہیں۔",
        "Removing the themed icons is not available yet — it needs a device test first.": "تھیم والے آئیکنز ہٹانا ابھی دستیاب نہیں ہے — پہلے ڈیوائس ٹیسٹ ضروری ہے۔",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "اپنی ہوم اسکرین پر ایپ آئیکنز کو iOS 18 آئیکن سیٹ سے بدلیں، جو جزوی ریسٹور کے ذریعے WebClip بک مارکس کے طور پر لگائے جاتے ہیں۔",
        "Saving supervision backup…": "نگرانی بیک اپ محفوظ کیا جا رہا ہے…",
        "Select all": "سب منتخب کریں",
        "Select the apps to theme.": "وہ ایپس منتخب کریں جن پر تھیم لگانی ہے۔",
        "Show Supervision Mode": "نگرانی موڈ دکھائیں",
        "Show Supervision Mode is locked": "نگرانی موڈ دکھانا مقفل ہے",
        "Shows the supervision text on the Lock Screen.": "لاک اسکرین پر نگرانی کا متن دکھاتا ہے۔",
        "Supervision backup complete": "نگرانی بیک اپ مکمل",
        "Supervision backup required to unlock": "ان لاک کرنے کے لیے نگرانی بیک اپ ضروری ہے",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "نگرانی بیک اپ آپ کی موجودہ لاک اسکرین حالت محفوظ کرتا ہے تاکہ اسے بعد میں بحال کیا جا سکے۔",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 آئیکن پیک میں استعمال ہونے والا WebClip آئیکن تھیمنگ میکانزم (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png)۔",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 آئیکن پیک صرف Premium کے لیے ہے — کوئی مفت استعمال نہیں ہے۔",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "آئیکن آرٹ ورک Apple کا ہے۔ یہ آئیکنز catwithabaloon نے Filza کے ساتھ جیل بریک شدہ iPhone 13 سے نکالے ہیں اور GPL-3.0 لائسنس کے تحت دوبارہ تقسیم کیے جاتے ہیں۔",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "یہ پیکجز صرف Premium سبسکرائبرز کے لیے ہیں۔ انہیں انسٹال کرنے کے لیے سبسکرپشن حاصل کریں۔",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "یہ صرف نگرانی کا متن دکھاتا ہے۔ یہ آپ کے آئی فون کو زیر نگرانی موڈ میں نہیں ڈالتا۔",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "اس پیک میں 35 iOS 18 ایپ آئیکنز ہیں، ہر ایپ کے لیے ایک، جو جزوی ریسٹور کے ذریعے آپ کی ہوم اسکرین پر WebClip بک مارکس کے طور پر لگائے جاتے ہیں۔ آپ کی اصل ایپس انسٹال رہتی ہیں — بک مارکس وہی ایپس نئے آئیکنز کے ساتھ کھولتے ہیں۔",
        "iOS 18 Icon Pack": "iOS 18 آئیکن پیک",
    ]

    // Round-2 strings for Chinese Traditional (Hong Kong) — 33 keys
    static let newStrings2ZhHK: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "35 個 iOS 18 App 圖示，來自 catwithabaloon/iOS-18-icon-pack 的 Beta 包。artwork 歸 Apple 所有，由作者使用 Filza 從一部已越獄的 iPhone 13 中提取，並依據 GPL-3.0 重新分發。",
        "As App Clips": "作為 App Clips",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "「作為 App Clips」會將書籤標記為 App Clips，而不是 WebClips。",
        "Backup Supervision State": "備份監管狀態",
        "Deploy Package File Subscriptions": "部署套件檔案訂閱",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "部署套件檔案訂閱僅限 Premium——訂閱者可獲得每一個新的遊戲和相機套裝。",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "部署套件檔案訂閱僅供 Premium 訂閱者使用。",
        "Deselect all": "取消全選",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "跟隨在 iOS 設定中設定的語言。當您的系統語言不受支援時，將返回英文。",
        "Hide Display Names": "隱藏顯示名稱",
        "Icons by catwithabaloon — GPL-3.0": "圖示由 catwithabaloon 提供 — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "方法來自 Cowabunga Lite (leminlimez) — GPL-3.0",
        "No photo or video backup is needed for this feature.": "此功能不需要備份相片或影片。",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "暫無訂閱套裝——新的遊戲和相機套裝準備就緒後會在此處顯示。",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 專屬部署套件——遊戲與相機優化。訂閱者可以安裝它們。",
        "Removing the themed icons is not available yet — it needs a device test first.": "尚無法移除已更換主題的圖示——需要先在裝置上測試。",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "將主畫面上的 App 圖示更換為 iOS 18 圖示集，透過部分還原以 WebClip 書籤的形式套用。",
        "Saving supervision backup…": "正在儲存監管備份…",
        "Select all": "全選",
        "Select the apps to theme.": "選擇要更換主題的 App。",
        "Show Supervision Mode": "顯示監管模式",
        "Show Supervision Mode is locked": "顯示監管模式已鎖定",
        "Shows the supervision text on the Lock Screen.": "在鎖定畫面上顯示監管文字。",
        "Supervision backup complete": "監管備份已完成",
        "Supervision backup required to unlock": "解鎖需要監管備份",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "監管備份會儲存您目前的鎖定畫面狀態，以便日後還原。",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 圖示包使用的 WebClip 圖示主題機制（HomeDomain Library/WebClips/*.webclip，Info.plist + icon.png）。",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 圖示包僅限 Premium——沒有免費使用機會。",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "圖示 artwork 歸 Apple 所有。這些圖示由 catwithabaloon 使用 Filza 從一部已越獄的 iPhone 13 中提取，並依據 GPL-3.0 授權重新分發。",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "這些套裝僅供 Premium 訂閱者使用。請訂閱後安裝。",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "這只會顯示監管文字，不會讓您的 iPhone 進入受監管模式。",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "此包包含 35 個 iOS 18 App 圖示，每個 App 一個，透過部分還原以 WebClip 書籤的形式套用到您的主畫面。您的原始 App 仍會保留——書籤會以新圖示開啟相同的 App。",
        "iOS 18 Icon Pack": "iOS 18 圖示包",
    ]

    // Round-2 strings for Korean (North Korea, standard Korean) — 33 keys
    static let newStrings2KoKP: [String: String] = [
        "35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0.": "catwithabaloon/iOS-18-icon-pack 베타 팩의 iOS 18 앱 아이콘 35개. 아트워크는 Apple의 것이며, 작성자가 Filza를 사용해 탈옥된 iPhone 13에서 추출했고 GPL-3.0에 따라 재배포됩니다.",
        "As App Clips": "App Clips로",
        "As App Clips marks the bookmarks as App Clips instead of WebClips.": "App Clips로 설정하면 책갈피가 WebClips가 아닌 App Clips로 표시됩니다.",
        "Backup Supervision State": "감독 상태 백업",
        "Deploy Package File Subscriptions": "Deploy 패키지 파일 구독",
        "Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package.": "Deploy 패키지 파일 구독은 Premium 전용입니다 — 구독자는 모든 새 게임 및 카메라 패키지를 받습니다.",
        "Deploy Package File Subscriptions are for Premium subscribers only.": "Deploy 패키지 파일 구독은 Premium 구독자 전용입니다.",
        "Deselect all": "모두 선택 해제",
        "Follow the language set in iOS Settings. Falls back to English when your system language is not supported.": "iOS 설정에 지정된 언어를 따릅니다. 시스템 언어가 지원되지 않으면 영어로 돌아갑니다.",
        "Hide Display Names": "표시 이름 숨기기",
        "Icons by catwithabaloon — GPL-3.0": "catwithabaloon 아이콘 — GPL-3.0",
        "Method by Cowabunga Lite (leminlimez) — GPL-3.0": "Cowabunga Lite (leminlimez) 방식 — GPL-3.0",
        "No photo or video backup is needed for this feature.": "이 기능에는 사진 또는 비디오 백업이 필요하지 않습니다.",
        "No subscription packages yet — new game and camera packages will appear here when they are ready.": "아직 구독 패키지가 없습니다 — 새 게임 및 카메라 패키지가 준비되면 여기에 표시됩니다.",
        "Premium-only Deploy packages — game and camera tweaks. Subscribers can install them.": "Premium 전용 Deploy 패키지 — 게임 및 카메라 트윅. 구독자는 설치할 수 있습니다.",
        "Removing the themed icons is not available yet — it needs a device test first.": "테마가 적용된 아이콘 제거는 아직 사용할 수 없습니다 — 먼저 기기 테스트가 필요합니다.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks through a partial restore.": "홈 화면의 앱 아이콘을 iOS 18 아이콘 세트로 교체합니다. 부분 복원을 통해 WebClip 책갈피로 적용됩니다.",
        "Saving supervision backup…": "감독 백업을 저장하는 중…",
        "Select all": "모두 선택",
        "Select the apps to theme.": "테마를 적용할 앱을 선택하세요.",
        "Show Supervision Mode": "감독 모드 표시",
        "Show Supervision Mode is locked": "감독 모드 표시가 잠겨 있습니다",
        "Shows the supervision text on the Lock Screen.": "잠금 화면에 감독 문구를 표시합니다.",
        "Supervision backup complete": "감독 백업 완료",
        "Supervision backup required to unlock": "잠금을 해제하려면 감독 백업이 필요합니다",
        "Supervision backup saves your current Lock Screen state so it can be restored later.": "감독 백업은 현재 잠금 화면 상태를 저장하므로 나중에 복원할 수 있습니다.",
        "The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).": "iOS 18 아이콘 팩에서 사용하는 WebClip 아이콘 테마 메커니즘(HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png).",
        "The iOS 18 icon pack is Premium only — there is no free use.": "iOS 18 아이콘 팩은 Premium 전용입니다 — 무료 사용이 없습니다.",
        "The icon artwork is Apple's. The icons were extracted by catwithabaloon from a jailbroken iPhone 13 with Filza and are redistributed under the GPL-3.0 license.": "아이콘 아트워크는 Apple의 것입니다. 이 아이콘은 catwithabaloon이 Filza를 사용해 탈옥된 iPhone 13에서 추출했으며 GPL-3.0 라이선스에 따라 재배포됩니다.",
        "These packages are for Premium subscribers only. Get a subscription to install them.": "이 패키지는 Premium 구독자 전용입니다. 설치하려면 구독하세요.",
        "This only shows the supervision text. It does not put your iPhone into supervised mode.": "감독 문구만 표시합니다. iPhone이 감독 모드로 전환되지는 않습니다.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen through a partial restore. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "이 팩에는 35개의 iOS 18 앱 아이콘이 포함되어 있으며, 앱당 하나씩 부분 복원을 통해 홈 화면에 WebClip 책갈피로 적용됩니다. 원래 앱은 그대로 설치되어 있습니다 — 책갈피는 새 아이콘으로 같은 앱을 엽니다.",
        "iOS 18 Icon Pack": "iOS 18 아이콘 팩",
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
