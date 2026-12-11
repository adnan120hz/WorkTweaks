# Device test checklist — WSRestoreEngine

Test phone ONLY if possible. Every step below produces evidence; a
feature is "device-proven" only when its row says so. Until then its
grade is code/CI — never present it as working.

## Evidence grades

| Grade | Meaning |
|---|---|
| `code` | Implemented, compiles. Nothing else. |
| `CI` | Built green on GitHub Actions. Still nothing else. |
| `device-proven` | Applied on a real phone, manually restarted, effect checked. |

## Current grades

| Item | Grade | Note |
|---|---|---|
| Engine core (host manifests, MBFile blob, ManifestStore, injector, MBDB) | `CI` | Ported from the reference engine's measured shapes; compiles on CI. |
| RSD device identity (`al_pre_device_info`) | `device-proven` | Read-only lockdown GetValue over the RSD tunnel; proven on iPhone16,1 iOS 27.2, iPhone12,1 iOS 27.0.1 and iPhone14,7 iOS 27.0.1 (2026-12-11). |
| Protective pull (`al_protective_backup_start`) | REMOVED 2026-12-11 | User order: partial restore only, no backup pull. The Rust FFI still exists but is never called. |
| MBDB synthesis + domain gate | `code` | Needs Step 2 below. |
| MobileBackup2 restore (`al_pre_restore`) | `code` | Via the vendored `idevice` crate (same client as the full restore); needs Step 4. |
| 1. Disable Thermal | `code` | Payload logic done; needs Apply + manual restart + check. |
| 2. Enable Thermal | `code` | Reverse of #1; needs Apply + manual restart + check. |
| 3. Show supervision text | `code` | Needs Apply + manual restart + Lock Screen check. |
| 4. Delete supervision text | `code` | Reverse of #3; needs Apply + manual restart + check. |
| 5. iOS 18 Icon | `code` — BLOCKED on data | Mechanism done; mapping EMPTY (see below). |
| 6. Block OTA Updates | `code` | Needs Apply + manual restart + Settings check. |
| Feature menus / UI | done | Menus rewired to the new engine; photo box only (iOS 27). |

## History (why this engine exists)

- 2026-12-10: the fresh from-scratch engine's full-backup fetch
  failed with MBErrorDomain/105 (41 GB free vs a ~80 GB backup set).
- 2026-12-11: the fetch was deleted; the merge base came from the
  app's saved backup copy. Then the unknown-state contradiction
  (box said "Backup done", Apply refused) was fixed by building
  from empty on unreadable state.
- 2026-12-11: Apply reached the device and the device rejected the
  sparse backup with MBErrorDomain/205 "SystemDomainsVersion not an
  NSString" — fixed by adding SystemDomainsVersion "24.0" + Lockdown
  to both plists.
- 2026-12-11: the sparse builder was replaced wholesale with the
  brief's engine (NSKeyedArchiver MBFile blobs, Status.plist,
  Properties table). That build failed on device with
  MBErrorDomain/203 "Unsupported status version: 10.0" — Status.plist
  Version was "10.0" (the Manifest version), but the correct Status
  version is "3.3" on iOS 27 ("2.4" on iOS 26).
- 2026-12-11: the whole engine was replaced with the reference
  method (protective pull → prune → inject → restore; MBDB synthesis
  on iOS ≤26). The per-feature backup boxes and gates are deleted;
  the merge base comes from the pulled backup.
- 2026-12-11: the protective pull was REMOVED by user order
  ("ambil partial restore nya aja yang bukan backup nya"). The
  2b8b1227 build's Apply failed before any pull with "Not enough
  free space for the backup pull: 0 MB free, need at least 5 GB" —
  the free-space gate measured a work directory that did not exist
  yet, so it always read 0. The iOS 27 flow is now synthesized
  partial restore only (host manifests + empty Files table +
  inject + audit + restore, feature builds from empty). Open risk:
  the device may reject a synthesized sqlite manifest on iOS 27
  (the reference engine's domain-registration warning).
- 2026-12-11: the user sent the WorkSlop package
  (`WorkSlop-PartialRestore-Paket.zip`, 11 files): partial restore
  ONLY, no backup session — no AFC backup like Golden Nugget, no
  pull; the manual photo/video backup already exists separately.
  The engine was re-ported from the package (IOS27PartialRestore
  on iOS 27, PartialRestoreEngine on iOS ≤26): legacy MBDB backup
  synthesized from nothing, Status 2.4 / Manifest 9.1 /
  SystemDomainsVersion 20.0 on BOTH branches, flat payloads by
  fileID, Manifest.db removed, domain gate before any device
  work. The sqlite engine (WSMBFileBlob / WSManifestStore /
  WSTweakInjector) was deleted. The package's own file warns this
  MBDB-on-27 method is "a diagnostic switch, not a fix" and
  "expected to fail at the restore step on a real iOS 27 device".
- 2026-12-11: the user ordered a 100% port from the reference
  engine (5 steps: read the full repo, port 100% for the 6
  features, partial restore only, audit after build down to
  commas/dots/numbers/bytes, verify 2x) and to FORGET the
  WorkSlop package entirely. The port (Rust `d88a2e53` +
  Swift): restore options are now exactly the reference
  engine's two keys (sparse `to_plist`); payloads are XML
  plists; the daemon file is written whole (104 allowed keys,
  remembered selections merged); Enable Thermal writes the
  whole dict with thermal off (the old delete guard always
  threw); Delete Supervision writes the reset null (empty XML
  plist, primary + mirror); Disable OTA is the reference
  engine's daemon group — the 7-key MobileAsset block is gone
  (it is not in the reference engine); WebClip stays
  WorkSlop/Cowabunga Lite. The reference engine's own verdict
  on this forced branch is unchanged: expected to fail at the
  restore step on a real iOS 27 device.

## Step 0 — Preparation (test phone if possible)

- [ ] Phone is a TEST phone (not the main phone if one is available).
- [ ] A tunnel is up (external VPN app presenting a `utun` interface).
- [ ] A pairing file is in the app's Documents folder — the iOS 17+
      RemotePairing record (identifier/private_key/public_key). That
      is all the RSD path needs: NO certificates, NO legacy pairing
      file, NO Strengthen step.
- [ ] Phone UNLOCKED (Face ID / passcode) — a locked phone fails the
      exchange with MBErrorDomain/208.
- [ ] On iOS 27: Backup Photos & Videos done in the menu first (at
      least 1 photo or video saved).
- [ ] Install the IPA from CI (unsigned — sign it with the test
      phone's usual method).

## Step 1 — RSD device identity (transport, read-only)

- [ ] With the tunnel UP, run any Apply's first step:
      `al_pre_device_info` over RSD.
- [ ] Expected: the device identity in the Log
      (`iPhoneXX,Y iOS 27.x (...) "..."`), no host to enter, no TLS.
- [ ] If it fails with "the loopback VPN is off", the tunnel is down
      — connect the VPN app and retry. That message means the tunnel,
      never the pairing file.
- [ ] If it fails: send the Log. Do NOT proceed to Apply until the
      identity read works.

## Step 2 — MBDB synthesis + domain gate (no pull)

- [ ] Apply a feature (e.g. Show Supervision). The Log should show:
      `iOS 27: synthesizing an MBDB partial-restore backup (no device pull)`,
      then `MBDB backup: N row(s), M payload file(s)`.
- [ ] There must be NO "backup pull" line and NO free-space error —
      the pull is gone. If either appears, the build is stale.
- [ ] If the Log shows a domain refusal ("partial restore refuses
      ..."), the feature's payload is in a banned or unknown domain —
      stop and send the Log.

## Step 3 — Restore (in the Log)

- [ ] Expected: the restore runs, the device pulls the payload
      files (served > 0), and the Log ends with "restore finished —
      restart the iPhone manually".
- [ ] If the device serves 0 files or refuses: stop and send the
      Log — the MBDB-on-27 question is answered by this step.

## Step 4 — Per-feature Apply (one at a time, in order)

Apply ONE feature, restart MANUALLY (the phone does NOT reboot by
itself on this engine), check the effect, then move to the next.
If any step fails, stop and send the Log — do not try the next feature
on a half-applied phone.

### 1. Disable Thermal
- [ ] Apply → restart manually.
- [ ] Check: thermal daemon is off. (How: the phone no longer
      throttles under sustained load; confirm via behaviour, not by
      assumption. Record what you observed.)
- [ ] Revert with feature 2 before testing anything else thermal.

### 2. Enable Thermal
- [ ] Apply → restart manually.
- [ ] Check: thermal daemon is back on (throttling behaviour returns).
- [ ] Check: applying it a second time is a no-op (already on).

### 3. Show supervision text
- [ ] Apply → restart manually.
- [ ] Check: supervision text appears on the Lock Screen.
- [ ] Confirm the label says "Show supervision text", never
      "Supervise this iPhone".

### 4. Delete supervision text
- [ ] Apply → restart manually.
- [ ] Check: the supervision text is gone from the Lock Screen.
- [ ] Check: applying it a second time is a no-op.

### 5. iOS 18 Icon — BLOCKED on mapping
- [ ] DO NOT TEST yet. The 2.0 pack has no number→app mapping and
      its icons are 60×60 thumbnails. Before this feature can be
      tested, the mapping must be resolved: either visually identify
      the 203 thumbnails, or use the Beta pack (files named by bundle
      ID at 1024×1024) as the icon source. Then:
- [ ] Apply → restart manually.
- [ ] Check: the new icons appear on the Home Screen; the originals
      are in the App Library / a folder.

### 6. Block OTA Updates
- [ ] Apply → restart manually.
- [ ] Check: Settings → General → Software Update offers NO update
      (the check is redirected to the tvOS seed).
- [ ] Confirm the feature is labeled as a BLOCK, not a delay.

## Step 5 — Report back

For each feature: what you did, what the phone did, the full Log,
and a photo/video of the effect. The grade moves to `device-proven`
only on that evidence.
