import Foundation

// MARK: - WorkFile direct-deploy strings (Indonesian)
//
// New English source strings for WorkFile as a direct-deploy
// -only method (AppDataView.swift WorkFile tab explanation
// card, DeployView.swift WorkFile row + resolving line).
// WorkFile no longer browses files: Deploy scans containers
// (BlobSwap grant + container metadata plist) and deploys
// straight to the target. English needs no table — the key
// is the string; this dict carries the Indonesian values,
// merged into the "id" table in WTLang.swift (same pattern
// as newStringsAppDataID / newStringsDeployID). Other
// languages fall back to English until translated.
//
// Proper nouns kept as-is: WorkFile, BlobSwap, Normal,
// Airlift, Deploy Package, Quick Access, Media, App Groups.

extension WTStrings {
    static let newStringsWorkFileID: [String: String] = [
        "Deploy directly to the target container": "Deploy langsung ke container target",
        "Direct Deploy Package only: scans containers with BlobSwap + metadata plist, then deploys straight to the target. No file browsing in this method. No escape needed, so it can work on iOS 27.3 beta 2 / 3 / RC too.": "Hanya Deploy Package langsung: memindai container dengan BlobSwap + metadata plist, lalu deploy langsung ke target. Metode ini tidak menelusuri file. Tidak butuh escape, jadi bisa jalan juga di iOS 27.3 beta 2 / 3 / RC.",
        "Direct deploy only — no browsing. Scans containers with the BlobSwap grant + container metadata plist, then deploys straight to the target. No pairing file or VPN needed. Not proven on every iOS build — if it fails, try Normal or Airlift.": "Hanya deploy langsung — tidak menelusuri file. Memindai container dengan grant BlobSwap + metadata plist container, lalu deploy langsung ke target. Tidak perlu pairing file atau VPN. Belum terbukti di semua build iOS — kalau gagal, coba Normal atau Airlift.",
        "No browsing, no manual path": "Tidak menelusuri file, tidak ada path manual",
        "Open Deploy Package (WorkFile)": "Buka Deploy Package (WorkFile)",
        "Scan containers (BlobSwap + metadata plist)": "Pindai container (BlobSwap + metadata plist)",
        "Scanning containers with BlobSwap + metadata plist — this can take a while.": "Memindai container dengan BlobSwap + metadata plist — ini bisa memakan waktu.",
        "This method does not browse files — there is no Quick Access, Media or App Groups browser here. Choose a Deploy Package and WorkFile scans the containers (BlobSwap grant + container metadata plist), finds the package's target, and deploys directly. To browse files, use Normal Method or Airlift Method above.": "Metode ini tidak menelusuri file — tidak ada browser Quick Access, Media, atau App Groups di sini. Pilih Deploy Package dan WorkFile akan memindai container (grant BlobSwap + metadata plist container), menemukan target package, lalu deploy langsung. Untuk menelusuri file, pakai Metode Normal atau Metode Airlift di atas.",
        "WorkFile is for direct deploy only": "WorkFile hanya untuk deploy langsung",
        "Status": "Status",
        "Pending": "Pending",
        "Scanning container": "Memindai container",
        "Backing up": "Membuat backup",
        "Writing": "Menulis",
        "Verifying": "Memverifikasi",
        "Done": "Selesai",
        "Failed": "Gagal",
        "Processing…": "Memproses…",
        "Target found — tap Apply to continue.": "Target ditemukan — ketuk Apply untuk melanjutkan.",
        "The WorkFile Method could not grant access to the containers folder (BlobSwap grant refused), so %@ could not be looked up. Nothing was deployed. Try the Normal or Airlift Method above.": "Metode WorkFile tidak bisa mendapatkan akses ke folder containers (grant BlobSwap ditolak), jadi %@ tidak bisa dicari. Tidak ada yang di-deploy. Coba Metode Normal atau Airlift di atas.",
        "Target container not found for %@ with the WorkFile Method — %@ container(s) were scanned and none matches. Is the app installed? Try switching the deploy method above (Normal or Airlift).": "Container target tidak ditemukan untuk %@ dengan Metode WorkFile — %@ container dipindai dan tidak ada yang cocok. Apakah aplikasinya terinstal? Coba ganti metode deploy di atas (Normal atau Airlift).",
        "The WorkFile Method listed %@ container(s) but could only read the metadata of %@, so %@ could not be identified. Nothing was deployed. Try the Normal or Airlift Method above.": "Metode WorkFile menemukan %@ container tapi hanya bisa membaca metadata %@ di antaranya, jadi %@ tidak bisa diidentifikasi. Tidak ada yang di-deploy. Coba Metode Normal atau Airlift di atas.",
    ]
}
