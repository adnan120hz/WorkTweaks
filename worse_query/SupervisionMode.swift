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

// MARK: - Original supervision-state backup

/// Preserves the CURRENT com.apple.springboard.plist
/// (ManagedPreferencesDomain) so Show Supervision Mode can
/// be disabled/reverted later. Same three-source capture
/// as ThermalBackupStore, same folder layout:
///
///   Documents/SupervisionBackup/com.apple.springboard.plist
///   Documents/SupervisionBackup/SupervisionBackup.json
///     { "savedAt": ISO-8601, "source": "escape" |
///       "fullBackup" | "unknown", "keyPresent": bool? }
enum SupervisionBackupStore {

    enum Source: String {
        case escape = "escape"
        case fullBackup = "fullBackup"
        case unknown = "unknown"
        /// The file does not exist on the device — recorded by
        /// capture when a source proves it (live read found no
        /// file, or the newest full backup's Manifest.db has no
        /// row for it). "unknown" stays for "could not tell".
        case absent = "absent"
        /// The file as the engine last wrote it (Apply succeeded) —
        /// the merge base for the next Apply of the inverse feature.
        case applied = "applied"
    }

    struct Metadata: Codable {
        let savedAt: String
        let source: String
        /// True when the saved plist already contains the
        /// SBShowSupervisionTextOnLockScreen key; nil when
        /// the state is unknown (no plist bytes captured).
        let keyPresent: Bool?
    }

    static var folderURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("SupervisionBackup", isDirectory: true)
    }

    static var plistURL: URL { folderURL.appendingPathComponent("com.apple.springboard.plist") }
    static var metadataURL: URL { folderURL.appendingPathComponent("SupervisionBackup.json") }

    /// True when the backup step has completed (metadata
    /// exists). Does NOT mean plist bytes were captured;
    /// check `savedPlist()` for that.
    static var hasBackup: Bool {
        FileManager.default.fileExists(atPath: metadataURL.path)
    }

    static func savedPlist() -> Data? {
        try? Data(contentsOf: plistURL)
    }

    static func metadata() -> Metadata? {
        guard let data = try? Data(contentsOf: metadataURL),
              let meta = try? JSONDecoder().decode(Metadata.self, from: data) else { return nil }
        return meta
    }

    /// The revert target for Disable Supervision Mode
    /// (DisableSupervisionModeView below): saved bytes
    /// when present, else the single-key fallback
    /// (key=false).
    static func revertTarget() -> PartialRestoreTarget {
        if let saved = savedPlist() {
            return PartialRestoreTarget.disableSupervisionModeRestoring(savedPlist: saved)
        }
        return PartialRestoreTarget.disableSupervisionModeFallback()
    }

    /// The backups list is snapshotted on the CALLER's
    /// thread: FullBackupManager is @MainActor, so the
    /// background queue below must not read it.
    static func capture(completion: @escaping (Result<Metadata, MessageError>) -> Void) {
        let backups = FullBackupManager.shared.backups
        DispatchQueue.global(qos: .userInitiated).async {
            let result = captureSync(backups: backups)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func captureSync(backups: [FullBackupSummary]) -> Result<Metadata, MessageError> {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            return .failure(MessageError(message: "Could not create the SupervisionBackup folder (\(error.localizedDescription))."))
        }
        switch readLiveSpringboardPlist() {
        case .found(let live):
            return save(plist: live, source: .escape)
        case .absent:
            // The grant ran and the file is not there — that is
            // proof of absence, not a failure to read.
            return recordAbsent()
        case .failed:
            break
        }
        switch readFromNewestFullBackup(backups: backups) {
        case .found(let fromBackup):
            return save(plist: fromBackup, source: .fullBackup)
        case .absent:
            // The backup enumerates every file; no row for this
            // path means it does not exist on the device.
            return recordAbsent()
        case .failed:
            break
        }
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: Source.unknown.rawValue,
            keyPresent: nil
        )
        do {
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
            try? fm.removeItem(at: plistURL)
        } catch {
            return .failure(MessageError(message: "Could not record the supervision backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// Record that the file does not exist on the device. Any
    /// stale plist is removed so a later Apply builds from empty
    /// instead of merging into bytes from another phone/state.
    static func recordAbsent() -> Result<Metadata, MessageError> {
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: Source.absent.rawValue,
            keyPresent: false
        )
        do {
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
            try? FileManager.default.removeItem(at: plistURL)
        } catch {
            return .failure(MessageError(message: "Could not record the supervision backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// After a successful Apply, store the exact bytes the engine
    /// wrote as the merge base for the next Apply — the inverse
    /// feature needs the post-Apply state, not the pre-Apply one.
    /// Key presence is recomputed from the written bytes.
    static func recordApplied(_ plist: Data) -> Result<Metadata, MessageError> {
        save(plist: plist, source: .applied)
    }

    private static func save(plist: Data, source: Source) -> Result<Metadata, MessageError> {
        let keyPresent: Bool? = {
            guard let dict = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil) as? [String: Any] else { return nil }
            return dict["SBShowSupervisionTextOnLockScreen"] != nil
        }()
        let meta = Metadata(
            savedAt: ISO8601DateFormatter().string(from: Date()),
            source: source.rawValue,
            keyPresent: keyPresent
        )
        do {
            try plist.write(to: plistURL, options: .atomic)
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metadataURL, options: .atomic)
        } catch {
            return .failure(MessageError(message: "Could not save the supervision backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// Attempt 1: read the live springboard plist through
    /// the sandbox-escape grant. UNVERIFIED whether the grant
    /// covers /var/Managed Preferences at all. Distinguishes
    /// found / absent (grant ran, file missing) / failed
    /// (grant or read failed — proves nothing).
    private static func readLiveSpringboardPlist() -> CaptureRead {
        // Canonical spelling: /var is a symlink to
        // /private/var (see canonicalScanPath). The space
        // in "Managed Preferences" is part of the path.
        let path = "/private/var/Managed Preferences/mobile/com.apple.springboard.plist"
        let handle = consumeExtension(path, create: false)
        guard handle > 0 else { return .failed }
        defer { releaseExtension(handle) }
        guard FileManager.default.fileExists(atPath: path) else { return .absent }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return .failed }
        return .found(data)
    }

    /// Attempt 2: the springboard plist blob from the
    /// newest local full backup
    /// (ManagedPreferencesDomain). "No backups" or an
    /// unreadable Manifest is .failed; a readable Manifest
    /// with no row for this path is .absent.
    private static func readFromNewestFullBackup(backups: [FullBackupSummary]) -> CaptureRead {
        guard let newest = backups.first else { return .failed }
        let dir = FullBackupManager.shared.pristineDir(for: newest.udid)
        guard let entries = try? FullBackupManifestReader.listFiles(backupDir: dir) else { return .failed }
        guard let entry = entries.first(where: {
                  $0.domain == "ManagedPreferencesDomain" &&
                  $0.relativePath == "mobile/com.apple.springboard.plist" &&
                  $0.flags == 1
              }) else { return .absent }
        let blobURL = FullBackupManifestReader.blobURL(backupDir: dir, fileID: entry.fileID)
        guard let data = try? Data(contentsOf: blobURL) else { return .failed }
        return .found(data)
    }
}

// MARK: - Supervision lock (same version split as thermal)

/// iOS 27: photo/video backup + supervision-state backup.
/// iOS 26: supervision-state backup only.
/// iOS 17/18: no backup needed; the menu opens directly.
/// Photo counting reuses ThermalDILock (live BackUP_Data
/// count — opening the box never counts, only saved items).
enum SupervisionLock {
    static var requiresPhotoBackup: Bool { ThermalDILock.requiresPhotoBackup }
    static var requiresStateBackup: Bool { ThermalDILock.requiresThermalBackup }
    static var photosDone: Bool { ThermalDILock.photosDone }
    static var stateBackupDone: Bool { SupervisionBackupStore.hasBackup }

    static var isUnlocked: Bool {
        (!requiresPhotoBackup || photosDone) &&
        (!requiresStateBackup || stateBackupDone)
    }

    static var photoBoxState: ThermalDILock.BoxState { ThermalDILock.photoBoxState }

    static var stateBoxState: ThermalDILock.BoxState {
        if stateBackupDone { return .done }
        return requiresStateBackup ? .locked : .pending
    }
}

final class SupervisionLockStore: ObservableObject {
    @Published private(set) var photoCount: Int = 0
    @Published private(set) var stateDone: Bool = false
    @Published private(set) var unlocked: Bool = false

    func refresh() {
        photoCount = ThermalDILock.savedPhotoVideoCount
        stateDone = SupervisionLock.stateBackupDone
        unlocked = SupervisionLock.isUnlocked
    }
}

// MARK: - Supervision lock boxes

/// Same pattern as ThermalDILockBoxesView: photo box
/// (existing PhotoBackupView, reused) + supervision-state
/// box (capture the original state). States shown as
/// Locked / Pending / Backup done.
struct SupervisionLockBoxesView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var lockStore: SupervisionLockStore
    @State private var showPhotoBackup = false
    @State private var isCapturingState = false
    @State private var stateMessage: String?

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                if SupervisionLock.requiresPhotoBackup {
                    lockBox(
                        titleKey: "Backup Photos & Videos",
                        systemImage: "photo",
                        state: SupervisionLock.photoBoxState,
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
                    titleKey: "Backup Supervision State",
                    systemImage: "eye",
                    state: SupervisionLock.stateBoxState,
                    detail: SupervisionLock.stateBackupDone
                        ? wtLang.tr("Supervision backup complete")
                        : SupervisionLock.requiresStateBackup
                            ? wtLang.tr("Supervision backup required to unlock")
                            : wtLang.tr("Back up before Apply")
                ) {
                    SoundEffects.playTap()
                    captureState()
                }
                if let stateMessage {
                    Text(stateMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                Text(wtLang.tr("Supervision backup saves your current Lock Screen state so it can be restored later."))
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
        .disabled(isCapturingState)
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

    private func captureState() {
        guard !isCapturingState else { return }
        isCapturingState = true
        stateMessage = wtLang.tr("Saving supervision backup…")
        SupervisionBackupStore.capture { result in
            isCapturingState = false
            switch result {
            case .success:
                stateMessage = wtLang.tr("Supervision backup complete")
                lockStore.refresh()
            case .failure(let error):
                stateMessage = error.message
            }
        }
    }
}

// MARK: - Show Supervision Mode menu

/// Normal feature: NO high-risk label, NO free-use limit,
/// NO premium gate (user order). Gated only by the two
/// backups (photo/video on iOS 27, original-state backup
/// on iOS 26/27). The original state is saved so
/// Disable Supervision Mode (DisableSupervisionModeView
/// below) can restore it later — see
/// SupervisionBackupStore.revertTarget().
struct ShowSupervisionModeView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = SupervisionLockStore()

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

            if SupervisionLock.requiresPhotoBackup || SupervisionLock.requiresStateBackup {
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
            // The backup boxes show on every iOS version: Apply
            // needs the Backup step attempted even where the
            // menu is not locked (iOS 17/18). A state the step
            // could not read builds from empty (fresh file) —
            // only a never-attempted step refuses.
            SupervisionLockBoxesView(lockStore: lockStore)

            WTSectionCard {
                // Fresh engine (PartialRestore26): merges the
                // supervision key into the saved springboard plist
                // when one was captured; an unreadable state
                // builds from empty (fresh file, only this key).
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Show Supervision Mode",
                    makePREFeature: { PREShowSupervisionFeature() }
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

/// Mirrors Show Supervision Mode exactly: same lock/
/// backup flow (photo/video on iOS 27, original-state
/// backup on iOS 26/27), same iOS 17.0–27.3 developer
/// beta 1 support, same terms — NO high-risk label, NO
/// free-use limit, NO premium gate (user order). It
/// restores the original supervision state via partial
/// restore: the saved com.apple.springboard.plist bytes
/// when the Show flow took that backup, else a
/// single-key plist with
/// SBShowSupervisionTextOnLockScreen=false (same
/// fallback limitation as Enable Thermal — other
/// springboard entries are NOT restored then; the UI
/// says so). No Nugget method line in the menu (the
/// credit + license stay in License & Credits).
/// The device does NOT reboot: after success the user
/// restarts manually, same as every other partial
/// restore in this app.
struct DisableSupervisionModeView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = SupervisionLockStore()

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge ThermalDIWarningCard carries.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Hides the supervision text on the Lock Screen."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Restores your original Lock Screen state. If no supervision backup exists, only the supervision text is turned off."))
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

            if SupervisionLock.requiresPhotoBackup || SupervisionLock.requiresStateBackup {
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
            // The backup boxes show on every iOS version: Apply
            // needs the Backup step attempted even where the
            // menu is not locked (iOS 17/18). A state the step
            // could not read builds from empty (fresh file) —
            // only a never-attempted step refuses.
            SupervisionLockBoxesView(lockStore: lockStore)

            WTSectionCard {
                // Fresh engine (PartialRestore26): Disable Supervision
                // DELETES SBShowSupervisionTextOnLockScreen from the
                // live springboard plist — it no longer restores the
                // saved bytes. The supervision backup capture (lock
                // box) stays as part of the lock flow.
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Disable Supervision Mode",
                    makePREFeature: { PREDeleteSupervisionFeature() }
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
