// WTRustLog.swift
// Fix round 8 — UDID observability, root cause #1.
//
// The Rust backup library (WorkTweaksBackupFFI) has a global tracing
// subscriber that is installed by `wtb_log_init` — but nothing in Swift
// ever called it, so every `tracing::info!` inside the library (including
// the `Logger::log` calls in `al_device_udid`'s connect_tunnel /
// gather_device_info path) was discarded. That made the round-7 UDID
// failure ("Could not find this iPhone's UDID") unobservable: no step
// ever reached the app Log.
//
// This installer wires the subscriber to the app Log once, at launch:
// the callback is a non-capturing closure (so Swift can pass it as a C
// function pointer) that prints each line as `[Rust] <line>`. `Console`
// captures stdout, so the lines land in the in-app Log and in the
// exported WorkTweaks.log file. The UDID value itself is never logged
// (see backup.rs device_udid_run — it logs only "UDID received (40 hex
// chars)" or a malformed-length warning).
//
// The callback may be invoked from arbitrary Rust threads; `print` is
// thread-safe, and the callback copies the message immediately because
// `msg` is only valid for the duration of the call.

import Foundation
import WorkTweaksBackupFFI

enum WTRustLog {
    private static var installed = false
    private static let lock = NSLock()

    /// Install the Rust library's global log subscriber (idempotent).
    /// Safe to call on every launch; later calls are no-ops.
    static func install() {
        var shouldInstall = false
        lock.withLock {
            if !installed {
                installed = true
                shouldInstall = true
            }
        }
        guard shouldInstall else { return }

        // Non-capturing closure → C function pointer (ALLogCallback).
        let callback: ALLogCallback = { _, msg in
            guard let msg else { return }
            print("[Rust] \(String(cString: msg))")
        }
        let rc = wtb_log_init(callback, nil)
        if rc != 0 {
            // 1 = already initialised (per the header). Anything else is
            // unexpected, but the app keeps running — Rust logs just stay
            // silent, exactly as they were before this fix.
            print("[Rust] wtb_log_init returned \(rc) (1 = already initialised)")
        }
    }
}
