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
//     OTABackupStore.revertTarget() exists so a future
//     revert menu can restore the saved state.

// MARK: - Original OTA-state backup

/// Preserves the CURRENT com.apple.MobileAsset.plist
/// (ManagedPreferencesDomain) so Disable OTA can be
/// reverted later. Same three-source capture as
/// SupervisionBackupStore, same folder layout:
///
///   Documents/OTAStateBackup/com.apple.MobileAsset.plist
///   Documents/OTAStateBackup/OTAStateBackup.json
///     { "savedAt": ISO-8601, "source": "escape" |
///       "fullBackup" | "unknown", "keyPresent": bool? }
enum OTABackupStore {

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
        /// MobileAssetServerURL-com.apple.MobileAsset.
        /// SoftwareUpdate key; nil when the state is
        /// unknown (no plist bytes captured).
        let keyPresent: Bool?
    }

    static var folderURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("OTAStateBackup", isDirectory: true)
    }

    static var plistURL: URL { folderURL.appendingPathComponent("com.apple.MobileAsset.plist") }
    static var metadataURL: URL { folderURL.appendingPathComponent("OTAStateBackup.json") }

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

    /// The revert target for a future Enable OTA menu:
    /// saved bytes when present, else an empty plist (no
    /// override keys — the phone then uses its default
    /// update servers).
    static func revertTarget() -> PartialRestoreTarget {
        if let saved = savedPlist() {
            return PartialRestoreTarget.disableOTAReverting(savedPlist: saved)
        }
        return PartialRestoreTarget.disableOTAFallback()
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
            return .failure(MessageError(message: "Could not create the OTAStateBackup folder (\(error.localizedDescription))."))
        }
        switch readLiveMobileAssetPlist() {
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
            return .failure(MessageError(message: "Could not record the OTA backup (\(error.localizedDescription))."))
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
            return .failure(MessageError(message: "Could not record the OTA backup (\(error.localizedDescription))."))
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
            return dict["MobileAssetServerURL-com.apple.MobileAsset.SoftwareUpdate"] != nil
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
            return .failure(MessageError(message: "Could not save the OTA backup (\(error.localizedDescription))."))
        }
        return .success(meta)
    }

    /// Attempt 1: read the live MobileAsset plist through
    /// the sandbox-escape grant. UNVERIFIED whether the grant
    /// covers /var/Managed Preferences at all. Distinguishes
    /// found / absent (grant ran, file missing) / failed
    /// (grant or read failed — proves nothing).
    private static func readLiveMobileAssetPlist() -> CaptureRead {
        // Canonical spelling: /var is a symlink to
        // /private/var (see canonicalScanPath). The space
        // in "Managed Preferences" is part of the path.
        let path = "/private/var/Managed Preferences/mobile/com.apple.MobileAsset.plist"
        let handle = consumeExtension(path, create: false)
        guard handle > 0 else { return .failed }
        defer { releaseExtension(handle) }
        guard FileManager.default.fileExists(atPath: path) else { return .absent }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return .failed }
        return .found(data)
    }

    /// Attempt 2: the MobileAsset plist blob from the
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
                  $0.relativePath == "mobile/com.apple.MobileAsset.plist" &&
                  $0.flags == 1
              }) else { return .absent }
        let blobURL = FullBackupManifestReader.blobURL(backupDir: dir, fileID: entry.fileID)
        guard let data = try? Data(contentsOf: blobURL) else { return .failed }
        return .found(data)
    }
}

// MARK: - OTA lock (same version split as thermal)

/// iOS 27: photo/video backup + OTA-state backup.
/// iOS 26: OTA-state backup only.
/// iOS 17/18: no backup needed; the menu opens directly.
/// Photo counting reuses ThermalDILock (live BackUP_Data
/// count — opening the box never counts, only saved items).
enum OTALock {
    static var requiresPhotoBackup: Bool { ThermalDILock.requiresPhotoBackup }
    static var requiresStateBackup: Bool { ThermalDILock.requiresThermalBackup }
    static var photosDone: Bool { ThermalDILock.photosDone }
    static var stateBackupDone: Bool { OTABackupStore.hasBackup }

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

final class OTALockStore: ObservableObject {
    @Published private(set) var photoCount: Int = 0
    @Published private(set) var stateDone: Bool = false
    @Published private(set) var unlocked: Bool = false

    func refresh() {
        photoCount = ThermalDILock.savedPhotoVideoCount
        stateDone = OTALock.stateBackupDone
        unlocked = OTALock.isUnlocked
    }
}

// MARK: - OTA lock boxes

/// Same pattern as SupervisionLockBoxesView: photo box
/// (existing PhotoBackupView, reused) + OTA-state box
/// (capture the original state). States shown as
/// Locked / Pending / Backup done.
struct OTALockBoxesView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var lockStore: OTALockStore
    @State private var showPhotoBackup = false
    @State private var isCapturingState = false
    @State private var stateMessage: String?

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                if OTALock.requiresPhotoBackup {
                    lockBox(
                        titleKey: "Backup Photos & Videos",
                        systemImage: "photo",
                        state: OTALock.photoBoxState,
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
                    titleKey: "Backup OTA State",
                    systemImage: "arrow.down.circle",
                    state: OTALock.stateBoxState,
                    detail: OTALock.stateBackupDone
                        ? wtLang.tr("OTA backup complete")
                        : OTALock.requiresStateBackup
                            ? wtLang.tr("OTA backup required to unlock")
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
                Text(wtLang.tr("OTA backup saves your current software-update state so it can be restored later."))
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
        stateMessage = wtLang.tr("Saving OTA backup…")
        OTABackupStore.capture { result in
            isCapturingState = false
            switch result {
            case .success:
                stateMessage = wtLang.tr("OTA backup complete")
                lockStore.refresh()
            case .failure(let error):
                stateMessage = error.message
            }
        }
    }
}

// MARK: - Disable OTA menu

/// Normal feature: NO high-risk label, NO free-use limit,
/// NO premium gate (user order). Gated only by the two
/// backups (photo/video on iOS 27, original-state backup
/// on iOS 26/27). The original state is saved so a future
/// Enable OTA menu can restore it — see
/// OTABackupStore.revertTarget(). No Nugget method line in
/// the menu (the credit + license stay in License &
/// Credits). The device does NOT reboot: after success the
/// user restarts manually, same as every other partial
/// restore in this app.
struct DisableOTAView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var lockStore = OTALockStore()

    var body: some View {
        WTGlassPage {
            // Plain info card — deliberately WITHOUT the
            // HIGH RISK badge ThermalDIWarningCard carries.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Stops your iPhone from finding and downloading new iOS software updates."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Your original software-update state is backed up first, so it can be restored later."))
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

            if OTALock.requiresPhotoBackup || OTALock.requiresStateBackup {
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
            // The backup boxes show on every iOS version: Apply
            // needs the Backup step attempted even where the
            // menu is not locked (iOS 17/18). A state the step
            // could not read builds from empty (fresh file) —
            // only a never-attempted step refuses.
            OTALockBoxesView(lockStore: lockStore)

            WTSectionCard {
                // Fresh engine (PartialRestore26): merges the 7 OTA
                // keys into the saved MobileAsset plist when one
                // was captured; an unreadable state builds from
                // empty (fresh file, only those keys).
                PartialRestoreApplySection(
                    feature: nil,
                    alertTitleKey: "Disable OTA",
                    makePREFeature: { PREBlockOTAFeature() }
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
