# Transport design — PartialRestoreEngine

How this app talks to the phone's own MobileBackup2 service, what is
known, and what is not. This document is the source of truth for the
transport; code comments point here. Nothing in it is claimed from a
device test — see `DEVICE_TEST.md` for the evidence grades.

## 1. The problem

A partial restore needs two things the iOS sandbox does not hand out:

1. **A backup in MobileBackup format** (solved — `PREBackupBuilder`:
   Info.plist, Manifest.plist, Manifest.db, blobs at `xx/<fileID>`).
2. **A channel to `com.apple.mobilebackup2` on the phone itself**
   (the hard part — this document).

## 2. The channel, as reworked (2026-12-10)

The first version of this engine spoke the pre-iOS-17 USB lockdownd
path: plain TCP to port 62078 plus a mutual-TLS session with X.509
certificates from a legacy pairing record. That was the wrong path
on iOS 27 — the app's only pairing record is the iOS 17+
RemotePairing record (identifier/private_key/public_key: keys only,
no certificates), so every Apply failed before it connected, and
demanding legacy certificates ("Strengthen Pairing") was the wrong
requirement. The hand-rolled Swift transport
(`Transport/PRELockdownClient`, `PRETLSSession`, `PREPairingRecord`,
`PREPlistSocket`, `PREMobileBackup2Client`,
`PREMobileBackup2FileProvider`) is deleted with it.

The engine now uses the same transport the full backup/restore flow
already uses — the WorkTweaks-owned Rust FFI
(`rust-core/src/partial.rs`, `al_pre_*`):

```
App (PREEngine, Swift)
  └─ al_pre_device_info / al_pre_restore (Rust FFI)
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
- **Merge base — no fetch** (deleted 2026-12-11): the engine NEVER
  reads the current file from the device. A mobilebackup2 Backup
  exchange has no selective-file request, so reading one small file
  made the device upload its whole backup set — and on a device test
  (2026-12-10) the daemon refused to start because free space
  (41 GB) was smaller than the data to back up (MBErrorDomain/105).
  The merge base comes from Swift instead: the app's locally saved
  backup copy of the file (captured by the Backup step), or a
  recorded "absent" state when the file does not exist on the device.
  `al_pre_fetch_file` is deleted entirely (Rust + header), so the
  fetch is unreachable by construction.
- **Restore** (`al_pre_restore`): the vendored crate's
  `restore_from_path` of the Swift-built sparse backup dir; the
  device asks for `<SourceIdentifier>/...` paths and the delegate
  serves them from the sparse dir (SourceIdentifier = the GUID in
  the sparse backup's Info.plist). The phone reboots (normal on
  iOS 26).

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
  flags 1 = file / 2 = directory. (Public format; verified against
  real backups in the past by the author of this engine's notes.)
  The `file` column is an NSKeyedArchiver MBFile blob
  (PREBackupBuilder.MBFileRecord); Status.plist
  (IsFullBackup=false, BackupState="new", SnapshotState="finished")
  and a Properties table are written too. Info.plist and
  Manifest.plist carry "SystemDomainsVersion": "24.0" (NSString)
  plus an empty Lockdown dict — the device rejects the restore
  with MBErrorDomain/205 without it (device test 2026-12-11).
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
- Restore options: `SystemFiles`, `ShouldReboot`, `DontCopy`,
  `PreserveSettings`, `RemoveItemsNotRestored` (must stay `false` for
  a sparse backup — a sparse backup must never wipe files it does not
  contain).

## 5. Open unknowns (to be settled by the first device test)

> 2026-12-11: the sparse-backup builder was replaced wholesale with
> the brief's engine (PartialRestoreEngine.swift): NSKeyedArchiver
> MBFile blobs (was: plain-dict binary plist), Status.plist,
> Properties table, "Last Backup Date" in Info.plist. Domains/paths
> were NOT changed — they stay the Nugget-verified ones
> (DatabaseDomain etc.); the brief's RootDomain for disabled.plist
> is flagged VERIFY in the brief itself. SystemDomainsVersion
> "24.0" + Lockdown {} were added to both plists (205 fix).
> The MBFile blob bytes are still unverified against a real
> device-authored entry (Get Backup File) — compare bytes, not
> just shape, if the next restore fails at file serving.

The old unknowns about the hand-rolled Swift client (Restore
request nesting, DownloadFiles request shape, TLS session upgrade,
tunnel endpoint) are settled by the rework: the vendored `idevice`
crate drives the DeviceLink protocol, and the Rust tunnel dials a
known fallback list. What is NOT settled — nothing on the RSD path
has run on a device yet:

1. **RSD pair-verify with the app's RemotePairing record.** The
   vendored crate's RPPairing path is the same code the full backup
   flow uses, but the partial calls (`al_pre_*`) have not run on a
   device. The first `al_pre_device_info` is the read-only proof.
2. **Merge-base coverage.** The Apply now depends on the Backup step
   capturing a real copy (or a proven-absent record) for every touched
   file. Unverified: whether the sandbox-escape grant covers /var/db
   and /var/Managed Preferences on iOS 27 — the next device test's
   backup-step outcome shows it. (2026-12-11 device test: the
   escape grant does NOT cover /var/db on the test phone, so
   capture records "unknown". Apply no longer refuses on
   "unknown" — it builds from empty, like the legacy engine
   and Nugget, and logs that the file is written fresh. Only
   a never-attempted Backup step refuses.)
3. **Sparse restore acceptance.** Whether the device accepts the
   crate's `restore_from_path` of a Swift-built sparse backup with
   the GUID remap, and reboots. The served-files guard (>0) is the
   Apply's confirmation.
4. **Directory rows in Manifest.db.** v1 writes directory rows with a
   trailing slash (`Library/WebClips/`). If the device rejects the
   manifest, the slash is the first thing to check.
5. **Info.plist `Version` "10.0".** The backup-format version the
   device expects on iOS 26; if the device rejects the backup, this is
   a candidate.

## 6. Safety rules (non-negotiable)

- Only unencrypted backups. Encrypted backups are refused.
- `RemoveItemsNotRestored` is always `false`.
- A plist feature never overwrites a file it has not read: a touched
  path with neither a saved copy nor an absence record aborts the Apply.
- UDID and serial number are never logged (only product type / iOS
  version / device name).
- No certificates are ever minted or required on this path; the
  pairing private key never leaves the Rust FFI and is never written
  to disk by the engine.
