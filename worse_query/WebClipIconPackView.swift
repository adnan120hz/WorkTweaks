import SwiftUI

// MARK: - iOS 18 icon pack menu (WebClip, partial restore)
//
// PREMIUM-ONLY, no free use (user order 2026-12-09). The gate
// is enforced in two places, per PATCHES-C §3: the menu shows
// a locked state with a Get Subscriptions prompt while the
// user is not Premium, AND the Apply button itself refuses
// to run without Premium. There is no free-use counter for
// this feature — nothing to count, nothing to spend.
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
// iOS 27 warnings: the same all-caps warnings + restore-mode
// image as the Thermal menus are shown, because the risk
// belongs to partial restore on iOS 27, not to the icons.
// There are NO photo/thermal backup lock boxes for this
// feature — none were ordered; the warnings stand on their
// own. The HIGH RISK label is shown for the same reason
// (partial restore on iOS 27 can wipe data — Nugget README).
//
// BLOCKED — device test required before shipping (see
// BUILD-NOTES-WEBCLIP.md): the WebClip mechanism is
// unverified on iOS 26/27, and post-restore refresh
// (respring/reboot) is unknown from source. Test phone only.

// MARK: - Shared warning + credit card

/// Credit (catwithabaloon icons + Cowabunga Lite method,
/// both GPL-3.0), iOS support, partial-restore + Find My
/// caveats, and the iOS 27 block (both all-caps warnings +
/// the RestoreMode image). Mirrors ThermalDIWarningCard's
/// iOS 27 block exactly — same keys, same image — but with
/// this feature's own credits, NOT Nugget's.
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
                Text(wtLang.tr("This feature uses a partial restore. Your iPhone needs a pairing file and Local Dev VPN."))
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

                if isIOS27 {
                    Divider()
                    Text(wtLang.tr("IOS 27 WILL DELETE YOUR PHOTOS AND VIDEOS. MAKE SURE YOU HAVE BACKED UP IN THE BACKUP PHOTOS AND VIDEOS MENU."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("ON IOS 27 YOUR IPHONE WILL ENTER A GREY LOCK SCREEN. SWIPE UP, ENTER YOUR PASSCODE, AND YOUR IPHONE WILL ENTER RESTORE MODE AS SHOWN IN THE PICTURE."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    // Fix round 3, item 25: the restore screen
                    // inside a Dynamic Island phone frame —
                    // the RestoreMode photo itself is a notch
                    // iPhone, so its screen is cropped out of
                    // the photo and shown under a Dynamic
                    // Island pill (see
                    // DynamicIslandPhoneFrame.swift).
                    // Displayed small (180pt wide, aspect
                    // kept) so the warning card stays
                    // compact — fix round 3 item 23.
                    RestoreModeInDynamicIslandFrame()
                        .frame(maxWidth: 180)
                        .frame(maxWidth: .infinity, alignment: .center)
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

// MARK: - Premium lock card

/// Shown while the user is not Premium: the premium-only
/// message + a button that opens Get Subscriptions.
/// GetSubscriptionsView has no paywallMessageKey parameter
/// yet (PATCHES-C §1b is a spec, not applied code), so the
/// sheet opens with paywall: true only.
struct IconPackPremiumLockCard: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var showSubscriptions = false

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
                // NOTE: the literal below is the premium-lock key
                // from BUILD-NOTES-ICONPACK.md §6. IconPackCredit
                // has no premiumOnlyMessage constant yet — when
                // the integrator adds one there, switch this
                // line to wtLang.tr(IconPackCredit.premiumOnlyMessage).
                Text(wtLang.tr(IconPackCredit.premiumOnlyMessage))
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
/// progress, and result. Premium-gated at the button
/// (defense in depth — the menu already hides this
/// section while locked). No free-use counter: this
/// feature is Premium-only, so a successful restore
/// consumes nothing.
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
        PremiumStore.isPremium && !selectedApps.isEmpty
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
            Text(wtLang.tr("This feature uses a partial restore. Your iPhone needs a pairing file and Local Dev VPN."))
        }
    }

    private func runRestore() {
        guard !isRunning else { return }
        // Premium gate at the action entry point (PATCHES-C
        // §3 rule): the button is disabled without Premium,
        // but the check lives here too, not only in the UI.
        guard PremiumStore.isPremium else {
            resultIsError = true
            resultMessage = wtLang.tr(IconPackCredit.premiumOnlyMessage)
            return
        }
        // UDID first, on the main thread: resolving it
        // reads @MainActor FullBackupManager, so it must
        // not happen on the background queue below.
        let udid: String
        switch PartialRestoreUDID.resolve() {
        case .success(let value): udid = value
        case .failure(let error):
            resultIsError = true
            resultMessage = error.message
            return
        }
        isRunning = true
        resultMessage = nil
        progressText = wtLang.tr("Restoring…")
        let apps = selectedApps
        let hideNames = hideDisplayNames
        let appClips = asAppClips
        let pairingPath = PairingController.pairingFilePath()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = WebClipRestoreRunner.run(
                apps: apps,
                hideDisplayNames: hideNames,
                asAppClips: appClips,
                udid: udid,
                pairingPath: pairingPath,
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

/// Premium-only menu: Before/After photos, the app list
/// with per-app iOS 18 icon previews and selection, the
/// two Cowabunga toggles, and Apply via partial restore.
/// Non-Premium users see the description, the Before/After
/// photos and the lock card — the list and Apply stay
/// hidden until Premium unlocks them.
struct IconPackView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Same UserDefaults key PremiumStore.isPremium reads
    /// ("wt.premiumUnlocked"), observed so the menu unlocks
    /// the moment a code redeems in the sheet.
    @AppStorage("wt.premiumUnlocked") private var isPremium = false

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

            WTSectionCard {
                IconPackBeforeAfterView()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            IconPackWarningCard()

            if !isPremium {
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
