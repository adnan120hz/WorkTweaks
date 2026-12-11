import Foundation
import SwiftUI
import Combine

// MARK: - Show Supervision Mode — partial-restore menu
//
// Mechanism (VERIFIED from Nugget source, leminlimez,
// AGPL-3.0):
//   BasicPlistTweak(FileLocation.springboard,
//   "SBShowSupervisionTextOnLockScreen") — default value
//   true, owner/group 501 — tweak_loader.py:261-264
//   (load_springboard, called for every version by
//   load_all_tweaks); basic_plist_locations.py:12;
//   ManagedPreferencesDomain,
//   mobile/com.apple.springboard.plist.
//   Nugget's UI label: "Show Supervision Text on Lock
//   Screen" (gui/pages/tools/springboard.py:24).
//   Like every BasicPlistTweak, Nugget writes a FRESH
//   plist with only the tweak key — it replaces the whole
//   on-device com.apple.springboard.plist. That is why the
//   original-state backup exists.
//
// Scope (user orders 2026-12-09):
//   * NO HIGH RISK label, NO 1x free limit, NO
//     premium-only — built as a normal feature.
//   * GATED by backups like Disable Thermal: (1) a
//     photo/video backup AND (2) a backup of the ORIGINAL
//     supervision state, so it can be disabled/reverted
//     later. Same version split as thermal: photo/video
//     backup required on iOS 27; original-state backup
//     required on iOS 26/27; iOS 17/18 open directly.
//     The split is the user's thermal rule, not a Nugget
//     version gate — load_springboard has no version
//     condition, so the mechanism does not contradict it.
//     Caveat on 17/18: without a saved original, a later
//     revert can only write a single-key plist
//     (key=false), losing other springboard entries —
//     the same fallback limitation as Enable Thermal.
//   * The iOS 27 all-caps warnings + restore-mode image
//     ARE shown: the risk is a property of partial restore
//     on iOS 27 (Nugget README:11), not of the tweak.
//     The HIGH RISK badge is NOT shown (not specified).

// MARK: - Show Supervision Mode menu

/// Normal feature: NO high-risk label, NO free-use limit,
/// NO premium gate (user order). Gated only by the photo/video
/// backup on iOS 27. The engine reads the current springboard
/// plist from the protective backup it pulls at Apply time, so
/// there is no Backup Supervision State box or gate any more.
struct ShowSupervisionModeView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = WSFeatureLockStore()

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge ThermalDIWarningCard carries.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Shows the supervision text on the Lock Screen."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("This only shows the supervision text. It does not put your iPhone into supervised mode."))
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
                    Text(wtLang.tr("After applying, restart your iPhone manually — a respring is not enough."))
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
                        // Fix round 3, item 25: the restore
                        // screen inside a Dynamic Island
                        // phone frame — the RestoreMode photo
                        // itself is a notch iPhone (see
                        // DynamicIslandPhoneFrame.swift).
                        // Displayed small (180pt wide, aspect
                        // kept) so the warning card stays
                        // compact — fix round 3 item 23.
                        RestoreModeInDynamicIslandFrame()
                            .frame(maxWidth: 180)
                            .frame(maxWidth: .infinity, alignment: .center)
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

            if WSFeatureLock.requiresPhotoBackup {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: lockStore.unlocked ? "lock.open.fill" : "lock.fill")
                                .foregroundStyle(lockStore.unlocked ? .green : .red)
                            Text(lockStore.unlocked
                                 ? wtLang.tr("Unlocked")
                                 : wtLang.tr("Show Supervision Mode is locked"))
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
            // design). The engine reads the springboard plist from
            // the protective backup it pulls at Apply time, so there
            // is no Backup Supervision State box or gate any more.
            WSPhotoBackupBoxView(lockStore: lockStore)

            WTSectionCard {
                // New engine (PartialRestore26): merges the
                // supervision key into the pulled springboard plist;
                // an absent file builds from empty (fresh file, only
                // this key).
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Show Supervision Mode",
                    makeWSFeature: { WSShowSupervisionFeature() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }
        }
        .navigationTitle(wtLang.tr("Show Supervision Mode"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }
}

// MARK: - Disable Supervision Mode menu

/// Mirrors Show Supervision Mode exactly: same lock
/// (photo/video on iOS 27), same iOS 17.0–27.3 developer
/// beta 1 support, same terms — NO high-risk label, NO
/// free-use limit, NO premium gate (user order). It
/// DELETES SBShowSupervisionTextOnLockScreen from the
/// current springboard plist — the engine reads the file
/// from the protective backup it pulls at Apply time, so
/// other springboard entries are preserved (merged, not
/// overwritten). No Nugget method line in the menu (the
/// credit + license stay in License & Credits).
/// The device does NOT reboot: after success the user
/// restarts manually, same as every other partial
/// restore in this app.
struct DisableSupervisionModeView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = WSFeatureLockStore()

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge ThermalDIWarningCard carries.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Hides the supervision text on the Lock Screen."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Removes the supervision text from the current springboard file. This only removes the displayed text — it does not unsupervise a phone that is truly supervised."))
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
                    Text(wtLang.tr("After applying, restart your iPhone manually — a respring is not enough."))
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
                        // Fix round 3, item 25: the restore
                        // screen inside a Dynamic Island
                        // phone frame — the RestoreMode photo
                        // itself is a notch iPhone (see
                        // DynamicIslandPhoneFrame.swift).
                        // Displayed small (180pt wide, aspect
                        // kept) so the warning card stays
                        // compact — fix round 3 item 23.
                        RestoreModeInDynamicIslandFrame()
                            .frame(maxWidth: 180)
                            .frame(maxWidth: .infinity, alignment: .center)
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

            if WSFeatureLock.requiresPhotoBackup {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: lockStore.unlocked ? "lock.open.fill" : "lock.fill")
                                .foregroundStyle(lockStore.unlocked ? .green : .red)
                            Text(lockStore.unlocked
                                 ? wtLang.tr("Unlocked")
                                 : wtLang.tr("Disable Supervision Mode is locked"))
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
            // design). The engine reads the springboard plist from
            // the protective backup it pulls at Apply time, so there
            // is no Backup Supervision State box or gate any more.
            WSPhotoBackupBoxView(lockStore: lockStore)

            WTSectionCard {
                // New engine (PartialRestore26): Disable Supervision
                // DELETES SBShowSupervisionTextOnLockScreen from the
                // pulled springboard plist — it no longer restores
                // saved bytes.
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Disable Supervision Mode",
                    makeWSFeature: { WSDeleteSupervisionFeature() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }
        }
        .navigationTitle(wtLang.tr("Disable Supervision Mode"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }
}
