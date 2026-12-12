import Foundation
import SwiftUI
import Combine

// MARK: - Daemons — partial-restore menu (v9.0)
//
// Mechanism (same daemon file as thermal / OTA): per-daemon
// toggles written into DatabaseDomain /
// com.apple.xpc.launchd/disabled.plist as the whole daemon
// dict (all 124 keys false — the 104 allowed keys plus the
// 20 Daemons extra labels — the selected daemons true, the
// remembered thermal and OTA selections merged in), owner
// 0/0. A daemon switched on here stops running in the
// background, so it stops using battery. 34 daemons in two
// categories (WSDaemonKeys.biggerSaving / safeSmallSaving).
//
// Quota (user decision 2026-12-12, mirroring Disable
// Thermal's shape — ThermalDIFreeUse):
//   * Safe list (15): the Apply overall is free 1 time,
//     then Plus +3 (4 total), Pro unlimited
//     (ThermalDIFreeUse.Action.daemons, recorded by the
//     apply section on success only).
//   * Bigger-saving list (19): NO free use. Plus gets 2
//     applies, Pro unlimited
//     (ThermalDIFreeUse.Action.daemonsBiggerSaving). Its
//     toggles are locked when the quota cannot be used, and
//     the counter is recorded by the engine only when an
//     apply actually changes the bigger-saving selection
//     (WSRestoreEngine) — safe-list-only applies never burn
//     it, and turning the whole list back off is free.
//
// Scope (same terms as Disable OTA): NO HIGH RISK badge.
// Gated by the photo/video backup on iOS 27 (the manual
// local backup — the partial restore itself touches no
// media). The iOS 27 all-caps warnings ARE shown: the risk
// is a property of partial restore on iOS 27, not of the
// tweak. No restore-mode photo in this menu. The device
// does NOT reboot: after success the user restarts
// manually, same as every other partial restore in this app.

/// Battery-saving daemon toggles. Toggle state starts from
/// the remembered selection (WSDaemonState.daemonsDisabled)
/// — what the last successful Apply wrote — so the switches
/// always show the device's current daemon state as this app
/// last set it.
struct DaemonsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = WSFeatureLockStore()
    @State private var disabled: Set<String> = WSDaemonState.daemonsDisabled

    /// True when the bigger-saving toggles may be changed:
    /// Pro (unlimited) or Plus within the 2-apply limit.
    /// One-line gate — Pro-only would be
    /// `SubscriptionStore.isPro` here.
    private var categoryAUnlocked: Bool {
        ThermalDIFreeUse.canUse(.daemonsBiggerSaving)
    }

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge, same as Disable OTA.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Disable background daemons to save battery — dozens of tweaks, one switch each."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("The daemons you switch on stop running in the background, so they stop using battery. Your thermal and OTA settings are kept when this applies."))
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
                                 : wtLang.tr("Daemons is locked"))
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

            categoryCard(
                header: wtLang.tr("Bigger battery saving"),
                labels: WSDaemonKeys.biggerSaving,
                locked: !categoryAUnlocked,
                lockCaption: categoryAUnlocked ? nil : wtLang.tr(
                    SubscriptionStore.isPlus
                        ? "Plus limit used — Pro is unlimited"
                        : "Plus/Pro subscribers only"))

            categoryCard(
                header: wtLang.tr("Safe — small saving"),
                labels: WSDaemonKeys.safeSmallSaving,
                locked: false,
                lockCaption: nil)

            WTSectionCard {
                // New engine (PartialRestore26): writes the whole
                // daemon dict (selected daemons on, remembered
                // thermal and OTA kept); an absent file builds
                // from empty. The .daemons quota (free 1, Plus
                // +3, Pro unlimited) is enforced and recorded by
                // the apply section, exactly like Disable Thermal.
                PartialRestoreApplySection(
                    feature: .daemons,
                    alertTitleKey: "Daemons",
                    makeWSFeature: { WSDaemonsFeature(disabledLabels: disabled) }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }
        }
        .navigationTitle(wtLang.tr("Daemons"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }

    // MARK: Rows

    /// One category of daemon toggles. `locked` disables every
    /// toggle in the card (the bigger-saving list for
    /// non-subscribers and Plus users out of applies) — the
    /// switches still show the remembered state, they just
    /// cannot be changed.
    private func categoryCard(header: String, labels: [String],
                              locked: Bool, lockCaption: String?) -> some View {
        WTSectionCard(header: header) {
            VStack(alignment: .leading, spacing: 0) {
                if let lockCaption {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                        Text(lockCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    Divider().padding(.leading, 14)
                }
                ForEach(Array(labels.enumerated()), id: \.element) { index, label in
                    Toggle(isOn: binding(for: label)) {
                        Text(shortName(label))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .disabled(locked)
                    if index < labels.count - 1 {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
    }

    private func binding(for label: String) -> Binding<Bool> {
        Binding(
            get: { disabled.contains(label) },
            set: { on in
                if on {
                    disabled.insert(label)
                } else {
                    disabled.remove(label)
                }
            })
    }

    /// "com.apple.photoanalysisd" → "photoanalysisd".
    private func shortName(_ label: String) -> String {
        label.hasPrefix("com.apple.")
            ? String(label.dropFirst("com.apple.".count))
            : label
    }
}
