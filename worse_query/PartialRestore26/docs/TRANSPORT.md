# Transport design — WSRestoreEngine

How this app talks to the phone's own MobileBackup2 service, what is
known, and what is not. This document is the source of truth for the
transport; code comments point here. Nothing in it is claimed from a
device test — see `DEVICE_TEST.md` for the evidence grades.

## 1. The problem

A partial restore needs two things the iOS sandbox does not hand out:

1. **A backup in MobileBackup format** (solved — the engine pulls a
   real protective backup from the device, prunes it, and injects the
   feature's rows; on iOS 26 and below it synthesizes a legacy MBDB
   backup).
2. **A channel to `com.apple.mobilebackup2` on the phone itself**
   (the hard part — this document).

## 2. The channel

The engine uses the same transport the full backup/restore flow
already uses — the WorkTweaks-owned Rust FFI
(`rust-core/src/backup.rs` + `rust-core/src/partial.rs`,
`al_pre_device_info` / `al_protective_backup_start` /
`al_pre_restore`):

```
App (WSRestoreEngine, Swift)
  ├─ al_pre_device_info (Rust FFI) — lockdown identity, read-only
  ├─ al_protective_backup_start (Rust FFI) — the selective pull
  │    └─ WtBackupDelegate (selective): mid-stream keep-set filter,
  │       capacity free-space answer, 0-byte stand-ins for drained
  │       files, stand-in cleanup after the exchange
  └─ al_pre_restore (Rust FFI) — restore the pruned + injected backup
       └─ connect_tunnel (rust-core/src/connect.rs)
            └─ RSD at port 49152 through the loopback VPN tunnel,
               authenticated with the RemotePairing record's KEYS
               (RPPairing pair-verify — no certificates anywhere)
            └─ TLS-PSK tunnel → CDTunnel → userspace TCP adapter
       └─ MobileBackup2Client (vendored `idevice` crate, DeviceLink
          DL-array protocol) — the same client the full backup and
          full restore already run on
```

- **Device identity** (`al_pre_device_info`): lockdown GetValue over
  the RSD tunnel — read-only, no backup, no restore, no device write.
- **Protective pull** (`al_protective_backup_start`): a mobilebackup2
  Backup exchange with the mid-stream filter on. The device streams
  its backup; the delegate keeps only the keep-set (backup metadata,
  SystemPreferencesDomain, MessagesDomain, the HomeDomain prefixes,
  and the six features' own files) and drains everything else
  (photos, videos, keychain, app containers) into a sink, leaving a
  0-byte stand-in at each drained file's host path so the device's
  final manifest-vs-tree validation still passes. The stand-ins are
  removed right after the exchange, before the prune. The delegate
  answers the device's free-space check with the volume's CAPACITY,
  not its free bytes: the plan is data that already occupies this
  very volume, so a plan larger than free space is normal — the
  filter drains most of it and only the keep-set is ever written.
  Reporting free space makes the device refuse with
  MBErrorDomain/105 before streaming a single file (seen on a device
  test 2026-12-10: 41 GB free vs a ~80 GB backup set).
  The pull is what triggers the device's Trust / backup-password
  dialog and establishes an authorized mobilebackup2 session —
  without it iOS 27 refuses the later restore from an un-authorized
  session — and it is what hands the engine the device's REAL
  Manifest.db (a synthesized sqlite manifest is rejected on iOS 27:
  the real one carries the device's own domain registration).
- **Merge base — from the pull, never a fetch.** The engine reads
  the current contents of the files the feature touches out of the
  pulled backup (payload at `<deviceDir>/<fileID[:2]>/<fileID>`).
  A file the pull does not have is built from empty (fresh file,
  only this feature's keys) and the Log says so plainly. There is
  no per-feature Backup step any more — the old Backup Thermal /
  Backup Supervision State / Backup OTA State boxes and gates are
  deleted; only the photo/video backup (iOS 27) remains, because
  the pull excludes media by design.
- **Restore** (`al_pre_restore`): the vendored crate's
  `restore_from_path` of the pruned + injected backup dir; the
  device asks for `<SourceIdentifier>/...` paths and the delegate
  serves them from the device dir (SourceIdentifier = the UDID —
  the GUID in the backup's Info.plist). ShouldReboot is FALSE:
  the phone does not reboot; the user restarts manually.

## 3. How the app reaches RSD at all

An iOS app cannot open a socket to the phone's own RSD service from
inside its sandbox. The endpoint must be a **tunnel interface**:

- **Option A (works today, no paid dev):** an external VPN app that
  presents a `utun` interface and routes the phone's own IP back to
  itself (e.g. Local Dev VPN, if still obtainable). The Rust
  fallback list dials `10.7.0.1` first, then `10.7.0.2`, `10.7.0.3`,
  `10.0.0.1`, `172.16.0.1` — no host is configured by the caller.
- **Option B (needs paid Apple Developer):** a built-in packet-tunnel
  NetworkExtension in this app. That requires the packet-tunnel
  entitlement, which only a paid Developer Program membership grants.
  This repo has NO extension target in v0.1.0 — it is a documented
  future step, not a hidden dependency.

The tunnel must be up for any of this to work. That is architecture,
not a bug. When it is down, RSD refuses the connection and Apply
says so plainly ("the loopback VPN is off") — never again a
pairing/certificates message.

## 4. What is known (public protocol knowledge)

- MobileBackup format: Info.plist keys, Manifest.db schema
  (`Files(fileID, domain, relativePath, flags, file)`), fileID =
  SHA-1 of `domain + "-" + relativePath`, blob layout `xx/<fileID>`,
  flags 1 = file / 2 = directory / 4 = symlink. The `file` column
  is an NSKeyedArchiver MBFile blob (WSMBFileBlob): `Mode` must be
  an `Int` (a UInt32 is boxed as an object reference and the device
  answers MBErrorDomain/205 "Invalid file type: 00"); `InodeNumber`
  is present on every device row; `Digest` (SHA-1 of the payload)
  is present on 11 domains (HomeDomain, SystemPreferencesDomain,
  ManagedPreferencesDomain, DatabaseDomain, RootDomain, …).
  Status.plist for iOS 27 is Version **"3.3"** (iOS 26: "2.4") —
  the old engine wrote "10.0" there and the device answered the
  2026-12-11 test with MBErrorDomain/203 "Unsupported status
  version: 10.0" ("10.0" is the MANIFEST version, not the Status
  version). Manifest.plist carries Version "10.0" (iOS 26: "9.1"),
  SystemDomainsVersion "24.0" (iOS 26: "20.0"), DataProtection true,
  the fixed 1336-byte BackupKeyBag (omitting it is MBErrorDomain/205
  "No keybag in manifest"), and an empty Lockdown dict.
- RSD (iOS 17+): the phone's Remote Service Discovery on port 49152;
  the RemotePairing record's keys authenticate the session
  (RPPairing pair-verify); services (lockdown, mobilebackup2) are
  started through RSD. No X.509 certificates are involved anywhere
  on this path.
- MobileBackup2 message names: `DLMessageDownloadFiles`,
  `DLMessageUploadFiles`, `DLMessageCreateDirectory`, `DLMessageRemove`,
  `DLMessageMoveFiles`, `DLMessageCopyItem`, `DLMessageGetFreeDiskSpace`,
  `DLMessageStatus`, `DLMessagePing`, `DLMessageDisconnect`,
  `DLMessageProcessMessage`.
- Restore options: `SystemFiles`, `ShouldReboot` (false here — the
  user restarts manually), `DontCopy`, `PreserveSettings`,
  `RemoveItemsNotRestored` (must stay `false` for a pruned backup —
  a pruned backup must never wipe files it does not contain).
- The device's first DL message during a backup is a DownloadFiles
  request for `<udid>/Status.plist`; its second asks for
  `<udid>/Manifest.db`. The host pre-creates both (plus
  Manifest.plist and Info.plist) before the pull — a host that
  cannot serve them fails before a single payload is offered.

## 5. Open unknowns (to be settled by the first device test)

1. **The upload stream's (directory, file) naming.** The mid-stream
   filter's correctness depends on which of the two strings carries
   the domain. The filter keeps a file when EITHER input matches the
   keep-set (keeping extra is harmless; dropping a needed file is
   what produces MBErrorDomain/205), and the first 25 filter
   decisions are logged so the Log reveals the true naming. If the
   pull keeps 0 files, the Log's filter sample is the diagnosis.
2. **Protective-pull authorization.** Whether the device accepts the
   pull (Trust dialog, backup-password dialog, 5 GB free-space
   floor) and uploads a real `Files`-shaped Manifest.db. The pull
   must keep > 0 files; a kept-0 pull refuses the Apply honestly.
3. **Prune + inject + restore acceptance.** Whether the device
   accepts the restore of the pruned + injected backup, and whether
   the MBFile blob bytes (measured shape, not yet compared against a
   real device-authored entry) serve correctly. If the restore fails
   while serving files, compare the blob bytes against Get Backup
   File first.
4. **The iOS ≤26 MBDB branch.** Whether the device accepts a
   synthesized MBDB backup (Manifest.mbdb + flat payloads) with no
   device pull. Untested on any device.
5. **RSD pair-verify with the app's RemotePairing record** on this
   path. The vendored crate's RPPairing path is the same code the
   full backup flow uses, but the protective pull and the restore
   have not run on a device. The first `al_pre_device_info` is the
   read-only proof.

## 6. Safety rules (non-negotiable)

- Only unencrypted backups. Encrypted backups are refused.
- `RemoveItemsNotRestored` is always `false`.
- A plist feature never overwrites a file it has not read: on iOS
  27 the merge base comes from the pulled backup; a file the pull
  does not have is built from empty and the Log says so.
- UDID and serial number are never logged (only product type / iOS
  version / device name).
- No certificates are ever minted or required on this path; the
  pairing private key never leaves the Rust FFI and is never written
  to disk by the engine.
- The protective pull never writes photos, videos, keychain or app
  containers to disk — they are drained mid-stream.
