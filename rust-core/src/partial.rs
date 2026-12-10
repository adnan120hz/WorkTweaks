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
//! Three one-shot FFI calls (same shape as `al_backup_start` /
//! `al_restore_start` — each dials its own tunnel; no session is
//! kept across calls):
//!   al_pre_device_info — lockdown identity for the sparse backup.
//!   al_pre_fetch_file  — current on-device contents of one file,
//!                        via a mobilebackup2 Backup exchange.
//!   al_pre_restore     — restore a Swift-built sparse backup dir.
//!
//! SAFETY RULE (kept from the Swift engine): a fetch that FAILS
//! refuses the Apply — the engine never overwrites a plist it has
//! not read. A fetch that completes WITHOUT the file means the file
//! does not exist on the device (the feature builds from empty).
//! The fetch has one honest cost: the mobilebackup2 protocol has no
//! selective-file request, so with no previous Manifest.db offered
//! the device uploads its whole backup set for one file. The fetch
//! therefore takes as long as a backup upload takes on that phone.

use std::ffi::{c_char, c_void};
use std::fs;
use std::future::Future;
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use idevice::services::lockdown::LockdownClient;
use idevice::services::mobilebackup2::BackupDelegate;
use idevice::IdeviceError;
use sha1::Digest as _;

use crate::backup::{
    build_info_plist, cancel_requested, check_final_dict, connect_mobilebackup2,
    free_disk_space, gather_device_info, parse_restore_options, reset_cancel_for_run,
    WtBackupDelegate, ALBackupProgressCb,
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

/// Unique-enough temp suffix (process id + nanoseconds). No uuid crate
/// in this crate; this only names scratch directories.
fn unique_id() -> String {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("{}-{nanos}", std::process::id())
}

/// Read a backup dir's Info.plist (the sparse backup's own identity:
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
// Fetch delegate — keeps one blob, sinks the rest
// ---------------------------------------------------------------------------

/// Writer that captures everything written into a shared Vec.
struct SharedVecWriter {
    data: Arc<Mutex<Vec<u8>>>,
}

impl std::io::Write for SharedVecWriter {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        if let Ok(mut data) = self.data.lock() {
            data.extend_from_slice(buf);
        }
        Ok(buf.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

/// [`BackupDelegate`] for a single-file fetch: the device uploads its
/// whole backup set (there is no selective-file request in the
/// mobilebackup2 protocol — no previous Manifest.db is offered, so
/// the device sends everything it has), and this delegate keeps ONLY
/// the one wanted blob, in memory, discarding the rest into a sink.
/// Nothing is written to disk except the Info.plist the device reads
/// to accept the Backup request.
pub struct PreFetchDelegate {
    /// Temp backup dir's Info.plist, served to the device when it asks
    /// for it (the device refuses a Backup request without one).
    info_plist: PathBuf,
    /// fileID = SHA-1(domain + "-" + relativePath), lowercase hex.
    wanted_file_id: String,
    /// Bytes of the wanted file, once received.
    captured: Arc<Mutex<Vec<u8>>>,
    /// Set by `on_file_received` when the wanted file arrives. A file
    /// could legitimately be empty, so "bytes present" alone is not
    /// proof it arrived.
    found: Arc<AtomicBool>,
}

impl PreFetchDelegate {
    fn new(info_plist: PathBuf, wanted_file_id: String) -> Self {
        Self {
            info_plist,
            wanted_file_id,
            captured: Arc::new(Mutex::new(Vec::new())),
            found: Arc::new(AtomicBool::new(false)),
        }
    }

    fn is_wanted(&self, path: &Path) -> bool {
        path.file_name()
            .map(|n| n.to_string_lossy() == self.wanted_file_id)
            .unwrap_or(false)
    }

    fn is_info_plist(path: &Path) -> bool {
        path.file_name()
            .map(|n| n == "Info.plist")
            .unwrap_or(false)
    }
}

impl BackupDelegate for PreFetchDelegate {
    fn get_free_disk_space(&self, path: &Path) -> u64 {
        free_disk_space(path)
    }

    fn open_file_read<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Box<dyn std::io::Read + Send>, IdeviceError>> + Send + 'a>>
    {
        // The device reads OUR Info.plist to accept the Backup
        // request. Everything else it asks for (the previous
        // Manifest.db, for the diff) is absent on purpose: no
        // previous manifest means the device uploads everything,
        // which is what makes the wanted file arrive at all.
        let is_info = Self::is_info_plist(path);
        let info_plist = self.info_plist.clone();
        Box::pin(async move {
            if is_info {
                let f = std::fs::File::open(&info_plist)
                    .map_err(|e| IdeviceError::InternalError(e.to_string()))?;
                Ok(Box::new(f) as Box<dyn std::io::Read + Send>)
            } else {
                Err(IdeviceError::NotFound)
            }
        })
    }

    fn create_file_write<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Box<dyn std::io::Write + Send>, IdeviceError>> + Send + 'a>>
    {
        let is_wanted = self.is_wanted(path);
        let captured = Arc::clone(&self.captured);
        Box::pin(async move {
            if cancel_requested() {
                return Err(IdeviceError::InternalError("fetch cancelled".into()));
            }
            if is_wanted {
                Ok(Box::new(SharedVecWriter { data: captured })
                    as Box<dyn std::io::Write + Send>)
            } else {
                Ok(Box::new(std::io::sink()) as Box<dyn std::io::Write + Send>)
            }
        })
    }

    fn create_dir_all<'a>(
        &'a self,
        _path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        // Nothing is written to disk on the fetch path.
        Box::pin(async move { Ok(()) })
    }

    fn remove<'a>(
        &'a self,
        _path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        Box::pin(async move { Ok(()) })
    }

    fn rename<'a>(
        &'a self,
        _from: &'a Path,
        _to: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        Box::pin(async move { Ok(()) })
    }

    fn copy<'a>(
        &'a self,
        _src: &'a Path,
        _dst: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        Box::pin(async move { Ok(()) })
    }

    fn exists<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = bool> + Send + 'a>> {
        // Only our Info.plist exists in the fetch's temp dir.
        let is_info = Self::is_info_plist(path);
        Box::pin(async move { is_info })
    }

    fn is_dir<'a>(
        &'a self,
        _path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = bool> + Send + 'a>> {
        Box::pin(async move { false })
    }

    fn list_dir<'a>(
        &'a self,
        _path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Vec<idevice::services::mobilebackup2::DirEntryInfo>, IdeviceError>> + Send + 'a>>
    {
        Box::pin(async move { Ok(vec![]) })
    }

    fn on_file_received(&self, path: &str, _file_count: u32) {
        // The device names uploads as "<source>/<fileID>" (flat) or
        // "<source>/xx/<fileID>" — either way the fileID is the tail.
        if path.ends_with(&self.wanted_file_id) {
            self.found.store(true, Ordering::Relaxed);
        }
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

async fn fetch_file_run(
    pairing_path: String,
    domain: String,
    relative_path: String,
    dest_path: String,
    logger: &Logger,
) -> Result<String, String> {
    reset_cancel_for_run();
    logger.log(format!(
        "al_pre_fetch_file: fetching current {domain}/{relative_path} via mobilebackup2"
    ));
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;

    // Identity + WillEncrypt pre-check (same as backup_run): an
    // encrypted backup would come back encrypted and useless here.
    let (info, will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    if will_encrypt {
        return Err("Backup encryption is enabled on this device (lockdown com.apple.mobile.backup WillEncrypt=true). Disable encrypted backups in Finder/iTunes (uncheck 'Encrypt local backup') and try again — the current-file fetch needs an unencrypted backup.".into());
    }

    // Temp backup dir + Info.plist FIRST (the device refuses a Backup
    // request without one — same rule as backup_run).
    let source = unique_id();
    let tmp_root = std::env::temp_dir().join(format!("pre-fetch-{source}"));
    let backup_dir = tmp_root.join(&source);
    fs::create_dir_all(&backup_dir)
        .map_err(|e| format!("create temp backup dir {}: {e}", backup_dir.display()))?;
    let info_path = backup_dir.join("Info.plist");
    let mut buf = Vec::new();
    plist::to_writer_binary(&mut buf, &plist::Value::Dictionary(build_info_plist(&info)))
        .map_err(|e| format!("encode Info.plist: {e}"))?;
    fs::write(&info_path, buf)
        .map_err(|e| format!("write {}: {e}", info_path.display()))?;

    let mut hasher = sha1::Sha1::new();
    hasher.update(format!("{domain}-{relative_path}").as_bytes());
    let file_id = hex::encode(hasher.finalize());

    let delegate = PreFetchDelegate::new(info_path, file_id);
    let found = Arc::clone(&delegate.found);
    let captured = Arc::clone(&delegate.captured);
    logger.log("al_pre_fetch_file: connecting mobilebackup2 service...");
    let mut client = connect_mobilebackup2(&mut tunnel, &info.udid, logger).await?;
    logger.log("al_pre_fetch_file: mobilebackup2 handshake ok — the device may upload its whole backup set for this one file (no selective-file request exists in the protocol); this can take a while");
    let res = client
        .backup_from_path(&tmp_root, Some(&source), None, &delegate)
        .await;
    let outcome: Result<bool, String> = match res {
        Ok(final_dict) => {
            check_final_dict(final_dict)?;
            Ok(found.load(Ordering::Relaxed))
        }
        Err(e) => {
            if cancel_requested() {
                Err("fetch cancelled".to_string())
            } else {
                let dbg = format!("{e:?}");
                if dbg.contains(idevice::DL_READ_TIMEOUT_MSG) {
                    Err("fetch interrupted: timed out waiting for data from the iPhone (no data for 10 minutes — the iPhone may be locked or waiting for the passcode)".to_string())
                } else {
                    Err(format!("fetch failed: {dbg}"))
                }
            }
        }
    };
    // Temp dir is scratch either way.
    let _ = fs::remove_dir_all(&tmp_root);
    let present = outcome?;
    if present {
        let bytes = captured.lock().map(|g| g.clone()).unwrap_or_default();
        if let Some(parent) = Path::new(&dest_path).parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent).map_err(|e| format!("create dest dir: {e}"))?;
            }
        }
        fs::write(&dest_path, bytes).map_err(|e| format!("write {dest_path}: {e}"))?;
        logger.log("al_pre_fetch_file: current file received");
    } else {
        logger.log("al_pre_fetch_file: backup finished without the file — it does not exist on the device");
    }
    serde_json::to_string(&serde_json::json!({ "present": present }))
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

/// `al_pre_fetch_file` — current on-device contents of one file, via a
/// mobilebackup2 Backup exchange. BLOCKS — run off the main thread.
/// `dest_path` receives the file bytes when present; `out_json` is
/// `{"present": true}` then, `{"present": false}` when the backup
/// finished without the file (it does not exist on the device).
/// Returns 0 on success (present or absent), 1 on error (tunnel /
/// DL failure — the caller must refuse to apply, never guess).
///
/// # Safety
/// All pointer args must be null or valid for their documented types.
pub unsafe fn fetch_file_start(
    pairing_path: *const c_char,
    domain: *const c_char,
    relative_path: *const c_char,
    dest_path: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "airlift_pairing.plist");
    let domain = opt_str(domain, "");
    let relative_path = opt_str(relative_path, "");
    let dest_path = opt_str(dest_path, "");
    if domain.is_empty() || relative_path.is_empty() || dest_path.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("domain, relative_path and dest_path must not be empty");
        }
        return 1;
    }
    let res = crate::ffi_util::run_with_large_stack("al_pre_fetch_file", move || {
        let logger = Logger::new(None, std::ptr::null_mut());
        crate::runtime::run_sync_local(fetch_file_run(
            pairing_path,
            domain,
            relative_path,
            dest_path,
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
