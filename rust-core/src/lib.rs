//! WorkTweaks backup FFI — C-callable surface for the on-device full
//! backup / restore feature ("Full Disable Liquid Glass", Phase 1+2).
//!
//! This crate is WorkTweaks-owned and self-contained: it vendors the
//! `idevice` 0.1.63 crate (path-patched, same revision aircard-ios
//! pins) and carries its own copy of the pairing-tunnel connect
//! plumbing. It has zero dependency on aircard-ios as a library.
//!
//! Exports:
//!   al_backup_start        — full unencrypted backup (blocks)
//!   al_backup_cancel       — best-effort cancel of a running backup/restore
//!   al_backup_list         — list backups under a root (local only)
//!   al_backup_info         — Info.plist + snapshot state (local only)
//!   al_backup_extract_file — copy one blob out of a backup (local only)
//!   al_backup_will_encrypt — lockdown WillEncrypt pre-check
//!   al_device_udid         — lockdown UniqueDeviceID (read-only UDID lookup)
//!   al_pre_device_info     — lockdown identity for the partial-restore
//!                             engine (RSD path; RemotePairing keys only)
//!   al_pre_restore         — restore a Swift-built sparse backup dir
//!                             (mobilebackup2 Restore exchange, RSD path)
//!   al_restore_start       — restore a backup (blocks; HARD-GATED OFF
//!                             in Swift until the unmodified-restore
//!                             device test passes)
//!   wtb_log_init           — install the tracing subscriber
//!   wtb_string_free        — free any char* returned by this library
//!   wtb_set_target_host(s) — target-host config for the tunnel dial
//!   wtb_clear_target_hosts — clear target-host config
//!
//! NOTE on the `wtb_` prefix: the seven `al_backup_*` /
//! `al_restore_start` symbols keep their `al_` names because the
//! Swift side already references those exact names, and AirliftFFI
//! does not define them (its pin predates the backup commit), so
//! there is no collision. The support functions are `wtb_`-prefixed
//! because AirliftFFI already exports `al_log_init`,
//! `al_string_free` and `al_set_target_host(s)` — defining them
//! here too would be duplicate symbols at app link time. The two
//! libraries' heap strings are interchangeable for freeing (both
//! are `CString::into_raw` on the same system allocator), so Swift
//! may keep using Airlift's `al_string_free` for these strings, or
//! use `wtb_string_free`. Likewise, Swift's existing
//! `al_set_target_host("10.7.0.1")` call configures Airlift's copy
//! of the statics, not this crate's — but this crate's default
//! fallback list already starts with 10.7.0.1, so the backup
//! transport works without any extra call; `wtb_set_target_host`
//! exists if Swift ever needs to steer this crate explicitly.

use std::ffi::{c_char, c_void};

pub mod backup;
pub mod connect;
pub mod ffi_util;
pub mod logging;
pub mod partial;
pub mod runtime;
pub mod tunnel;

pub type ALBackupProgressCb = backup::ALBackupProgressCb;

// ---------------------------------------------------------------------------
// Logging / string free (wtb_-prefixed; see the module docs)
// ---------------------------------------------------------------------------

/// Install the global tracing subscriber. Returns 0 on success, 1 if
/// already initialised. Call once at launch.
#[no_mangle]
pub extern "C" fn wtb_log_init(cb: logging::LogCallback, ctx: *mut c_void) -> i32 {
    logging::init(cb, ctx)
}

/// Free any `*mut c_char` returned by this library.
///
/// # Safety
/// `p` must be null or a pointer returned by one of this library's functions.
#[no_mangle]
pub unsafe extern "C" fn wtb_string_free(p: *mut c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        ffi_util::string_free(p);
    }));
}

// ---------------------------------------------------------------------------
// Target Host Configuration (wtb_-prefixed; see the module docs)
// ---------------------------------------------------------------------------

/// Set the primary target host/IP (e.g. "10.7.0.1") to dial first for
/// RSD and tunnel operations. Passing NULL or "" resets to None.
/// Returns 0 on success.
#[no_mangle]
pub unsafe extern "C" fn wtb_set_target_host(host: *const c_char) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let host_str = if host.is_null() {
            None
        } else {
            let s = ffi_util::opt_str(host, "").trim().to_string();
            if s.is_empty() { None } else { Some(s) }
        };
        connect::set_target_host(host_str);
        0
    }));
    res.unwrap_or(1)
}

/// Set additional candidate target hosts (e.g. from local interface discovery).
/// `hosts` is an array of C-strings of length `count`.
/// Returns 0 on success.
#[no_mangle]
pub unsafe extern "C" fn wtb_set_target_hosts(hosts: *const *const c_char, count: usize) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let mut list = Vec::new();
        if !hosts.is_null() {
            for i in 0..count {
                let p = *hosts.add(i);
                if !p.is_null() {
                    let s = ffi_util::opt_str(p, "").trim().to_string();
                    if !s.is_empty() && !list.contains(&s) {
                        list.push(s);
                    }
                }
            }
        }
        connect::set_target_hosts(list);
        0
    }));
    res.unwrap_or(1)
}

/// Clear custom target host settings, reverting to default tunnel IP fallbacks.
#[no_mangle]
pub extern "C" fn wtb_clear_target_hosts() {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        connect::clear_target_hosts();
    }));
}

// ---------------------------------------------------------------------------
// Full Device Backup / Restore (mobilebackup2)
// ---------------------------------------------------------------------------

/// Start a full unencrypted device backup. BLOCKS until the backup finishes
/// or fails — run off the main thread.
/// `pairing_path` — path produced by al_pairing_run_host.
/// `backup_root`  — host directory; the backup lands in "<backup_root>/<UDID>/".
/// `log_cb`       — receives log lines (called from arbitrary threads; may be NULL).
/// `progress_cb`  — receives byte/file progress (may be NULL).
/// `out_json`     — set to {"udid","backup_dir","files","bytes"}; free with wtb_string_free().
/// `out_error`    — set on failure; free with wtb_string_free().
/// Returns 0 on success (Status.plist SnapshotState == "finished"), 1 otherwise.
/// Fails fast if lockdown reports backup encryption enabled (WillEncrypt=true).
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_backup_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
    log_cb: connect::ALLogCallback,
    ctx: *mut c_void,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::backup_start(pairing_path, backup_root, log_cb, ctx, progress_cb, progress_ctx, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_backup_start: {e:?}"));
            }
            1
        }
    }
}

/// Selective (protective) backup pull for the six-feature engine.
/// BLOCKS — run off the main thread. Same arguments and result shape
/// as `al_backup_start`; the result JSON additionally carries `kept` /
/// `drained` filter counts. The delegate runs the mid-stream keep-set
/// filter (photos, videos, keychain and app containers are drained,
/// never written) and answers the device's free-space check with the
/// volume's capacity, so the pull starts on a phone whose free space
/// is smaller than the whole backup set.
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_protective_backup_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
    log_cb: connect::ALLogCallback,
    ctx: *mut c_void,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::protective_backup_start(pairing_path, backup_root, log_cb, ctx, progress_cb, progress_ctx, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_protective_backup_start: {e:?}"));
            }
            1
        }
    }
}

/// Request cancellation of a running backup/restore. The delegate still
/// aborts at the next file boundary, but a run blocked waiting for the
/// next DL message now also unblocks at once: the cancel wakes the
/// vendored `read_exact_dl` (Notify) and the run reports "backup
/// cancelled" / "restore cancelled". A run that is merely slow (not
/// stuck) also ends promptly on cancel. Safe to call from any thread,
/// including the progress callback.
#[no_mangle]
pub extern "C" fn al_backup_cancel() {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::request_cancel();
    }));
}

/// List backups under `backup_root`. Local only — no device connection.
/// `out_json` — JSON array of
/// `{"udid","device_name","product_version","date","bytes","finished"}`;
/// `finished` is `Status.plist SnapshotState == "finished"`.
/// Free with wtb_string_free(). Returns 0 on success, 1 on error.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_backup_list(
    backup_root: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::backup_list(backup_root, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_backup_list: {e:?}"));
            }
            1
        }
    }
}

/// Read `Info.plist` for one backup plus its snapshot state. Local only.
/// `out_json` — Info.plist fields plus `udid`, `backup_dir`,
/// `snapshot_state`. Free with wtb_string_free(). Returns 0 on success.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_backup_info(
    backup_root: *const c_char,
    udid: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::backup_info(backup_root, udid, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_backup_info: {e:?}"));
            }
            1
        }
    }
}

/// Extract one file from a backup. Local only — no device connection.
/// The blob name is `SHA1(domain + "-" + relative_path)` (lowercase hex),
/// copied flat from "<backup_root>/<udid>/" to `dest_path`.
/// Returns 0 on success, 1 if the blob is missing or the copy fails.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_backup_extract_file(
    backup_root: *const c_char,
    udid: *const c_char,
    domain: *const c_char,
    relative_path: *const c_char,
    dest_path: *const c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::backup_extract_file(backup_root, udid, domain, relative_path, dest_path, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_backup_extract_file: {e:?}"));
            }
            1
        }
    }
}

/// Query lockdown `GetValue("com.apple.mobile.backup", "WillEncrypt")`.
/// Sets `*out_will_encrypt` to 0/1. Returns 0 on success, 1 on error
/// (pairing/tunnel/lockdown failure). A missing key counts as 0
/// (encryption off).
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_backup_will_encrypt(
    pairing_path: *const c_char,
    out_will_encrypt: *mut i32,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::backup_will_encrypt(pairing_path, out_will_encrypt, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_backup_will_encrypt: {e:?}"));
            }
            1
        }
    }
}

/// Returns the connected iPhone's UDID (lockdown UniqueDeviceID) as
/// `{"udid": "..."}`. Read-only: no backup, no restore, no device
/// write. Swift calls this from `PartialRestoreUDID.resolve()` so
/// Apply can name the `<UDID>-edited` dir without any full backup.
/// `pairing_path` — path produced by al_pairing_run_host.
/// `out_json` — `{"udid"}` on success; free with wtb_string_free().
/// Returns 0 on success, 1 on error (pairing/tunnel/lockdown failure).
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_device_udid(
    pairing_path: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::device_udid_start(pairing_path, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_device_udid: {e:?}"));
            }
            1
        }
    }
}

/// Partial-restore device I/O over RSD (iOS 17+). The fresh engine's
/// Apply reaches mobilebackup2 through the RemotePairing record's
/// keys — no legacy certificates. See `partial.rs` for the design.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_pre_device_info(
    pairing_path: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        partial::device_info_start(pairing_path, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_pre_device_info: {e:?}"));
            }
            1
        }
    }
}

/// Restore a Swift-built sparse backup dir. BLOCKS — run off the main
/// thread. `options_json` takes the same keys as `al_restore_start`.
/// `out_json` — `{"udid","backup_dir","source_identifier"}` on success.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_pre_restore(
    pairing_path: *const c_char,
    sparse_backup_dir: *const c_char,
    options_json: *const c_char,
    log_cb: connect::ALLogCallback,
    ctx: *mut c_void,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        partial::restore_partial_start(pairing_path, sparse_backup_dir, options_json, log_cb, ctx, progress_cb, progress_ctx, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_pre_restore: {e:?}"));
            }
            1
        }
    }
}

/// Restore a backup to the connected device. BLOCKS — run off the main thread.
/// `options_json` — e.g. `{"reboot":true,"preserve-settings":true,
/// "system-files":false,"dont-copy-backup":false}` (all optional; these are
/// the defaults). Swift's `Restore*` keys are accepted too
/// (`RestoreShouldReboot`, `RestorePreserveSettings`, `RestoreSystemFiles`,
/// `RestoreDontCopyBackup`, `RemoveItemsNotRestored`).
/// Restores the EDITED duplicate (`<backup_root>/<UDID>-edited/`), never
/// the pristine backup. `out_json` — `{"udid","backup_dir"}` on success.
///
/// HARD-GATED OFF in Swift: this function is implemented, but it must NEVER
/// be called until the unmodified-restore device test passes. A restore
/// reboots the device and can wipe it if the backup is incomplete.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented use.
#[no_mangle]
pub unsafe extern "C" fn al_restore_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
    options_json: *const c_char,
    log_cb: connect::ALLogCallback,
    ctx: *mut c_void,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        backup::restore_start(pairing_path, backup_root, options_json, log_cb, ctx, progress_cb, progress_ctx, out_json, out_error)
    }));
    match res {
        Ok(rc) => rc,
        Err(e) => {
            if !out_error.is_null() {
                *out_error = ffi_util::cstr(format!("Rust panic in al_restore_start: {e:?}"));
            }
            1
        }
    }
}
