import SwiftUI
import UIKit

// MARK: - Intro gating (v8.0 fix round 2, item 12)
//
// The second half of the intro: before the app opens, the
// user runs three steps in order —
//   1. back up Mobile Gestalt,
//   2. back up Thermal,
//   3. open the developer's TikTok link.
// Only when all three are done does "Get Started" enable
// — on iOS 27.x; on iOS 17/18/26 the backup steps do not
// gate it (v8.0 fix round 4, item 11) and only the TikTok
// tap does. Only that button calls onComplete (which the
// parent wires to the existing intro "seen" mechanism,
// wt.welcomeV2Seen — see IntroView).
//
// Every step REUSES an existing flow, nothing is
// re-implemented:
//   1. Gestalt — the Backup tab's "Back Up Now": the same
//      `GestaltManager.createManualSnapshot()` that
//      BackupView calls, behind a big "+" button in the row
//      (v8.0 fix round 3, item 20). The "+" tap is the ONLY
//      thing that creates the backup: this screen's load
//      runs with `seedOriginalSnapshot: false`, so entering
//      the step never writes a snapshot and never completes
//      the step by itself — load() is only used to CHECK
//      whether a backup already exists. A backup made in an
//      earlier session still counts (no forced duplicate).
//   2. Thermal — the Disable Thermal lock flow's capture:
//      the same `ThermalBackupStore.capture` that
//      ThermalDILockBoxesView calls, with the same
//      "Saving thermal backup…" / "Thermal backup complete"
//      strings. Existence is the same check the lock uses:
//      `ThermalBackupStore.hasBackup`.
//   3. TikTok — a tap-to-open button for
//      https://www.tiktok.com/@adnan.120hz (a URL, so it
//      needs no translation). Tapping marks it done.
//
// v8.0 fix round 4, item 11: the BACKUP LOCK (steps 1–2
// gating "Get Started") is iOS 27.x ONLY —
// `requiresBackupLock` is `ThermalDILock.iosMajor == 27`,
// the same iOS-27 detection the Disable Thermal /
// Disable Dynamic Island lock uses. On iOS 17/18/26
// there is NO backup lock in the intro: the two backup
// rows stay visible and usable (the user may still back
// up — the subtitle still advises it), but they never
// block "Get Started" and TikTok is the current step
// from the start. Only the TikTok tap gates the button
// there. On iOS 27.x the flow is unchanged: backups
// first, in order, then TikTok.
//
// Smart completion: a step whose backup already exists
// shows as done — no duplicate backup is forced. The
// backups themselves are the record (read live from disk),
// so nothing extra is persisted for steps 1–2; only the
// TikTok tap is remembered (wt.introTikTokOpened), so a
// user who quits mid-gating does not re-tap it next launch.
// If a step fails, its error is shown in the row and the
// button stays enabled to retry — the gate never traps
// the user without a way forward.
//
// No new translation keys are added: step titles and
// buttons reuse existing table keys ("Back Up Now",
// "Backup Thermal", "Thermal backup complete", "Backup
// done", "Done", "Get Started", "Follow for updates, demos
// and new tweaks."); the few new English strings go through
// wtLang.tr as keys, which falls back to the English source
// itself in languages without a translation.

struct IntroGatingView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var manager: GestaltManager = .shared

    /// Called only when all three steps are done — the
    /// parent marks the intro seen and opens the app.
    let onComplete: () -> Void

    /// Step 3 remembers being opened, so a mid-gating quit
    /// does not force a re-tap next launch. Steps 1–2 need
    /// no flag: the backups on disk are the record.
    @AppStorage("wt.introTikTokOpened") private var tiktokOpened = false

    @State private var appeared = false
    @State private var isCapturingThermal = false
    @State private var thermalMessage: String?

    private static let tiktokURL = URL(string: "https://www.tiktok.com/@adnan.120hz")!

    private enum Step {
        case gestalt, thermal, tiktok
    }

    private enum StepState {
        case done, current, locked
    }

    /// Done when ANY MobileGestalt snapshot exists — the
    /// Original (seeded by the first successful load) or a
    /// manual / after-Apply one. Same data the Backup tab
    /// lists.
    private var gestaltDone: Bool {
        manager.originalSnapshot != nil || !manager.otherSnapshots.isEmpty
    }

    /// The newest Gestalt backup's date, for the done row.
    private var gestaltBackupDate: Date? {
        manager.originalSnapshot?.date ?? manager.otherSnapshots.first?.date
    }

    /// Same existence check the Disable Thermal lock uses.
    private var thermalDone: Bool { ThermalBackupStore.hasBackup }

    /// v8.0 fix round 4, item 11: the intro backup lock
    /// applies ONLY on iOS 27.x. Same detection the
    /// Disable Thermal / Disable Dynamic Island lock uses
    /// (`ThermalDILock.iosMajor`, from
    /// `ProcessInfo.processInfo.operatingSystemVersion`).
    /// On iOS 17/18/26 this is false and the backup steps
    /// never gate "Get Started".
    private var requiresBackupLock: Bool { ThermalDILock.iosMajor == 27 }

    /// On iOS 27.x all three steps gate the button; on
    /// iOS 17/18/26 only the TikTok tap does.
    private var allDone: Bool {
        (!requiresBackupLock || gestaltDone) &&
        (!requiresBackupLock || thermalDone) &&
        tiktokOpened
    }

    /// Steps run in order on iOS 27.x: the current step is
    /// the first one not yet done; later steps stay locked
    /// until their turn. On iOS 17/18/26 the backup steps
    /// are skipped — TikTok is current from the start.
    private var currentStep: Step {
        if requiresBackupLock {
            if !gestaltDone { return .gestalt }
            if !thermalDone { return .thermal }
        }
        return .tiktok
    }

    private func state(of step: Step) -> StepState {
        switch step {
        case .gestalt:
            return gestaltDone ? .done : .current
        case .thermal:
            if thermalDone { return .done }
            // On iOS 17/18/26 the thermal row is optional,
            // not locked behind step 1 — it stays tappable.
            return (gestaltDone || !requiresBackupLock) ? .current : .locked
        case .tiktok:
            if tiktokOpened { return .done }
            return (!requiresBackupLock || (gestaltDone && thermalDone)) ? .current : .locked
        }
    }

    var body: some View {
        WTGlassPage {
            WTPageHeader(
                kicker: "WORKTWEAKS • SETUP",
                title: wtLang.tr("Before You Start"),
                subtitle: wtLang.tr("Back up MobileGestalt and Thermal first, so you can always restore. Then say hi on TikTok.")
            )
            .introLiquidDrop(isActive: appeared)

            WTSectionCard(
                header: wtLang.tr("Setup"),
                headerIcon: "checklist",
                footer: wtLang.tr("Backups stay on this iPhone. You only do this once.")
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    gestaltRow
                        .introLiquidDrop(isActive: appeared, delay: 0.08)
                    Divider().padding(.leading, 14)
                    thermalRow
                        .introLiquidDrop(isActive: appeared, delay: 0.16)
                    if let thermalMessage {
                        Text(thermalMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                    Divider().padding(.leading, 14)
                    tiktokRow
                        .introLiquidDrop(isActive: appeared, delay: 0.24)
                }
            }

            Button {
                SoundEffects.playTap()
                onComplete()
            } label: {
                HStack(spacing: 8) {
                    Text(wtLang.tr("Get Started"))
                    Image(systemName: "arrow.right")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!allDone)
            .opacity(allDone ? 1 : 0.45)
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .introLiquidDrop(isActive: appeared, delay: 0.32)
        }
        .animation(.introLiquid, value: gestaltDone)
        .animation(.introLiquid, value: thermalDone)
        .animation(.introLiquid, value: tiktokOpened)
        .animation(.introLiquid, value: manager.isLoading)
        .animation(.introLiquid, value: isCapturingThermal)
        .animation(.introLiquid, value: thermalMessage != nil)
        .onAppear {
            withAnimation(.introLiquid) { appeared = true }
            // The intro is the first thing that needs the
            // Gestalt state, so load it now — but WITHOUT
            // seeding the Original snapshot (item 20): load()
            // here only CHECKS whether a backup already exists
            // (refreshSnapshots reads the snapshots on disk).
            // The backup itself is created only when the user
            // taps the "+" button in step 1. RootView calls
            // load() again with the default once the intro
            // completes, and that call seeds the Original if
            // it is still missing.
            manager.load(seedOriginalSnapshot: false)
            manager.refreshSnapshots()
        }
    }

    // MARK: - Step 1: back up Mobile Gestalt
    //
    // The Backup tab's "Back Up Now", inlined as a row: the
    // same manager.createManualSnapshot() call. The row
    // itself is NOT a button — the big circular "+" button
    // on the right is the ONLY thing that creates the backup
    // (item 20: no auto-creation on entering the step, no
    // auto-complete from load()). Once a snapshot exists the
    // "+" is replaced by the done check with the backup date,
    // and no duplicate backup is forced.

    private var gestaltRow: some View {
        HStack(spacing: 10) {
            RowIcon(systemImage: "externaldrive.badge.timemachine")
            VStack(alignment: .leading, spacing: 2) {
                Text(wtLang.tr("Backup Mobile Gestalt"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if gestaltDone, let date = gestaltBackupDate {
                    Text("\(wtLang.tr("Backup done")) • \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if manager.isLoading {
                    Text(wtLang.tr("Loading…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let error = manager.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(wtLang.tr("Save a snapshot of your tweaks so you can restore them later."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            gestaltTrailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(wtLang.tr("Backup Mobile Gestalt"))
    }

    /// The step-1 trailing: a big circular "+" while the step
    /// is current (the only backup trigger), a spinner while
    /// loading, the green done check once a snapshot exists.
    private var gestaltTrailing: some View {
        Group {
            if gestaltDone {
                stateTrailing(for: .gestalt)
            } else if manager.isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    SoundEffects.playTap()
                    manager.createManualSnapshot()
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(wtLang.theme.accent, in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                // v8.0 fix round 4, item 11: on iOS 17/18/26
                // the backup is optional, so the "+" stays
                // enabled even though TikTok is the current
                // step; on iOS 27.x it is enabled only on
                // its turn.
                .disabled(requiresBackupLock && currentStep != .gestalt)
                .opacity(!requiresBackupLock || currentStep == .gestalt ? 1 : 0.45)
                .accessibilityLabel(wtLang.tr("Back Up Now"))
            }
        }
    }

    // MARK: - Step 2: back up Thermal
    //
    // The Disable Thermal lock flow's thermal box, inlined
    // as a row: the same ThermalBackupStore.capture call
    // ThermalDILockBoxesView makes, with the same strings.
    // The lock's own "done" is the metadata file existing,
    // so a backup from an earlier session counts here too.

    private var thermalRow: some View {
        Button {
            SoundEffects.playTap()
            captureThermal()
        } label: {
            HStack(spacing: 10) {
                RowIcon(systemImage: "thermometer")
                VStack(alignment: .leading, spacing: 2) {
                    Text(wtLang.tr("Backup Thermal"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(thermalDone
                         ? wtLang.tr("Thermal backup complete")
                         : wtLang.tr("Thermal backup saves your current thermal state so Enable Thermal can restore it later."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                stateTrailing(for: .thermal)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // v8.0 fix round 4, item 11: on iOS 17/18/26 the
        // thermal row is optional, so it stays tappable
        // even though TikTok is the current step; on
        // iOS 27.x it is tappable only on its turn.
        .disabled((requiresBackupLock && currentStep != .thermal) || isCapturingThermal || thermalDone)
        .accessibilityLabel(wtLang.tr("Backup Thermal"))
    }

    /// Same capture as ThermalDILockBoxesView.captureThermal.
    private func captureThermal() {
        guard !isCapturingThermal else { return }
        isCapturingThermal = true
        thermalMessage = wtLang.tr("Saving thermal backup…")
        ThermalBackupStore.capture { result in
            isCapturingThermal = false
            switch result {
            case .success:
                thermalMessage = wtLang.tr("Thermal backup complete")
            case .failure(let error):
                thermalMessage = error.message
            }
        }
    }

    // MARK: - Step 3: TikTok
    //
    // Tap-to-open button for the developer's TikTok. The
    // step completes when the link actually opens (openURL
    // reports it handled); if it does not open, the step
    // stays current and the user can tap again.

    private var tiktokRow: some View {
        Button {
            SoundEffects.playTap()
            // The SwiftUI openURL action returns Void in this
            // SDK, so open through UIApplication directly: the
            // step completes only when the link actually opens,
            // and the button stays enabled to retry if not.
            UIApplication.shared.open(Self.tiktokURL, options: [:]) { handled in
                if handled {
                    DispatchQueue.main.async { tiktokOpened = true }
                }
            }
        } label: {
            HStack(spacing: 10) {
                RowIcon(systemImage: "music.note")
                VStack(alignment: .leading, spacing: 2) {
                    Text("TikTok")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("@adnan.120hz • \(wtLang.tr("Follow for updates, demos and new tweaks."))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                stateTrailing(for: .tiktok)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(currentStep != .tiktok || tiktokOpened)
        .accessibilityLabel("TikTok @adnan.120hz")
    }

    // MARK: - Step state trailing

    private func stateTrailing(for step: Step) -> some View {
        Group {
            switch state(of: step) {
            case .done:
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(wtLang.tr(step == .tiktok ? "Done" : "Backup done"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
            case .current:
                if step == .gestalt && manager.isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else if step == .thermal && isCapturingThermal {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            case .locked:
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
