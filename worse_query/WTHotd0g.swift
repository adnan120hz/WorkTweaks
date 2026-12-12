//
//  WTHotd0g.swift
//  WorkTweaks
//
//  Integration skeleton for the hotd0g sandbox escape
//  (Simon Münch / lostfnm, GPL-3.0 — see Hotd0gShim.h/.m headers,
//  credit preserved verbatim there; License & Credits entry required
//  before this ships enabled).
//
//  STATUS: prepared 2026-12-13, feature flag OFF by default, no UI entry,
//  no behavior change to Normal / WorkFile / Airlift methods.
//  Nothing in the app calls this yet. Device proof pending: PoC first,
//  then this wrapper behind the flag. See ~/workspace/hotd0g-integration-plan.md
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
    /// Master switch. Default OFF. Flip only after device proof
    /// (see integration plan test protocol). Persisted so a test
    /// build can enable it without recompiling once UI exists.
    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "wt.hotd0gEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "wt.hotd0gEnabled") }
    }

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
        guard isEnabled else { return false }
        return dict(hd_connect())["ok"] as? Bool ?? false
    }

    /// Path-bookmark grant. Only works when the path can be lstat'd
    /// (bookmarkDataWithOptions fails otherwise — shim reports
    /// stage "lstat" as UNTESTED, not denied).
    static func grant(path: String) -> GrantResult {
        guard isEnabled else { return disabledResult }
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
        guard isEnabled else { return disabledResult }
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
        guard isEnabled else { return disabledResult }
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
        guard isEnabled else { return [:] }
        return dict(hd_status(path))
    }

    static func list(path: String) -> [[AnyHashable: Any]] {
        guard isEnabled else { return [] }
        return dict(hd_list(path))["entries"] as? [[AnyHashable: Any]] ?? []
    }

    static func read(path: String, maxBytes: UInt64 = 1_048_576) -> Data? {
        guard isEnabled else { return nil }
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
        guard isEnabled else { return false }
        do {
            try data.write(to: URL(fileURLWithPath: path), options: [])
            return true
        } catch {
            print("[hotd0g] write failed \(path): \(error.localizedDescription)")
            return false
        }
    }

    static func identity() -> [AnyHashable: Any] {
        dict(hd_identity())
    }

    private static var disabledResult: GrantResult {
        GrantResult(ok: false, resolvedPath: "", tokenClass: "none",
                    writable: false, stage: "disabled",
                    detail: "hotd0g feature flag is off")
    }
}
