//  WFBlobSwapBridge.swift
//  Ported from WorkFile (BlobSwapBridge.swift) for the App
//  Data browser and Deploy container identification.
//
import Foundation

/// Pembungkus `bs_grant` dari BlobSwap, dengan log sukses/gagal
/// yang rapi untuk Log.
///
/// Catatan dari source `blob_swap.m`:
/// - Target harus berada di dalam `/private/var/mobile/Media`
///   atau di bawah `/private/var/mobile/Containers/...`.
///   Path persis `/private/var/mobile/Containers` akan ditolak.
/// - `bs_grant` bersifat blocking (menunggu balasan XPC, bisa beberapa
///   detik), jadi tidak boleh dipanggil dari main thread.
/// - Scope hasil grant langsung di-consume di dalam `bs_grant`,
///   jadi setelah fungsi ini selesai proses kita punya aksesnya.
/// - `bs_grant` tidak mengembalikan nilai, jadi sukses/gagal ditentukan
///   dari apakah target benar-benar bisa dibaca setelah grant.
/// Hasil grant yang bisa dibedakan caller, supaya kegagalan
/// tidak pernah diam: path di luar wilayah BlobSwap beda
/// penyebabnya dengan grant yang ditolak sistem, dan UI
/// harus bisa bilang yang mana.
enum WFGrantOutcome {
    /// Target bisa dibaca setelah grant.
    case granted
    /// Path di luar Media/Containers — grant tidak pernah
    /// diminta ke sistem.
    case unsupportedPath
    /// Grant diminta, tapi target tetap tidak bisa dibaca.
    case denied
}

enum WFBlobSwap {
    static let mediaRoot = "/private/var/mobile/Media"
    static let containersRoot = "/private/var/mobile/Containers"

    /// Queue serial: grant tidak boleh jalan bersamaan.
    private static let queue = DispatchQueue(label: "cc.forcequit.worse-query.blobswap", qos: .userInitiated)
    private static var grantedRoots: Set<String> = []

    static func isSupported(path: String) -> Bool {
        path == mediaRoot
            || path.hasPrefix(mediaRoot + "/")
            || path.hasPrefix(containersRoot + "/")
    }

    /// Minta akses sandbox untuk `path` (atau folder induknya kalau file).
    /// Grant yang sudah pernah berhasil untuk folder induk yang sama
    /// tidak diulang. Mengembalikan `true` kalau target bisa dibaca
    /// setelah grant.
    @discardableResult
    static func grant(path: String) async -> Bool {
        await grantDetailed(path: path) == .granted
    }

    /// Sama seperti `grant(path:)`, tapi mengembalikan alasan
    /// kegagalannya. UI yang menampilkan error ke user wajib
    /// pakai varian ini — Bool saja membuat kegagalan grant
    /// tidak bisa dibedakan dari folder kosong.
    static func grantDetailed(path: String) async -> WFGrantOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: grantOnQueue(path: path))
            }
        }
    }

    /// Synchronous variant for background-queue callers (Deploy
    /// resolution / execution). Never call from the main thread
    /// or from the bridge queue itself.
    @discardableResult
    static func grantBlocking(path: String) -> Bool {
        grantBlockingDetailed(path: path) == .granted
    }

    /// Synchronous detailed variant: Deploy identification
    /// must be able to tell "grant refused" apart from
    /// "granted but no container matched" — collapsing both
    /// into one Bool is how a refused grant used to surface
    /// as a misleading "target container not found".
    static func grantBlockingDetailed(path: String) -> WFGrantOutcome {
        queue.sync { grantOnQueue(path: path) }
    }

    /// Runs on the serial bridge queue only.
    private static func grantOnQueue(path: String) -> WFGrantOutcome {
        let target = grantTarget(for: path)

        guard isSupported(path: target) else {
            print("[BlobSwap] ❌ FAILED — path di luar Media/Containers, grant dilewati: \(path)")
            return .unsupportedPath
        }

        // Cache skip is EXACT-target only. An ancestor grant
        // (e.g. the containers root granted during the deploy
        // scan) does not prove this folder itself is covered:
        // the file-provider scope may be non-recursive, and
        // isReadableFile on the folder says nothing about
        // reading/writing its children. Skipping on an
        // ancestor turned the execution grant for the target
        // container into a no-op whenever the scan had
        // granted the root first.
        if grantedRoots.contains(target),
           FileManager.default.isReadableFile(atPath: target) {
            print("[BlobSwap] ⏭ SKIPPED — sudah ter-grant: \(target)")
            return .granted
        }

        let readableBefore = FileManager.default.isReadableFile(atPath: target)
        print("[BlobSwap] Meminta akses ke: \(path)")
        if target != path {
            print("[BlobSwap]   target grant: \(target)")
        }
        print("[BlobSwap]   readable sebelum grant: \(readableBefore)")

        let start = Date()
        target.withCString { bs_grant($0) }
        let duration = String(format: "%.2f", Date().timeIntervalSince(start))

        let readableAfter = FileManager.default.isReadableFile(atPath: target)
        if readableAfter {
            grantedRoots.insert(target)
            let itemCount = (try? FileManager.default.contentsOfDirectory(atPath: target).count)
            let detail = itemCount.map { ", \($0) item terbaca" } ?? ""
            print("[BlobSwap] BERHASIL mendapatkan akses: \(target)\(detail) (\(duration)s)")
        } else {
            print("[BlobSwap] GAGAL mendapatkan akses: \(target) (\(duration)s). Cek log (bs) di atas untuk penyebabnya.")
        }
        return readableAfter ? .granted : .denied
    }

    private static func grantTarget(for rawPath: String) -> String {
        // Older receipts/paths may use /var/...; BlobSwap only
        // grants the canonical /private/var/... form.
        let path = rawPath.hasPrefix("/var/")
            ? "/private" + rawPath
            : rawPath
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        if exists, !isDirectory.boolValue {
            return (path as NSString).deletingLastPathComponent
        }
        // `bs_grant` menolak path persis ".../Containers".
        if path == containersRoot {
            return containersRoot + "/Data/Application"
        }
        return path
    }
}
