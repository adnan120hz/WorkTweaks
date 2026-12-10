# Device test checklist — PartialRestoreEngine

Test phone ONLY, on iOS 26. Never the main phone. Every step below
produces evidence; a feature is "device-proven" only when its row says
so. Until then its grade is code/CI — never present it as working.

## Evidence grades

| Grade | Meaning |
|---|---|
| `code` | Implemented, compiles. Nothing else. |
| `CI` | Built green on GitHub Actions. Still nothing else. |
| `device-proven` | Applied on a real iOS 26 phone, rebooted, effect checked. |

## Current grades (v0.1.0)

| Item | Grade | Note |
|---|---|---|
| Engine core (backup builder, fileIDs, Manifest.db) | `CI` | Logic validated against Python oracles locally; compiles on CI. |
| RSD device identity (`al_pre_device_info`) | `code` | Read-only lockdown GetValue over the RSD tunnel; needs Step 2 below. |
| MobileBackup2 restore (`al_pre_restore`) | `code` | Via the vendored `idevice` crate (same client as the full restore); needs Step 4. |
| Merge base (saved copy / absent / unreadable) | `code` | Fetch deleted 2026-12-11 after the 2026-12-10 device test failed it (MBErrorDomain/105). 2026-12-11: "unknown" no longer refuses — Apply builds from empty (fresh file, legacy/Nugget behavior) and logs it; only a never-attempted Backup step refuses. |
| 1. Disable Thermal | `code` | Payload logic done; needs Apply + reboot + check. |
| 2. Enable Thermal | `code` | Reverse of #1; needs Apply + reboot + check. |
| 3. Show supervision text | `code` | Needs Apply + reboot + Lock Screen check. |
| 4. Delete supervision text | `code` | Reverse of #3; needs Apply + reboot + check. |
| 5. iOS 18 Icon | `code` — BLOCKED on data | Mechanism done; mapping EMPTY (see below). |
| 6. Block OTA Updates | `code` | Needs Apply + reboot + Settings check. |
| Feature menus / UI | not built | Built LAST, only after device proof. |

## Step 0 — Preparation (test phone, iOS 26)

- [ ] Phone is a TEST phone on iOS 26 (not the main phone, not iOS 27).
- [ ] A tunnel is up (external VPN app presenting a `utun` interface).
- [ ] A pairing file is in the app's Documents folder — the iOS 17+
      RemotePairing record (identifier/private_key/public_key). That
      is all the RSD path needs: NO certificates, NO legacy pairing
      file, NO Strengthen step. (The old "export a legacy record"
      requirement was wrong and is deleted.)
- [ ] Install the v0.1.0 IPA from CI (unsigned — sign it with the
      test phone's usual method).

## Step 1 — Offline backup builder (no transport)

- [ ] Tap "Build Sparse Backup (Offline)".
- [ ] Expected: `OK sparse backup at .../sparse-test-disable-thermal`
      and a fileID listed. The expected fileID for
      `DatabaseDomain` + `com.apple.xpc.launchd/disabled.plist` is
      `876a63abe36aefe5888afe97a3d3fa5ff4786031`.
- [ ] Send the full Log if the fileID differs or the build fails.

## Step 2 — RSD device identity (transport, read-only)

- [ ] With the tunnel UP, run any Apply's first step (or the
      device-identity read): `al_pre_device_info` over RSD.
- [ ] Expected: the device identity in the Log
      (`iPhoneXX,Y iOS 26.x (...) "..."`), no host to enter, no TLS.
- [ ] If it fails with "the loopback VPN is off", the tunnel is down
      — connect the VPN app and retry. That message means the tunnel,
      never the pairing file.
- [ ] If it fails: send the Log. Do NOT proceed to Apply until the
      identity read works.

## Step 3 — Merge base (no fetch)

- [ ] Run the Backup step for the feature (e.g. Backup Thermal).
      Check the Log / backup metadata: a saved copy (`escape` /
      `fullBackup`), a proven-absent state, or "unknown" (state
      could not be read — the escape grant does not cover /var/db
      on the test phone). The engine never fetches from the device
      any more.
- [ ] If the backup records "unknown", Apply builds from empty and
      logs "state unreadable — no saved copy; feature builds from
      empty". Only a never-attempted Backup step refuses. Send the Log.

## Step 4 — Per-feature Apply (one at a time, in order)

Apply ONE feature, reboot, check the effect, then move to the next.
If any step fails, stop and send the Log — do not try the next feature
on a half-applied phone.

> 2026-12-11 device test (iPhone12,1 iOS 27.0.1, build 20c6b1a0):
> Apply reached the device and the device rejected the sparse backup
> with MBErrorDomain/205 "SystemDomainsVersion not an NSString" — the
> sparse Info.plist / Manifest.plist omitted SystemDomainsVersion,
> which real backups carry as a string. Fixed by adding
> "SystemDomainsVersion": "24.0" (Nugget uses "20.0"; the iOS-27 fork
> uses "24.0") plus an empty Lockdown dict to both plists, in the fresh
> builder and the legacy MinimalBackupBuilder. If the device still
> rejects, the next candidate value is "20.0".
>
> 2026-12-11 engine swap (user order): the whole sparse-backup
> builder was replaced with the brief's PartialRestoreEngine.swift
> design — NSKeyedArchiver MBFile blobs, Status.plist, Properties
> table. Domains/paths unchanged (Nugget-verified); SystemDomainsVersion
> fix kept. The MBFile blob bytes are still unverified vs a real
> device-authored entry — if the next restore fails while serving
> files, compare the blob bytes against Get Backup File first.

### 1. Disable Thermal
- [ ] Apply → phone reboots (expected on iOS 26).
- [ ] Check: thermal daemon is off. (How: the phone no longer
      throttles under sustained load; confirm via behaviour, not by
      assumption. Record what you observed.)
- [ ] Revert with feature 2 before testing anything else thermal.

### 2. Enable Thermal
- [ ] Apply → phone reboots.
- [ ] Check: thermal daemon is back on (throttling behaviour returns).
- [ ] Check: applying it a second time is a no-op (already on).

### 3. Show supervision text
- [ ] Apply → phone reboots.
- [ ] Check: supervision text appears on the Lock Screen.
- [ ] Confirm the label says "Show supervision text", never
      "Supervise this iPhone".

### 4. Delete supervision text
- [ ] Apply → phone reboots.
- [ ] Check: the supervision text is gone from the Lock Screen.
- [ ] Check: applying it a second time is a no-op.

### 5. iOS 18 Icon — BLOCKED on mapping
- [ ] DO NOT TEST yet. The 2.0 pack has no number→app mapping and
      its icons are 60×60 thumbnails. Before this feature can be
      tested, the mapping must be resolved: either visually identify
      the 203 thumbnails, or use the Beta pack (files named by bundle
      ID at 1024×1024) as the icon source. Then:
- [ ] Apply → phone reboots.
- [ ] Check: the new icons appear on the Home Screen; the originals
      are in the App Library / a folder.

### 6. Block OTA Updates
- [ ] Apply → phone reboots.
- [ ] Check: Settings → General → Software Update offers NO update
      (the check is redirected to the tvOS seed).
- [ ] Confirm the feature is labeled as a BLOCK, not a delay.

## Step 5 — Report back

For each feature: what you did, what the phone did, the full Log,
and a photo/video of the effect. The grade moves to `device-proven`
only on that evidence.
