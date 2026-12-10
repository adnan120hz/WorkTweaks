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

## 2. The channel, as designed

```
App (this engine) ──TCP──► tunnel endpoint ──► lockdownd (:62078)
                                              └─ StartService ─► mobilebackup2
```

- **Framing** (`PREPlistSocket`): every message is a binary plist with
  a 4-byte big-endian length prefix. This framing is shared by lockdownd
  and mobilebackup2.
- **Lockdown** (`PRELockdownClient`): plaintext QueryType → GetValue
  (device identity) → StartSession (HostID + SystemBUID from the
  pairing record). If the reply sets `EnableSessionSSL`, the client
  opens a new mutual-TLS connection (pairing identity + root-cert trust,
  `PRETLSSession`) and repeats the handshake. Then StartService
  (`com.apple.mobilebackup2`) returns a port and `EnableServiceSSL`.
  Identity creation: iOS has no `SecIdentityCreateWithCertificate`, so
  the pairing cert + key are added to the app's keychain (labelled by
  HostID) and the identity is fetched back with `SecItemCopyMatching`;
  the identity is then bridged to the Network framework with
  `sec_identity_create`, and the verify block evaluates the device's
  certificate against the pairing root cert (via the `sec_trust_t` /
  `SecTrust` bridge).
- **MobileBackup2** (`PREMobileBackup2Client`): the client sends the
  Restore request, then the device drives: it asks for files
  (`DLMessageDownloadFiles`) and this engine answers each one with the
  blob from the sparse backup (`DLMessageUploadFiles`). Status and
  disconnect end the session; the phone reboots (normal on iOS 26).
- **Current-file read** (`PREMobileBackup2FileProvider`): before Apply,
  the engine asks mobilebackup2 for a backup and picks the needed files
  out of what the device uploads, so plist features merge into the real
  file. If the read fails, the engine REFUSES to apply (see §5).

## 3. How the app reaches lockdownd at all

An iOS app cannot open a socket to the phone's own lockdown service
from inside its sandbox. The endpoint must be a **tunnel interface**:

- **Option A (works today, no paid dev):** an external VPN app that
  presents a `utun` interface and routes the phone's own IP back to
  itself (e.g. Local Dev VPN, if still obtainable). The engine dials
  the tunnel gateway host (configurable `PREEndpoint`).
- **Option B (needs paid Apple Developer):** a built-in packet-tunnel
  NetworkExtension in this app. That requires the packet-tunnel
  entitlement, which only a paid Developer Program membership grants.
  This repo has NO extension target in v0.1.0 — it is a documented
  future step, not a hidden dependency.

`PREEndpoint` has no default host on purpose: the caller must say
where the tunnel is. There is no "just connect to localhost" path.

## 4. What is known (public protocol knowledge)

- MobileBackup format: Info.plist keys, Manifest.db schema
  (`Files(fileID, domain, relativePath, flags, file)`), fileID =
  SHA-1 of `domain + "-" + relativePath`, blob layout `xx/<fileID>`,
  flags 1 = file / 2 = directory. (Public format; verified against
  real backups in the past by the author of this engine's notes.)
- Lockdown messages: QueryType, GetValue, StartSession, StartService;
  StartSession reply carries `EnableSessionSSL` and `SessionID`.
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

1. **Restore request nesting.** Shape A (implemented): top-level
   `MessageName: "Restore"` with `TargetIdentifier`,
   `SourceIdentifier`, `RestoreOptions`. Shape B (alternative): a
   `DLMessageProcessMessage` wrapping the same fields. The device's
   reply decides; change only from the device log.
2. **DownloadFiles request shape.** The device may ask by domain+path,
   by fileID, or both. The client handles both; the log will show which
   one arrives.
3. **Current-file fetch (backup exchange).** The exact Backup request
   shape, and whether the device streams its whole backup set or just
   what is needed. The fetch is time-boxed (60 s default); if it does
   not deliver, the engine refuses to apply rather than guessing.
4. **TLS session upgrade.** Whether lockdownd accepts a fresh TLS
   connection with a repeated StartSession (implemented) vs. requiring
   an in-place upgrade of the plaintext connection (what
   libimobiledevice does). If the fresh connection is rejected, the
   client must be reworked to upgrade in place.
5. **Directory rows in Manifest.db.** v1 writes directory rows with a
   trailing slash (`Library/WebClips/`). If the device rejects the
   manifest, the slash is the first thing to check.
6. **Info.plist `Version` "10.0".** The backup-format version the
   device expects on iOS 26; if the device rejects the backup, this is
   a candidate.
7. **Tunnel endpoint on iOS 26.** The exact host the tunnel presents
   for lockdown (gateway IP vs. loopback). The harness's Probe step
   settles it.

## 6. Safety rules (non-negotiable)

- Only unencrypted backups. Encrypted backups are refused.
- `RemoveItemsNotRestored` is always `false`.
- A plist feature never overwrites a file it has not read: a failed
  current-file fetch aborts the Apply.
- UDID and serial number are never logged (only product type / iOS
  version / device name).
- The pairing private key never leaves the Security framework and is
  never written to disk by the engine.
