// WTLangDeployID.swift — Deploy method choice strings (EN keys, ID values)
//
// New strings for the three-way Deploy method picker
// (Normal / WorkFile / Airlift). English needs no table —
// the key is the string; this dict carries the Indonesian
// values. Coordinator: merge into the "id" table in
// WTLang.swift, e.g.
//   "id": id.merging(...).merging(newStringsDeployID) { _, new in new },
// Other languages fall back to English until translated.
//
// Proper nouns kept as-is: WorkFile, Airlift, BlobSwap,
// LaunchServices, worse_query, VPN. %@ placeholders stay in
// the same order as the English key.

import Foundation

extension WTStrings {
    static let newStringsDeployID: [String: String] = [
        "WorkFile Deploy": "Deploy WorkFile",
        "The v8.0 way: identifies the target via LaunchServices and writes with the sandbox escape (worse_query). No pairing file or VPN needed.": "Cara v8.0: mengidentifikasi target lewat LaunchServices dan menulis dengan sandbox escape (worse_query). Tidak perlu pairing file atau VPN.",
        "Identifies the target from its container metadata and writes locally with the BlobSwap grant. No pairing file or VPN needed. Not proven on every iOS build — if it fails, try Normal or Airlift.": "Mengidentifikasi target dari metadata container-nya dan menulis secara lokal dengan grant BlobSwap. Tidak perlu pairing file atau VPN. Belum terbukti di semua build iOS — kalau gagal, coba Normal atau Airlift.",
        "WorkFile deploys left: %d of 20": "Deploy WorkFile tersisa: %d dari 20",
        "Deploy via WorkFile needs a Plus or Pro subscription.": "Deploy via WorkFile butuh langganan Plus atau Pro.",
        "Target container not found for %@ with the Normal Method. Try switching the deploy method above (WorkFile or Airlift).": "Container target tidak ditemukan untuk %@ dengan Metode Normal. Coba ganti metode deploy di atas (WorkFile atau Airlift).",
        "Target container not found for %@ with the WorkFile Method. Try switching the deploy method above (Normal or Airlift).": "Container target tidak ditemukan untuk %@ dengan Metode WorkFile. Coba ganti metode deploy di atas (Normal atau Airlift).",
        "Target container not found for %@ with the Airlift Method. Try switching the deploy method above (Normal or WorkFile).": "Container target tidak ditemukan untuk %@ dengan Metode Airlift. Coba ganti metode deploy di atas (Normal atau WorkFile).",
        "Target container not found for %@ with the Airlift Method — Airlift cannot look up %@ targets over the tunnel (only Application targets). Try switching the deploy method above (Normal or WorkFile).": "Container target tidak ditemukan untuk %@ dengan Metode Airlift — Airlift tidak bisa mencari target %@ lewat tunnel (hanya target Application). Coba ganti metode deploy di atas (Normal atau WorkFile).",
    ]
}
