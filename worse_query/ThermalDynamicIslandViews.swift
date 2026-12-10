import SwiftUI

// MARK: - Disable Thermal / Enable Thermal / Disable Dynamic Island menus
//
// SharedUI style: WTGlassPage + WTSectionCard, plain rows,
// SF Symbols, no decorative gradients. Every user-facing
// string goes through wtLang.tr(...) — the English source
// strings are the keys; another agent translates them.
//
// Lock rules (shared by Disable Thermal and Disable
// Dynamic Island; Enable Thermal has no lock boxes):
//   iOS 27: both boxes required (photos + thermal backup).
//   iOS 26: thermal backup only.
//   iOS 17/18: no backup needed.
// Correction chain (2026-12-09): the "(PC only)" full
// lock was briefly assigned to Dynamic Island and then
// re-assigned to Disable Liquid Glass (PATCHES-A.md §5).
// DI keeps the shared flow below. There is NO separate
// Enable Dynamic Island flow — the DI menu directs the
// user to the Tweaks menu to re-enable it.

// MARK: - Shared warning card

/// HIGH RISK label, iOS support, safety
/// caveats, and the iOS 27 warnings + restore-mode image.
/// Shown at the top of every thermal/DI menu. The iOS 27
/// block (both all-caps warnings + the RestoreMode image)
/// appears only on iOS 27; on iOS 17/18/26 the menu shows
/// the no-photo-backup-needed note instead.
struct ThermalDIWarningCard: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Extra caveat lines for the thermal menus (the DI
    /// menu passes an empty list — its caveats are the
    /// shared Find My / restore ones below).
    var extraCaveats: [String] = []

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
                ForEach(extraCaveats, id: \.self) { caveat in
                    Text(caveat)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isIOS27 {
                    Divider()
                    Text(wtLang.tr("IOS 27 WILL DELETE YOUR PHOTOS AND VIDEOS. MAKE SURE YOU HAVE BACKED UP IN THE BACKUP PHOTOS AND VIDEOS MENU."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("ON IOS 27 YOUR IPHONE WILL ENTER A GREY LOCK SCREEN. SWIPE UP, ENTER YOUR PASSCODE, AND YOUR IPHONE WILL ENTER RESTORE MODE AS SHOWN IN THE PICTURE."))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    // Fix round 3, item 25 + fix round 6,
                    // item 2: the restore screen inside a
                    // Dynamic Island phone frame — the
                    // RestoreMode photo itself is a notch
                    // iPhone, so its screen is cropped out
                    // of the photo and shown under a Dynamic
                    // Island pill (see DynamicIslandPhone-
                    // Frame.swift). Round 6 brings Disable
                    // Dynamic Island in too (it kept the
                    // bare notch photo until now): every
                    // menu sharing this card shows the same
                    // image now, so there is no opt-in flag
                    // anymore. The frame's bezel is black in
                    // both modes (round 6 — the user wants
                    // the frame black in light mode too).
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
    }
}

// MARK: - Shared lock boxes (Disable Thermal + Disable Dynamic Island)

/// The two unlock boxes. iOS 27 shows both; iOS 26 shows
/// only Backup Thermal; iOS 17/18 shows neither (the menu
/// opens directly — this view is not used there).
/// Tapping a box runs its step: the photo box opens the
/// existing PhotoBackupView (reused, not duplicated); the
/// thermal box captures the thermal backup. Counts come
/// from live state — opening a box never counts, only
/// saved items / a completed capture do.
struct ThermalDILockBoxesView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var lockStore: ThermalDILockStore
    @State private var showPhotoBackup = false
    @State private var isCapturingThermal = false
    @State private var thermalMessage: String?

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                if ThermalDILock.requiresPhotoBackup {
                    lockBox(
                        titleKey: "Backup Photos & Videos",
                        systemImage: "photo",
                        state: ThermalDILock.photoBoxState,
                        detail: lockStore.photoCount > 0
                            ? "\(lockStore.photoCount) • \(wtLang.tr("Photos & videos backed up"))"
                            : wtLang.tr("Back up at least 1 photo or video to unlock")
                    ) {
                        SoundEffects.playTap()
                        showPhotoBackup = true
                    }
                    Divider().padding(.leading, 14)
                }
                lockBox(
                    titleKey: "Backup Thermal",
                    systemImage: "thermometer",
                    state: ThermalDILock.thermalBoxState,
                    detail: ThermalDILock.thermalBackupDone
                        ? (thermalStateUnreadable
                            ? wtLang.tr("Thermal state unreadable — Apply writes a fresh file")
                            : wtLang.tr("Thermal backup complete"))
                        : ThermalDILock.requiresThermalBackup
                            ? wtLang.tr("Thermal backup required to unlock")
                            : wtLang.tr("Back up before Apply")
                ) {
                    SoundEffects.playTap()
                    captureThermal()
                }
                if let thermalMessage {
                    Text(thermalMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                Text(wtLang.tr("Thermal backup saves your current thermal state so Enable Thermal can restore it later."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
        }
        .sheet(isPresented: $showPhotoBackup) {
            PhotoBackupView()
                .onDisappear { lockStore.refresh() }
        }
        .disabled(isCapturingThermal)
    }

    private func lockBox(titleKey: String, systemImage: String, state: ThermalDILock.BoxState, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RowIcon(systemImage: systemImage)
                VStack(alignment: .leading, spacing: 2) {
                    Text(wtLang.tr(titleKey))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Image(systemName: stateIcon(state))
                        .foregroundStyle(stateColor(state))
                    Text(wtLang.tr(state.labelKey))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(stateColor(state))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stateIcon(_ state: ThermalDILock.BoxState) -> String {
        switch state {
        case .locked: return "lock.fill"
        case .pending: return "clock"
        case .done: return "checkmark.circle.fill"
        }
    }

    private func stateColor(_ state: ThermalDILock.BoxState) -> Color {
        switch state {
        case .locked: return .red
        case .pending: return .orange
        case .done: return .green
        }
    }

    private func captureThermal() {
        guard !isCapturingThermal else { return }
        isCapturingThermal = true
        thermalMessage = wtLang.tr("Saving thermal backup…")
        ThermalBackupStore.capture { result in
            isCapturingThermal = false
            switch result {
            case .success(let meta):
                // "Done" with an unreadable state is not a real
                // backup: say so instead of "Thermal backup
                // complete" — Apply will write a fresh file.
                thermalMessage = meta.source == ThermalBackupStore.Source.unknown.rawValue
                    ? wtLang.tr("Thermal state unreadable — Apply writes a fresh file")
                    : wtLang.tr("Thermal backup complete")
                lockStore.refresh()
            case .failure(let error):
                thermalMessage = error.message
            }
        }
    }

    /// True when a Backup Thermal step completed but the current
    /// thermal state could not be read (escape grant refused,
    /// no local full backup). The box still counts as done —
    /// Apply proceeds by writing a fresh file — but the detail
    /// line must not claim a backup was saved.
    private var thermalStateUnreadable: Bool {
        ThermalBackupStore.metadata()?.source == ThermalBackupStore.Source.unknown.rawValue
    }
}

// MARK: - Shared apply section (partial restore run)

/// Transport gate, free-use / Premium state, Apply button
/// with confirmation, progress, and result.
/// Only successful restores consume a free use (the
/// runner reports success before recordSuccess runs).
/// `feature` is nil for features with no free-use limit
/// (Show Supervision Mode — user order: no 1x limit, no
/// premium-only); the paywall card and the counter are
/// then skipped entirely. `alertTitleKey` is "HIGH RISK"
/// for the thermal/DI menus; supervision passes its own
/// title because no HIGH RISK label was specified for it.
/// The device does NOT reboot: after success the user
/// restarts manually.
struct PartialRestoreApplySection: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let feature: ThermalDIFreeUse.Action?
    // No default here: a `let` WITH a default value cannot
    // be assigned in init (it is already initialized), so
    // the HIGH RISK default lives on the init parameter.
    let alertTitleKey: String
    /// Legacy-engine target (WTPartialRestoreTransport). Nil when
    /// the menu runs on the fresh engine instead.
    let makeTarget: (() -> PartialRestoreTarget)?
    /// Fresh-engine feature (PartialRestore26, PRE*). When set,
    /// Apply runs on the fresh engine (PartialRestoreRunner26)
    /// and makeTarget is ignored. Nil = legacy engine — Disable
    /// Dynamic Island keeps it; the six swapped menus pass this.
    let makePREFeature: (() -> PREFeature)?

    /// Explicit init: the synthesized memberwise init does
    /// not accept `alertTitleKey` at the supervision call
    /// site (Swift 6 / Xcode 26 reports it as an extra
    /// argument), so the arguments are spelled out here with
    /// the HIGH RISK default preserved.
    init(feature: ThermalDIFreeUse.Action?, alertTitleKey: String = "HIGH RISK", makeTarget: (() -> PartialRestoreTarget)? = nil, makePREFeature: (() -> PREFeature)? = nil) {
        self.feature = feature
        self.alertTitleKey = alertTitleKey
        self.makeTarget = makeTarget
        self.makePREFeature = makePREFeature
    }
    @State private var transport = TransportGate.check()
    @State private var showConfirm = false
    @State private var isRunning = false
    @State private var progressText: String?
    @State private var resultMessage: String?
    @State private var resultIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !transport.isReady {
                TransportGateCard(status: transport) {
                    transport = TransportGate.check()
                }
            }

            if let feature, !ThermalDIFreeUse.canUse(feature) {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(wtLang.tr("Free use used — get a subscription to use this feature again."))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            Button(wtLang.tr("Apply")) {
                SoundEffects.playTap()
                showConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunning || !transport.isReady || (feature.map { !ThermalDIFreeUse.canUse($0) } ?? false))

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
        .alert(wtLang.tr(alertTitleKey), isPresented: $showConfirm) {
            Button(wtLang.tr("Cancel"), role: .cancel) {}
            Button(wtLang.tr("Apply"), role: .destructive) { runRestore() }
        } message: {
            Text(wtLang.tr("This feature uses a partial restore. Your iPhone needs a pairing file and a VPN tunnel (from your VPN app)."))
        }
    }

    private func runRestore() {
        guard !isRunning else { return }
        // Fresh-engine path (PartialRestore26): the six swapped
        // menus pass makePREFeature. No UDID resolution — the
        // engine reads the device identity from lockdown itself
        // and validates the sparse backup against it.
        if let makePREFeature {
            isRunning = true
            resultMessage = nil
            progressText = wtLang.tr("Restoring…")
            let preFeature = makePREFeature()
            DispatchQueue.global(qos: .userInitiated).async {
                let result = PartialRestoreRunner26.run(
                    feature: preFeature,
                    progress: { _, _, filesDone, stage in
                        Task { @MainActor in
                            progressText = stage.isEmpty
                                ? wtLang.tr("Restoring…")
                                : "\(wtLang.tr("Restoring…")) \(stage) (\(filesDone))"
                        }
                    },
                    log: { line in
                        print("[ThermalDI] restore: \(line)")
                    }
                )
                Task { @MainActor in
                    isRunning = false
                    progressText = nil
                    switch result {
                    case .success:
                        if let feature { ThermalDIFreeUse.recordSuccess(for: feature) }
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
            return
        }
        // Legacy path (unchanged): UDID first, on the main thread.
        guard let makeTarget else {
            resultIsError = true
            resultMessage = "This menu has no restore target configured — please report this as a bug."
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
        let target = makeTarget()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = PartialRestoreRunner.run(
                target: target,
                udid: udid,
                progress: { _, _, filesDone, stage in
                    Task { @MainActor in
                        progressText = stage.isEmpty
                            ? wtLang.tr("Restoring…")
                            : "\(wtLang.tr("Restoring…")) \(stage) (\(filesDone))"
                    }
                },
                log: { line in
                    print("[ThermalDI] restore: \(line)")
                }
            )
            Task { @MainActor in
                isRunning = false
                progressText = nil
                switch result {
                case .success:
                    if let feature { ThermalDIFreeUse.recordSuccess(for: feature) }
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

// MARK: - Disable Thermal menu

struct DisableThermalView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = ThermalDILockStore()

    var body: some View {
        WTGlassPage {
            ThermalDIWarningCard(extraCaveats: [
                wtLang.tr("Disabling thermal protection can make your iPhone overheat. Use it at your own risk."),
                wtLang.tr("Overheating is bad for the IC (the chip) and can damage it permanently."),
                wtLang.tr("After disabling thermal protection, battery may show as an unknown part in Settings."),
            ])
            .wtMenuTopDropIn()

            if ThermalDILock.requiresPhotoBackup || ThermalDILock.requiresThermalBackup {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: lockStore.unlocked ? "lock.open.fill" : "lock.fill")
                                .foregroundStyle(lockStore.unlocked ? .green : .red)
                            Text(lockStore.unlocked
                                 ? wtLang.tr("Unlocked")
                                 : wtLang.tr("Disable Thermal is locked"))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            // The backup boxes show on every iOS version: Apply
            // needs the Backup step attempted even where the
            // menu is not locked (iOS 17/18). A state the step
            // could not read builds from empty (fresh file) —
            // only a never-attempted step refuses.
            ThermalDILockBoxesView(lockStore: lockStore)

            WTSectionCard {
                // Fresh engine (PartialRestore26): merges the thermal
                // key into the saved disabled.plist when one was
                // captured; an unreadable state builds from empty
                // (fresh file, only that key).
                PartialRestoreApplySection(
                    feature: .disableThermal,
                    makePREFeature: { PREDisableThermalFeature() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }
        }
        .navigationTitle(wtLang.tr("Disable Thermal"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }
}

// MARK: - Enable Thermal menu (revert)

/// Restores the saved thermal state. No lock boxes and no
/// photo backup requirement — it undoes Disable Thermal.
/// When a saved thermal backup exists, its exact bytes are
/// restored. When none exists, the fallback writes
/// {com.apple.thermalmonitord: false}: the daemon is
/// re-enabled, but other disabled-daemon entries the phone
/// may have had are NOT restored — the UI says so.
struct EnableThermalView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var hasSavedBackup = ThermalBackupStore.hasBackup

    var body: some View {
        WTGlassPage {
            ThermalDIWarningCard(extraCaveats: [
                wtLang.tr("Thermal backup saves your current thermal state so Enable Thermal can restore it later."),
            ])
            .wtMenuTopDropIn()

            WTSectionCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: hasSavedBackup ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(hasSavedBackup ? .green : .orange)
                        Text(hasSavedBackup
                             ? wtLang.tr("Thermal backup complete")
                             : wtLang.tr("Thermal backup required to unlock"))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !hasSavedBackup {
                        Text(wtLang.tr("Thermal backup saves your current thermal state so Enable Thermal can restore it later."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            WTSectionCard {
                // Fresh engine (PartialRestore26): Enable Thermal
                // DELETES com.apple.thermalmonitord from the live
                // disabled.plist — it no longer restores the saved
                // bytes. The thermal backup capture (lock box) stays:
                // it is part of the lock flow, and the saved state is
                // still the record of what was on the phone.
                PartialRestoreApplySection(
                    feature: .enableThermal,
                    makePREFeature: { PREEnableThermalFeature() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .navigationTitle(wtLang.tr("Enable Thermal"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            hasSavedBackup = ThermalBackupStore.hasBackup
        }
    }
}

// MARK: - Disable Dynamic Island menu

/// Shares the Disable Thermal lock/backup flow (same
/// boxes, same rules). HIGH RISK label,
/// iOS support, Find My + transport caveats, iOS 27
/// warnings + restore-mode image. NO separate Enable
/// Dynamic Island flow: the menu directs the user to the
/// Tweaks menu to re-enable it.
struct DisableDynamicIslandView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = ThermalDILockStore()

    var body: some View {
        WTGlassPage {
            ThermalDIWarningCard()
            .wtMenuTopDropIn()

            if ThermalDILock.requiresPhotoBackup || ThermalDILock.requiresThermalBackup {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: lockStore.unlocked ? "lock.open.fill" : "lock.fill")
                                .foregroundStyle(lockStore.unlocked ? .green : .red)
                            Text(lockStore.unlocked
                                 ? wtLang.tr("Unlocked")
                                 : wtLang.tr("Disable Dynamic Island is locked"))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                ThermalDILockBoxesView(lockStore: lockStore)
                // Fix round 4, item 5: website first + TikTok
                // below the backup boxes — links, not a lock.
                WTWebsiteTikTokCard()
            }

            WTSectionCard {
                PartialRestoreApplySection(
                    feature: .disableDynamicIsland,
                    makeTarget: { PartialRestoreTarget.disableDynamicIsland() }
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .disabled(!lockStore.unlocked)
            }

            WTSectionCard {
                Text(wtLang.tr("To enable Dynamic Island again, go to the Tweaks menu."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
        }
        .navigationTitle(wtLang.tr("Disable Dynamic Island"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { lockStore.refresh() }
    }
}
