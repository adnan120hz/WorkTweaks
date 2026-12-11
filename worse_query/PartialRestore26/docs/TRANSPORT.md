# Transport design — WSRestoreEngine

How this app talks to the phone's own MobileBackup2 service, what is
known, and what is not. This document is the source of truth for the
transport; code comments point here. Nothing in it is claimed from a
device test — see `DEVICE_TEST.md` for the evidence grades.

## 1. The problem

A partial restore needs two things the iOS sandbox does not hand out:

1. **A backup in MobileBackup format** (solved — the engine
   synthesizes one from nothing on both branches: a legacy MBDB
   backup (Manifest.mbdb + flat payloads), Status 2.4 /
   Manifest 9.1 / SystemDomainsVersion 20.0, no Manifest.db.
   There is NO device pull any more — removed by user order
   2026-12-11, after the pull's free-space gate misread
   the phone as having 0 MB free — and NO sqlite manifest: the
   iOS 27 flow is the WorkSlop package's MBDB method, not the
   reference engine's sqlite one).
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
  manifests itself (Status 2.4, Manifest 9.1,
  SystemDomainsVersion 20.0, the fixed 1336-byte BackupKeyBag)
  plus `Manifest.mbdb` and the payloads flat, named by fileID —
  the reference engine's forced branch ("Force Partial Restore"
  on iOS 27 = the ordinary iOS 26 partial restore, built from
  nothing). There is no protective pull any more: the user
  ordered partial restore only ("ambil partial restore nya aja
  yang bukan backup nya", 2026-12-11), and the pull's 5 GB
  free-space gate had just misread the phone as having 0 MB free
  (it measured a work directory that did not exist yet). A
  domain gate runs before any device work (banned
  CameraRoll/Media/Health, no AppDomain-*, whitelist of the four
  tweak domains) — a WorkTweaks addition, the reference engine
  has none. Honest risk, from the reference engine itself: it
  calls this forced branch "a diagnostic switch, not a fix" and
  "expected to fail at the restore step on a real iOS 27
  device" — the first device test settles it.
- **Payloads.** XML plists, built from empty. The daemon file
  is written WHOLE (all 104 allowed keys `false`, enabled groups
  `true`); the last-applied daemon selections are remembered
  locally so Disable Thermal and Disable OTA never silently
  undo each other. A delete writes the reference engine's reset
  null (a valid empty XML plist over the whole file, primary +
  mirror). Disable OTA is the reference engine's daemon group
  (four OTA daemons in `disabled.plist`) — the 7-key MobileAsset
  block is NOT in the reference engine and is gone. WebClip
  icons stay WorkSlop/Cowabunga Lite (no WebClip code exists in
  the reference engine).
- **Merge base — none.** Every feature builds from empty (fresh
  file, only its keys) and the Log says so plainly. There is no
  per-feature Backup step any more — the old Backup Thermal /
  Backup Supervision State / Backup OTA State boxes and gates are
  deleted; only the photo/video backup (iOS 27) remains.
- **Restore** (`al_pre_restore`): the vendored crate's
  `restore_from_path` of the synthesized backup dir; the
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

- MobileBackup format: Info.plist keys, legacy MBDB record layout
  (domain, filename, link, hash, key, mode, inode, user/group,
  mtime/atime/ctime, size, flags 4, 0 properties; header `mbdb`
  + `0x05 0x00`), fileID = SHA-1 of `domain + "-" + relativePath`,
  payloads flat by fileID. The host manifests carry Status
  Version **"2.4"**, Manifest Version **"9.1"**,
  SystemDomainsVersion **"20.0"** on BOTH branches — the
  package's iOS 27 method deliberately uses the iOS 26 numbers.
  (History: the old sqlite engine wrote Status "3.3" — correct
  for a sqlite manifest — and before it the brief engine wrote
  "10.0" and the device answered the 2026-12-11 test with
  MBErrorDomain/203 "Unsupported status version: 10.0", because
  "10.0" is the MANIFEST version, not the Status version.)
  Manifest.plist carries DataProtection true, the fixed
  1336-byte BackupKeyBag (omitting it is MBErrorDomain/205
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
  request for `<udid>/Status.plist`; on this branch it then reads
  `<udid>/Manifest.mbdb` and asks for each payload by its fileID.
  There is no `Manifest.db` on this branch — it is deleted, and
  the host must NOT serve one. The host pre-creates Status.plist,
  Manifest.plist, Info.plist and Manifest.mbdb before the restore.

## 5. Open unknowns (to be settled by the first device test)

1. **MBDB-on-27 acceptance.** Whether the device accepts a
   restore of a legacy MBDB backup on iOS 27 (Status 2.4 /
   Manifest 9.1 / SystemDomainsVersion 20.0). The reference
   engine calls this method "a diagnostic switch, not a fix" and
   "expected to fail at the restore step on a real iOS 27
   device". The first device test settles it; a rejection here
   will most likely read as MBErrorDomain/205 or a silent
   zero-files-served restore.
2. **MBDB row acceptance.** Whether the device accepts the
   synthesized rows (measured shape: mode 0o755|S_IFREG/S_IFDIR,
   owner 501 — DatabaseDomain 0 —, random 8-byte file inodes,
   SHA-1 hash, flags 4). If the restore fails while serving
   files, compare the rows against a real device-authored MBDB
   entry first.
3. **The iOS ≤26 MBDB branch.** Same synthesis, same question,
   on iOS 26 and below. Untested on any device.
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
