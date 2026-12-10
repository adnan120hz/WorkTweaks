//! Legacy lockdown pairing, minted on-device (iOS 27 fix).
//!
//! The problem: on iOS 27 the app's own "Pair This iPhone" flow
//! (RPPairing host) produces a RemotePairing record — identifier /
//! private_key / public_key only, no certificates. The fresh
//! partial-restore engine (PartialRestore26) opens its TLS session
//! to lockdownd with a client certificate, so an Apply fails at
//! the first step with "pairing record missing" when the only
//! record is RemotePairing. The workaround so far was a legacy
//! pairing file exported from a computer (idevicepair / Jitterbug).
//!
//! This module mints the same legacy record on the phone itself:
//! it dials the existing tunnel (which only needs the
//! RemotePairing record), asks lockdownd for a legacy Pair, and
//! writes the resulting record — HostCertificate, HostPrivateKey,
//! RootCertificate, RootPrivateKey, DeviceCertificate, EscrowBag,
//! HostID, SystemBUID — to a plist the engine can use for TLS.
//!
//! The crypto and the Pair exchange come from the vendored
//! `idevice` crate, which already implements both: `ca::generate_
//! certificates` (RSA + x509-cert) and `LockdownClient::pair`
//! (Pair request, trust-dialog polling, EscrowBag capture). This
//! file only wires those pieces to the tunnel this crate already
//! knows how to open (`connect_tunnel`) and to the FFI surface
//! (`al_pairing_legacy_start`). No aircard-ios code is used here:
//! the legacy record is minted by WorkTweaks' own Rust core.
//!
//! The device shows a trust dialog for the legacy Pair ("Trust
//! This Computer?"). The user must tap Trust on the iPhone; the
//! Pair call polls while the dialog is pending and gives up after
//! 180s so a never-answered dialog cannot hang the caller
//! forever. The FFI call BLOCKS — Swift must call it off the
//! main thread.
//!
//! The new record is written to a SEPARATE file from the
//! RemotePairing one (Swift decides the path, e.g.
//! `worktweaks_pairing_legacy.plist`): the tunnel still needs the
//! RemotePairing record, so the old file must stay untouched.

use std::ffi::{c_char, c_void};

use crate::connect::{connect_tunnel, Logger, ALLogCallback};
use crate::ffi_util::{cstr, opt_str, run_with_large_stack};

/// Mint a legacy lockdown pairing record for this iPhone and write
/// it to `out_path`. BLOCKS until the Pair finishes or fails — run
/// off the main thread.
///
/// `pairing_path` — the existing pairing file (RemotePairing
/// record from "Pair This iPhone"); only used to open the tunnel.
/// `out_path`     — where the legacy record plist is written.
/// `host_id`      — HostID for the new record (Swift reuses the
///                  RemotePairing record's identifier when it has
///                  one, else a fresh UUID). Must not be empty.
/// `system_buid`  — SystemBUID for the new record (fresh UUID).
///                  Must not be empty.
/// `log_cb`       — receives log lines (may be NULL; the lines also
///                  go through the global tracing subscriber).
/// `out_json`     — set to {"host_id","system_buid",
///                  "has_device_certificate","has_escrow_bag",
///                  "session_validated"}; free with wtb_string_free().
/// `out_error`    — set on failure; free with wtb_string_free().
/// Returns 0 on success, 1 on error, 2 when both out-pointers are
/// NULL.
///
/// # Safety
/// All pointer arguments must be null or valid for their documented
/// types.
pub unsafe fn pairing_legacy_start(
    pairing_path: *const c_char,
    out_path: *const c_char,
    host_id: *const c_char,
    system_buid: *const c_char,
    log_cb: ALLogCallback,
    ctx: *mut c_void,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "");
    let out_path = opt_str(out_path, "");
    let host_id = opt_str(host_id, "");
    let system_buid = opt_str(system_buid, "");
    let ctx_usize = ctx as usize;
    let res = run_with_large_stack("al_pairing_legacy", move || {
        let logger = Logger::new(log_cb, ctx_usize as *mut c_void);
        crate::runtime::run_sync_local(pairing_legacy_run(
            pairing_path,
            out_path,
            host_id,
            system_buid,
            &logger,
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

async fn pairing_legacy_run(
    pairing_path: String,
    out_path: String,
    host_id: String,
    system_buid: String,
    logger: &Logger,
) -> Result<String, String> {
    if pairing_path.is_empty() {
        return Err("pairing_path must not be empty".to_string());
    }
    if out_path.is_empty() {
        return Err("out_path must not be empty".to_string());
    }
    if host_id.is_empty() || system_buid.is_empty() {
        return Err("host_id and system_buid must not be empty".to_string());
    }
    logger.log("al_pairing_legacy: strengthening pairing — minting a legacy lockdown record with certificates");
    let pairing_bytes = std::fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    logger.log("al_pairing_legacy: pairing file read, connecting tunnel");
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;
    logger.log("al_pairing_legacy: tunnel connected, opening lockdownd");
    let mut lockdown = tunnel.connect_lockdown_client(logger).await?;
    logger.log("al_pairing_legacy: requesting legacy Pair — if your iPhone shows a trust dialog, tap Trust");
    let pair_result = tokio::time::timeout(
        std::time::Duration::from_secs(180),
        lockdown.pair(host_id.clone(), system_buid.clone(), Some("WorkTweaks")),
    )
    .await;
    let pairing_file = match pair_result {
        Ok(Ok(pf)) => pf,
        Ok(Err(e)) => {
            return Err(format!(
                "legacy Pair failed: {e:?} — if the iPhone never showed a trust dialog, open Settings › Privacy & Security › Developer Mode and try again"
            ));
        }
        Err(_) => {
            return Err(
                "legacy Pair timed out after 180s — the iPhone may still be showing a trust dialog; tap Trust, then try again"
                    .to_string(),
            );
        }
    };
    logger.log("al_pairing_legacy: device accepted the legacy Pair — validating the new record with StartSession");
    let has_escrow_bag = pairing_file.escrow_bag.is_some();
    let session_validated = match lockdown.start_session(&pairing_file).await {
        Ok(_) => {
            logger.log("al_pairing_legacy: StartSession with the new record succeeded");
            true
        }
        Err(e) => {
            logger.log(format!(
                "al_pairing_legacy: WARNING — StartSession with the new record failed ({e:?}); the record was still accepted by Pair, keeping it"
            ));
            false
        }
    };
    let bytes = pairing_file
        .serialize()
        .map_err(|e| format!("Failed to serialize legacy pairing record: {e:?}"))?;
    if let Some(parent) = std::path::Path::new(&out_path).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent).map_err(|e| {
                format!("Failed to create output directory {}: {e}", parent.display())
            })?;
        }
    }
    // Atomic write: temp file in the same directory, then rename.
    let tmp_path = format!("{out_path}.tmp");
    std::fs::write(&tmp_path, &bytes)
        .map_err(|e| format!("Failed to write legacy pairing record to {tmp_path}: {e}"))?;
    std::fs::rename(&tmp_path, &out_path).map_err(|e| {
        format!("Failed to move legacy pairing record into place at {out_path}: {e}")
    })?;
    logger.log(format!(
        "al_pairing_legacy: legacy pairing record saved to {out_path} (escrow_bag: {has_escrow_bag}, session_validated: {session_validated})"
    ));
    serde_json::to_string(&serde_json::json!({
        "host_id": host_id,
        "system_buid": system_buid,
        "has_device_certificate": true,
        "has_escrow_bag": has_escrow_bag,
        "session_validated": session_validated,
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}
