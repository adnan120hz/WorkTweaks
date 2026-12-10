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
| Lockdown handshake + probe | `code` | Needs Probe step below. |
| MobileBackup2 restore | `code` | Restore nesting is open unknown #1. |
| Current-file fetch | `code` | Open unknown #3; engine refuses to apply until it works. |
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
- [ ] A pairing plist is in the app's Documents folder
      (`pairing.plist`: HostID, SystemBUID, HostCertificate,
      HostPrivateKey, RootCertificate, RootPrivateKey — PEM strings).
- [ ] Install the v0.1.0 IPA from CI (unsigned — sign it with the
      test phone's usual method).

## Step 1 — Offline backup builder (no transport)

- [ ] Tap "Build Sparse Backup (Offline)".
- [ ] Expected: `OK sparse backup at .../sparse-test-disable-thermal`
      and a fileID listed. The expected fileID for
      `DatabaseDomain` + `com.apple.xpc.launchd/disabled.plist` is
      `876a63abe36aefe5888afe97a3d3fa5ff4786031`.
- [ ] Send the full Log if the fileID differs or the build fails.

## Step 2 — Lockdown probe (transport, read-only)

- [ ] Enter the tunnel host (e.g. `10.7.0.1`) and tap
      "Probe Lockdown (QueryType)".
- [ ] Expected: `OK lockdown: iPhoneXX,Y iOS 26.x (...) "..."`.
- [ ] If it fails: send the Log. This settles open unknowns #4 (TLS
      upgrade) and #7 (tunnel endpoint). Do NOT proceed to Apply
      until the probe works.

## Step 3 — Current-file fetch (read-only)

- [ ] (Harness step — added once Step 2 works.) Request the fetch of
      `ManagedPreferencesDomain / mobile/com.apple.springboard.plist`.
- [ ] Record: how long it took, how many messages arrived, and
      whether the file arrived. This settles open unknown #3.
- [ ] If the device streams a whole backup set, note the time and
      size — the fetch may need the old-manifest trick.

## Step 4 — Per-feature Apply (one at a time, in order)

Apply ONE feature, reboot, check the effect, then move to the next.
If any step fails, stop and send the Log — do not try the next feature
on a half-applied phone.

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
