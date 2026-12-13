import Foundation

// VPN tunnel guide strings, Indonesian. Merged into the
// "id" table in WTLang.swift; other languages fall back
// to English.

extension WTStrings {
    static let newStringsVpnID: [String: String] = [
        "The pairing file is the transport Airlift uses to reach the device. Green = ready, gray = not ready. The VPN tunnel can come from Local Dev VPN, or from the WireGuard loopback config at applejr.net.": "Pairing file adalah transport yang dipakai Airlift untuk menjangkau perangkat. Hijau = siap, abu-abu = belum siap. Tunnel VPN bisa dari Local Dev VPN, atau dari config loopback WireGuard di applejr.net.",
        "VPN Tunnel": "Tunnel VPN",
        "The tunnel can come from either app — use whichever works on your iPhone:": "Tunnel-nya bisa dari salah satu aplikasi ini — pakai yang jalan di iPhone kamu:",
        "Option 1 — Local Dev VPN: open the Local Dev VPN app and tap Connect.": "Pilihan 1 — Local Dev VPN: buka aplikasi Local Dev VPN lalu ketuk Connect.",
        "Option 2 — WireGuard loopback (applejr.net): install the WireGuard app, open applejr.net and download the loopback config, import it into WireGuard, then turn that tunnel ON.": "Pilihan 2 — WireGuard loopback (applejr.net): install aplikasi WireGuard, buka applejr.net dan download config loopback-nya, import ke WireGuard, lalu nyalakan tunnel itu.",
        "Open applejr.net": "Buka applejr.net",
        "Make sure the VPN icon shows in the status bar, then Apply right away — an idle loopback tunnel drops on its own.": "Pastikan ikon VPN muncul di status bar, lalu langsung Apply — tunnel loopback yang nganggur akan putus sendiri.",
    ]
}
