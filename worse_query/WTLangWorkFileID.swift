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
    ]
}
