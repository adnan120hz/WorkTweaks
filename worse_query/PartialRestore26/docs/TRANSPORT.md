# Transport design — WSRestoreEngine

How this app talks to the phone's own MobileBackup2 service, what is
known, and what is not. This document is the source of truth for the
transport; code comments point here. Nothing in it is claimed from a
device test — see `DEVICE_TEST.md` for the evidence grades.

## 1. The problem

A partial restore needs two things the iOS sandbox does not hand out:

1. **A backup in MobileBackup format** (solved — the engine
   synthesizes one from nothing on both branches: a sqlite
   `Files` manifest on iOS 27, a legacy MBDB backup on iOS 26
   and below. There is NO device pull any more — removed by user
   order 2026-12-11, after the pull's free-space gate misread
   the phone as having 0 MB free).
2. **A channel to `com.apple.mobilebackup2` on the phone itself**
   (the hard part — this document).

## 2. The channel

The engine uses the same transport the full backup/restore flow
already uses — the WorkTweaks-owned Rust FFI
(`rust-core/src/backup.rs` + `rust-core/src/partial.rs`,
`al_pre_device_info` / `al_pre_restore`):

```
App (WSRestoreEngine, Swift)
  ├─ al_pre_device_info (Rust FFI) — lockdown identity, read-only
  └─ al_pre_restore (Rust FFI) — restore the synthesized backup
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
- **Synthesized backup (no pull).** The engine writes the host
  manifests itself (Status 3.3, Manifest 10.0, Info) plus an empty
  `Files` table, then injects only the feature's rows. There is no
  protective pull any more: the user ordered partial restore only
  ("ambil partial restore nya aja yang bukan backup nya",
  2026-12-11), and the pull's 5 GB free-space gate had just
  misread the phone as having 0 MB free (it measured a work
  directory that did not exist yet). Honest risk, carried from the
  reference engine: a synthesized sqlite manifest may be rejected
  on iOS 27 because the real Manifest.db carries the device's own
  domain registration — the first device test settles it.
- **Merge base — none.** Every feature builds from empty (fresh
  file, only its keys) and the Log says so plainly. There is no
  per-feature Backup step any more — the old Backup Thermal /
  Backup Supervision State / Backup OTA State boxes and gates are
  deleted; only the photo/video backup (iOS 27) remains.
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
  `RemoveItemsNotRestored` (must stay `false` — a synthesized
  backup must never wipe files it does not contain).
- The device's first DL message during a restore is a DownloadFiles
  request for `<udid>/Status.plist`; its second asks for
  `<udid>/Manifest.db`. The host pre-creates both (plus
  Manifest.plist and Info.plist) before the restore — a host that
  cannot serve them fails before a single payload is offered.

## 5. Open unknowns (to be settled by the first device test)

1. **Synthesized-manifest acceptance on iOS 27.** Whether the
   device accepts a restore of a backup synthesized from nothing
   (sqlite `Files` manifest with only the feature's rows). The
   reference engine warns a synthesized manifest is rejected
   because the real Manifest.db carries the device's own domain
   registration — the protective pull existed to get around that,
   and the user ordered it removed. The first device test settles
   it; a rejection here will most likely read as MBErrorDomain/205.
2. **Inject + restore acceptance.** Whether the device accepts the
   restore of the injected backup, and whether the MBFile blob
   bytes (measured shape, not yet compared against a real
   device-authored entry) serve correctly. If the restore fails
   while serving files, compare the blob bytes against Get Backup
   File first.
3. **The iOS ≤26 MBDB branch.** Whether the device accepts a
   synthesized MBDB backup (Manifest.mbdb + flat payloads) with no
   device pull. Untested on any device.
4. **RSD pair-verify with the app's RemotePairing record** on this
   path. The vendored crate's RPPairing path is the same code the
   full backup flow uses, but the restore has not run on a device.
   The first `al_pre_device_info` is the read-only proof.

## 6. Safety rules (non-negotiable)

- Only unencrypted backups. Encrypted backups are refused.
- `RemoveItemsNotRestored` is always `false`.
- A plist feature never overwrites a file it has not read: every
  feature builds from empty (fresh file, only its keys) and the
  Log says so.
- UDID and serial number are never logged (only product type / iOS
  version / device name).
- No certificates are ever minted or required on this path; the
  pairing private key never leaves the Rust FFI and is never written
  to disk by the engine.
