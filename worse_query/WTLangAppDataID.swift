import Foundation

// MARK: - App Data three-method strings (Indonesian)
//
// New English source strings introduced by the App Data
// three-method page (AppDataView.swift container,
// AppDataNormalView.swift, WFFileBrowserView.swift), with
// their Indonesian translations. English needs no table —
// the key is the string.
//
// COORDINATOR: merge `newStringsAppDataID` into the "id"
// table in WTLang.swift (same pattern as newStringsID /
// newStrings2ID). Until that merge lands, these keys fall
// back to English in Indonesian — visible but not broken.
// Other languages fall back to English for these keys until
// translated, same as every other newStrings round.

extension WTStrings {
    static let newStringsAppDataID: [String: String] = [
        "%@ is not available on this iOS (%@).": "%@ tidak tersedia di iOS ini (%@).",
        "%d container(s) resolved over Airlift.": "%d container berhasil di-resolve lewat Airlift.",
        "Airlift Method": "Metode Airlift",
        "Airlift Method is blocked above iOS 27.2 beta 2 on this iOS. Try WorkFile Method instead.": "Metode Airlift diblokir di atas iOS 27.2 beta 2 pada iOS ini. Coba Metode WorkFile.",
        "Airlift Method needs iOS 17 or later. Try WorkFile Method instead.": "Metode Airlift butuh iOS 17 atau lebih baru. Coba Metode WorkFile.",
        "BlobSwap can only grant access to Media and Containers.": "BlobSwap hanya bisa memberikan akses ke Media dan Containers.",
        "Browses Media, App Groups and App Data folders with a BlobSwap grant per folder. No escape needed, so it can work on iOS 27.3 beta 2 / 3 / RC too.": "Menelusuri folder Media, App Groups, dan App Data dengan grant BlobSwap per folder. Tidak butuh escape, jadi bisa jalan juga di iOS 27.3 beta 2 / 3 / RC.",
        "Copy Path": "Salin Path",
        "Could not read this iPhone's iOS build number, so Airlift Method cannot check whether it works here. Try WorkFile Method instead.": "Nomor build iOS iPhone ini tidak bisa dibaca, jadi Metode Airlift tidak bisa memeriksa apakah metode ini jalan di sini. Coba Metode WorkFile.",
        "Could not read this iPhone's iOS build number, so Normal Method cannot check whether the escape works here. Try WorkFile Method instead.": "Nomor build iOS iPhone ini tidak bisa dibaca, jadi Metode Normal tidak bisa memeriksa apakah escape jalan di sini. Coba Metode WorkFile.",
        "Empty Folder": "Folder Kosong",
        "Go to Path": "Buka Path",
        "If %@ keeps failing, try another method above — WorkFile or Airlift.": "Kalau %@ terus gagal, coba metode lain di atas — WorkFile atau Airlift.",
        "No Results": "Tidak Ada Hasil",
        "No containers resolved over Airlift yet. Resolve one by bundle ID below.": "Belum ada container yang di-resolve lewat Airlift. Resolve satu container pakai bundle ID di bawah.",
        "No file matches \"%@\".": "Tidak ada file yang cocok dengan \"%@\".",
        "Normal Method": "Metode Normal",
        "Normal Method is blocked on this iOS: worse_query is patched in iOS 27.3 beta 2, so the escape scan cannot run. Try WorkFile Method instead.": "Metode Normal diblokir di iOS ini: worse_query sudah ditambal di iOS 27.3 beta 2, jadi pemindaian escape tidak bisa jalan. Coba Metode WorkFile.",
        "Normal Method needs iOS 26.0 or later — the escape does not exist on this iOS. Try Airlift Method or WorkFile Method instead.": "Metode Normal butuh iOS 26.0 atau lebih baru — escape tidak ada di iOS ini. Coba Metode Airlift atau Metode WorkFile.",
        "Not on this iOS": "Tidak di iOS ini",
        "Nothing was scanned and nothing was changed. Pick another method above — each method reaches containers a different way, so one being blocked does not block the others.": "Tidak ada yang dipindai dan tidak ada yang diubah. Pilih metode lain di atas — tiap metode mencapai container dengan cara berbeda, jadi satu metode diblokir tidak memblokir yang lain.",
        "Open Path": "Buka Path",
        "Quick Access (BlobSwap)": "Akses Cepat (BlobSwap)",
        "Reading directory…": "Membaca direktori…",
        "Resolves one app container at a time by bundle ID over the pairing + VPN tunnel. Needs the pairing file and the VPN connected. iOS 17 / 18 / 26 / 27, iOS 27 up to 27.2 beta 2.": "Me-resolve satu container aplikasi per bundle ID lewat tunnel pairing + VPN. Butuh file pairing dan VPN tersambung. iOS 17 / 18 / 26 / 27, iOS 27 sampai 27.2 beta 2.",
        "Scans every app container on this iPhone through the worse_query escape. Works on iOS 26.0 – 27.3 beta 1.": "Memindai semua container aplikasi di iPhone ini lewat escape worse_query. Jalan di iOS 26.0 – 27.3 beta 1.",
        "Search files": "Cari file",
        "Show Hidden Files": "Tampilkan File Tersembunyi",
        "The Bundle/Application folder is locked by the system and cannot be accessed.": "Folder Bundle/Application dikunci oleh sistem dan tidak dapat diakses.",
        "This was the %@. Go back and try another method above — the other methods reach containers a different way.": "Ini tadi %@. Kembali dan coba metode lain di atas — metode lain mencapai container dengan cara berbeda.",
        "Try again, or go back and try another method — Normal or Airlift reach containers a different way. The (bs) and [BlobSwap] lines are in the Log.": "Coba lagi, atau kembali dan coba metode lain — Normal atau Airlift mencapai container dengan cara berbeda. Baris (bs) dan [BlobSwap] ada di Log.",
        "WorkFile Method": "Metode WorkFile",
        "WorkFile Method can only open paths inside /private/var/mobile/Media or /private/var/mobile/Containers/... — this path is outside both, so no grant was requested.": "Metode WorkFile hanya bisa membuka path di dalam /private/var/mobile/Media atau /private/var/mobile/Containers/... — path ini di luar keduanya, jadi grant tidak diminta.",
        "WorkFile Method cannot open this path: BlobSwap only grants folders inside /private/var/mobile/Media or /private/var/mobile/Containers/..., so no grant was requested.": "Metode WorkFile tidak bisa membuka path ini: BlobSwap hanya memberikan grant untuk folder di dalam /private/var/mobile/Media atau /private/var/mobile/Containers/..., jadi grant tidak diminta.",
        "WorkFile Method failed here: access was granted, but reading the folder failed (%@).": "Metode WorkFile gagal di sini: akses diberikan, tapi membaca folder gagal (%@).",
        "WorkFile Method failed here: the BlobSwap grant was refused and the folder could not be read (%@).": "Metode WorkFile gagal di sini: grant BlobSwap ditolak dan folder tidak bisa dibaca (%@).",
        "WorkFile Method failed here: the BlobSwap grant was refused, so this folder shows as empty — it is not necessarily empty.": "Metode WorkFile gagal di sini: grant BlobSwap ditolak, jadi folder ini tampil kosong — belum tentu benar-benar kosong.",
        "WorkFile Method warning: the BlobSwap grant was refused. What is listed below may be incomplete.": "Peringatan Metode WorkFile: grant BlobSwap ditolak. Daftar di bawah mungkin tidak lengkap.",
        "WorkFile Method — couldn't open this folder": "Metode WorkFile — gagal membuka folder ini",
    ]
}
