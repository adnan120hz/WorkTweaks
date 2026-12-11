import Foundation
import SwiftUI
import Combine

// MARK: - Disable OTA — partial-restore menu
//
// Mechanism (VERIFIED from Nugget source, leminlimez,
// AGPL-3.0 — Nugget v5.2.0, commit 26e0c50, fresh clone
// ~/workspace/nugget-verify/, verified 2026-12-10):
//   TweakID.DisableOTAFile: AdvancedPlistTweak(
//       FileLocation.ota, { ...7 keys... }, is_risky=True)
//       — tweak_loader.py:425-437 (load_risky, called for
//       every version by load_all_tweaks).
//   FileLocation.ota =
//       "/var/Managed Preferences/mobile/com.apple.MobileAsset.plist"
//       — basic_plist_locations.py:31.
//   device_manager.py get_domain_for_path maps
//       "/var/Managed Preferences/" ->
//       "ManagedPreferencesDomain", relative path
//       "mobile/com.apple.MobileAsset.plist"
//       (device_manager.py:504).
//   AdvancedPlistTweak defaults owner/group 501
//       (tweak_classes.py:69-77), and its apply_tweak
//       builds a FRESH plist with only the tweak keys
//       (tweak_classes.py:83-90) — it replaces the whole
//       on-device com.apple.MobileAsset.plist. That is why
//       the original-state backup exists.
//   Nugget's UI: the "Disable OTA" checkbox on the Risky
//       page (gui/pages/tools/risky.py:13, 24-25).
//   The 7 keys, verbatim:
//       "MobileAssetServerURL-com.apple.MobileAsset.MobileSoftwareUpdate.UpdateBrain":
//           "https://mesu.apple.com/assets/tvOS16DeveloperSeed"
//       "MobileAssetSUAllowOSVersionChange": false
//       "MobileAssetSUAllowSameVersionFullReplacement": false
//       "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdate":
//           "https://mesu.apple.com/assets/tvOS16DeveloperSeed"
//       "MobileAssetServerURL-com.apple.MobileAsset.RecoveryOSUpdateBrain":
//           "https://mesu.apple.com/assets/tvOS16DeveloperSeed"
//       "MobileAssetServerURL-com.apple.MobileAsset.SoftwareUpdate":
//           "https://mesu.apple.com/assets/tvOS16DeveloperSeed"
//       "MobileAssetAssetAudience":
//           "65254ac3-f331-4c19-8559-cbe22f5bc1a6"
//   The update-server URLs are pointed at the tvOS 16
//   developer seed and OS version changes are disallowed,
//   so the iPhone is offered no iOS update.
//
//   NOT the Daemons-page OTA toggle: Daemon.OTA
//   (daemons_tweak.py:5-10) disables four OTA daemons
//   (com.apple.mobile.softwareupdated,
//   com.apple.OTATaskingAgent,
//   com.apple.softwareupdateservicesd,
//   com.apple.mobile.NRDUpdated) in disabled.plist — a
//   different mechanism. The "Disable OTA" checkbox is
//   DisableOTAFile above, and that is what is built here.
//
//   Nugget marks this tweak is_risky=True: it only
//   applies when risky tweaks are allowed
//   (tweak_classes.py:83-85). WorkTweaks has no risky
//   gate; this menu ships on the same terms as Show
//   Supervision Mode (no HIGH RISK badge specified,
//   no free-use limit, no premium gate — user order).
//   Flagged for the coordinator: if a HIGH RISK badge is
//   wanted for it later, that is builder A's call.
//
// Scope (user orders 2026-12-10, same terms as Show
// Supervision Mode):
//   * NO HIGH RISK label, NO 1x free limit, NO
//     premium-only — built as a normal feature.
//   * GATED by backups like Disable Thermal: (1) a
//     photo/video backup AND (2) a backup of the ORIGINAL
//     OTA state, so it can be reverted later. Same version
//     split as thermal: photo/video backup required on
//     iOS 27; original-state backup required on iOS 26/27;
//     iOS 17/18 open directly. The split is the user's
//     thermal rule, not a Nugget version gate — load_risky
//     has no version condition, so the mechanism does not
//     contradict it.
//     Caveat on 17/18: without a saved original, a later
//     revert can only write an empty plist (no override
//     keys), losing other MobileAsset entries — the same
//     fallback limitation as Enable Thermal.
//   * The iOS 27 all-caps warnings ARE shown: the risk
//     is a property of partial restore on iOS 27 (Nugget
//     README:11), not of the tweak. The restore-mode
//     photo is NOT shown in this menu (fix round 7,
//     item 3): it was the old bare notch photo, and this
//     menu shows only the Before/After photos.
//     The HIGH RISK badge is NOT shown (not specified).
//   * No "Enable OTA" revert menu ships in this round:
//     a future revert menu can restore the saved state
//     via the legacy target.

// MARK: - Disable OTA menu

/// Normal feature: NO high-risk label, NO free-use limit,
/// NO premium gate (user order). Gated only by the photo/video
/// backup on iOS 27. The engine reads the current MobileAsset
/// plist from the protective backup it pulls at Apply time, so
/// there is no Backup OTA State box or gate any more. No Nugget
/// method line in the menu (the credit + license stay in License &
/// Credits). The device does NOT reboot: after success the
/// user restarts manually, same as every other partial
/// restore in this app.
struct DisableOTAView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = WSFeatureLockStore()

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge ThermalDIWarningCard carries.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Stops your iPhone from finding and downloading new iOS software updates."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("The 7 update-check keys are merged into your current software-update file, so your other settings in it are kept."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Supports iOS 17.0 to iOS 27.3 developer beta 1."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("This feature uses a partial restore. Your iPhone needs a pairing file and a VPN tunnel (from your VPN app)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Find My must be turned off to use this feature."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if ThermalDILock.iosMajor == 27 {
                        Divider()
                        Text(wtLang.tr("IOS 27 WILL DELETE YOUR PHOTOS AND VIDEOS. MAKE SURE YOU HAVE BACKED UP IN THE BACKUP PHOTOS AND VIDEOS MENU."))
                            .font(.subheadline.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("ON IOS 27 YOUR IPHONE WILL ENTER A GREY LOCK SCREEN. SWIPE UP, ENTER YOUR PASSCODE, AND YOUR IPHONE WILL ENTER RESTORE MODE AS SHOWN IN THE PICTURE."))
                            .font(.subheadline.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        // Fix round 7, item 3: NO restore-mode
                        // photo in this menu — it showed the
                        // old bare notch photo, and this menu
                        // shows only the Before/After photos
                        // below. The warnings above stay.
                    } else {
                        Divider()
                        Text(wtLang.tr("On iOS 17, iOS 18 and iOS 26 you do not need to back up your photos and videos."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("Photo backup is only required on iOS 27."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            // Fix round 3 integration: Before/After
            // (builder F) — below the description, above
            // the lock / action rows. The Before photo
            // already shows a real Dynamic Island pill,
            // so its slot opts out of the drawn pill;
            // the After asset is a bare screenshot, so
            // its slot keeps the drawn pill (see
            // DisableOTABeforeAfterView.swift).
            DisableOTABeforeAfterView()

            if WSFeatureLock.requiresPhotoBackup {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: lockStore.unlocked ? "lock.open.fill" : "lock.fill")
                                .foregroundStyle(lockStore.unlocked ? .green : .red)
                            Text(lockStore.unlocked
                                 ? wtLang.tr("Unlocked")
                                 : wtLang.tr("Disable OTA is locked"))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            // The photo box shows on iOS 27: Apply needs a photo/video
            // backup first (the protective pull excludes media by
            // design). The engine reads the MobileAsset plist from
            // the protective backup it pulls at Apply time, so there
            // is no Backup OTA State box or gate any more.
            WSPhotoBackupBoxView(lockStore: lockStore)

            WTSectionCard {
                // New engine (PartialRestore26): merges the 7 OTA
                // keys into the pulled MobileAsset plist; an absent
                // file builds from empty (fresh file, only those keys).
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Disable OTA",
                    makeWSFeature: { WSBlockOTAFeature() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }
        }
        .navigationTitle(wtLang.tr("Disable OTA"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }
}
