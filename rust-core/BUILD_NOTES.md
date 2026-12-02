# WorkTweaks Backup FFI — BUILD NOTES

WorkTweaks-owned Rust crate for the "Full Disable Liquid Glass"
feature (full on-device backup / restore via
`com.apple.mobilebackup2`, unencrypted only). Self-contained: zero
dependency on aircard-ios as a library. Nothing here is committed
by the author of these notes — files only, commit is the
coordinator's job.

Source of truth for the design: `~/workspace/goals/worktweaks-ios-tweak-app/hidden_files/full-disable-liquid-glass-design.md`
(§1 transport, §2 protocol, §3.2–3.3 FFI surface + gaps).

## What was copied from where

All aircard-ios material is from commit
**`1d8ba01402332d7f66714d4feb630d391068e93a`** (parent `40640c4d`),
read via the public tarball
`https://codeload.github.com/adnan120hz/aircard-ios/tar.gz/1d8ba014…`
(read-only; aircard-ios was NOT modified, committed to, or
dispatched — see "Aircard is read-only" below).

| This file | Copied from (aircard @ 1d8ba014) | How |
|---|---|---|
| `src/backup.rs` (1,180 lines) | `rust-core/src/backup.rs` (1,180 lines) | Verbatim, except the 4 adaptations listed under "Changed" |
| `src/ffi_util.rs` (51 lines) | `rust-core/src/ffi_util.rs` | Verbatim |
| `src/logging.rs` (73 lines) | `rust-core/src/logging.rs` | Verbatim |
| `src/connect.rs` (557 lines) | `rust-core/src/exploit.rs` (2,838 lines) — ONLY the connect path: `ALLogCallback` + `Logger`, `AppDeviceTunnel` enum + `connect_lockdown_client` + `connect_service`, `connect_service_lockdown`, target-host statics + `CachedRoute` + setters, `resolve_target_hosts`, `try_lockdown`, `try_rsd`, `connect_tunnel`, `connect_service_rsd` | Extracted verbatim, except the adaptations listed under "Changed" |
| `src/tunnel.rs` (620 lines) | `rust-core/vendor/idevice-ffi/src/tunnel_provider.rs` (1,026 lines) — ONLY the async core: `TunnelFailureKind`/`TunnelFailure`, `HostSource`, dial constants + `CACHED_TUNNEL_HOST`, `tunnel_host_candidates`, `DialOutcome`, `CandidateState`, `dial_once`, `adapter_over_tunnel`, `finish_tunnel`, `ErrorKindStr`, `tunnel_create_remotexpc_multihost_async`, `tunnel_create_rppairing_multihost_async` | Extracted verbatim, except the adaptations listed under "Changed" |
| `src/runtime.rs` (32 lines) | `rust-core/vendor/idevice-ffi/src/lib.rs` — `LOCAL_RUNTIME` + `run_sync_local` | Verbatim logic, rewritten with `std::sync::LazyLock` instead of `once_cell::Lazy` (one less dependency) |
| `vendor/idevice/` (111 files, 1.4 MB) | `rust-core/vendor/idevice/` — the whole vendored `idevice` crate 0.1.63 (`jkcoxson/idevice` rev `7bd551c…`) | Verbatim copy; `diff -r` against aircard @ 1d8ba014 is empty |
| `include/worktweaks_backup.h` — the 7 backup declarations | `rust-core/include/airlift.h` — the +94-line backup section (`ALBackupProgressCb` + `al_backup_start/cancel/list/info/extract_file/will_encrypt` + `al_restore_start`) | Verbatim signatures |
| `build-ios.sh` | repo-root `build-ios.sh` @ 1d8ba014 (aircard's AirliftFFI packager) | Adapted: device slice only, output `../worse_query/WorkTweaksBackupFFI.xcframework`, lib name `libworktweaks_backup_ffi.a` |
| `Cargo.toml` — idevice dep + `[patch]` | `rust-core/Cargo.toml` @ 1d8ba014 | Same git rev + same patch mechanism; feature set trimmed (see "Dropped") |

## What was dropped vs aircard

- **All of `exploit.rs` except the connect path** (~2,300 lines):
  AirTraffic staging/write/inject, `connect_afc`,
  `connect_installation_proxy`, `find_container`, `device_respring`,
  syslog stream, `grappa.rs` (Grappa token — AirTraffic-only),
  `build_archive*` / `build_books_plist`, `posix_rel`,
  `random_hex`. The backup flow never touches any of it.
- **`pairing.rs`** (RPPairing host): the backup crate only *reads*
  an existing pairing file; pairing is Airlift's job.
- **`idevice-ffi` as a dependency**: aircard links the whole
  vendored `idevice-ffi` crate (20,384 lines, dozens of service
  modules) for two things — `run_sync_local` (now `src/runtime.rs`)
  and the tunnel-dial async functions (now `src/tunnel.rs`).
  Vendoring all of idevice-ffi would have pulled in its USB /
  CoreDeviceProxy / WDA / screenshot / DVT surface for no benefit.
- **Aircard Cargo deps not needed here**: `zip`, `sha2`
  (exploit-only). Kept: `sha1` (blob naming in `backup.rs`),
  `hex`, `plist`, `serde`/`serde_json`, `tokio`, `tracing` /
  `tracing-subscriber`, `libc`.
- **idevice features trimmed** vs aircard's list: kept `aws-lc`,
  `remote_pairing`, `tunnel_tcp_stack`, `rsd`, `tcp`, `xpc`,
  `pair`, `mobilebackup2`. Dropped: `core_device_proxy`, `afc`,
  `usbmuxd`, `syslog_relay`, `installation_proxy`.
- **The CI workflow**: NOT copied — another agent owns
  `.github/workflows/build-backup-ffi.yml`. `build-ios.sh` is
  written to match what that workflow already expects (`cd
  rust-core && ./build-ios.sh`, output
  `worse_query/WorkTweaksBackupFFI.xcframework`).

## What was changed vs aircard

1. **Crate/module names**: package `airlift_ffi` →
   `worktweaks_backup_ffi`; `exploit.rs` → `connect.rs`;
   `idevice_ffi::run_sync_local` → `crate::runtime::run_sync_local`.
2. **Device-visible client label** `"Airlift"` → `"WorkTweaks"`
   (7 places: `TcpProvider` label, `Idevice::new` labels,
   tunnel host name passed to the RPPairing dial). This is the
   name the device sees as the pairing host; WorkTweaks pairs as
   "WorkTweaks" (`PairingController.swift`). The `"airlift:"`
   log-line prefix is deliberately kept verbatim so a diff
   against aircard stays readable.
3. **`tunnel.rs` let-chain rewritten** for edition 2021:
   `tunnel_host_candidates` used `if let … && let …` (Rust 2024
   only); rewritten as nested `if let`s. Behaviour identical.
   (Edition 2024 was tried and reverted: it would have forced
   `unsafe {}` blocks around every FFI body copied from aircard's
   edition-2021 crate.)
4. **Support FFI symbols are `wtb_`-prefixed, not `al_`**
   (`wtb_log_init`, `wtb_string_free`, `wtb_set_target_host(s)`,
   `wtb_clear_target_hosts`). Reason: AirliftFFI already exports
   `al_log_init`, `al_string_free`, `al_set_target_host(s)` — if
   this library defined them too, the app would fail to link with
   duplicate symbols. The seven backup symbols keep their exact
   `al_backup_*` / `al_restore_start` names because Swift already
   references those names and AirliftFFI (pinned at 40640c4d,
   before the backup commit) does not define them.
   - Strings returned by this library are `CString::into_raw`
     on the system allocator, so Swift may free them with
     Airlift's `al_string_free` (as the current Swift code does)
     or with `wtb_string_free` — both work.
   - Swift's existing `al_set_target_host("10.7.0.1")` call
     configures Airlift's copy of the target-host statics, not
     this crate's. That is harmless: this crate's default
     fallback list already starts with `10.7.0.1`
     (`connect.rs::resolve_target_hosts`). `wtb_set_target_host`
     exists if Swift ever needs to steer this crate explicitly.
5. **`build-ios.sh` is device-only** (no simulator slice),
   matching the workflow's `targets: aarch64-apple-ios`.

## Honest gaps (carried over from the aircard implementation — do NOT paper over)

- **No AFC `/com.apple.itunes.lock_sync` exclusive lock and no
  `NP_SYNC_*` notifications.** The vendored AFC client exposes
  the `FileLock` opcode but no lock API, and
  `notification_proxy` is not enabled in this crate; building
  the lock from raw AFC packets was judged too fragile to
  improvise. A concurrent iTunes/Finder sync during a backup
  could therefore interfere. The UI must say so. (Same note as
  in `backup.rs` module docs.)
- **Cancellation is best-effort**: the vendored `process_dl_loop`
  has no cancel hook. `WtBackupDelegate` aborts the backup
  (upload) loop at the next file boundary by failing
  `create_file_write`; during a restore (download) the loop
  swallows per-file errors, so a cancel there only fails the
  remaining file sends one by one.
- **`al_restore_start` is implemented but HARD-GATED OFF in
  Swift** — it must never be called until the
  unmodified-restore device test passes. A restore reboots the
  device and can wipe it if the backup is incomplete.
- **Unencrypted backups only**: `WillEncrypt=true` fails fast
  with instructions to disable backup encryption first.
- **Untested on iOS 27 / on-device**: the vendored
  `mobilebackup2` client has no device-test evidence in this
  repo; protocol versions [2.0, 2.1] and the DL flow match
  libimobiledevice, but iOS 27 may have additions (e.g. a
  passcode step, new messages). Only a device run answers that.
- **`Info.plist` is lockdown-only**: `IC-Info.sidb` /
  `iTunesPrefs` are NOT written — no lockdown value supplies
  them, and placeholders would be invented data.
- **The vendored `idevice` 0.1.63 crate does NOT parse
  `Manifest.db`** (no sqlite, no `Files`-table reader anywhere
  in the crate). Phase 2 manifest work cannot be grounded in
  this crate; see the design doc §4.1 / Phase 0 finding.

## Aircard is read-only

aircard-ios was read via the public tarball only. No commit,
dispatch, revert, or file change was made there. The `1d8ba014`
backup commit stays in aircard-ios unused by WorkTweaks, per the
user's 2026-12-02 ~17:52 decision ("kita kan bahas worktweaks").

## Verification (this Linux VM, 2026-12-02)

- `cargo check` — passes, 0 warnings. (Rust 1.100.1, found at
  `~/.cargo/bin` — not on the default PATH.)
- `cargo test backup::` — **5/5 pass** (same five tests as
  aircard: `free_disk_space_is_real`,
  `list_and_info_roundtrip`, `extract_uses_sha1_blob_name`,
  `restore_options_parsing`, `info_plist_field_set`).
- `cargo build --release` (host x86_64) — succeeds; `nm` on
  `libworktweaks_backup_ffi.a` shows all 12 exported symbols:
  `al_backup_start`, `al_backup_cancel`, `al_backup_list`,
  `al_backup_info`, `al_backup_extract_file`,
  `al_backup_will_encrypt`, `al_restore_start`, plus
  `wtb_log_init`, `wtb_string_free`, `wtb_set_target_host`,
  `wtb_set_target_hosts`, `wtb_clear_target_hosts`.
- `diff -r` of `vendor/idevice/` vs aircard @ 1d8ba014 — empty
  (identical). `Cargo.lock` pins `idevice` 0.1.63.
- `cargo check --target aarch64-apple-ios` — **BLOCKED on this
  Linux VM, honestly not verified**: the `aarch64-apple-ios`
  std component installed fine via rustup, but the check fails
  while building `aws-lc-sys` because `cc-rs` cannot find
  `xcrun` (no Xcode / Apple SDK on Linux). This is a toolchain
  limitation, not a code error: the failure is in the vendored
  crypto backend's C build script, before any of this crate's
  code is compiled for the target. The iOS slice is therefore
  only proven by CI (`build-backup-ffi.yml` → `build-ios.sh` on
  macos-26). No new platform-specific code was added vs
  aircard's proven set — the only `cfg` gates in the new code
  are `#[cfg(unix)]` (`statfs` in `backup.rs`, iOS is unix) and
  the vendored `#[cfg(not(target_os = "ios"))]` loopback push in
  `tunnel.rs`, both already present in the aircard version.
- `build-ios.sh` itself was NOT run here: it needs macOS +
  Xcode (`xcodebuild -create-xcframework`). It will run in CI
  via `build-backup-ffi.yml` (another agent owns that workflow).
- No device test exists or was attempted (no iPhone here);
  `al_backup_start` / `al_restore_start` / `al_backup_will_encrypt`
  are unverified against a real device.
- The `target/` build directory (1.6 GB) was removed after
  verification so the tree stays clean; CI rebuilds from
  scratch.

## Module map collision (fixed 2026-12-02, CI-proven)

Xcode flattens every linked static xcframework's headers into one
build-products `include/` dir. Two frameworks each shipping a
`module.modulemap` therefore collide: `error: Multiple commands
produce '.../Release-iphoneos/include/module.modulemap'` (seen in
build-ipa run 46870100217). Fix: this crate ships NO
`module.modulemap` (none in `rust-core/include/`, none in the
xcframework skeleton). The `WorkTweaksBackupFFI` module is declared
in AirliftFFI's committed
`worse_query/AirliftFFI.xcframework/ios-arm64/Headers/module.modulemap`,
next to the `AirliftFFI` declaration — one file, both modules.

Second half of the fix (build-ipa run 46872101835): one umbrella per
directory — Clang rejects two umbrella headers in the SAME directory
(`umbrella for module 'AirliftFFI' already covers this directory`), so
a combined map with both umbrellas at the top level does NOT work.
The backup header therefore lives in a subdirectory:
`rust-core/include/WorkTweaksBackupFFI/worktweaks_backup.h`, and the
combined map names it by its relative path
(`umbrella header "WorkTweaksBackupFFI/worktweaks_backup.h"`). Do NOT
move the header back to the top level and do NOT re-add a modulemap
to this crate: the next build-ipa will fail the same way.
