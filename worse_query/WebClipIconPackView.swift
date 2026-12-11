import SwiftUI

// MARK: - iOS 18 icon pack menu (WebClip, partial restore)
//
// SUBSCRIPTION-ONLY, no free use (user order 2026-12-09):
// Plus gets 3 applies, Pro unlimited — see
// SubscriptionStore.canUseIconPack. The gate is enforced
// in two places, per PATCHES-C §3: the menu shows a
// locked state with a Get Subscriptions prompt while the
// user has no icon quota left, AND the Apply button itself
// refuses to run without quota. A successful apply
// consumes one use; failures never do.
//
// Mechanism: WebClip bookmarks via partial restore, verified
// from Cowabunga Lite source (leminlimez, GPL-3.0) — see
// WebClipIconPack.swift and WEBCLIP-RESEARCH.md. The menu
// applies a USER-SELECTED SUBSET of the 35 apps, not
// all-or-nothing. The two Cowabunga toggles are exposed:
// "Hide Display Names" (Title "") and "As App Clips"
// (IsAppClip).
//
// Removal: NOT built and NOT offered here. Whether a
// restore removes stale WebClips is NOT VERIFIED (research
// §9.4) — the menu says so honestly instead of shipping a
// remove button that guesses at deletion behaviour.
//
// iOS 27 warnings: the same all-caps warnings as the
// Thermal menus are shown, because the risk belongs to
// partial restore on iOS 27, not to the icons. The
// restore-mode image is NOT shown in this menu (fix
// round 7, item 4): it shows only the Before/After
// photos. There are NO photo/thermal backup lock boxes
// for this feature — none were ordered; the warnings
// stand on their own. The HIGH RISK label is shown for
// the same reason (partial restore on iOS 27 can wipe
// data — Nugget README).
//
// BLOCKED — device test required before shipping (see
// BUILD-NOTES-WEBCLIP.md): the WebClip mechanism is
// unverified on iOS 26/27, and post-restore refresh
// (respring/reboot) is unknown from source. Test phone only.

// MARK: - Shared warning + credit card

/// Credit (catwithabaloon icons + Cowabunga Lite method,
/// both GPL-3.0), iOS support, partial-restore + Find My
/// caveats, and the iOS 27 block (both all-caps warnings).
/// Mirrors ThermalDIWarningCard's iOS 27 block exactly —
/// same keys, minus the image (fix round 7, item 4) —
/// but with this feature's own credits, NOT Nugget's.
struct IconPackWarningCard: View {
    @EnvironmentObject private var wtLang: WTLangStore

    private var isIOS27: Bool { ThermalDILock.iosMajor == 27 }

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(wtLang.tr("HIGH RISK"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.red)
                }
                Text(wtLang.tr("Method by Cowabunga Lite (leminlimez) — GPL-3.0"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Icons by catwithabaloon — GPL-3.0"))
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
                Text(wtLang.tr("After applying, restart your iPhone manually — a respring is not enough."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if isIOS27 {
                    Divider()
                    Text(wtLang.tr("IOS 27 WILL DELETE YOUR PHOTOS AND VIDEOS. MAKE SURE YOU HAVE BACKED UP IN THE BACKUP PHOTOS AND VIDEOS MENU."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("ON IOS 27 YOUR IPHONE WILL ENTER A GREY LOCK SCREEN. SWIPE UP, ENTER YOUR PASSCODE, AND YOUR IPHONE WILL ENTER RESTORE MODE AS SHOWN IN THE PICTURE."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    // Fix round 7, item 4: NO restore-mode
                    // photo in this menu — it shows only
                    // the Before/After photos above. The
                    // warnings above stay.
                } else {
                    Divider()
                    Text(wtLang.tr("No photo or video backup is needed for this feature."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

// MARK: - Subscription lock card

/// Shown while the user cannot use the icon pack: either
/// not subscribed at all, or a Plus subscriber who spent
/// all 3 icon uses. The message says which. GetSubscriptionsView
/// opens the subscriptions sheet.
struct IconPackPremiumLockCard: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var showSubscriptions = false

    /// Lock message: the quota-spent line for a subscribed
    /// user, the subscribers-only line for everyone else.
    /// (IconPackCredit.premiumOnlyMessage still says
    /// "Premium only" — stale since Premium was replaced
    /// by Plus/Pro — so this card uses its own key now.
    /// That constant lives in IconPackCredit.swift, which
    /// this worker may not edit.)
    private var lockMessageKey: String {
        SubscriptionStore.hasSubscription
            ? "You have used all your iOS 18 Icon uses. Upgrade to Pro for unlimited use."
            : "The iOS 18 icon pack is for subscribers only — there is no free use."
    }

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                    Text(wtLang.tr("Locked"))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(wtLang.tr(lockMessageKey))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Button(wtLang.tr("Get Subscriptions")) {
                    SoundEffects.playTap()
                    showSubscriptions = true
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(paywall: true)
                .environmentObject(wtLang)
        }
    }
}

// MARK: - Apply section (partial restore run)

/// Transport gate, Apply button with confirmation,
/// progress, and result. Subscription-gated at the button
/// (defense in depth — the menu already hides this
/// section while locked). A successful restore consumes
/// one icon use (Plus 3x, Pro unlimited); failures never do.
struct IconPackApplySection: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let selectedApps: [IconPackApp]
    let hideDisplayNames: Bool
    let asAppClips: Bool
    @State private var transport = TransportGate.check()
    @State private var showConfirm = false
    @State private var isRunning = false
    @State private var progressText: String?
    @State private var resultMessage: String?
    @State private var resultIsError = false

    private var canApply: Bool {
        SubscriptionStore.canUseIconPack && !selectedApps.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !transport.isReady {
                TransportGateCard(status: transport) {
                    transport = TransportGate.check()
                }
            }

            Button(wtLang.tr("Apply")) {
                SoundEffects.playTap()
                showConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunning || !transport.isReady || !canApply)

            if isRunning {
                ProgressView()
                if let progressText {
                    Text(progressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let resultMessage {
                Text(resultMessage)
                    .font(.caption)
                    .foregroundStyle(resultIsError ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert(wtLang.tr("HIGH RISK"), isPresented: $showConfirm) {
            Button(wtLang.tr("Cancel"), role: .cancel) {}
            Button(wtLang.tr("Apply"), role: .destructive) { runRestore() }
        } message: {
            Text(wtLang.tr("This feature uses a partial restore. Your iPhone needs a pairing file and a VPN tunnel (from your VPN app)."))
        }
    }

    private func runRestore() {
        guard !isRunning else { return }
        // Subscription gate at the action entry point
        // (PATCHES-C §3 rule): the button is disabled
        // without quota, but the check lives here too, not
        // only in the UI. No free use: Plus gets 3 applies,
        // Pro unlimited — see SubscriptionStore.
        guard SubscriptionStore.canUseIconPack else {
            resultIsError = true
            resultMessage = wtLang.tr(SubscriptionStore.hasSubscription
                ? "You have used all your iOS 18 Icon uses. Upgrade to Pro for unlimited use."
                : "The iOS 18 icon pack is for subscribers only — there is no free use.")
            return
        }
        // New engine (PartialRestore26): no UDID resolution —
        // the engine reads the device identity from lockdown itself.
        // The mappings come from the bundled Beta-pack assets (see
        // WSWebClipRestoreRunner) — the 2.0 pack has no mapping.
        isRunning = true
        resultMessage = nil
        progressText = wtLang.tr("Restoring…")
        let apps = selectedApps
        let hideNames = hideDisplayNames
        let appClips = asAppClips
        DispatchQueue.global(qos: .userInitiated).async {
            let result = WSWebClipRestoreRunner.run(
                apps: apps,
                hideDisplayNames: hideNames,
                asAppClips: appClips,
                progress: { _, _, filesDone, stage in
                    Task { @MainActor in
                        progressText = stage.isEmpty
                            ? wtLang.tr("Restoring…")
                            : "\(wtLang.tr("Restoring…")) \(stage) (\(filesDone))"
                    }
                },
                log: { line in
                    print("[IconPack] restore: \(line)")
                }
            )
            Task { @MainActor in
                isRunning = false
                progressText = nil
                switch result {
                case .success:
                    // A successful apply consumes one icon
                    // use (Plus 3x, Pro unlimited, no free
                    // use). Failures never consume anything.
                    SubscriptionStore.recordIconPackSuccess()
                    resultIsError = false
                    resultMessage = wtLang.tr("Your iPhone will restart after the restore. Restart it manually.")
                case .failure(let error):
                    resultIsError = true
                    switch error {
                    case .message(let message): resultMessage = message
                    }
                }
            }
        }
    }
}

// MARK: - iOS 18 icon pack menu

/// Subscription-only menu: Before/After photos, the app list
/// with per-app iOS 18 icon previews and selection, the
/// two Cowabunga toggles, and Apply via partial restore.
/// Users without icon quota left see the description, the
/// Before/After photos and the lock card — the list and
/// Apply stay hidden until they subscribe or upgrade.
struct IconPackView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Active tier, observed so the menu unlocks the moment
    /// a code redeems in the sheet. The gate reads the tier
    /// (not a separate bool) so Plus quota and Pro
    /// unlimited stay in one place: SubscriptionStore.
    @AppStorage("wt.subscriptionTier") private var subscriptionTierRaw = ""
    @AppStorage("wt.iconPackUseCount") private var iconPackUseCount = 0

    /// Live icon quota for this install (reads the observed
    /// @AppStorage values, so the menu refreshes when the
    /// tier or the count changes).
    private var canUseIconPack: Bool {
        let tier = SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none
        if tier == .pro { return true }
        if tier == .plus { return iconPackUseCount < SubscriptionStore.plusIconPackUses }
        return false
    }

    /// Selected bundle IDs. Default: all 35 — the user
    /// deselects the apps they do not want themed.
    @State private var selectedIDs: Set<String> = Set(IconPackAssets.all.map(\.bundleID))
    @State private var hideDisplayNames = false
    @State private var asAppClips = false

    private var selectedApps: [IconPackApp] {
        IconPackAssets.all.filter { selectedIDs.contains($0.bundleID) }
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr(IconPackCredit.menuDescription))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr(IconPackCredit.provenanceNote))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            WTSectionCard {
                IconPackBeforeAfterView()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            IconPackWarningCard()

            if !canUseIconPack {
                IconPackPremiumLockCard()
            } else {
                // Cowabunga toggles.
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 0) {
                        Toggle(wtLang.tr("Hide Display Names"), isOn: $hideDisplayNames)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        Divider().padding(.leading, 14)
                        Toggle(wtLang.tr("As App Clips"), isOn: $asAppClips)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        Text(wtLang.tr("As App Clips marks the bookmarks as App Clips instead of WebClips."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                }

                // App list with selection + icon previews.
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(wtLang.tr("Select the apps to theme."))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Text(wtLang.tr("%d selected", selectedIDs.count))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        Divider().padding(.leading, 14)
                        HStack(spacing: 12) {
                            Button(wtLang.tr("Select all")) {
                                SoundEffects.playTap()
                                selectedIDs = Set(IconPackAssets.all.map(\.bundleID))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                            Button(wtLang.tr("Deselect all")) {
                                SoundEffects.playTap()
                                selectedIDs = []
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                            Spacer(minLength: 0)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        ForEach(IconPackAssets.all) { app in
                            appRow(app)
                            if app.bundleID != IconPackAssets.all.last?.bundleID {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                }

                // Removal is NOT offered: unverified (research §9.4).
                WTSectionCard {
                    Text(wtLang.tr("Removing the themed icons is not available yet — it needs a device test first."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }

                WTSectionCard {
                    IconPackApplySection(
                        selectedApps: selectedApps,
                        hideDisplayNames: hideDisplayNames,
                        asAppClips: asAppClips
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .navigationTitle(wtLang.tr("iOS 18 Icon Pack"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func appRow(_ app: IconPackApp) -> some View {
        Button {
            SoundEffects.playTap()
            if selectedIDs.contains(app.bundleID) {
                selectedIDs.remove(app.bundleID)
            } else {
                selectedIDs.insert(app.bundleID)
            }
        } label: {
            HStack(spacing: 10) {
                // The iOS 18 icon preview. If an imageset is
                // ever missing, the row shows a plain app
                // placeholder — never a faked icon.
                if UIImage(named: app.imagesetName) != nil {
                    Image(app.imagesetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: "app.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .foregroundStyle(.secondary)
                }
                Text(app.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: selectedIDs.contains(app.bundleID) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selectedIDs.contains(app.bundleID) ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
