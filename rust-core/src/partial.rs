//! Partial-restore device I/O over RSD (iOS 17+) — the transport for the
//! fresh partial-restore engine (PartialRestore26, PRE*).
//!
//! WHY THIS EXISTS: the first version of the fresh engine spoke the
//! pre-iOS-17 USB lockdownd path — plain TCP to port 62078 plus a
//! mutual-TLS session with X.509 certificates from a legacy pairing
//! record. On iOS 27 the app's only pairing record is the iOS 17+
//! RemotePairing record (identifier/private_key/public_key — keys
//! only, no certificates), so every Apply failed before it connected,
//! and the "fix" (mint a legacy record on-device, "Strengthen
//! Pairing") was the wrong requirement: it made the user chase
//! certificates for a path the phone no longer uses.
//!
//! The native iOS 17+ path is RSD (Remote Service Discovery): the app
//! reaches the phone's RSD service at port 49152 through the loopback
//! VPN tunnel, authenticates with the RemotePairing record's KEYS
//! (RPPairing pair-verify — no certificates anywhere), opens the
//! TLS-PSK tunnel, and starts services (lockdown, mobilebackup2)
//! through RSD. That is exactly what `crate::connect::connect_tunnel`
//! + `AppDeviceTunnel::connect_service` already do for the full
//! backup/restore flow — this module reuses them, so the partial
//! restore speaks the same proven transport instead of a second,
//! hand-rolled one. The vendored `MobileBackup2Client` (DeviceLink
//! DL-array protocol) runs the backup/restore exchanges; the Swift
//! engine's dict-shaped `MessageName` client is deleted with it.
//!
//! Two one-shot FFI calls (same shape as `al_backup_start` /
//! `al_restore_start` — each dials its own tunnel; no session is
//! kept across calls):
//!   al_pre_device_info — lockdown identity for the sparse backup.
//!   al_pre_restore     — restore a Swift-built sparse backup dir.
//!
//! The engine NEVER fetches the current file from the device: a
//! mobilebackup2 Backup exchange has no selective-file request, so
//! reading one small file would make the device upload its whole
//! backup set (multi-GB, and the daemon refuses to start when free
//! space is smaller than the data to back up — MBErrorDomain/105).
//! The merge base comes from Swift instead: the app's locally saved
//! backup copy of the file (captured by the Backup step), or a
//! recorded "absent" state when the file does not exist on the
//! device. A touched path with neither a saved copy nor an absence
//! record refuses the Apply — the engine never overwrites a plist
//! it has not read.

use std::ffi::{c_char, c_void};
use std::fs;
use std::path::Path;

use idevice::services::lockdown::LockdownClient;

use crate::backup::{
    cancel_requested, check_final_dict, connect_mobilebackup2, gather_device_info,
    parse_restore_options, reset_cancel_for_run, WtBackupDelegate, ALBackupProgressCb,
};
use crate::connect::{connect_tunnel, Logger, ALLogCallback};
use crate::ffi_util::{cstr, opt_str};

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

/// Best-effort string `GetValue` (same shape as backup.rs'
/// `opt_lockdown_string`, which is private to that module).
async fn pre_lockdown_string(lockdown: &mut LockdownClient, key: &str) -> Option<String> {
    lockdown
        .get_value(Some(key), None)
        .await
        .ok()?
        .as_string()
        .map(|s| s.to_string())
}

/// GUID = SourceIdentifier, Target Identifier = device UDID).
fn read_sparse_info(sparse_dir: &Path) -> Result<plist::Dictionary, String> {
    match plist::Value::from_file(sparse_dir.join("Info.plist")) {
        Ok(plist::Value::Dictionary(d)) => Ok(d),
        Ok(_) => Err(format!(
            "Info.plist in {} is not a dictionary",
            sparse_dir.display()
        )),
        Err(e) => Err(format!(
            "no Info.plist in sparse backup {}: {e}",
            sparse_dir.display()
        )),
    }
}

// ---------------------------------------------------------------------------
// Async device flows
// ---------------------------------------------------------------------------

async fn device_info_run(pairing_path: String, logger: &Logger) -> Result<String, String> {
    logger.log("al_pre_device_info: connecting tunnel (RSD) for device identity");
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;
    let mut lockdown = tunnel.connect_lockdown_client(logger).await?;
    let udid = pre_lockdown_string(&mut lockdown, "UniqueDeviceID")
        .await
        .ok_or_else(|| "lockdown GetValue UniqueDeviceID failed".to_string())?;
    let product_type = pre_lockdown_string(&mut lockdown, "ProductType")
        .await
        .ok_or_else(|| "lockdown GetValue ProductType failed".to_string())?;
    let product_version = pre_lockdown_string(&mut lockdown, "ProductVersion")
        .await
        .ok_or_else(|| "lockdown GetValue ProductVersion failed".to_string())?;
    let build_version = pre_lockdown_string(&mut lockdown, "BuildVersion")
        .await
        .ok_or_else(|| "lockdown GetValue BuildVersion failed".to_string())?;
    let serial_number = pre_lockdown_string(&mut lockdown, "SerialNumber")
        .await
        .ok_or_else(|| "lockdown GetValue SerialNumber failed".to_string())?;
    let device_name = pre_lockdown_string(&mut lockdown, "DeviceName")
        .await
        .unwrap_or_else(|| "iPhone".to_string());
    // The UDID and serial number are never logged (they identify the
    // device; the Log gets exported and shared).
    logger.log(format!(
        "al_pre_device_info: {product_type} iOS {product_version} ({build_version}) \"{device_name}\""
    ));
    serde_json::to_string(&serde_json::json!({
        "udid": udid,
        "device_name": device_name,
        "product_type": product_type,
        "product_version": product_version,
        "build_version": build_version,
        "serial_number": serial_number,
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}

async fn restore_partial_run(
    pairing_path: String,
    sparse_backup_dir: String,
    options_json: String,
    logger: &Logger,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
) -> Result<String, String> {
    reset_cancel_for_run();
    let opts = parse_restore_options(&options_json)?;
    let sparse_dir = Path::new(&sparse_backup_dir);
    // SourceIdentifier + TargetIdentifier come from the sparse backup's
    // own Info.plist (GUID + Target Identifier) — never guessed.
    let info_dict = read_sparse_info(sparse_dir)?;
    let source = info_dict
        .get("GUID")
        .and_then(|v| v.as_string())
        .ok_or_else(|| "sparse backup Info.plist has no GUID (SourceIdentifier)".to_string())?
        .to_string();
    let target = info_dict
        .get("Target Identifier")
        .and_then(|v| v.as_string())
        .ok_or_else(|| "sparse backup Info.plist has no Target Identifier".to_string())?
        .to_string();
    let sparse_name = sparse_dir
        .file_name()
        .ok_or_else(|| format!("sparse backup dir {sparse_backup_dir} has no name"))?
        .to_string_lossy()
        .into_owned();
    let backup_root = sparse_dir
        .parent()
        .ok_or_else(|| format!("sparse backup dir {sparse_backup_dir} has no parent"))?
        .to_path_buf();

    logger.log("al_pre_restore: connecting tunnel (RSD) for sparse restore");
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;
    let (info, _will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    if info.udid != target {
        return Err("sparse backup targets a different device (Target Identifier does not match the connected iPhone) — refusing to restore".to_string());
    }
    logger.log("al_pre_restore: connecting mobilebackup2 service...");
    let mut client = connect_mobilebackup2(&mut tunnel, &info.udid, logger).await?;
    // The device asks for "<SourceIdentifier>/..." paths; the delegate
    // serves them from the sparse dir (same remap pattern as the full
    // restore's <UDID> → <UDID>-edited).
    let delegate = WtBackupDelegate::new(progress_cb, progress_ctx, "restore")
        .with_remap(source.clone(), sparse_name);
    logger.log("al_pre_restore: sending Restore request...");
    let res = client
        .restore_from_path(&backup_root, Some(&source), Some(opts), &delegate)
        .await;
    match res {
        Ok(final_dict) => {
            check_final_dict(final_dict)?;
        }
        Err(e) => {
            if cancel_requested() {
                return Err("restore cancelled".to_string());
            }
            let dbg = format!("{e:?}");
            if dbg.contains(idevice::DL_READ_TIMEOUT_MSG) {
                return Err("restore interrupted: timed out waiting for data from the iPhone (no data for 10 minutes — the iPhone may be locked or waiting for the passcode)".to_string())
            }
            return Err(format!("restore failed: {dbg}"));
        }
    }
    logger.log("al_pre_restore: DL loop ended — device confirmed the restore");
    serde_json::to_string(&serde_json::json!({
        "udid": info.udid,
        "backup_dir": sparse_backup_dir,
        "source_identifier": source,
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}

// ---------------------------------------------------------------------------
// FFI-facing entry points (called from lib.rs #[no_mangle] wrappers)
// ---------------------------------------------------------------------------

/// `al_pre_device_info` — lockdown identity over the RSD tunnel.
/// Read-only: no backup, no restore, no device write. Returns 0 +
/// out_json `{"udid","device_name","product_type","product_version",
/// "build_version","serial_number"}` on success, 1 + out_error
/// otherwise.
///
/// # Safety
/// All pointer args must be null or valid for their documented types.
pub unsafe fn device_info_start(
    pairing_path: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "airlift_pairing.plist");
    let res = crate::ffi_util::run_with_large_stack("al_pre_device_info", move || {
        let logger = Logger::new(None, std::ptr::null_mut());
        crate::runtime::run_sync_local(device_info_run(pairing_path, &logger))
    });
    match res {
        Ok(Ok(json)) => {
            if !out_json.is_null() {
                *out_json = cstr(json);
            }
            0
        }
        Ok(Err(e)) => {
            if !out_error.is_null() {
                *out_error = cstr(e);
            }
            1
        }
        Err(panic_msg) => {
            if !out_error.is_null() {
                *out_error = cstr(panic_msg);
            }
            1
        }
    }
}

/// `al_pre_restore` — restore a Swift-built sparse backup dir.
/// BLOCKS — run off the main thread. `sparse_backup_dir` is the
/// backup itself (Info.plist / Manifest.db / blobs); its Info.plist
/// GUID is the SourceIdentifier and its Target Identifier must match
/// the connected device. `options_json` takes the same keys as
/// `al_restore_start` (RestoreShouldReboot, RestoreDontCopyBackup,
/// RestorePreserveSettings, RestoreSystemFiles,
/// RemoveItemsNotRestored). `out_json` — `{"udid","backup_dir",
/// "source_identifier"}` on success.
///
/// # Safety
/// All pointer args must be null or valid for their documented types.
pub unsafe fn restore_partial_start(
    pairing_path: *const c_char,
    sparse_backup_dir: *const c_char,
    options_json: *const c_char,
    log_cb: ALLogCallback,
    ctx: *mut c_void,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "airlift_pairing.plist");
    let sparse_backup_dir = opt_str(sparse_backup_dir, "");
    let options_json = opt_str(options_json, "");
    let ctx_usize = ctx as usize;
    let progress_ctx_usize = progress_ctx as usize;
    if sparse_backup_dir.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("sparse_backup_dir must not be empty");
        }
        return 1;
    }
    let res = crate::ffi_util::run_with_large_stack("al_pre_restore", move || {
        let logger = Logger::new(log_cb, ctx_usize as *mut c_void);
        crate::runtime::run_sync_local(restore_partial_run(
            pairing_path,
            sparse_backup_dir,
            options_json,
            &logger,
            progress_cb,
            progress_ctx_usize as *mut c_void,
        ))
    });
    match res {
        Ok(Ok(json)) => {
            if !out_json.is_null() {
                *out_json = cstr(json);
            }
            0
        }
        Ok(Err(e)) => {
            if !out_error.is_null() {
                *out_error = cstr(e);
            }
            1
        }
        Err(panic_msg) => {
            if !out_error.is_null() {
                *out_error = cstr(panic_msg);
            }
            1
        }
    }
}
