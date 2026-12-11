// WorkTweaks backup FFI — C surface for the full-device backup /
// restore feature ("Full Disable Liquid Glass", Phase 1+2).
//
// The seven al_backup_* / al_restore_start declarations below are
// verbatim from aircard-ios rust-core/include/airlift.h @ 1d8ba014
// (the +94-line backup section). The wtb_* support functions are
// WorkTweaksBackupFFI-only: AirliftFFI already exports al_log_init,
// al_string_free and al_set_target_host(s), so this library must not
// define those names (duplicate symbols at app link time).
//
// All fallible calls return an int32 code (0 == OK). Heap strings must
// be released with wtb_string_free() — or with Airlift's
// al_string_free(), which frees the same way (both are
// CString::into_raw on the same system allocator).
#ifndef WORKTWEAKS_BACKUP_H
#define WORKTWEAKS_BACKUP_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// ---------------------------------------------------------------------------
// Logging
// ---------------------------------------------------------------------------

// Receives every formatted log line. `msg` is only valid for the duration of
// the call — copy it. May be called from arbitrary Rust threads.
typedef void (*ALLogCallback)(void *ctx, const char *msg);

// Install the global tracing subscriber. Returns 0 on success, 1 if already
// initialised. Call once at launch. (Airlift's al_log_init does the same
// job; either one is enough — this one only exists so this library can
// stand alone.)
int32_t wtb_log_init(ALLogCallback cb, void *ctx);

// Free any char* returned by this library.
void wtb_string_free(char *p);

// ---------------------------------------------------------------------------
// Target Host Configuration
// ---------------------------------------------------------------------------

// Set the primary target host/IP (e.g. "10.7.0.1") to dial first for RSD and tunnel operations.
// Passing NULL or "" resets to None.
// Returns 0 on success.
// NOTE: Swift already calls Airlift's al_set_target_host("10.7.0.1").
// That configures Airlift's copy of these statics, not this library's —
// but this library's default fallback list already starts with
// 10.7.0.1, so the backup transport works without any extra call.
// Use this only if Swift ever needs to steer this library explicitly.
int32_t wtb_set_target_host(const char *host);

// Set additional candidate target hosts (e.g. from local interface discovery).
// `hosts` is an array of C-strings of length `count`.
// Returns 0 on success.
int32_t wtb_set_target_hosts(const char *const *hosts, size_t count);

// Clear custom target host settings, reverting to default tunnel IP fallbacks.
void wtb_clear_target_hosts(void);

// ---------------------------------------------------------------------------
// Full Device Backup / Restore (mobilebackup2)
// ---------------------------------------------------------------------------

// Progress callback for backup/restore. `stage` is "backup" or "restore";
// valid only for the duration of the call. May be called from arbitrary
// Rust threads; `bytes_total` is 0 while the device has not reported a total.
typedef void (*ALBackupProgressCb)(void *ctx,
                                   uint64_t bytes_done,
                                   uint64_t bytes_total,
                                   uint32_t files_done,
                                   const char *stage);

// Start a full unencrypted device backup. BLOCKS until the backup finishes
// or fails — run off the main thread.
// `pairing_path` — path produced by al_pairing_run_host.
// `backup_root`  — host directory; the backup lands in "<backup_root>/<UDID>/".
// `log_cb`       — receives log lines (called from arbitrary threads; may be NULL).
// `progress_cb`  — receives byte/file progress (may be NULL).
// `out_json`     — set to {"udid","backup_dir","files","bytes"}; free with wtb_string_free().
// `out_error`    — set on failure; free with wtb_string_free().
// Returns 0 on success (Status.plist SnapshotState == "finished"), 1 otherwise.
// Fails fast if lockdown reports backup encryption enabled (WillEncrypt=true):
// this build supports unencrypted backups only — disable "Encrypt local backup"
// in Finder/iTunes first.
int32_t al_backup_start(const char *pairing_path,
                        const char *backup_root,
                        ALLogCallback log_cb,
                        void *ctx,
                        ALBackupProgressCb progress_cb,
                        void *progress_ctx,
                        char **out_json,
                        char **out_error);

// Request cancellation of a running backup/restore. Best-effort: the
// mobilebackup2 DeviceLink loop has no cancel hook, so a backup aborts at
// the next file boundary; a restore only fails its remaining file sends.
// Safe to call from any thread, including the progress callback.
void al_backup_cancel(void);

// Selective (protective) backup pull for the six-feature engine.
// Same arguments and result shape as `al_backup_start`; the result JSON
// additionally carries `kept` / `drained` filter counts. The delegate runs
// the mid-stream keep-set filter (photos, videos, keychain and app
// containers are drained, never written to disk) and answers the device's
// free-space check with the volume's capacity, so the pull starts on a
// phone whose free space is smaller than the whole backup set.
// Fails fast on encrypted backups, like `al_backup_start`.
int32_t al_protective_backup_start(const char *pairing_path,
                                   const char *backup_root,
                                   ALLogCallback log_cb,
                                   void *ctx,
                                   ALBackupProgressCb progress_cb,
                                   void *progress_ctx,
                                   char **out_json,
                                   char **out_error);

// List backups under `backup_root`. Local only — no device connection.
// `out_json` — JSON array of
// {"udid","device_name","product_version","date","bytes","finished"};
// `finished` is Status.plist SnapshotState == "finished".
// Free with wtb_string_free(). Returns 0 on success, 1 on error.
int32_t al_backup_list(const char *backup_root,
                       char **out_json,
                       char **out_error);

// Read Info.plist for one backup plus its snapshot state. Local only.
// `out_json` — Info.plist fields plus `udid`, `backup_dir`,
// `snapshot_state`. Free with wtb_string_free(). Returns 0 on success.
int32_t al_backup_info(const char *backup_root,
                       const char *udid,
                       char **out_json,
                       char **out_error);

// Extract one file from a backup. Local only — no device connection.
// The blob name is SHA1(domain + "-" + relative_path) (lowercase hex),
// copied flat from "<backup_root>/<udid>/" to `dest_path`.
// Returns 0 on success, 1 if the blob is missing or the copy fails.
int32_t al_backup_extract_file(const char *backup_root,
                               const char *udid,
                               const char *domain,
                               const char *relative_path,
                               const char *dest_path,
                               char **out_error);

// Query lockdown GetValue("com.apple.mobile.backup", "WillEncrypt").
// Sets `*out_will_encrypt` to 0/1. Returns 0 on success, 1 on error
// (pairing/tunnel/lockdown failure). A missing key counts as 0
// (encryption off).
int32_t al_backup_will_encrypt(const char *pairing_path,
                               int32_t *out_will_encrypt,
                               char **out_error);

// Returns the connected iPhone's UDID (lockdown UniqueDeviceID) as
// {"udid": "..."}. Read-only: no backup, no restore, no device
// write. Swift calls this from PartialRestoreUDID.resolve() so Apply
// can name the <UDID>-edited dir without any full backup.
// `pairing_path` — path produced by al_pairing_run_host.
// `out_json` — {"udid"} on success; free with wtb_string_free().
// Returns 0 on success, 1 on error (pairing/tunnel/lockdown failure).
int32_t al_device_udid(const char *pairing_path,
                       char **out_json,
                       char **out_error);

// Partial-restore device I/O over RSD (iOS 17+). The fresh engine's
// Apply reaches mobilebackup2 through the RemotePairing record's
// keys — no legacy certificates. See rust-core/src/partial.rs.

// Returns the connected iPhone's identity (lockdown GetValue) as
// {"udid","device_name","product_type","product_version",
// "build_version","serial_number"}. Read-only: no backup, no
// restore, no device write. Free with wtb_string_free(). Returns 0
// on success, 1 on error (pairing/tunnel/lockdown failure).
int32_t al_pre_device_info(const char *pairing_path,
                           char **out_json,
                           char **out_error);

// Restore a Swift-built sparse backup dir. BLOCKS — run off the main
// thread. `sparse_backup_dir` is the backup itself (Info.plist /
// Manifest.db / blobs); its Info.plist GUID is the SourceIdentifier
// and its Target Identifier must match the connected device.
// `options_json` takes the same keys as `al_restore_start`
// (RestoreShouldReboot, RestoreDontCopyBackup, RestorePreserveSettings,
// RestoreSystemFiles, RemoveItemsNotRestored). `out_json` —
// {"udid","backup_dir","source_identifier"} on success.
int32_t al_pre_restore(const char *pairing_path,
                       const char *sparse_backup_dir,
                       const char *options_json,
                       ALLogCallback log_cb,
                       void *ctx,
                       ALBackupProgressCb progress_cb,
                       void *progress_ctx,
                       char **out_json,
                       char **out_error);

// Restore the EDITED duplicate (<backup_root>/<UDID>-edited/) to the
// connected device. BLOCKS — run off the main thread.
// `options_json` — e.g. {"reboot":true,"preserve-settings":true,
// "system-files":false,"dont-copy-backup":false} (all optional; these are
// the defaults). Swift's Restore* keys are accepted too
// (RestoreShouldReboot, RestorePreserveSettings, RestoreSystemFiles,
// RestoreDontCopyBackup, RemoveItemsNotRestored). `out_json` —
// {"udid","backup_dir"} on success.
//
// HARD-GATED OFF in Swift: this function is implemented, but it must NEVER
// be called until the unmodified-restore device test passes. A restore
// reboots the device and can wipe it if the backup is incomplete.
int32_t al_restore_start(const char *pairing_path,
                         const char *backup_root,
                         const char *options_json,
                         ALLogCallback log_cb,
                         void *ctx,
                         ALBackupProgressCb progress_cb,
                         void *progress_ctx,
                         char **out_json,
                         char **out_error);


#ifdef __cplusplus
}
#endif

#endif /* WORKTWEAKS_BACKUP_H */
