// WSFeatureLock.swift — WorkTweaks
//
// The lock for the six features on the new engine.
//
// The new engine reads the current file from the protective backup
// it pulls at Apply time, so the old per-feature backup boxes
// (Backup Thermal / Backup Supervision State / Backup OTA State)
// and their gates are gone. The only pre-Apply requirement left is
// the one that is genuinely separate: on iOS 27 the user backs up
// photos & videos first (the protective pull excludes media by
// design, so it cannot be the photo backup). On iOS 17/18/26 there
// is no requirement at all.
//
// Disable Dynamic Island keeps the old lock (ThermalDILock + its
// boxes) — it still runs on the legacy engine.

import SwiftUI
import Combine

/// The six-feature lock: photo/video backup on iOS 27, nothing else.
enum WSFeatureLock {
    /// True on iOS 27 — photo/video backup is required.
    static var requiresPhotoBackup: Bool { ThermalDILock.requiresPhotoBackup }

    static var photosDone: Bool { ThermalDILock.photosDone }

    /// True when the menu may be used.
    static var isUnlocked: Bool { !requiresPhotoBackup || photosDone }
}

/// Observable lock state for the six-feature menus.
/// Refresh on appear and after the photo-backup sheet dismisses.
final class WSFeatureLockStore: ObservableObject {
    @Published private(set) var photoCount: Int = 0
    @Published private(set) var unlocked: Bool = false

    func refresh() {
        photoCount = ThermalDILock.savedPhotoVideoCount
        unlocked = WSFeatureLock.isUnlocked
    }
}

/// The photo/video box only. Tapping it opens the existing
/// PhotoBackupView (reused, not duplicated). Counts come from live
/// state — opening the box never counts, only saved items do.
struct WSPhotoBackupBoxView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var lockStore: WSFeatureLockStore
    @State private var showPhotoBackup = false

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                if WSFeatureLock.requiresPhotoBackup {
                    Button {
                        SoundEffects.playTap()
                        showPhotoBackup = true
                    } label: {
                        HStack(spacing: 10) {
                            RowIcon(systemImage: "photo")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(wtLang.tr("Backup Photos & Videos"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(lockStore.photoCount > 0
                                     ? "\(lockStore.photoCount) • \(wtLang.tr("Photos & videos backed up"))"
                                     : wtLang.tr("Back up at least 1 photo or video to unlock"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            HStack(spacing: 5) {
                                Image(systemName: stateIcon(ThermalDILock.photoBoxState))
                                    .foregroundStyle(stateColor(ThermalDILock.photoBoxState))
                                Text(wtLang.tr(ThermalDILock.photoBoxState.labelKey))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(stateColor(ThermalDILock.photoBoxState))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sheet(isPresented: $showPhotoBackup) {
            PhotoBackupView()
                .onDisappear { lockStore.refresh() }
        }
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
}
