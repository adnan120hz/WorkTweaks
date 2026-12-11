//! Full device backup / restore via `com.apple.mobilebackup2`.
//!
//! WorkTweaks feature: "Full Disable Liquid Glass" — Phase 1 creates a full
//! on-device backup (browseable, editable), Phase 2 edits files inside it.
//!
//! Flow for `al_backup_start`:
//!   1. Connect the pairing tunnel (RSD or Lockdown, same as the exploit).
//!   2. Lockdown `GetValue` for device identity + the `WillEncrypt`
//!      pre-check (`com.apple.mobile.backup`). Encrypted backups are refused
//!      — this build supports unencrypted backups ONLY.
//!   3. Write `<backup_root>/<UDID>/Info.plist` (libimobiledevice
//!      `mobilebackup_factory_info_plist_new` field set, sourced from
//!      lockdown only — fields the device does not return are omitted).
//!   4. `MobileBackup2Client::backup_from_path` with [`WtBackupDelegate`].
//!   5. Verify the device wrote `Status.plist` with
//!      `SnapshotState == "finished"` before reporting success.
//!
//! Known gaps (honest, do NOT paper over):
//!   * No AFC `/com.apple.itunes.lock_sync` exclusive lock and no
//!     `NP_SYNC_*` / `com.apple.itunes-mobdev.sync*` notifications. The
//!     vendored AFC client exposes the `FileLock` opcode but no lock API,
//!     and `notification_proxy` is not enabled in this crate; building the
//!     lock from raw AFC packets was judged too fragile to improvise.
//!     A concurrent iTunes/Finder sync during a backup could therefore
//!     interfere. The UI must say so.
//!   * Cancellation is best-effort but now unblocks a stuck run: the
//!     vendored `process_dl_loop` still has no cancel hook, so the
//!     delegate aborts the backup (upload) loop at the next file
//!     boundary by failing `create_file_write`; during a restore
//!     (download) the loop swallows per-file errors, so a cancel there
//!     only fails the remaining file sends one by one. What changed
//!     2026-12-03 (stuck-backup fix): every DL-loop read goes through
//!     the vendored `read_exact_dl` choke point, which (a) fails after
//!     10 silent minutes with a clear "DL read timed out" error
//!     (unanswered passcode prompt / locked device no longer hang the
//!     FFI call forever) and (b) wakes at once when `al_backup_cancel`
//!     fires, so Cancel ends even a run blocked mid-read. The Swift
//!     side also holds a `UIBackgroundTask` around each run; the audio
//!     keep-alive remains the primary background mechanism, the
//!     background task is only a grace window for transitions.
//!   * `al_restore_start` is implemented but HARD-GATED OFF in Swift — it
//!     must never be called until the unmodified-restore device test passes.
//!
//! The vendored `idevice` 0.1.63 crate does NOT parse `Manifest.db`
//! (no sqlite, no `Files`-table reader anywhere in the crate), so the
//! Phase 2 manifest design cannot be grounded in this crate. See the
//! coordinator report for details.

use std::ffi::{c_char, c_void, CString};
use std::fs;
use std::future::Future;
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::Mutex;

use idevice::services::lockdown::LockdownClient;
use idevice::services::mobilebackup2::{
    BackupDelegate, FsBackupDelegate, MobileBackup2Client, RestoreOptions,
};
use idevice::{Idevice, IdeviceError, IdeviceService};
use sha1::Digest as _;

use crate::connect::{connect_tunnel, Logger, ALLogCallback};
use crate::ffi_util::{cstr, opt_str};

/// Progress callback for backup/restore. `stage` is `"backup"` or
/// `"restore"`; valid only for the duration of the call.
pub type ALBackupProgressCb = Option<
    extern "C" fn(ctx: *mut c_void, bytes_done: u64, bytes_total: u64, files_done: u32, stage: *const c_char),
>;

// ---------------------------------------------------------------------------
// Cancellation
// ---------------------------------------------------------------------------

/// Set by `al_backup_cancel`; checked by the delegate at file boundaries
/// and by the vendored `read_exact_dl` before every DL read. The flag
/// alone cannot wake a read already blocked inside `read_exact_dl` —
/// `request_cancel` also fires the vendored Notify for that (see
/// `idevice::notify_dl_read_cancel`).
static BACKUP_CANCEL: AtomicBool = AtomicBool::new(false);

pub fn request_cancel() {
    BACKUP_CANCEL.store(true, Ordering::SeqCst);
    // Wake a DL read blocked in `read_exact_dl` at once — without this
    // a cancel during a silent stall would wait out the 10-minute read
    // timeout instead of ending the run now.
    idevice::notify_dl_read_cancel();
}

pub(crate) fn cancel_requested() -> bool {
    BACKUP_CANCEL.load(Ordering::SeqCst)
}

/// Clear a stale cancel before a new run — the same reset
/// `backup_run` / `restore_run` do inline. Used by the partial-restore
/// module (`crate::partial`), which has its own runs.
pub(crate) fn reset_cancel_for_run() {
    BACKUP_CANCEL.store(false, Ordering::SeqCst);
    idevice::reset_dl_read_cancel();
}

// ---------------------------------------------------------------------------
// Free disk space (real value, not the vendored crate's hard-coded 0)
// ---------------------------------------------------------------------------

/// Fallback only if `statfs` fails on every ancestor: 1 TiB. The device
/// would then attempt a backup larger than the disk, but `statfs` failing
/// outright should not happen on a real host volume.
const FREE_DISK_SPACE_FALLBACK: u64 = 1 << 40;

/// Available bytes on the volume containing `path`, walking up to the
/// nearest existing ancestor. Falls back to [`FREE_DISK_SPACE_FALLBACK`].
pub(crate) fn free_disk_space(path: &Path) -> u64 {
    let mut cur = Some(path);
    while let Some(p) = cur {
        if let Some(bytes) = statfs_free(p) {
            return bytes;
        }
        cur = p.parent();
    }
    FREE_DISK_SPACE_FALLBACK
}

#[cfg(unix)]
fn statfs_free(path: &Path) -> Option<u64> {
    use std::os::unix::ffi::OsStrExt;
    let cpath = CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut st: libc::statfs = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::statfs(cpath.as_ptr(), &mut st) };
    if rc != 0 {
        return None;
    }
    let bsize = st.f_bsize as i64;
    if bsize <= 0 {
        return None;
    }
    Some((st.f_bavail as u64).saturating_mul(bsize as u64))
}

/// Total capacity in bytes of the volume containing `path`, walking up
/// to the nearest existing ancestor. Same fallback as free space.
///
/// A selective (filtered) backup answers the device's free-space check
/// with this number instead of the free bytes: the plan is data that
/// already occupies this very volume, so a plan larger than free space
/// is normal — the mid-stream filter drains most of it and only the
/// keep-set is ever written. Reporting free space makes the device
/// refuse a backup that would have written a few hundred MB
/// (MBErrorDomain/105). See `WtBackupDelegate::get_free_disk_space`.
#[cfg(unix)]
fn statfs_capacity(path: &Path) -> Option<u64> {
    use std::os::unix::ffi::OsStrExt;
    let cpath = CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut st: libc::statfs = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::statfs(cpath.as_ptr(), &mut st) };
    if rc != 0 {
        return None;
    }
    let bsize = st.f_bsize as i64;
    if bsize <= 0 {
        return None;
    }
    Some((st.f_blocks as u64).saturating_mul(bsize as u64))
}

pub(crate) fn volume_capacity(path: &Path) -> u64 {
    let mut cur = Some(path);
    while let Some(p) = cur {
        if let Some(bytes) = statfs_capacity(p) {
            return bytes;
        }
        cur = p.parent();
    }
    FREE_DISK_SPACE_FALLBACK
}

#[cfg(not(unix))]
fn statfs_free(_path: &Path) -> Option<u64> {
    None
}

#[cfg(not(unix))]
fn statfs_capacity(_path: &Path) -> Option<u64> {
    None
}

// ---------------------------------------------------------------------------
// Protective (selective) keep-set — mid-stream filter
// ---------------------------------------------------------------------------
//
// Ported from the reference's ProtectiveBackup keep-set (device-side
// upload names): backup metadata files are always kept; SystemPreferences
// and Messages domains are kept whole; the HomeDomain prefixes below
// (Apple ID, SpringBoard, Control Center, Shortcuts, WebClips, WebApp,
// WebKit website data, AddressBook) are kept; everything else — photos,
// videos, keychain, app containers — is drained mid-stream and never
// written to disk. The manifest-row predicate that drives the prune is
// the Swift twin of this (WSProtectiveBackup.keepsRow); the two are not
// interchangeable — this one matches upload names, that one matches
// (domain, relativePath) rows.
//
// WorkTweaks extension (not in the reference's keep-set): the six
// features' own files are ALSO kept, so the engine can merge into the
// device's current content instead of writing a fresh file blindly:
// DatabaseDomain's disabled.plist, ManagedPreferencesDomain's
// springboard + MobileAsset plists, and the HomeDomain WebClips tree.
// Those domains are small preference files — no media — so keeping
// them whole costs nothing.

/// Backup metadata files, always preserved (the device uploads these
/// in the same stream; without them the backup is un-restorable).
fn is_metadata_file(name: &str) -> bool {
    let base = name.rsplit('/').next().unwrap_or(name);
    matches!(
        base,
        "Info.plist"
            | "Manifest.plist"
            | "Manifest.db"
            | "Manifest.db-shm"
            | "Manifest.db-wal"
            | "Status.plist"
    )
}

/// Normalize a device-side name: backslashes to slashes, no leading
/// slashes. The upload stream's exact spelling is only observable on
/// device, so both filter inputs are normalized the same way.
fn norm_device_name(name: &str) -> String {
    let mut s = name.replace('\\', "/");
    while let Some(stripped) = s.strip_prefix('/') {
        s = stripped.to_string();
    }
    s
}

fn domain_match(name: &str, domain: &str) -> bool {
    name == domain || name.starts_with(&format!("{domain}/"))
}

/// Strip iOS 27's `b/<n>/` or `.b/<n>/` root so the same rules apply
/// to the raw tree layout.
fn strip_ios27_root(name: &str) -> String {
    for prefix in ["b", ".b"] {
        if let Some(rest) = name.strip_prefix(&format!("{prefix}/")) {
            if let Some(slash) = rest.find('/') {
                let seg = &rest[..slash];
                if seg.parse::<u64>().is_ok() {
                    return rest[slash + 1..].to_string();
                }
            }
        }
    }
    name.to_string()
}

fn tree_match(name: &str, trees: &[&str]) -> bool {
    let stripped = strip_ios27_root(name);
    trees
        .iter()
        .any(|t| stripped == *t || stripped.starts_with(&format!("{t}/")))
}

fn path_match(name: &str, path: &str) -> bool {
    if name == path || name.starts_with(&format!("{path}/")) {
        return true;
    }
    if name == format!("HomeDomain/{path}") || name.starts_with(&format!("HomeDomain/{path}/")) {
        return true;
    }
    tree_match(name, &[path])
}

/// The reference's keep-set, applied to one device-side upload name.
fn is_protective_file(name: &str) -> bool {
    let name = norm_device_name(name);
    if is_metadata_file(&name) {
        return true;
    }
    if domain_match(&name, "SystemPreferencesDomain") || domain_match(&name, "MessagesDomain") {
        return true;
    }
    if tree_match(
        &name,
        &["Library/Messages", "Library/SMS", "Library/MessagesMetaData"],
    ) {
        return true;
    }
    const HOME_PREFIXES: &[&str] = &[
        "Library/Accounts",
        "Library/ConfigurationProfiles",
        "Library/Preferences",
        "Library/SpringBoard",
        "Library/ControlCenter",
        "Library/Shortcuts",
        "Library/WebClips",
        "Library/WebApp",
        "Library/WebKit/WebsiteData",
        "Library/AddressBook",
    ];
    HOME_PREFIXES.iter().any(|p| path_match(&name, p))
}

/// WorkTweaks extension: the six features' own files, kept whole so
/// the engine can merge into the device's current content.
fn is_feature_file(name: &str) -> bool {
    let name = norm_device_name(name);
    name.starts_with("DatabaseDomain/")
        || name.starts_with("ManagedPreferencesDomain/")
        || name.starts_with("HomeDomain/Library/WebClips/")
}

/// One filter decision for the (device_name, file_name) pair the
/// upload stream hands the delegate. Keep when either input matches
/// — the exact split between the two strings is only observable on
/// device, and keeping a file the run did not have to keep is
/// harmless while dropping one the device expects is what produces
/// MBErrorDomain/205.
fn protective_keep(device_name: &str, file_name: &str) -> bool {
    if is_metadata_file(file_name) || is_metadata_file(device_name) {
        return true;
    }
    is_protective_file(device_name)
        || is_protective_file(file_name)
        || is_feature_file(device_name)
        || is_feature_file(file_name)
}

// ---------------------------------------------------------------------------
// Delegate
// ---------------------------------------------------------------------------

/// [`BackupDelegate`] wrapping [`FsBackupDelegate`]: real free-disk-space
/// reporting, progress forwarding, and best-effort cancellation.
///
/// The progress callback + ctx are stored as raw `usize` (same pattern as
/// `logging.rs`); the struct is `Send + Sync` by construction because the
/// callback is only ever invoked as an `extern "C"` fn pointer.
pub struct WtBackupDelegate {
    inner: FsBackupDelegate,
    progress_cb: usize,
    progress_ctx: usize,
    stage: &'static str,
    files_done: AtomicU32,
    /// Files served TO the device during a restore (open_file_read).
    /// `on_file_received` never fires on the restore path (the device
    /// downloads, it does not upload), so without this the progress
    /// callback would report 0 files for a whole restore and the
    /// caller's served-files guard would fail a good restore.
    files_served: AtomicU32,
    bytes_done: AtomicU64,
    bytes_total: AtomicU64,
    /// Optional path remap (restore only): any path component equal to
    /// `remap_from` is served from `remap_to` instead. Set for restore so
    /// the device can be told the plain UDID as SourceIdentifier while
    /// every file still comes from the `<UDID>-edited` directory.
    /// `None` for backup: paths are used as-is.
    remap_from: Option<String>,
    remap_to: Option<String>,
    /// Selective (protective) backup: the mid-stream filter is on.
    /// Only set for `al_protective_backup_start` — a full backup keeps
    /// this false and answers free space honestly.
    selective: bool,
    /// 0-byte stand-ins left by the filter, for post-exchange cleanup.
    drained: Mutex<Vec<PathBuf>>,
    /// Filter accounting, for the run summary.
    filter_kept: AtomicU32,
    filter_dropped: AtomicU32,
    /// First filter decisions (device_name, file_name, keep), for the
    /// Log — the upload stream's naming is only observable on device.
    filter_sample: Mutex<Vec<(String, String, bool)>>,
}

unsafe impl Send for WtBackupDelegate {}
unsafe impl Sync for WtBackupDelegate {}

impl WtBackupDelegate {
    pub(crate) fn new(progress_cb: ALBackupProgressCb, progress_ctx: *mut c_void, stage: &'static str) -> Self {
        Self {
            inner: FsBackupDelegate,
            progress_cb: progress_cb.map(|f| f as usize).unwrap_or(0),
            progress_ctx: progress_ctx as usize,
            stage,
            files_done: AtomicU32::new(0),
            files_served: AtomicU32::new(0),
            bytes_done: AtomicU64::new(0),
            bytes_total: AtomicU64::new(0),
            remap_from: None,
            remap_to: None,
            selective: false,
            drained: Mutex::new(Vec::new()),
            filter_kept: AtomicU32::new(0),
            filter_dropped: AtomicU32::new(0),
            filter_sample: Mutex::new(Vec::new()),
        }
    }

    /// Enable the selective (protective) filter: capacity free-space
    /// answers + the mid-stream keep-set. Only for the protective pull.
    pub(crate) fn with_selective(mut self) -> Self {
        self.selective = true;
        self
    }

    /// Remove the 0-byte stand-ins the filter left, best effort. Only
    /// files that are still 0 bytes are removed — a real file is never
    /// deleted by mistake. Returns how many were removed. Run after the
    /// backup exchange ends and before any manifest prune: a stand-in
    /// left in place would make the prune keep a row whose payload is
    /// empty, and the device would answer the later restore with
    /// MBErrorDomain/205.
    pub(crate) fn cleanup_drained_files(&self) -> usize {
        let paths = match self.drained.lock() {
            Ok(mut g) => std::mem::take(&mut *g),
            Err(_) => return 0,
        };
        let mut removed = 0;
        for p in paths {
            let is_empty = fs::metadata(&p).map(|m| m.len() == 0).unwrap_or(false);
            if is_empty && fs::remove_file(&p).is_ok() {
                removed += 1;
            }
        }
        removed
    }

    /// One-line filter summary for the run log.
    pub(crate) fn filter_summary(&self) -> String {
        format!(
            "protective filter: kept {} file(s), drained {} file(s)",
            self.filter_kept.load(Ordering::Relaxed),
            self.filter_dropped.load(Ordering::Relaxed)
        )
    }

    /// The first filter decisions, for the Log.
    pub(crate) fn filter_sample_lines(&self) -> Vec<String> {
        let sample = match self.filter_sample.lock() {
            Ok(g) => g.clone(),
            Err(_) => return Vec::new(),
        };
        sample
            .into_iter()
            .map(|(d, f, keep)| {
                format!(
                    "filter: {} | {} -> {}",
                    d,
                    f,
                    if keep { "keep" } else { "drain" }
                )
            })
            .collect()
    }

    /// Enable the restore path remap: paths whose backup-dir component is
    /// `from` (the plain UDID) are served from `to` (`<UDID>-edited`).
    /// Only used for restore; backup keeps `None` (no remap).
    pub(crate) fn with_remap(mut self, from: String, to: String) -> Self {
        self.remap_from = Some(from);
        self.remap_to = Some(to);
        self
    }

    /// Rewrite a delegate path through the remap, if configured. Matches
    /// on a whole path COMPONENT (the backup-dir name), never on a
    /// substring, so blob fileIDs (40 lowercase hex chars, no dashes)
    /// can never collide with a UDID (`XXXXXXXX-XXXXXXXXXXXXXXXX`).
    fn remap_path(&self, path: &Path) -> PathBuf {
        let (Some(from), Some(to)) = (&self.remap_from, &self.remap_to) else {
            return path.to_path_buf();
        };
        let mut out = PathBuf::new();
        for c in path.components() {
            match c {
                std::path::Component::Normal(os)
                    if os == std::ffi::OsStr::new(from.as_str()) =>
                {
                    out.push(to);
                }
                _ => out.push(c.as_os_str()),
            }
        }
        out
    }

    fn emit(&self) {
        if self.progress_cb == 0 {
            return;
        }
        // Safety: progress_cb was stored from a valid extern "C" fn pointer.
        let cb: extern "C" fn(*mut c_void, u64, u64, u32, *const c_char) =
            unsafe { std::mem::transmute(self.progress_cb) };
        let stage = CString::new(self.stage).unwrap_or_else(|_| CString::new("backup").unwrap());
        // files_done is the honest count for the stage: files received
        // during a backup, files served during a restore.
        let files = if self.stage == "restore" {
            self.files_served.load(Ordering::Relaxed)
        } else {
            self.files_done.load(Ordering::Relaxed)
        };
        cb(
            self.progress_ctx as *mut c_void,
            self.bytes_done.load(Ordering::Relaxed),
            self.bytes_total.load(Ordering::Relaxed),
            files,
            stage.as_ptr(),
        );
    }
}

impl BackupDelegate for WtBackupDelegate {
    fn get_free_disk_space(&self, path: &Path) -> u64 {
        let remapped = self.remap_path(path);
        if self.selective {
            // A selective run answers with the volume's CAPACITY, not
            // its free bytes: the plan is data that already occupies
            // this very volume, so a plan larger than free space is
            // normal — the mid-stream filter drains most of it and
            // only the keep-set is ever written. Reporting free space
            // makes the device refuse with MBErrorDomain/105 before
            // streaming a single file. Capacity is the honest ceiling:
            // plan <= used < capacity, so the check passes while
            // staying far below a 1 TiB fiction.
            let free = free_disk_space(&remapped);
            let total = volume_capacity(&remapped);
            return free.max(total);
        }
        free_disk_space(&remapped)
    }

    fn should_preserve(&self, device_name: &str, file_name: &str) -> bool {
        if !self.selective {
            return true;
        }
        let keep = protective_keep(device_name, file_name);
        if keep {
            self.filter_kept.fetch_add(1, Ordering::Relaxed);
        } else {
            self.filter_dropped.fetch_add(1, Ordering::Relaxed);
        }
        if let Ok(mut sample) = self.filter_sample.lock() {
            if sample.len() < 25 {
                sample.push((
                    device_name.to_string(),
                    file_name.to_string(),
                    keep,
                ));
            }
        }
        keep
    }

    fn note_drained_file(&self, path: &Path) {
        if let Ok(mut drained) = self.drained.lock() {
            drained.push(path.to_path_buf());
        }
    }

    fn open_file_read<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Box<dyn std::io::Read + Send>, IdeviceError>> + Send + 'a>>
    {
        // The remapped path is owned by this future: the inner call borrows
        // it only while awaited inside this block, so no temporary escapes.
        let path = self.remap_path(path);
        Box::pin(async move {
            let reader = self.inner.open_file_read(&path).await?;
            // Restore path only: every successful read here is a file
            // the device asked for and is about to receive. Count it
            // (plus its bytes, best-effort) so the progress callback
            // moves during a restore — on_file_received never fires
            // there, so without this files_done would stay 0.
            if self.stage == "restore" {
                self.files_served.fetch_add(1, Ordering::Relaxed);
                if let Ok(meta) = std::fs::metadata(&path) {
                    self.bytes_done.fetch_add(meta.len(), Ordering::Relaxed);
                }
                self.emit();
            }
            Ok(reader)
        })
    }

    fn create_file_write<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Box<dyn std::io::Write + Send>, IdeviceError>> + Send + 'a>>
    {
        let path = self.remap_path(path);
        Box::pin(async move {
            // Best-effort cancel: failing here aborts the vendored
            // handle_upload_files loop via `?` at the next file boundary.
            if cancel_requested() {
                return Err(IdeviceError::InternalError("backup cancelled".into()));
            }
            self.inner.create_file_write(&path).await
        })
    }

    fn create_dir_all<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        let path = self.remap_path(path);
        Box::pin(async move { self.inner.create_dir_all(&path).await })
    }

    fn remove<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        let path = self.remap_path(path);
        Box::pin(async move { self.inner.remove(&path).await })
    }

    fn rename<'a>(
        &'a self,
        from: &'a Path,
        to: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        let from = self.remap_path(from);
        let to = self.remap_path(to);
        Box::pin(async move { self.inner.rename(&from, &to).await })
    }

    fn copy<'a>(
        &'a self,
        src: &'a Path,
        dst: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<(), IdeviceError>> + Send + 'a>> {
        let src = self.remap_path(src);
        let dst = self.remap_path(dst);
        Box::pin(async move { self.inner.copy(&src, &dst).await })
    }

    fn exists<'a>(&'a self, path: &'a Path) -> Pin<Box<dyn Future<Output = bool> + Send + 'a>> {
        let path = self.remap_path(path);
        Box::pin(async move { self.inner.exists(&path).await })
    }

    fn is_dir<'a>(&'a self, path: &'a Path) -> Pin<Box<dyn Future<Output = bool> + Send + 'a>> {
        let path = self.remap_path(path);
        Box::pin(async move { self.inner.is_dir(&path).await })
    }

    fn list_dir<'a>(
        &'a self,
        path: &'a Path,
    ) -> Pin<Box<dyn Future<Output = Result<Vec<idevice::services::mobilebackup2::DirEntryInfo>, IdeviceError>> + Send + 'a>>
    {
        let path = self.remap_path(path);
        Box::pin(async move { self.inner.list_dir(&path).await })
    }

    fn on_file_received(&self, _path: &str, file_count: u32) {
        self.files_done.store(file_count, Ordering::Relaxed);
        self.emit();
    }

    fn on_progress(&self, bytes_done: u64, bytes_total: u64, _overall_progress: f64) {
        self.bytes_done.store(bytes_done, Ordering::Relaxed);
        self.bytes_total.store(bytes_total, Ordering::Relaxed);
        self.emit();
    }
}

// ---------------------------------------------------------------------------
// plist helpers (local reads — no device connection)
// ---------------------------------------------------------------------------

fn plist_to_json(v: &plist::Value) -> serde_json::Value {
    match v {
        plist::Value::Dictionary(d) => {
            let mut obj = serde_json::Map::new();
            for (k, val) in d.iter() {
                obj.insert(k.clone(), plist_to_json(val));
            }
            serde_json::Value::Object(obj)
        }
        plist::Value::Array(a) => {
            serde_json::Value::Array(a.iter().map(plist_to_json).collect())
        }
        plist::Value::String(s) => serde_json::Value::String(s.clone()),
        plist::Value::Boolean(b) => serde_json::Value::Bool(*b),
        plist::Value::Real(r) => serde_json::json!(r),
        plist::Value::Integer(i) => {
            if let Some(s) = i.as_signed() {
                serde_json::json!(s)
            } else if let Some(u) = i.as_unsigned() {
                serde_json::json!(u)
            } else {
                serde_json::Value::Null
            }
        }
        plist::Value::Date(d) => serde_json::Value::String(d.to_xml_format()),
        plist::Value::Data(data) => serde_json::Value::String(hex::encode(data)),
        plist::Value::Uid(u) => serde_json::json!(u.get()),
        _ => serde_json::Value::Null,
    }
}

fn read_plist_dict(path: &Path) -> Option<plist::Dictionary> {
    match plist::Value::from_file(path).ok()? {
        plist::Value::Dictionary(d) => Some(d),
        _ => None,
    }
}

fn read_info(backup_dir: &Path) -> Option<plist::Dictionary> {
    read_plist_dict(&backup_dir.join("Info.plist"))
}

fn read_status(backup_dir: &Path) -> Option<plist::Dictionary> {
    read_plist_dict(&backup_dir.join("Status.plist"))
}

/// Iterative (non-recursive) walk: (file count, total bytes).
fn dir_stats(path: &Path) -> (u64, u64) {
    let mut files = 0u64;
    let mut bytes = 0u64;
    let mut stack = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        if let Ok(rd) = fs::read_dir(&dir) {
            for entry in rd.flatten() {
                let p = entry.path();
                match entry.file_type() {
                    Ok(ft) if ft.is_dir() => stack.push(p),
                    Ok(ft) if ft.is_file() => {
                        files += 1;
                        bytes += entry.metadata().map(|m| m.len()).unwrap_or(0);
                    }
                    _ => {}
                }
            }
        }
    }
    (files, bytes)
}

// ---------------------------------------------------------------------------
// Local (no-device) operations: list / info / extract
// ---------------------------------------------------------------------------

/// `al_backup_list` implementation. Reads `Info.plist` + `Status.plist`
/// per `<backup_root>/<UDID>/` directory; `finished` is
/// `Status.plist SnapshotState == "finished"`.
pub fn list_local_backups(backup_root: &str) -> Result<String, String> {
    let root = Path::new(backup_root);
    let rd = fs::read_dir(root)
        .map_err(|e| format!("cannot read backup root {backup_root}: {e}"))?;
    let mut out: Vec<serde_json::Value> = Vec::new();
    for entry in rd.flatten() {
        let dir = entry.path();
        if !dir.is_dir() {
            continue;
        }
        let udid = entry.file_name().to_string_lossy().into_owned();
        // Edited duplicates (<UDID>-edited) are NOT backups
        // (2026-12-04 audit): listing them produced a bogus second
        // row in the Backups list (same name/date/size), and deleting
        // that row deleted the real edited copy. Same filter as the
        // Swift local-scan fallback.
        if udid.ends_with("-edited") {
            continue;
        }
        let info = read_info(&dir);
        let status = read_status(&dir);
        let (_files, bytes) = dir_stats(&dir);
        let date = status
            .as_ref()
            .and_then(|s| s.get("Date"))
            .map(plist_to_json)
            .filter(|v| !v.is_null())
            .or_else(|| {
                info.as_ref()
                    .and_then(|i| i.get("Last Backup Date"))
                    .map(plist_to_json)
            })
            .unwrap_or(serde_json::Value::Null);
        let finished = status
            .as_ref()
            .and_then(|s| s.get("SnapshotState"))
            .and_then(|v| v.as_string())
            == Some("finished");
        out.push(serde_json::json!({
            "udid": udid,
            "device_name": info.as_ref().and_then(|i| i.get("DeviceName")).and_then(|v| v.as_string()).unwrap_or(""),
            "product_version": info.as_ref().and_then(|i| i.get("ProductVersion")).and_then(|v| v.as_string()).unwrap_or(""),
            "date": date,
            "bytes": bytes,
            "finished": finished,
        }));
    }
    serde_json::to_string(&out).map_err(|e| format!("encode list JSON: {e}"))
}

/// `al_backup_info` implementation: `Info.plist` fields + `snapshot_state`.
pub fn local_backup_info(backup_root: &str, udid: &str) -> Result<String, String> {
    let dir = Path::new(backup_root).join(udid);
    let info = read_info(&dir)
        .ok_or_else(|| format!("no Info.plist in backup {udid} under {backup_root}"))?;
    let status = read_status(&dir);
    let mut obj = match plist_to_json(&plist::Value::Dictionary(info)) {
        serde_json::Value::Object(m) => m,
        _ => unreachable!("Dictionary converts to Object"),
    };
    obj.insert(
        "udid".into(),
        serde_json::Value::String(udid.to_string()),
    );
    obj.insert(
        "backup_dir".into(),
        serde_json::Value::String(dir.to_string_lossy().into_owned()),
    );
    obj.insert(
        "snapshot_state".into(),
        status
            .as_ref()
            .and_then(|s| s.get("SnapshotState"))
            .map(plist_to_json)
            .unwrap_or(serde_json::Value::Null),
    );
    serde_json::to_string(&serde_json::Value::Object(obj))
        .map_err(|e| format!("encode info JSON: {e}"))
}

/// `al_backup_extract_file` implementation. The blob name is
/// `SHA1(domain + "-" + relative_path)` (lowercase hex), stored flat in
/// `<backup_root>/<UDID>/`. Pure local copy — no device connection.
pub fn extract_file_local(
    backup_root: &str,
    udid: &str,
    domain: &str,
    relative_path: &str,
    dest_path: &str,
) -> Result<(), String> {
    let mut hasher = sha1::Sha1::new();
    hasher.update(format!("{domain}-{relative_path}").as_bytes());
    let blob = hex::encode(hasher.finalize());
    let src = Path::new(backup_root).join(udid).join(&blob);
    if !src.is_file() {
        return Err(format!(
            "backup blob {blob} not found for {domain}:{relative_path} in backup {udid}"
        ));
    }
    if let Some(parent) = Path::new(dest_path).parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| format!("create dest dir: {e}"))?;
        }
    }
    fs::copy(&src, dest_path).map_err(|e| format!("copy blob to {dest_path}: {e}"))?;
    Ok(())
}

// ---------------------------------------------------------------------------
// Device info via lockdown + Info.plist generation
// ---------------------------------------------------------------------------

pub(crate) struct DeviceInfo {
    pub(crate) udid: String,
    pub(crate) device_name: Option<String>,
    pub(crate) product_type: Option<String>,
    pub(crate) product_version: Option<String>,
    pub(crate) serial_number: Option<String>,
    pub(crate) guid: Option<String>,
    pub(crate) iccid: Option<String>,
    pub(crate) imei: Option<String>,
    pub(crate) meid: Option<String>,
}

/// Best-effort string `GetValue`: `None` if the key is absent, unreadable,
/// or not a string. Fields the device does not return are omitted from
/// `Info.plist` — never invented.
async fn opt_lockdown_string(
    lockdown: &mut LockdownClient,
    key: &str,
    domain: Option<&str>,
) -> Option<String> {
    lockdown
        .get_value(Some(key), domain)
        .await
        .ok()?
        .as_string()
        .map(|s| s.to_string())
}

/// Gather identity from lockdown. Returns `(info, will_encrypt)`.
///
/// A `WillEncrypt` lookup failure is treated as "not encrypted": the
/// `UniqueDeviceID` lookup just before it proves the lockdown channel is
/// alive, so a missing value here means the key is absent (encryption off),
/// not a transport failure.
pub(crate) async fn gather_device_info(
    tunnel: &mut crate::connect::AppDeviceTunnel,
    logger: &Logger,
) -> Result<(DeviceInfo, bool), String> {
    let mut lockdown = tunnel.connect_lockdown_client(logger).await?;
    let udid = opt_lockdown_string(&mut lockdown, "UniqueDeviceID", None)
        .await
        .ok_or_else(|| "lockdown GetValue UniqueDeviceID failed".to_string())?;
    let will_encrypt = match lockdown
        .get_value(Some("WillEncrypt"), Some("com.apple.mobile.backup"))
        .await
    {
        Ok(v) => v.as_boolean().unwrap_or(false),
        Err(_) => false,
    };
    Ok((
        DeviceInfo {
            device_name: opt_lockdown_string(&mut lockdown, "DeviceName", None).await,
            product_type: opt_lockdown_string(&mut lockdown, "ProductType", None).await,
            product_version: opt_lockdown_string(&mut lockdown, "ProductVersion", None)
                .await,
            serial_number: opt_lockdown_string(&mut lockdown, "SerialNumber", None).await,
            guid: opt_lockdown_string(&mut lockdown, "GUID", None).await,
            iccid: opt_lockdown_string(
                &mut lockdown,
                "IntegratedCircuitCardIdentity",
                None,
            )
            .await,
            imei: opt_lockdown_string(
                &mut lockdown,
                "InternationalMobileEquipmentIdentity",
                None,
            )
            .await,
            meid: opt_lockdown_string(&mut lockdown, "MobileEquipmentIdentifier", None)
                .await,
            udid,
        },
        will_encrypt,
    ))
}

/// libimobiledevice `mobilebackup_factory_info_plist_new` field set, sourced
/// from lockdown only. `IC-Info.sidb` / `iTunesPrefs` are NOT written: no
/// lockdown value in the vendored client supplies them, and placeholders
/// would be invented data.
pub(crate) fn build_info_plist(info: &DeviceInfo) -> plist::Dictionary {
    let mut d = plist::Dictionary::new();
    let put = |d: &mut plist::Dictionary, k: &str, v: &Option<String>| {
        if let Some(s) = v {
            d.insert(k.to_string(), plist::Value::String(s.clone()));
        }
    };
    put(&mut d, "DeviceName", &info.device_name);
    put(&mut d, "ProductType", &info.product_type);
    put(&mut d, "ProductVersion", &info.product_version);
    put(&mut d, "SerialNumber", &info.serial_number);
    d.insert(
        "TargetIdentifier".to_string(),
        plist::Value::String(info.udid.clone()),
    );
    d.insert(
        "UniqueIdentifier".to_string(),
        plist::Value::String(info.udid.clone()),
    );
    put(&mut d, "GUID", &info.guid);
    put(&mut d, "ICCID", &info.iccid);
    put(&mut d, "IMEI", &info.imei);
    put(&mut d, "MEID", &info.meid);
    d
}

fn write_info_plist(
    backup_root: &Path,
    info: &DeviceInfo,
) -> Result<PathBuf, String> {
    let dir = backup_root.join(&info.udid);
    fs::create_dir_all(&dir)
        .map_err(|e| format!("create backup dir {}: {e}", dir.display()))?;
    let path = dir.join("Info.plist");
    let mut buf = Vec::new();
    plist::to_writer_binary(&mut buf, &plist::Value::Dictionary(build_info_plist(info)))
        .map_err(|e| format!("encode Info.plist: {e}"))?;
    fs::write(&path, buf).map_err(|e| format!("write {}: {e}", path.display()))?;
    Ok(dir)
}

// ---------------------------------------------------------------------------
// Async device flows
// ---------------------------------------------------------------------------

pub(crate) async fn connect_mobilebackup2(
    tunnel: &mut crate::connect::AppDeviceTunnel,
    udid: &str,
    logger: &Logger,
) -> Result<MobileBackup2Client, String> {
    // Reuses AppDeviceTunnel::connect_service so the RSD shim
    // (com.apple.mobilebackup2.shim.remote), the bare service name, and the
    // Lockdown StartService fallback are all handled exactly like the
    // existing exploit services. The stream is post-rsd_checkin / post-TLS.
    let stream = tunnel.connect_service("com.apple.mobilebackup2", logger).await?;
    let mut idevice = Idevice::new(stream, "WorkTweaks");
    idevice.set_udid(udid.to_string());
    MobileBackup2Client::from_stream(idevice)
        .await
        .map_err(|e| format!("mobilebackup2 handshake failed: {e:?}"))
}

/// Check the final response dict the device sent at the end of the DL loop.
/// A non-zero `ErrorCode` is a device-reported failure.
pub(crate) fn check_final_dict(dict: Option<plist::Dictionary>) -> Result<(), String> {
    if let Some(d) = dict {
        if let Some(code) = d.get("ErrorCode").and_then(|v| v.as_unsigned_integer()) {
            if code != 0 {
                let desc = d
                    .get("ErrorDescription")
                    .and_then(|v| v.as_string())
                    .unwrap_or("unknown device error");
                return Err(format!("device reported error {code}: {desc}"));
            }
        }
    }
    Ok(())
}

/// The DL loop ending (`DLMessageDisconnect` with no final dict) is not by
/// itself proof of success: only `Status.plist` with
/// `SnapshotState == "finished"` proves the device completed the backup.
fn verify_finished_status(backup_dir: &Path) -> Result<(), String> {
    match read_status(backup_dir)
        .and_then(|s| s.get("SnapshotState").and_then(|v| v.as_string()).map(|s| s.to_string()))
    {
        Some(state) if state == "finished" => Ok(()),
        Some(state) => Err(format!(
            "backup ended with SnapshotState {state:?}, not \"finished\""
        )),
        None => Err("backup ended without Status.plist/SnapshotState".to_string()),
    }
}

async fn backup_run(
    pairing_path: String,
    backup_root: String,
    logger: &Logger,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
) -> Result<String, String> {
    BACKUP_CANCEL.store(false, Ordering::SeqCst);
    idevice::reset_dl_read_cancel();
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;

    // 1. Lockdown identity + WillEncrypt pre-check.
    let (info, will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    if will_encrypt {
        return Err("Backup encryption is enabled on this device (lockdown com.apple.mobile.backup WillEncrypt=true). Disable encrypted backups in Finder/iTunes (uncheck 'Encrypt local backup') and try again — this build supports unencrypted backups only.".into());
    }
    logger.log(format!("backup: device {} ({})", info.device_name.clone().unwrap_or_default(), info.udid));

    // 2. Info.plist BEFORE backup_from_path (the vendored crate only
    // creates the directory; the device refuses a backup without it).
    let backup_root_path = Path::new(&backup_root);
    let backup_dir = write_info_plist(backup_root_path, &info)?;
    logger.log(format!("backup: Info.plist written to {}", backup_dir.display()));

    // 3. mobilebackup2 DL loop.
    // Step-boundary logs (2026-12-03 investigation): before this fix the
    // Rust log went silent after "Info.plist written" until the run
    // completed or failed, so a run that died at 245 bytes / 0 files left
    // no trace of WHERE it died — handshake, Backup request, DL loop,
    // or final verification were indistinguishable. Each boundary below
    // logs so the next device Log pins the step.
    logger.log("backup: connecting mobilebackup2 service...");
    let mut client = connect_mobilebackup2(&mut tunnel, &info.udid, logger).await?;
    logger.log("backup: mobilebackup2 handshake ok, sending Backup request...");
    let delegate = WtBackupDelegate::new(progress_cb, progress_ctx, "backup");
    let res = client
        .backup_from_path(backup_root_path, Some(&info.udid), None, &delegate)
        .await;
    match res {
        Ok(final_dict) => {
            // Log the device's final verdict before the Status.plist gate:
            // a DL loop that ends with no files and no ErrorCode (e.g. an
            // immediate DLMessageDisconnect) must be visible here, not
            // only as the verify error below.
            let code = final_dict
                .as_ref()
                .and_then(|d| d.get("ErrorCode"))
                .and_then(|v| v.as_unsigned_integer());
            logger.log(format!(
                "backup: DL loop ended, final ErrorCode={}",
                code.map(|c| c.to_string())
                    .unwrap_or_else(|| "none".to_string())
            ));
            check_final_dict(final_dict)?;
        }
        Err(e) => {
            logger.log(format!("backup: DL loop failed: {e:?}"));
            if cancel_requested() {
                return Err("backup cancelled".to_string());
            }
            let dbg = format!("{e:?}");
            if dbg.contains(idevice::DL_READ_TIMEOUT_MSG) {
                return Err("backup interrupted: timed out waiting for data from the iPhone (no data for 10 minutes — the iPhone may be locked or waiting for the passcode)".to_string());
            }
            return Err(format!("backup failed: {dbg}"));
        }
    }
    verify_finished_status(&backup_dir)?;

    let (files, bytes) = dir_stats(&backup_dir);
    logger.log(format!("backup: finished ({files} files, {bytes} bytes)"));
    serde_json::to_string(&serde_json::json!({
        "udid": info.udid,
        "backup_dir": backup_dir.to_string_lossy(),
        "files": files,
        "bytes": bytes,
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}

/// Selective (protective) backup pull for the six-feature engine:
/// same exchange as [`backup_run`], but the delegate runs the
/// mid-stream keep-set filter and answers the device's free-space
/// check with the volume's capacity.
///
/// The pull exists for two jobs, and only the first is about data:
/// it is what triggers the device's Trust / backup-password dialog
/// and establishes an authorized mobilebackup2 session (without it
/// iOS 27 refuses the later restore from an un-authorized session),
/// and it is what hands the engine the device's REAL `Manifest.db`
/// — a synthesized sqlite manifest is rejected on iOS 27 because
/// the real one carries the device's own domain registration.
/// The Swift side prunes the pulled backup to the keep-set, injects
/// the feature's rows, and restores the result.
async fn protective_backup_run(
    pairing_path: String,
    backup_root: String,
    logger: &Logger,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
) -> Result<String, String> {
    BACKUP_CANCEL.store(false, Ordering::SeqCst);
    idevice::reset_dl_read_cancel();
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;

    // 1. Lockdown identity + WillEncrypt pre-check (same as a full backup).
    let (info, will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    if will_encrypt {
        return Err("Backup encryption is enabled on this device (lockdown com.apple.mobile.backup WillEncrypt=true). Disable encrypted backups in Finder/iTunes (uncheck 'Encrypt local backup') and try again — this build supports unencrypted backups only.".into());
    }
    logger.log(format!("protective backup: device {} ({})", info.device_name.clone().unwrap_or_default(), info.udid));

    // 2. Info.plist BEFORE backup_from_path (same as a full backup).
    // The Swift side already wrote the host manifests (Status.plist /
    // Manifest.plist / Manifest.db placeholder) into the device dir;
    // this overwrites Info.plist with the real lockdown values.
    let backup_root_path = Path::new(&backup_root);
    let backup_dir = write_info_plist(backup_root_path, &info)?;
    logger.log(format!("protective backup: Info.plist written to {}", backup_dir.display()));

    // 3. mobilebackup2 DL loop with the selective delegate.
    logger.log("protective backup: connecting mobilebackup2 service...");
    let mut client = connect_mobilebackup2(&mut tunnel, &info.udid, logger).await?;
    logger.log("protective backup: mobilebackup2 handshake ok, sending Backup request...");
    let delegate = WtBackupDelegate::new(progress_cb, progress_ctx, "backup").with_selective();
    let res = client
        .backup_from_path(backup_root_path, Some(&info.udid), None, &delegate)
        .await;
    // Stand-ins out BEFORE the prune, on every path: a stand-in left
    // in place would make the prune keep a row whose payload is empty.
    let cleaned = delegate.cleanup_drained_files();
    logger.log(delegate.filter_summary());
    if cleaned > 0 {
        logger.log(format!("protective backup: removed {cleaned} drained stand-in(s)"));
    }
    for line in delegate.filter_sample_lines() {
        logger.log(line);
    }
    match res {
        Ok(final_dict) => {
            let code = final_dict
                .as_ref()
                .and_then(|d| d.get("ErrorCode"))
                .and_then(|v| v.as_unsigned_integer());
            logger.log(format!(
                "protective backup: DL loop ended, final ErrorCode={}",
                code.map(|c| c.to_string())
                    .unwrap_or_else(|| "none".to_string())
            ));
            check_final_dict(final_dict)?;
        }
        Err(e) => {
            logger.log(format!("protective backup: DL loop failed: {e:?}"));
            if cancel_requested() {
                return Err("protective backup cancelled".to_string());
            }
            let dbg = format!("{e:?}");
            if dbg.contains(idevice::DL_READ_TIMEOUT_MSG) {
                return Err("protective backup interrupted: timed out waiting for data from the iPhone (no data for 10 minutes — the iPhone may be locked or waiting for the passcode)".to_string());
            }
            return Err(format!("protective backup failed: {dbg}"));
        }
    }
    verify_finished_status(&backup_dir)?;

    let (files, bytes) = dir_stats(&backup_dir);
    logger.log(format!("protective backup: finished ({files} files, {bytes} bytes)"));
    serde_json::to_string(&serde_json::json!({
        "udid": info.udid,
        "backup_dir": backup_dir.to_string_lossy(),
        "files": files,
        "bytes": bytes,
        "kept": delegate.filter_kept.load(Ordering::Relaxed),
        "drained": delegate.filter_dropped.load(Ordering::Relaxed),
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}

pub(crate) fn parse_restore_options(json: &str) -> Result<RestoreOptions, String> {
    if json.trim().is_empty() {
        return Ok(RestoreOptions::default());
    }
    let v: serde_json::Value =
        serde_json::from_str(json).map_err(|e| format!("invalid restore options JSON: {e}"))?;
    let get_bool = |keys: &[&str], default: bool| -> bool {
        for k in keys {
            if let Some(b) = v.get(*k).and_then(|x| x.as_bool()) {
                return b;
            }
        }
        default
    };
    let mut o = RestoreOptions::new();
    // Accept BOTH spellings (2026-12-04 audit): the short keys
    // ("reboot", "dont-copy-backup", ...) the lib.rs docs show, AND
    // the Restore* keys Swift actually sends ("RestoreShouldReboot",
    // "RestoreDontCopyBackup", ...). The old code only looked for the
    // short keys, so Swift's RestoreDontCopyBackup=true was silently
    // dropped and the device copied the backup aside first (copy=true)
    // on every restore. RemoveItemsNotRestored was not read at all.
    o.reboot = get_bool(&["reboot", "RestoreShouldReboot"], true);
    o.preserve_settings = get_bool(
        &["preserve_settings", "preserve-settings", "RestorePreserveSettings"],
        true,
    );
    o.system_files = get_bool(
        &["system_files", "system-files", "RestoreSystemFiles"],
        false,
    );
    // options_json "dont-copy-backup" maps to RestoreOptions.copy = false.
    o.copy = !get_bool(
        &["dont_copy_backup", "dont-copy-backup", "RestoreDontCopyBackup"],
        false,
    );
    o.remove_items_not_restored = get_bool(
        &[
            "remove_items_not_restored",
            "remove-items-not-restored",
            "RemoveItemsNotRestored",
        ],
        false,
    );
    // Sparse (partial) restore: the reference engine's restore
    // options carry exactly two keys (RestoreShouldReboot +
    // RestoreSystemFiles). Only the 6-feature partial-restore path
    // sends this; the full restore never does.
    o.sparse = get_bool(&["sparse"], false);
    Ok(o)
}

/// Directory name of the edited duplicate of a backup: `<UDID>-edited`.
fn edited_source_name(udid: &str) -> String {
    format!("{udid}-edited")
}

/// SourceIdentifier sent in the restore request: the PLAIN device UDID,
/// never the `-edited` directory name. The serving directory is decoupled
/// from this identifier by the delegate remap (see `restore_run`): the
/// device asks for `<UDID>/...` paths, the delegate serves them from the
/// edited copy. Kept as a named helper so the contract is pinned by test.
fn restore_source_identifier(udid: &str) -> &str {
    udid
}

async fn restore_run(
    pairing_path: String,
    backup_root: String,
    options_json: String,
    logger: &Logger,
    progress_cb: ALBackupProgressCb,
    progress_ctx: *mut c_void,
) -> Result<String, String> {
    BACKUP_CANCEL.store(false, Ordering::SeqCst);
    idevice::reset_dl_read_cancel();
    let opts = parse_restore_options(&options_json)?;
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;

    // UDID comes from the connected device (the FFI contract has no udid
    // parameter). The restore reads the EDITED duplicate
    // (<backup_root>/<UDID>-edited/), NOT the pristine backup
    // (2026-12-04 audit): passing the plain UDID as the source identifier
    // WITHOUT a remap served every file from <backup_root>/<UDID>/ and the
    // user's saved edits never reached the phone — the whole modified-only
    // gate was bypassed in effect.
    //
    // SOURCEIDENTIFIER TEST (2026-12-05): the second restore attempt with
    // build d3666ee6 failed again on the test phone, so the device may be
    // validating the SourceIdentifier against the backup's Info.plist
    // (which carries the real UDID) and refusing "<UDID>-edited".
    // The identifier and the serving directory are therefore DECOUPLED:
    // the restore request carries the PLAIN UDID as SourceIdentifier, so
    // the device asks for "<UDID>/Manifest.db" and "<UDID>/<fileID>",
    // while the delegate remaps every such path to the edited directory
    // (<UDID>-edited). The pristine backup is never served and never
    // renamed/moved on disk (a crash mid-restore must not leave backup
    // dirs swapped). The modified-only gate below is unchanged: restore
    // still refuses unless the EDITED copy has an Info.plist.
    // If this test build still fails the same way, the SourceIdentifier
    // hypothesis is disproven and the next suspect is elsewhere.
    let (info, _will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    let edited_source = edited_source_name(&info.udid);
    let backup_dir = Path::new(&backup_root).join(&edited_source);
    if read_info(&backup_dir).is_none() {
        return Err(format!(
            "no Info.plist in edited backup {} — restore runs only on the modified backup, never on a raw backup",
            backup_dir.display()
        ));
    }

    let mut client = connect_mobilebackup2(&mut tunnel, &info.udid, logger).await?;
    let delegate = WtBackupDelegate::new(progress_cb, progress_ctx, "restore")
        .with_remap(info.udid.clone(), edited_source.clone());
    let res = client
        .restore_from_path(
            Path::new(&backup_root),
            Some(restore_source_identifier(&info.udid)),
            Some(opts),
            &delegate,
        )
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
                return Err("restore interrupted: timed out waiting for data from the iPhone (no data for 10 minutes — the iPhone may be locked or waiting for the passcode)".to_string());
            }
            return Err(format!("restore failed: {dbg}"));
        }
    }
    serde_json::to_string(&serde_json::json!({
        "udid": info.udid,
        "backup_dir": backup_dir.to_string_lossy(),
    }))
    .map_err(|e| format!("encode result JSON: {e}"))
}

async fn will_encrypt_run(pairing_path: String, logger: &Logger) -> Result<bool, String> {
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;
    let mut lockdown = tunnel.connect_lockdown_client(logger).await?;
    // Absent key == encryption off (see gather_device_info).
    match lockdown
        .get_value(Some("WillEncrypt"), Some("com.apple.mobile.backup"))
        .await
    {
        Ok(v) => Ok(v.as_boolean().unwrap_or(false)),
        Err(_) => Ok(false),
    }
}

/// `al_device_udid` implementation (PATCHES-A.md §6, fix round 7):
/// lockdown `GetValue UniqueDeviceID` over the pairing tunnel.
/// Read-only: no backup dir is created, no restore runs, nothing is
/// written to the device. The Swift side needs the UDID BEFORE calling
/// `al_restore_start` (to name the `<UDID>-edited` dir), and no Swift
/// API returns it — this is the proper fix for the "Could not find
/// this iPhone's UDID" Apply failure. `gather_device_info` already
/// runs exactly this query; only the UDID is returned (the
/// WillEncrypt value it also reads is ignored here).
async fn device_udid_run(pairing_path: String, logger: &Logger) -> Result<String, String> {
    // Fix round 8 (UDID observability): every step logs through
    // `logger` (tracing::info! + the per-call callback). The
    // per-call callback here is None — these lines reach the app
    // Log ONLY because Swift installs the global subscriber via
    // wtb_log_init at launch (see WTRustLog.install). Before this
    // round the lookup ran completely silent: no log callback was
    // wired at all, so a failure inside connect_tunnel /
    // gather_device_info left no trace. The UDID value itself is
    // NEVER logged (it identifies the device; the Log gets exported
    // and shared) — only that a 40-hex UDID was received.
    logger.log("al_device_udid: starting UDID lookup");
    let pairing_bytes = fs::read(&pairing_path)
        .map_err(|e| format!("Failed to read pairing file at {pairing_path}: {e}"))?;
    logger.log("al_device_udid: pairing file read, connecting tunnel");
    let mut tunnel = connect_tunnel(&pairing_bytes, logger).await?;
    logger.log("al_device_udid: tunnel connected, querying lockdown UniqueDeviceID");
    let (info, _will_encrypt) = gather_device_info(&mut tunnel, logger).await?;
    if info.udid.len() == 40 {
        logger.log("al_device_udid: UDID received (40 hex chars)");
    } else {
        logger.log(format!(
            "al_device_udid: lockdown returned a malformed UDID ({} chars, expected 40)",
            info.udid.len()
        ));
    }
    serde_json::to_string(&serde_json::json!({ "udid": info.udid }))
        .map_err(|e| format!("encode result JSON: {e}"))
}

// ---------------------------------------------------------------------------
// FFI-facing entry points (called from lib.rs #[no_mangle] wrappers)
// ---------------------------------------------------------------------------

/// # Safety
/// All pointer args must be null or valid for their documented types.
pub unsafe fn backup_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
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
    let backup_root = opt_str(backup_root, "");
    let ctx_usize = ctx as usize;
    let progress_ctx_usize = progress_ctx as usize;
    if backup_root.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("backup_root must not be empty");
        }
        return 1;
    }
    let res = crate::ffi_util::run_with_large_stack("al_backup_start", move || {
        let logger = Logger::new(log_cb, ctx_usize as *mut c_void);
        crate::runtime::run_sync_local(backup_run(
            pairing_path,
            backup_root,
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

/// `al_protective_backup_start` implementation — the selective pull
/// for the six-feature engine. Same signature and result shape as
/// `backup_start`, plus `kept` / `drained` counts in the result JSON.
pub unsafe fn protective_backup_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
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
    let backup_root = opt_str(backup_root, "");
    let ctx_usize = ctx as usize;
    let progress_ctx_usize = progress_ctx as usize;
    if backup_root.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("backup_root must not be empty");
        }
        return 1;
    }
    let res = crate::ffi_util::run_with_large_stack("al_protective_backup_start", move || {
        let logger = Logger::new(log_cb, ctx_usize as *mut c_void);
        crate::runtime::run_sync_local(protective_backup_run(
            pairing_path,
            backup_root,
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

/// `al_backup_list` — local only, no device connection.
pub unsafe fn backup_list(
    backup_root: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let backup_root = opt_str(backup_root, "");
    if backup_root.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("backup_root must not be empty");
        }
        return 1;
    }
    match crate::ffi_util::run_with_large_stack("al_backup_list", move || {
        list_local_backups(&backup_root)
    }) {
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

/// `al_backup_info` — local only, no device connection.
pub unsafe fn backup_info(
    backup_root: *const c_char,
    udid: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let backup_root = opt_str(backup_root, "");
    let udid = opt_str(udid, "");
    if backup_root.is_empty() || udid.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("backup_root and udid must not be empty");
        }
        return 1;
    }
    match crate::ffi_util::run_with_large_stack("al_backup_info", move || {
        local_backup_info(&backup_root, &udid)
    }) {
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

/// `al_backup_extract_file` — local only, no device connection.
pub unsafe fn backup_extract_file(
    backup_root: *const c_char,
    udid: *const c_char,
    domain: *const c_char,
    relative_path: *const c_char,
    dest_path: *const c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let backup_root = opt_str(backup_root, "");
    let udid = opt_str(udid, "");
    let domain = opt_str(domain, "");
    let relative_path = opt_str(relative_path, "");
    let dest_path = opt_str(dest_path, "");
    if backup_root.is_empty()
        || udid.is_empty()
        || domain.is_empty()
        || relative_path.is_empty()
        || dest_path.is_empty()
    {
        if !out_error.is_null() {
            *out_error = cstr("backup_root, udid, domain, relative_path and dest_path must not be empty");
        }
        return 1;
    }
    match crate::ffi_util::run_with_large_stack("al_backup_extract_file", move || {
        extract_file_local(&backup_root, &udid, &domain, &relative_path, &dest_path)
    }) {
        Ok(Ok(())) => 0,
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

/// `al_backup_will_encrypt` — lockdown `GetValue` only, no backup started.
pub unsafe fn backup_will_encrypt(
    pairing_path: *const c_char,
    out_will_encrypt: *mut i32,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_will_encrypt.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "airlift_pairing.plist");
    let res = crate::ffi_util::run_with_large_stack("al_backup_will_encrypt", move || {
        let logger = Logger::new(None, std::ptr::null_mut());
        crate::runtime::run_sync_local(will_encrypt_run(pairing_path, &logger))
    });
    match res {
        Ok(Ok(will)) => {
            if !out_will_encrypt.is_null() {
                *out_will_encrypt = if will { 1 } else { 0 };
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

/// `al_device_udid` — lockdown `GetValue UniqueDeviceID` over the
/// pairing tunnel (see `device_udid_run`). Read-only: no backup, no
/// restore, no device write. Returns 0 + out_json `{"udid": "..."}`
/// on success, 1 + out_error otherwise.
pub unsafe fn device_udid_start(
    pairing_path: *const c_char,
    out_json: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_json.is_null() && out_error.is_null() {
        return 2;
    }
    let pairing_path = opt_str(pairing_path, "airlift_pairing.plist");
    let res = crate::ffi_util::run_with_large_stack("al_device_udid", move || {
        let logger = Logger::new(None, std::ptr::null_mut());
        crate::runtime::run_sync_local(device_udid_run(pairing_path, &logger))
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

/// `al_restore_start` — see the HARD-GATE note in lib.rs / airlift.h:
/// implemented, but Swift must never call it until the unmodified-restore
/// device test passes.
pub unsafe fn restore_start(
    pairing_path: *const c_char,
    backup_root: *const c_char,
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
    let backup_root = opt_str(backup_root, "");
    let options_json = opt_str(options_json, "");
    let ctx_usize = ctx as usize;
    let progress_ctx_usize = progress_ctx as usize;
    if backup_root.is_empty() {
        if !out_error.is_null() {
            *out_error = cstr("backup_root must not be empty");
        }
        return 1;
    }
    let res = crate::ffi_util::run_with_large_stack("al_restore_start", move || {
        let logger = Logger::new(log_cb, ctx_usize as *mut c_void);
        crate::runtime::run_sync_local(restore_run(
            pairing_path,
            backup_root,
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

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp_backup_root(tag: &str) -> PathBuf {
        let p = std::env::temp_dir().join(format!("wt-backup-test-{tag}"));
        let _ = fs::remove_dir_all(&p);
        fs::create_dir_all(&p).unwrap();
        p
    }

    fn write_plist(path: &Path, dict: plist::Dictionary) {
        let mut buf = Vec::new();
        plist::to_writer_binary(&mut buf, &plist::Value::Dictionary(dict)).unwrap();
        fs::write(path, buf).unwrap();
    }

    fn sample_backup(root: &Path, udid: &str) -> PathBuf {
        let dir = root.join(udid);
        fs::create_dir_all(&dir).unwrap();
        let mut info = plist::Dictionary::new();
        info.insert("DeviceName".into(), plist::Value::String("Adnan's iPhone".into()));
        info.insert("ProductType".into(), plist::Value::String("iPhone18,2".into()));
        info.insert("ProductVersion".into(), plist::Value::String("27.0.1".into()));
        info.insert("SerialNumber".into(), plist::Value::String("F17TEST1234".into()));
        info.insert("TargetIdentifier".into(), plist::Value::String(udid.into()));
        write_plist(&dir.join("Info.plist"), info);
        let mut status = plist::Dictionary::new();
        status.insert("SnapshotState".into(), plist::Value::String("finished".into()));
        status.insert(
            "Date".into(),
            plist::Value::Date(plist::Date::from_xml_format("2026-12-02T10:00:00Z").unwrap()),
        );
        write_plist(&dir.join("Status.plist"), status);
        dir
    }

    #[test]
    fn free_disk_space_is_real() {
        // /tmp must report a plausible non-zero value, not the vendored 0.
        assert!(free_disk_space(Path::new("/tmp")) > 1_000_000);
        // Non-existent nested path walks up to an existing ancestor.
        assert!(free_disk_space(Path::new("/tmp/no/such/dir/at/all")) > 1_000_000);
    }

    #[test]
    fn list_and_info_roundtrip() {
        let root = tmp_backup_root("list");
        let udid = "00008110-001A2B3C4D5E6F70";
        sample_backup(&root, udid);
        // One extra file so `bytes` is non-zero.
        fs::write(root.join(udid).join("Manifest.plist"), b"fake").unwrap();

        let list_json = list_local_backups(root.to_str().unwrap()).unwrap();
        let list: serde_json::Value = serde_json::from_str(&list_json).unwrap();
        let arr = list.as_array().unwrap();
        assert_eq!(arr.len(), 1);
        assert_eq!(arr[0]["udid"], udid);
        assert_eq!(arr[0]["device_name"], "Adnan's iPhone");
        assert_eq!(arr[0]["product_version"], "27.0.1");
        assert_eq!(arr[0]["finished"], true);
        assert!(arr[0]["bytes"].as_u64().unwrap() > 0);
        assert_eq!(arr[0]["date"], "2026-12-02T10:00:00Z");

        let info_json = local_backup_info(root.to_str().unwrap(), udid).unwrap();
        let info: serde_json::Value = serde_json::from_str(&info_json).unwrap();
        assert_eq!(info["DeviceName"], "Adnan's iPhone");
        assert_eq!(info["snapshot_state"], "finished");
        assert_eq!(info["udid"], udid);
        assert!(local_backup_info(root.to_str().unwrap(), "nope").is_err());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn extract_uses_sha1_blob_name() {
        let root = tmp_backup_root("extract");
        let udid = "00008110-001A2B3C4D5E6F70";
        let dir = root.join(udid);
        fs::create_dir_all(&dir).unwrap();
        let domain = "AppDomain-com.apple.mobilesafari";
        let rel = "Library/Preferences/com.apple.mobilesafari.plist";
        let mut hasher = sha1::Sha1::new();
        hasher.update(format!("{domain}-{rel}").as_bytes());
        let blob = hex::encode(hasher.finalize());
        fs::write(dir.join(&blob), b"plist-bytes").unwrap();

        let dest = root.join("out.plist");
        extract_file_local(root.to_str().unwrap(), udid, domain, rel, dest.to_str().unwrap())
            .unwrap();
        assert_eq!(fs::read(&dest).unwrap(), b"plist-bytes");
        // Missing blob errors.
        assert!(extract_file_local(
            root.to_str().unwrap(),
            udid,
            domain,
            "Library/Preferences/nope.plist",
            root.join("out2.plist").to_str().unwrap()
        )
        .is_err());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn restore_options_parsing() {
        let d = parse_restore_options("").unwrap();
        assert!(d.reboot && d.copy && d.preserve_settings && !d.system_files);
        let o = parse_restore_options(
            r#"{"reboot":false,"preserve-settings":false,"system-files":true,"dont-copy-backup":true}"#,
        )
        .unwrap();
        assert!(!o.reboot && !o.copy && !o.preserve_settings && o.system_files);
        assert!(parse_restore_options("{not json").is_err());
        // Swift's Restore* keys (FullBackupRestore.restoreOptionsJSON):
        // the old parser dropped them all, so RestoreDontCopyBackup=true
        // silently left copy=true (device copies the backup aside first).
        let swift = parse_restore_options(
            r#"{"RestoreSystemFiles":false,"RestoreShouldReboot":true,"RestoreDontCopyBackup":true,"RestorePreserveSettings":true,"RemoveItemsNotRestored":false}"#,
        )
        .unwrap();
        assert!(swift.reboot && !swift.copy && swift.preserve_settings);
        assert!(!swift.system_files && !swift.remove_items_not_restored);
        let swift_remove = parse_restore_options(
            r#"{"RemoveItemsNotRestored":true}"#,
        )
        .unwrap();
        assert!(swift_remove.remove_items_not_restored);
    }

    #[test]
    fn list_skips_edited_copies() {
        // An <UDID>-edited duplicate must not appear as a second backup.
        let root = tmp_backup_root("list-edited");
        let udid = "00008110-001A2B3C4D5E6F70";
        sample_backup(&root, udid);
        sample_backup(&root, &format!("{udid}-edited"));
        let list_json = list_local_backups(root.to_str().unwrap()).unwrap();
        let list: serde_json::Value = serde_json::from_str(&list_json).unwrap();
        let arr = list.as_array().unwrap();
        assert_eq!(arr.len(), 1);
        assert_eq!(arr[0]["udid"], udid);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn final_dict_gate() {
        // No final dict (DLMessageDisconnect) passes here — the
        // Status.plist gate below is what rejects it, not this check.
        assert!(check_final_dict(None).is_ok());
        let mut ok = plist::Dictionary::new();
        ok.insert("ErrorCode".into(), plist::Value::Integer(0u64.into()));
        assert!(check_final_dict(Some(ok)).is_ok());
        // A dict with no ErrorCode key also passes (same as None).
        assert!(check_final_dict(Some(plist::Dictionary::new())).is_ok());
        let mut bad = plist::Dictionary::new();
        bad.insert("ErrorCode".into(), plist::Value::Integer(5u64.into()));
        bad.insert(
            "ErrorDescription".into(),
            plist::Value::String("device refused".into()),
        );
        let err = check_final_dict(Some(bad)).unwrap_err();
        assert!(err.contains('5') && err.contains("device refused"), "{err}");
    }

    #[test]
    fn finished_status_gate() {
        // The gate the 245-byte diagnosis rests on: a DL loop that ends
        // Ok (even with ErrorCode 0, even via DLMessageDisconnect) must
        // still fail unless Status.plist says "finished".
        let root = tmp_backup_root("status-gate");
        let udid = "00008110-001A2B3C4D5E6F70";
        let dir = root.join(udid);
        fs::create_dir_all(&dir).unwrap();

        // No Status.plist at all (the 245-byte case: Info.plist only).
        assert!(verify_finished_status(&dir).is_err());

        // Status.plist present but not finished.
        let mut status = plist::Dictionary::new();
        status.insert(
            "SnapshotState".into(),
            plist::Value::String("incomplete".into()),
        );
        write_plist(&dir.join("Status.plist"), status);
        assert!(verify_finished_status(&dir).is_err());

        // Status.plist without SnapshotState.
        write_plist(&dir.join("Status.plist"), plist::Dictionary::new());
        assert!(verify_finished_status(&dir).is_err());

        // Only "finished" passes.
        let mut done = plist::Dictionary::new();
        done.insert(
            "SnapshotState".into(),
            plist::Value::String("finished".into()),
        );
        write_plist(&dir.join("Status.plist"), done);
        assert!(verify_finished_status(&dir).is_ok());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn restore_source_identifier_is_plain_udid() {
        // (i) The restore request must carry the PLAIN device UDID as
        // SourceIdentifier, never the "-edited" directory name.
        let udid = "00008120-00112840347BA01E";
        assert_eq!(restore_source_identifier(udid), udid);
        assert_eq!(edited_source_name(udid), format!("{udid}-edited"));
        assert_ne!(restore_source_identifier(udid), edited_source_name(udid));
    }

    #[test]
    fn restore_gate_requires_edited_info_plist() {
        // (iii) The modified-only gate: read_info on the EDITED dir must
        // succeed only when the edited copy has an Info.plist; a missing
        // edited copy (or one without Info.plist) refuses restore even
        // though the pristine backup is complete.
        let root = tmp_backup_root("sourceid-gate");
        let udid = "00008120-00112840347BA01E";
        sample_backup(&root, udid);
        // No edited dir at all -> gate fails.
        assert!(read_info(&root.join(edited_source_name(udid))).is_none());
        // Edited dir exists but has no Info.plist -> gate still fails.
        let edited = root.join(edited_source_name(udid));
        fs::create_dir_all(&edited).unwrap();
        assert!(read_info(&edited).is_none());
        // Edited dir WITH Info.plist -> gate passes.
        sample_backup(&root, &edited_source_name(udid));
        assert!(read_info(&edited).is_some());
        let _ = fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn restore_remap_serves_edited_bytes_not_pristine() {
        // (ii) With SourceIdentifier = plain UDID, the device asks for
        // "<UDID>/Manifest.db" / "<UDID>/<fileID>". The remapped delegate
        // must serve those paths from the -edited dir, byte for byte,
        // and must NEVER serve pristine bytes.
        use std::io::Read as _;
        let root = tmp_backup_root("sourceid-remap");
        let udid = "00008120-00112840347BA01E";
        let edited = edited_source_name(udid);
        let pristine_dir = root.join(udid);
        let edited_dir = root.join(&edited);
        fs::create_dir_all(&pristine_dir).unwrap();
        fs::create_dir_all(&edited_dir).unwrap();
        // Distinct marker bytes per dir, same file names.
        fs::write(pristine_dir.join("Manifest.db"), b"PRISTINE-MANIFEST").unwrap();
        fs::write(edited_dir.join("Manifest.db"), b"EDITED-MANIFEST").unwrap();
        let blob = "8529017fe1adab346622e5ac5a428b9f5740d581";
        fs::write(pristine_dir.join(blob), b"PRISTINE-BLOB").unwrap();
        fs::write(edited_dir.join(blob), b"EDITED-BLOB").unwrap();
        // A file that exists ONLY in pristine: must look absent through
        // the remapped delegate.
        fs::write(pristine_dir.join("only-pristine.txt"), b"PRISTINE-ONLY").unwrap();
        // A file that exists ONLY in edited: must be visible via the
        // plain-UDID path.
        fs::write(edited_dir.join("only-edited.txt"), b"EDITED-ONLY").unwrap();

        let delegate = WtBackupDelegate::new(None, std::ptr::null_mut(), "restore")
            .with_remap(udid.to_string(), edited.clone());

        // remap_path itself: plain-UDID component -> edited, everything
        // else untouched (incl. paths with no UDID component at all).
        assert_eq!(
            delegate.remap_path(&root.join(udid).join("Manifest.db")),
            root.join(&edited).join("Manifest.db")
        );
        assert_eq!(
            delegate.remap_path(&root.join(udid)),
            root.join(&edited)
        );
        assert_eq!(
            delegate.remap_path(&root.join("other").join("x")),
            root.join("other").join("x")
        );

        // Served bytes come from the edited dir, not pristine.
        let mut buf = Vec::new();
        delegate
            .open_file_read(&root.join(udid).join("Manifest.db"))
            .await
            .unwrap()
            .read_to_end(&mut buf)
            .unwrap();
        assert_eq!(buf, b"EDITED-MANIFEST");
        let mut buf = Vec::new();
        delegate
            .open_file_read(&root.join(udid).join(blob))
            .await
            .unwrap()
            .read_to_end(&mut buf)
            .unwrap();
        assert_eq!(buf, b"EDITED-BLOB");

        // exists/is_dir/list_dir all see the edited dir through the
        // plain-UDID path.
        assert!(delegate.exists(&root.join(udid).join("Manifest.db")).await);
        assert!(!delegate.exists(&root.join(udid).join("only-pristine.txt")).await);
        assert!(delegate.exists(&root.join(udid).join("only-edited.txt")).await);
        assert!(delegate.is_dir(&root.join(udid)).await);
        let entries = delegate.list_dir(&root.join(udid)).await.unwrap();
        let names: Vec<String> = entries.iter().map(|e| e.name.clone()).collect();
        assert!(names.contains(&"Manifest.db".to_string()));
        assert!(names.contains(&"only-edited.txt".to_string()));
        assert!(!names.contains(&"only-pristine.txt".to_string()));

        // The restore_from_path existence check (backup_root/<UDID>)
        // resolves to the EDITED dir through the same remap.
        assert!(delegate.exists(&root.join(udid)).await);

        // Control: WITHOUT the remap (the backup delegate) the same
        // plain-UDID paths serve PRISTINE bytes — the remap is what
        // makes restore safe, and backup is unaffected by it.
        let plain = WtBackupDelegate::new(None, std::ptr::null_mut(), "backup");
        let mut buf = Vec::new();
        plain
            .open_file_read(&root.join(udid).join("Manifest.db"))
            .await
            .unwrap()
            .read_to_end(&mut buf)
            .unwrap();
        assert_eq!(buf, b"PRISTINE-MANIFEST");
        assert!(plain.exists(&root.join(udid).join("only-pristine.txt")).await);
        assert!(!plain.exists(&root.join(udid).join("only-edited.txt")).await);
        let _ = fs::remove_dir_all(&root);
    }
}
