import Foundation
import SwiftUI
import Combine

// MARK: - Disable OTA — partial-restore menu
//
// Mechanism (100% port from the reference engine — user order
// 2026-12-11; the reference engine's OTA is its Daemons-page
// group, NOT a MobileAsset redirect):
//   Daemon group "OTA" ("Disable OTA Update Services"):
//       labels: com.apple.mobile.softwareupdated,
//               com.apple.OTATaskingAgent,
//               com.apple.softwareupdateservicesd,
//               com.apple.mobile.NRDUpdated
//   Written into DatabaseDomain /
//   com.apple.xpc.launchd/disabled.plist as the whole daemon
//   dict (every allowed key false, the four OTA labels true),
//   owner 0/0. Disabling those daemons means the update
//   services never run, so no iOS update is ever offered.
//
//   REPLACED 2026-12-11: the 7-key MobileAsset block
//   (redirecting the update check to the tvOS 16 developer
//   seed) came from desktop Nugget (leminlimez, v5.2.0,
//   DisableOTAFile) and does NOT exist in the reference
//   engine. The user's order is a 100% port from the
//   reference engine, so the daemon group is what ships now.
//   If the 7-key block is wanted back, that is a deliberate
//   re-add, not a port fix.
//
// Scope (user orders, same terms as the other normal features):
//   * NO HIGH RISK label, NO 1x free limit, NO
//     premium-only — built as a normal feature.
//   * GATED only by the photo/video backup on iOS 27 (the
//     manual local backup — the partial restore itself
//     touches no media). There is no per-feature original-
//     state backup any more: the engine builds from empty,
//     and a later revert writes the daemon dict with the OTA
//     labels off (no Enable OTA menu ships yet).
//   * The iOS 27 all-caps warnings ARE shown: the risk
//     is a property of partial restore on iOS 27, not of
//     the tweak. The restore-mode photo is NOT shown in
//     this menu (fix round 7, item 3): it was the old bare
//     notch photo, and this menu shows only the
//     Before/After photos.
//     The HIGH RISK badge is NOT shown (not specified).

// MARK: - Disable OTA menu

/// Normal feature: NO high-risk label, NO free-use limit,
/// NO premium gate (user order). Gated only by the photo/video
/// backup on iOS 27. The engine writes the whole daemon dict
/// (OTA labels on, remembered thermal selection kept) — there
/// is no per-feature state backup any more. No method line in
/// the menu (the credit + license stay in License & Credits).
/// The device does NOT reboot: after success the user restarts
/// manually, same as every other partial restore in this app.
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
                    Text(wtLang.tr("The OTA update service daemons are disabled, so the iPhone never checks for updates. Your thermal setting is kept when this applies."))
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
                    Text(wtLang.tr("TURN OFF ENCRYPT BACKUP WITH ITUNES & TURN OFF FIND MY"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.yellow)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Only normal iPhones can use this feature"))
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
            // backup first (the manual local backup — the partial
            // restore itself touches no media).
            WSPhotoBackupBoxView(lockStore: lockStore)

            WTSectionCard {
                // New engine (PartialRestore26): writes the whole
                // daemon dict (OTA labels on, remembered thermal
                // kept); an absent file builds from empty.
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
