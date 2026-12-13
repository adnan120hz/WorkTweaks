import Foundation

// Change Screen Resolution strings, Indonesian. Merged
// into the "id" table in WTLang.swift; other languages
// fall back to English.

extension WTStrings {
    static let newStringsResolutionID: [String: String] = [
        "Change Screen Resolution": "Ubah Resolusi Layar",
        "Change Screen Resolution needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement.": "Ubah Resolusi Layar butuh: sinkronisasi iCloud Drive AKTIF (Pengaturan > nama kamu > iCloud > Drive), sertifikat developer berbayar, bundle ID aplikasi sama dengan App ID sertifikat, dan entitlement Siri.",
        "Warning": "Peringatan",
        "This changes canvas_width / canvas_height in com.apple.iokit.IOMobileGraphicsFamily.plist, the virtual resolution iOS renders the UI at. A wrong resolution can make the UI broken or the screen black. The original file is backed up before the first change, and Restore Default removes the canvas keys.": "Ini mengubah canvas_width / canvas_height di com.apple.iokit.IOMobileGraphicsFamily.plist, resolusi virtual tempat iOS merender UI. Resolusi yang salah bisa bikin UI kacau atau layar hitam. File asli di-backup sebelum perubahan pertama, dan Pulihkan Default menghapus key canvas.",
        "Current Resolution": "Resolusi Sekarang",
        "Loading…": "Memuat…",
        "Device native": "Native perangkat",
        "No canvas keys set — the system default resolution is used.": "Belum ada key canvas — resolusi default sistem yang dipakai.",
        "Presets": "Preset",
        "Custom Resolution": "Resolusi Kustom",
        "Applying…": "Menerapkan…",
        "Apply Resolution": "Terapkan Resolusi",
        "Restore Default (remove canvas keys)": "Pulihkan Default (hapus key canvas)",
        "Apply this resolution?": "Terapkan resolusi ini?",
        "Cancel": "Batal",
        "Apply": "Terapkan",
        "A wrong resolution can make the UI broken or the screen black. The original file is backed up, and Restore Default removes the canvas keys. Reboot after applying.": "Resolusi yang salah bisa bikin UI kacau atau layar hitam. File asli di-backup, dan Pulihkan Default menghapus key canvas. Reboot setelah menerapkan.",
        "Custom Resolution is a Pro feature — get Pro to unlock it.": "Custom Resolution adalah fitur Pro — ambil Pro untuk membukanya.",
        "Get Pro": "Ambil Pro",
        "Resolution written. Reboot your device immediately without respringing so the system loads it.": "Resolusi ditulis. Reboot perangkatmu segera tanpa respring supaya sistem memuatnya.",
    ]
}
