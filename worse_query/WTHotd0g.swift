//
//  WTHotd0g.swift
//  WorkTweaks
//
//  Integration skeleton for the hotd0g sandbox escape
//  (Simon Münch / lostfnm, GPL-3.0 — see Hotd0gShim.h/.m headers,
//  credit preserved verbatim there; License & Credits entry required
//  before this ships enabled).
//
//  STATUS: ENABLED 2026-12-13 (user order: Status Bar must support
//  iOS 17 through 27.3 RC). No feature flag — the Status Bar menu
//  (WTStatusBarView / WTStatusBarHotd0g) calls this directly.
//  Device proof of the WRITE path is still pending: callers must
//  require a read-write token, back up first, verify by re-reading
//  and roll back on mismatch (WTStatusBarHotd0g does all four).
//
//  Mechanism (from shim source): NSXPCConnection to
//  com.apple.siri.VoiceShortcuts.xpc, resolveBookmarkData: with a
//  caller-built bookmark returns an FPSandboxingURLWrapper whose scope
//  is a sandbox-extension token; the shim consumes it process-wide.
//  Routes: hd_grant (path bookmark, needs lstat-able path),
//  hd_photos_grant (PhotosFileProvider ../ traversal into
//  /private/var/mobile/Media and /private/var/mobile/Containers),
//  hd_fid_grant (LocalStorage fid=<inode>, works on un-stat-able paths
//  via fsgetpath inode sweep). Shim filesystem primitives are
//  read-only (status/list/read); write capability is proven only via
//  token class (read vs read-write) + access(W_OK). Actual writes use
//  normal file IO after the scope is consumed — that is what
//  write(data:to:) below does, and it MUST be device-verified before
//  any feature relies on it.
//

import Foundation

enum WTHotd0g {
    struct GrantResult {
        let ok: Bool
        let resolvedPath: String
        let tokenClass: String   // "read-write" / "read" / "exception" / "unknown" / "none"
        let writable: Bool
        let stage: String
        let detail: String
    }

    private static func dict(_ v: Any?) -> [AnyHashable: Any] {
        v as? [AnyHashable: Any] ?? [:]
    }

    /// Connect to VoiceShortcuts.xpc. Safe to call repeatedly;
    /// shim reuses the live connection.
    @discardableResult
    static func connect() -> Bool {
        return dict(hd_connect())["ok"] as? Bool ?? false
    }

    /// Path-bookmark grant. Only works when the path can be lstat'd
    /// (bookmarkDataWithOptions fails otherwise — shim reports
    /// stage "lstat" as UNTESTED, not denied).
    static func grant(path: String) -> GrantResult {
        let r = dict(hd_grant(path))
        let after = dict(r["after"])
        return GrantResult(
            ok: r["ok"] as? Bool ?? false,
            resolvedPath: r["resolvedPath"] as? String ?? "",
            tokenClass: r["tokenClass"] as? String ?? "none",
            writable: after["writable"] as? Bool ?? false,
            stage: r["stage"] as? String ?? "",
            detail: r["error"] as? String ?? "")
    }

    /// PhotosFileProvider traversal grant. Path must be under
    /// /private/var/mobile/Media or /private/var/mobile/Containers.
    static func grantViaPhotos(path: String) -> GrantResult {
        let r = dict(hd_photos_grant(path))
        let resolved = r["url"] as? String ?? ""
        let writable = resolved.isEmpty
            ? false
            : (dict(hd_status(resolved))["writable"] as? Bool ?? false)
        return GrantResult(
            ok: r["ok"] as? Bool ?? false,
            resolvedPath: resolved,
            tokenClass: r["tokenClass"] as? String ?? "none",
            writable: writable,
            stage: r["state"] as? String ?? "",
            detail: r["error"] as? String ?? "")
    }

    /// LocalStorage fid=<inode> grant. Works on paths that cannot be
    /// stat'd (inode found via fsgetpath sweep / ancestor walk).
    /// First call may run the inode sweep (up to ~10s in shim).
    static func grantViaFid(path: String) -> GrantResult {
        let r = dict(hd_fid_grant(path))
        return GrantResult(
            ok: r["ok"] as? Bool ?? false,
            resolvedPath: r["resolved"] as? String ?? "",
            tokenClass: r["tokenClass"] as? String ?? "none",
            writable: r["writable"] as? Bool ?? false,
            stage: r["stage"] as? String ?? "",
            detail: r["detail"] as? String ?? "")
    }

    static func status(path: String) -> [AnyHashable: Any] {
        return dict(hd_status(path))
    }

    static func exists(path: String) -> Bool {
        status(path: path)["exists"] as? Bool ?? false
    }

    static func readable(path: String) -> Bool {
        status(path: path)["readable"] as? Bool ?? false
    }

    static func writable(path: String) -> Bool {
        status(path: path)["writable"] as? Bool ?? false
    }

    static func list(path: String) -> [[AnyHashable: Any]] {
        return dict(hd_list(path))["entries"] as? [[AnyHashable: Any]] ?? []
    }

    static func read(path: String, maxBytes: UInt64 = 1_048_576) -> Data? {
        let r = dict(hd_read(path, 0, maxBytes))
        guard r["ok"] as? Bool ?? false else { return nil }
        return r["data"] as? Data
    }

    /// Write via normal file IO after a grant scope has been consumed
    /// process-wide by the shim. NOT device-verified yet: shim only
    /// proves W_OK + token class, never writes. Callers must check
    /// grant.tokenClass == "read-write" and verify by re-reading.
    @discardableResult
    static func write(data: Data, to path: String) -> Bool {
        do {
            try data.write(to: URL(fileURLWithPath: path), options: [])
            return true
        } catch {
            print("[hotd0g] write failed \(path): \(error.localizedDescription)")
            return false
        }
    }

    /// All sweep-named paths under a root (canonical /private
    /// spelling). First call runs the inode sweep via the shim.
    /// SHALLOW: that sweep stops at inode 1.2M, so container
    /// contents are mostly missing (device 2026-12-13:
    /// 2,459 paths / 214 Application containers).
    static func sweepPaths(under root: String) -> [String] {
        (hd_container_paths(root) as? [String]) ?? []
    }

    /// Deep sweep: every inode up to a fresh-file baseline
    /// (32.7M on the 2026-12-13 device), keeping only paths
    /// under `root`, so Library/Preferences/<bundleID>.plist
    /// inside each container is named too. NO time limit
    /// (user order 2026-12-13: the 175s budget cut his scan
    /// at 193 of ~300 containers; duration depends on how
    /// many apps the iPhone has, ~6-7 minutes on his, and
    /// that is fine — it just needs scanning time).
    /// `maxSeconds` <= 0 = unlimited. Progress fires about
    /// every 2s (fraction, tried, cap, matched, elapsed)
    /// for UI + Log so it never looks hung. `shouldStop`,
    /// when given, is asked about every 2s with the paths
    /// collected so far; returning true stops the sweep
    /// immediately (target bundle ID already identified).
    /// A complete result is cached in the shim per prefix
    /// for the process, so App Data and Deploy share one
    /// sweep; an early-stopped partial is not cached.
    /// Blocks; background only.
    static func deepSweepPaths(
        under root: String, maxSeconds: Double = 0,
        progress: ((Double, UInt64, UInt64, UInt64, Double) -> Void)? = nil,
        shouldStop: (([String]) -> Bool)? = nil
    ) -> [String] {
        let paths = hd_deep_container_paths(root, maxSeconds, {
            fraction, tried, cap, matched, elapsed in
            progress?(fraction, tried, cap, matched, elapsed)
        }, { snapshot in
            guard let shouldStop else { return false }
            return shouldStop((snapshot as? [String]) ?? [])
        })
        return (paths as? [String]) ?? []
    }

    static func identity() -> [AnyHashable: Any] {
        dict(hd_identity())
    }

}
