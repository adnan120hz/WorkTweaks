import SwiftUI
import UniformTypeIdentifiers

// MARK: - Disable Full Liquid Glass page (Phase 1 + Phase 2 + Phase 3)
//
// Lists full backups of this iPhone, starts a new one, and
// opens the backup browser. Restore IS here: the Restore
// section lists ONLY backups with saved modifications, and
// the confirm view (FullBackupRestoreConfirmView) runs the
// pre-restore checks before a full restore of the MODIFIED
// backup. A raw/unmodified backup is never restorable —
// it does not appear in the Restore section and no restore
// action exists for it anywhere on this page.
//
// iOS range 26.0 – 27.3 beta 1, enforced by
// SupportInfo.normalDeployGate — the same gate as Normal
// Deploy, so the feature can never disagree with Deploy
// about a version. Outside the range the page shows the
// honest blocked state instead of a Start button.
//
// Honest caveat, shown on the page and never softened:
// whether the Liquid Glass keys do anything on iOS 27 is
// UNVERIFIED. This feature delivers the mechanism (full
// backup → browse → edit → restore the modified backup);
// it does not promise the effect.

struct FullBackupView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    @State private var transportStatus = TransportGate.check()
    @State private var restoreBackup: FullBackupSummary? = nil

    /// Current-batch percent (0–100) from the engine's
    /// bytesDone/bytesTotal, when the engine reports a
    /// total. Per-batch, NOT overall — see
    /// FullBackupManager.handleProgress.
    private var backupPercent: Int? {
        guard manager.progressBytesTotal > 0 else { return nil }
        let pct = Int(Double(manager.progressBytesDone) / Double(manager.progressBytesTotal) * 100)
        return min(100, max(0, pct))
    }

    /// Elapsed run time as m:ss (or h:mm:ss past an hour).
    /// Plain clock math from the manager's run-start date —
    /// no timer progress is ever invented.
    private func elapsedString(from start: Date, now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    var body: some View {
        WTGlassPage {
            if let reason = manager.gateReason {
                WTSectionCard(header: wtLang.tr("Disable Full Liquid Glass"), headerIcon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("iOS 26.0 – iOS 27.3 beta 1")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else {
                WTSectionCard(
                    header: wtLang.tr("Disable Full Liquid Glass"),
                    headerIcon: "externaldrive.fill",
                    footer: wtLang.tr("A full backup of this iPhone, made on-device — browse every file in it and edit the Liquid Glass keys inside it.")
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(wtLang.tr("Whether these keys disable Liquid Glass on iOS 27 is unverified — editing the backup does not promise the effect."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("This backup does not take the iTunes/Finder sync lock — a sync running at the same time could interfere with it. Do not sync with iTunes or Finder while a backup is running."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("If backup encryption is on, turn it off first in iTunes (Windows) or Finder (Mac) — you need the backup password to turn it off. This feature only works with unencrypted backups."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wtLang.tr("High Risk"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text(wtLang.tr("Restoring a backup replaces everything on this iPhone with the backup. The iPhone does NOT reboot by itself — restart it manually after the restore finishes. In the worst case, the iPhone will not boot and needs a recovery-mode firmware restore, which erases everything."))
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let free = manager.freeSpaceBytes, free >= 0 {
                            Text(wtLang.tr("Free space on this iPhone: %@", ByteCountFormatter.string(fromByteCount: free, countStyle: .file)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if manager.isBackingUp {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    ProgressView()
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(wtLang.tr("Backing up…"))
                                            .font(.subheadline.weight(.semibold))
                                        if !manager.progressStage.isEmpty {
                                            Text(manager.progressStage)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                if manager.progressBytesTotal > 0 {
                                    HStack(spacing: 8) {
                                        ProgressView(value: Double(manager.progressBytesDone), total: Double(manager.progressBytesTotal))
                                        if let pct = backupPercent {
                                            Text("\(pct)%")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }
                                    }
                                    Text(wtLang.tr("Downloaded: %@ of %@", ByteCountFormatter.string(fromByteCount: Int64(manager.progressBytesDone), countStyle: .file), ByteCountFormatter.string(fromByteCount: Int64(manager.progressBytesTotal), countStyle: .file)))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    // Per-batch honesty: the engine's
                                    // bytes/files counters reset each
                                    // DL upload batch (see
                                    // FullBackupManager.handleProgress),
                                    // so this percent is the current
                                    // batch's, never the whole backup's.
                                    Text(wtLang.tr("Percent is for the current batch, not the whole backup."))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Text(wtLang.tr("Files: %d", Int(manager.progressFilesDone)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let startedAt = manager.backupStartedAt {
                                    // Elapsed clock + stall banner, driven
                                    // by a 1s timeline — the clock only
                                    // reads the manager's run-start date
                                    // and last-movement date; no progress
                                    // is ever faked with a timer.
                                    TimelineView(.periodic(from: .now, by: 1)) { context in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(wtLang.tr("Elapsed: %@", elapsedString(from: startedAt, now: context.date)))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let last = manager.lastProgressAt,
                                               context.date.timeIntervalSince(last) > 60 {
                                                Text(wtLang.tr("No progress in the last minute — the backup may have stalled."))
                                                    .font(.caption)
                                                    .foregroundStyle(.orange)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                    }
                                }
                                Button(role: .destructive) {
                                    manager.cancelBackup()
                                } label: {
                                    Text(wtLang.tr("Cancel Backup"))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.bordered)
                            }
                        } else {
                            Button {
                                SoundEffects.playTap()
                                manager.startBackup()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "externaldrive.badge.timemachine")
                                        .font(.title2)
                                        .foregroundStyle(Color.accentColor)
                                    Text(wtLang.tr("Start Full Backup"))
                                        .font(.subheadline.weight(.semibold))
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!manager.isTransportReady)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if !manager.isTransportReady {
                    TransportGateCard(status: transportStatus) {
                        transportStatus = TransportGate.check()
                    }
                }
            }

            if manager.backups.isEmpty {
                WTSectionCard(header: wtLang.tr("Backups"), headerIcon: "externaldrive") {
                    Text(wtLang.tr("No full backups yet. Start one above — it takes a while, so keep WorkTweaks open."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            } else {
                WTSectionCard(header: wtLang.tr("Backups"), headerIcon: "externaldrive") {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(manager.backups.enumerated()), id: \.element.id) { pair in
                            let index = pair.offset
                            let backup = pair.element
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            NavigationLink {
                                FullBackupBrowserView(backup: backup)
                            } label: {
                                HStack(spacing: 12) {
                                    RowIcon(systemImage: backup.finished ? "externaldrive.fill.checkmark" : "externaldrive.fill")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(backup.deviceName)
                                            .font(.subheadline.weight(.medium))
                                        Text("iOS \(backup.productVersion)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if let date = backup.date {
                                            Text(date, format: .dateTime.day().month().year().hour().minute())
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Text("\(backup.formattedSize) · \(wtLang.tr(backup.finished ? "Finished" : "Unfinished"))")
                                            .font(.caption)
                                            .foregroundStyle(backup.finished ? Color.secondary : Color.orange)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            // Restore — MODIFIED backups only (user hard rule
            // 2026-12-02). A backup with no saved modifications
            // never appears here, and no restore action exists
            // for a raw backup anywhere on this page. The list
            // is filtered by manager.hasSavedModifications, and
            // the confirm view re-checks before restoring.
            if manager.gateReason == nil {
                let modifiedBackups = manager.backups.filter { manager.hasSavedModifications(udid: $0.udid) }
                WTSectionCard(header: wtLang.tr("Restore"), headerIcon: "arrow.counterclockwise") {
                    if modifiedBackups.isEmpty {
                        Text(wtLang.tr("No modified backups yet — save an edit first."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(modifiedBackups.enumerated()), id: \.element.id) { pair in
                                let index = pair.offset
                                let backup = pair.element
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                let modified = manager.modifiedFiles(udid: backup.udid)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 12) {
                                        RowIcon(systemImage: "externaldrive.fill.checkmark")
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(backup.deviceName)
                                                .font(.subheadline.weight(.medium))
                                            Text("iOS \(backup.productVersion)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let date = backup.date {
                                                Text(date, format: .dateTime.day().month().year().hour().minute())
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Text("\(backup.formattedSize) · \(wtLang.tr(backup.finished ? "Finished" : "Unfinished"))")
                                                .font(.caption)
                                                .foregroundStyle(backup.finished ? Color.secondary : Color.orange)
                                            Text(wtLang.tr("%d modified file(s)", modified.count))
                                                .font(.caption.weight(.semibold))
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    ForEach(modified.prefix(3)) { file in
                                        Text("\(file.domain)/\(file.relativePath)")
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Button {
                                        SoundEffects.playTap()
                                        restoreBackup = backup
                                    } label: {
                                        Label(wtLang.tr("Restore"), systemImage: "arrow.counterclockwise")
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if let status = manager.statusMessage {
                WTSectionCard {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }

            // A pre-start refusal is NOT a failed run: it
            // gets its own card and header ("Cannot start
            // backup", orange) instead of sharing the red
            // failure card. lastError below is only a run
            // that actually started and failed (or a
            // finished backup whose manifest failed
            // validation, shown next to "Full backup
            // finished.").
            if let refusal = manager.startRefusal {
                WTSectionCard(header: wtLang.tr("Cannot start backup")) {
                    Text(refusal)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }

            if let error = manager.lastError {
                WTSectionCard {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }
        }
        .navigationTitle(wtLang.tr("Disable Full Liquid Glass"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    manager.refreshBackups()
                    transportStatus = TransportGate.check()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .onAppear {
            manager.refreshBackups()
            manager.refreshFreeSpace()
            transportStatus = TransportGate.check()
        }
        .sheet(item: $restoreBackup) { backup in
            FullBackupRestoreConfirmView(backup: backup, modifiedFiles: manager.modifiedFiles(udid: backup.udid))
        }
    }
}

// MARK: - Backup browser
//
// File-manager-style browser over ALL files in the backup
// from Manifest.db. Top level = domains, then path
// components as folders with folder icons; tap a folder to
// drill in, breadcrumb to go back up. Files open in
// FullBackupFileDetailView (unchanged). Search shows flat
// matching results across domain + path. The browser reads
// the EDITED duplicate when one exists (so saved edits are
// visible) and the pristine backup otherwise; the pristine
// copy is never written by any path here.
//
// Jump-to shortcuts: TWO Liquid Glass targets. (1) the
// feature-flags Global.plist — SystemPreferencesDomain,
// FeatureFlags/Global.plist (on-device
// /var/preferences/FeatureFlags/Global.plist, the file the
// verified iOS 26.6 flag set came from). (2) the per-domain
// SwiftUI flag plist — HomeDomain,
// Library/Preferences/FeatureFlags/Domain/SwiftUI.plist
// (on-device /Library/Preferences/FeatureFlags/Domain/
// SwiftUI.plist, holding only Solarium Enabled = false).
// Each jump resolves its file inside the loaded manifest
// entries and navigates to its file detail; when a file is
// not in this backup it says so inline instead of
// navigating anywhere. Neither file is claimed
// authoritative: whether iOS reads the Domain file or
// Global.plist, and whether the Domain file is even in a
// backup, are both unverified — the device test decides.
//
// Unfinished backup: when Manifest.db is missing (the
// backup never finished — 0 files transferred, so the
// device never created Manifest.db), the browser shows an
// honest state with Retry Backup and Delete Unfinished
// Backup instead of the file list. The list, jump, search
// and Add File all need the manifest, so they stay hidden
// until a backup with a readable manifest is loaded.

struct FullBackupBrowserView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    @Environment(\.dismiss) private var dismiss
    let backup: FullBackupSummary

    @State private var entries: [FullBackupFileEntry] = []
    @State private var loadError: String? = nil
    @State private var didLoad = false
    @State private var searchText = ""
    @State private var showAddFile = false
    @State private var showCreateFolder = false
    /// Folder drill-down path: [domain, subfolder, ...].
    /// Empty = top level (domains).
    @State private var folderPath: [String] = []
    /// The jump target's manifest entry, when resolved.
    @State private var jumpEntry: FullBackupFileEntry? = nil
    @State private var jumpActive = false
    @State private var showDeleteConfirm = false
    @State private var showDeleteFinishedConfirm = false
    @State private var showRepairConfirm = false
    @State private var isRepairing = false
    @State private var repairMessage: String? = nil
    @State private var showRepairResult = false

    /// One Liquid Glass jump target. `domain` is the
    /// expected domain (shown in the row). When
    /// `strictDomain` is false the relativePath alone
    /// identifies the file — it still resolves if the
    /// manifest lists that path under another domain.
    private struct JumpTarget {
        let domain: String
        let relativePath: String
        let strictDomain: Bool
    }

    /// The TWO Liquid Glass jump targets: (1) the
    /// feature-flags Global.plist — SystemPreferencesDomain,
    /// FeatureFlags/Global.plist; (2) the
    /// per-domain SwiftUI flag plist — HomeDomain,
    /// Library/Preferences/FeatureFlags/Domain/SwiftUI.plist
    /// (SwiftUI.Solarium Enabled = false, same flag as in
    /// Global.plist, one file per domain).
    private static let liquidGlassTargets: [JumpTarget] = [
        JumpTarget(domain: "SystemPreferencesDomain", relativePath: "FeatureFlags/Global.plist", strictDomain: true),
        JumpTarget(domain: "HomeDomain", relativePath: "Library/Preferences/FeatureFlags/Domain/SwiftUI.plist", strictDomain: false),
    ]

    /// The dir being browsed: the edited duplicate when one
    /// exists, else the pristine backup.
    private var browseDir: URL {
        manager.hasEditedCopy(for: backup.udid)
            ? manager.editedDir(for: backup.udid)
            : manager.pristineDir(for: backup.udid)
    }

    private var isBrowsingEditedCopy: Bool {
        manager.hasEditedCopy(for: backup.udid)
    }

    /// A jump target's manifest entry, when this backup
    /// contains it. Nil while loading or when the file is
    /// not in this backup. Target 1 matches domain + path;
    /// target 2 matches by relativePath under any domain.
    private func liquidGlassEntry(for target: JumpTarget) -> FullBackupFileEntry? {
        entries.first {
            $0.relativePath == target.relativePath
                && (!target.strictDomain || $0.domain == target.domain)
        }
    }

    /// True once loading finished and there is no manifest
    /// to browse: Manifest.db missing/unreadable on an
    /// unfinished backup, or an unfinished backup with 0
    /// files in it. (A finished backup whose manifest cannot
    /// be read is a different failure and keeps its own
    /// error card with retry actions below.)
    private var showUnfinishedState: Bool {
        guard didLoad else { return false }
        if loadError != nil { return !backup.finished }
        return !backup.finished && entries.isEmpty
    }

    private var isSearching: Bool { !searchText.isEmpty }

    private var filteredEntries: [FullBackupFileEntry] {
        guard isSearching else { return entries }
        let needle = searchText.lowercased()
        return entries.filter {
            $0.domain.lowercased().contains(needle)
                || $0.relativePath.lowercased().contains(needle)
        }
    }

    /// One folder row in the file-manager view.
    private struct BrowserFolder: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    /// Path components of an entry below the current folder.
    /// folderPath is [domain, subfolder, ...]; the returned
    /// components are the entry's relativePath split, after
    /// dropping the subfolders already descended into. Nil
    /// when the entry is not under the current folder. The
    /// first `descended` components must EQUAL the drilled-in
    /// subfolders — merely counting them would leak files
    /// from sibling folders (e.g. Library/SMS/sms.db into
    /// Library/Preferences) at depth 2 and below.
    private func remainingComponents(of entry: FullBackupFileEntry) -> [String]? {
        guard !folderPath.isEmpty else { return nil }
        guard entry.domain == folderPath[0] else { return nil }
        let parts = entry.relativePath.split(separator: "/").map(String.init)
        let descended = folderPath.count - 1
        guard parts.count > descended else { return nil }
        guard Array(parts.prefix(descended)) == Array(folderPath.dropFirst()) else { return nil }
        return Array(parts.dropFirst(descended))
    }

    /// Subfolders at the current folder, with the number of
    /// files below each (recursive). At the top level the
    /// "folders" are the domains.
    private var currentFolders: [BrowserFolder] {
        if folderPath.isEmpty {
            let grouped = Dictionary(grouping: entries, by: \.domain)
            return grouped.keys.sorted().map {
                BrowserFolder(name: $0, count: grouped[$0]?.count ?? 0)
            }
        }
        var counts: [String: Int] = [:]
        for entry in entries {
            guard let parts = remainingComponents(of: entry), parts.count > 1 else { continue }
            counts[parts[0], default: 0] += 1
        }
        return counts.keys.sorted().map {
            BrowserFolder(name: $0, count: counts[$0] ?? 0)
        }
    }

    /// Files directly inside the current folder, sorted by
    /// path. Empty at the top level — every file belongs to
    /// a domain.
    private var currentFiles: [FullBackupFileEntry] {
        guard !folderPath.isEmpty else { return [] }
        return entries.filter {
            guard let parts = remainingComponents(of: $0) else { return false }
            return parts.count == 1
        }.sorted { $0.relativePath < $1.relativePath }
    }

    /// Breadcrumb crumbs: the backup name, then each folder
    /// in the drill-down path. Tapping crumb i jumps back up
    /// to folderPath.prefix(i).
    private var breadcrumb: [String] {
        [backup.deviceName] + folderPath
    }

    /// Display name of the current folder: last component,
    /// or the backup name at the top level.
    private var currentFolderName: String {
        folderPath.last ?? backup.deviceName
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard(
                header: backup.deviceName,
                footer: isBrowsingEditedCopy
                    ? wtLang.tr("Edited copy") + " — " + manager.editedDir(for: backup.udid).path
                    : wtLang.tr("Pristine copy") + " — " + manager.pristineDir(for: backup.udid).path
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("iOS \(backup.productVersion) · \(backup.formattedSize) · \(wtLang.tr("Files: %d", entries.count))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(wtLang.tr(backup.finished ? "Finished" : "Unfinished"))
                        .font(.caption)
                        .foregroundStyle(backup.finished ? Color.secondary : Color.orange)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            if !didLoad && loadError == nil {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Reading the backup…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if showUnfinishedState {
                // Unfinished backup: Manifest.db never
                // appeared, so there is nothing to browse.
                // Explain why, and offer Retry or Delete.
                // The file list, jump, search and Add File
                // all need the manifest, so they stay hidden.
                WTSectionCard(header: wtLang.tr("Unfinished"), headerIcon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(wtLang.tr("This backup never finished — 0 files were transferred, so the device never created Manifest.db. That file only appears once the backup starts transferring files."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            manager.startBackup()
                            dismiss()
                        } label: {
                            Label(wtLang.tr("Retry Backup"), systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .disabled(manager.isBackingUp)
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label(wtLang.tr("Delete Unfinished Backup"), systemImage: "trash")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if let loadError {
                // Finished backup whose manifest cannot be
                // read — a different failure from an
                // unfinished backup, so it keeps its own
                // card instead of the unfinished state.
                // The Finished badge above stays honest
                // (the device did finish); the card shows
                // the specific reason, a re-read retry, and
                // Retry Backup + Delete Backup. The backup
                // is NOT relabelled Unfinished.
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(wtLang.tr("The backup finished, but its Manifest.db could not be read."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(loadError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            retryLoad()
                        } label: {
                            Label(wtLang.tr("Try Again"), systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        Button {
                            manager.startBackup()
                            dismiss()
                        } label: {
                            Label(wtLang.tr("Retry Backup"), systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .disabled(manager.isBackingUp)
                        Button(role: .destructive) {
                            showDeleteFinishedConfirm = true
                        } label: {
                            Label(wtLang.tr("Delete Backup"), systemImage: "trash")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if entries.isEmpty {
                WTSectionCard {
                    Text(wtLang.tr("No files in this backup."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            } else {
                // Jump to the Liquid Glass targets: the
                // feature-flags Global.plist and the
                // per-domain SwiftUI flag plist. Each row
                // resolves its file inside the loaded
                // manifest; when a file is not in this
                // backup the inline note says so and the row
                // stays disabled — never a dead navigation.
                // The footer states both unknowns honestly:
                // neither file is claimed authoritative.
                WTSectionCard(
                    header: wtLang.tr("Jump to Liquid Glass keys"),
                    headerIcon: "magnifyingglass",
                    footer: wtLang.tr("Whether iOS reads the Domain file or Global.plist is unverified — the device test decides.") + " " + wtLang.tr("Whether this Domain file is even included in a backup is unverified.")
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(Self.liquidGlassTargets.enumerated()), id: \.element.relativePath) { index, target in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            let entry = liquidGlassEntry(for: target)
                            Button {
                                if let entry {
                                    jumpEntry = entry
                                    jumpActive = true
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.fill")
                                        .foregroundStyle(.secondary)
                                    Text("\(target.domain)/\(target.relativePath)")
                                        .font(.system(.caption, design: .monospaced))
                                        .lineLimit(2)
                                    Spacer(minLength: 0)
                                    if entry != nil {
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(entry == nil)
                            if entry == nil {
                                Text(wtLang.tr("The Liquid Glass file is not in this backup."))
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                            }
                        }
                    }
                }
                .background(
                    NavigationLink("", destination: Group {
                        if let jumpEntry {
                            FullBackupFileDetailView(backup: backup, entry: jumpEntry)
                        }
                    }, isActive: $jumpActive)
                )

                WTSectionCard(header: wtLang.tr("Search all files"), headerIcon: "magnifyingglass") {
                    TextField(wtLang.tr("Search"), text: $searchText)
                        .disableAutocorrection(true)
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                }

                if isSearching {
                    // Flat matching results across domain +
                    // path, no folder grouping while searching.
                    if filteredEntries.isEmpty {
                        WTSectionCard {
                            Text(wtLang.tr("No matching files."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                    } else {
                        WTSectionCard(header: wtLang.tr("Files: %d", filteredEntries.count)) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                                    if index > 0 {
                                        Divider()
                                            .padding(.leading, 14)
                                    }
                                    searchResultRow(entry)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } else {
                    // Breadcrumb: tap a crumb to go up.
                    WTSectionCard {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(breadcrumb.enumerated()), id: \.offset) { index, crumb in
                                    if index > 0 {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Button {
                                        folderPath = Array(folderPath.prefix(index))
                                    } label: {
                                        Text(crumb)
                                            .font(.caption.weight(index == breadcrumb.count - 1 ? .semibold : .regular))
                                            .foregroundStyle(index == breadcrumb.count - 1 ? Color.primary : Color.accentColor)
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(index == breadcrumb.count - 1)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                    }

                    WTSectionCard(header: currentFolderName, headerIcon: "folder") {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(currentFolders.enumerated()), id: \.element.id) { index, folder in
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                Button {
                                    folderPath.append(folder.name)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "folder.fill")
                                            .foregroundStyle(Color.accentColor)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(folder.name)
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(1)
                                            Text(wtLang.tr("Files: %d", folder.count))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            ForEach(Array(currentFiles.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 || !currentFolders.isEmpty {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                NavigationLink {
                                    FullBackupFileDetailView(backup: backup, entry: entry)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "doc")
                                            .foregroundStyle(.secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(fileName(of: entry))
                                                .font(.system(.caption, design: .monospaced))
                                                .lineLimit(2)
                                            Text(ByteCountFormatter.string(fromByteCount: entry.blobSize, countStyle: .file))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                WTSectionCard {
                    Button {
                        showAddFile = true
                    } label: {
                        Label(wtLang.tr("Add File"), systemImage: "plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 14)
                    Button {
                        showCreateFolder = true
                    } label: {
                        Label(wtLang.tr("Create Folder"), systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Repair Manifest (edited copy only):
                    // fixes rows whose timestamps are not
                    // plain numbers, so the iPhone accepts
                    // the manifest at restore. Only needed
                    // for backups edited by an older build.
                    if isBrowsingEditedCopy {
                        Divider().padding(.leading, 14)
                        Button {
                            showRepairConfirm = true
                        } label: {
                            Label(wtLang.tr("Repair Manifest"), systemImage: "wrench.and.screwdriver")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isRepairing)
                    }
                }
                // Re-read the manifest when an Add / Create
                // sheet dismisses (2026-12-04 audit): the
                // sheet may have created the edited duplicate
                // and added a row to it, and the entries loaded
                // onAppear are otherwise stale — the new file
                // or folder would not appear until leaving and
                // re-entering the browser.
                .sheet(isPresented: $showAddFile, onDismiss: { loadEntries() }) {
                    FullBackupAddFileSheet(backup: backup)
                }
                .sheet(isPresented: $showCreateFolder, onDismiss: { loadEntries() }) {
                    FullBackupCreateFolderSheet(backup: backup)
                }
            }
        }
        .navigationTitle(wtLang.tr("Browse Backup"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(wtLang.tr("Delete this backup?"), isPresented: $showDeleteFinishedConfirm) {
            Button(wtLang.tr("Delete"), role: .destructive) {
                manager.deleteBackup(udid: backup.udid)
                dismiss()
            }
            Button(wtLang.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(wtLang.tr("This deletes the backup from this iPhone. It cannot be undone."))
        }
        .alert(wtLang.tr("Delete this unfinished backup?"), isPresented: $showDeleteConfirm) {
            Button(wtLang.tr("Delete"), role: .destructive) {
                manager.deleteBackup(udid: backup.udid)
                dismiss()
            }
            Button(wtLang.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(wtLang.tr("This deletes the unfinished backup from this iPhone. It cannot be undone."))
        }
        .alert(wtLang.tr("Repair this manifest?"), isPresented: $showRepairConfirm) {
            Button(wtLang.tr("Repair")) {
                runRepair()
            }
            Button(wtLang.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(wtLang.tr("Scans the edited backup's manifest and fixes rows whose timestamps are not plain numbers, so the iPhone accepts it at restore. The pristine backup is never touched."))
        }
        .alert(wtLang.tr("Manifest repair"), isPresented: $showRepairResult) {
            Button(wtLang.tr("OK"), role: .cancel) {}
        } message: {
            Text(repairMessage ?? "")
        }
        .onAppear {
            loadEntries()
        }
    }

    /// Run the manifest repair off the main thread (it scans
    /// every row), then show the result and re-read the
    /// manifest.
    private func runRepair() {
        isRepairing = true
        let dir = browseDir
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FullBackupManifestWriter.repairTimestamps(backupDir: dir)
            DispatchQueue.main.async {
                isRepairing = false
                switch result {
                case .success(let message):
                    repairMessage = message
                    loadEntries()
                case .failure(let error):
                    repairMessage = error.message
                }
                showRepairResult = true
            }
        }
    }

    /// One flat search-result row: full domain/path so a
    /// match is identifiable outside its folder.
    private func searchResultRow(_ entry: FullBackupFileEntry) -> some View {
        NavigationLink {
            FullBackupFileDetailView(backup: backup, entry: entry)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.domain)/\(entry.relativePath)")
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2)
                Text(ByteCountFormatter.string(fromByteCount: entry.blobSize, countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Last path component of an entry's relativePath.
    private func fileName(of entry: FullBackupFileEntry) -> String {
        entry.relativePath.split(separator: "/").last.map(String.init) ?? entry.relativePath
    }

    /// Re-read the manifest after a failed load (the
    /// "Try Again" button on the finished-but-unreadable
    /// card). Resets the loading state so the spinner
    /// shows again while the direct reader runs.
    private func retryLoad() {
        didLoad = false
        loadError = nil
        entries = []
        loadEntries()
    }

    private func loadEntries() {
        let dir = browseDir
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let found = try FullBackupManifestReader.listFiles(backupDir: dir)
                Task { @MainActor in
                    self.entries = found
                    self.loadError = nil
                    self.didLoad = true
                }
            } catch {
                Task { @MainActor in
                    self.loadError = (error as? FullBackupManifestError)?.message
                        ?? wtLang.tr("Could not read this backup's Manifest.db.")
                    self.didLoad = true
                }
            }
        }
    }
}

// MARK: - File detail
//
// Shows the blob for one manifest row: domain, path,
// fileID, size, SHA-1. Plist files open in the general
// PlistEditor engine (on the EDITED duplicate — the editor
// never sees the pristine blob); text files open in a plain
// viewer; anything else shows size + blob hash only.
//
// The Manifest inspector dumps the decoded MBFile blob keys
// for the selected file — that dump is how the first real
// iOS 27 backup answers the manifest question, and it is
// recorded to the Log.

struct FullBackupFileDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    let backup: FullBackupSummary
    let entry: FullBackupFileEntry

    @Environment(\.dismiss) private var dismiss
    @State private var blobData: Data? = nil
    @State private var blobMissing = false
    @State private var inspectorDump: String? = nil
    @State private var commitMessage: String? = nil
    @State private var commitFailed = false
    @State private var isCommitting = false
    @State private var isPreparingCopy = false
    @State private var editedBlobPath: String? = nil
    @State private var showPlistEditor = false
    @State private var prepareError: String? = nil
    @State private var showRestorePrompt = false
    @State private var showRestoreConfirm = false
    @State private var showDeleteFileConfirm = false
    @State private var isDeletingFile = false
    @State private var deleteFileMessage: String? = nil
    @State private var deleteFileFailed = false

    /// True when the blob in the edited copy differs from the
    /// pristine blob — i.e. this file has a saved edit.
    /// (The manager API is still named isFileStaged; this
    /// view-local name is the view's own wording.)
    private var isEdited: Bool {
        manager.isFileStaged(udid: backup.udid, fileID: entry.fileID)
    }

    private var editedBlobURL: URL {
        FullBackupManifestReader.blobURL(backupDir: manager.editedDir(for: backup.udid), fileID: entry.fileID)
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: wtLang.tr("File"), headerIcon: "doc") {
                VStack(alignment: .leading, spacing: 0) {
                    detailRow(wtLang.tr("Domain"), entry.domain)
                    Divider().padding(.leading, 14)
                    detailRow("Path", entry.relativePath)
                    Divider().padding(.leading, 14)
                    detailRow(wtLang.tr("File ID"), entry.fileID)
                    Divider().padding(.leading, 14)
                    if let data = blobData {
                        detailRow(wtLang.tr("Size"), ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                        Divider().padding(.leading, 14)
                        detailRow("SHA-1", FullBackupHash.sha1Hex(of: data))
                    }
                }
            }
            .wtMenuTopDropIn()

            if blobMissing {
                WTSectionCard {
                    Text(wtLang.tr("Could not read this backup's Manifest.db."))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }

            // Manifest inspector — dumps the decoded
            // `file`-blob plist keys for this file and
            // records the dump to the Log.
            WTSectionCard(footer: wtLang.tr("Manifest dump saved to the Log.")) {
                Button {
                    inspectorDump = FullBackupManifestReader.inspectFileBlob(
                        backupDir: manager.pristineDir(for: backup.udid),
                        entry: entry
                    )
                } label: {
                    Label(wtLang.tr("Manifest inspector"), systemImage: "list.bullet.rectangle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let inspectorDump {
                WTSectionCard(header: wtLang.tr("Manifest inspector")) {
                    Text(inspectorDump)
                        .font(.system(.caption, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }

            if entry.isPlist {
                WTSectionCard(
                    header: wtLang.tr("Property List"),
                    footer: wtLang.tr("Edits happen in the edited copy — the pristine backup is never touched.")
                ) {
                    Button {
                        openInPlistEditor()
                    } label: {
                        Label(wtLang.tr("Open in Plist Editor"), systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isPreparingCopy)
                }
                .background(
                    NavigationLink("", destination: Group {
                        if let editedBlobPath {
                            PlistEditorView(manager: AppDataManager.shared, path: editedBlobPath, name: entry.relativePath)
                        }
                    }, isActive: $showPlistEditor)
                )
                if let prepareError {
                    WTSectionCard {
                        Text(prepareError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
            } else if let data = blobData, isTextData(data) {
                NavigationLink {
                    FullBackupTextViewerView(title: entry.relativePath, data: data)
                } label: {
                    WTSectionCard {
                        HStack {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                            Text(wtLang.tr("Text File"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
            }

            // Saved edit + commit. Save writes the edit into
            // the backup for real (blob rewritten, Manifest.db
            // Size updated) — the honest caveat is that the
            // device has not yet proven it accepts the edit
            // on restore. The edited file can still be
            // exported and checked.
            if isEdited {
                WTSectionCard(
                    header: wtLang.tr("Edited copy"),
                    footer: wtLang.tr("This edit is saved into the backup. Whether the device accepts it on restore is unverified until a restore is tested.")
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(wtLang.tr("Edit saved — the edited file is saved in the edited copy and the backup manifest has been updated."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        Divider().padding(.leading, 14)
                        Button {
                            commitEdit()
                        } label: {
                            Text(isCommitting ? wtLang.tr("Saving…") : wtLang.tr("Save to backup"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isCommitting)
                        Divider().padding(.leading, 14)
                        ShareLink(item: editedBlobURL, preview: SharePreview(entry.relativePath)) {
                            Label(wtLang.tr("Export Edited File"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let commitMessage {
                    WTSectionCard {
                        Text(commitMessage)
                            .font(.caption)
                            .foregroundStyle(commitFailed ? .orange : .secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
            }

            // Delete this one file from the EDITED duplicate
            // only — the pristine backup is never touched.
            // After a delete, Add File accepts the same path
            // again, so a bad add (for example an empty file)
            // can be fixed without deleting the whole backup.
            // Folders cannot be deleted (their children rows
            // would be orphaned).
            if entry.flags == 1 {
                WTSectionCard(
                    header: wtLang.tr("Delete File"),
                    footer: wtLang.tr("This deletes the file from the edited backup only. The pristine backup is never touched.")
                ) {
                    Button {
                        showDeleteFileConfirm = true
                    } label: {
                        Label(isDeletingFile ? wtLang.tr("Deleting…") : wtLang.tr("Delete File"), systemImage: "trash")
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeletingFile)
                }

                if let deleteFileMessage {
                    WTSectionCard {
                        Text(deleteFileMessage)
                            .font(.caption)
                            .foregroundStyle(deleteFileFailed ? .orange : .secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
            }
        }
        .navigationTitle(entry.relativePath)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadBlob()
        }
        // "Ready to restore?" — hardcoded English, exactly as
        // the user worded it (not via WTLang). "Later" dismisses
        // only; "Now" opens the restore confirm sheet for this
        // backup, which lists the saved modifications.
        .alert("Ready to restore?", isPresented: $showRestorePrompt) {
            Button("Later", role: .cancel) {}
            Button("Now") { showRestoreConfirm = true }
        }
        .sheet(isPresented: $showRestoreConfirm) {
            FullBackupRestoreConfirmView(backup: backup, modifiedFiles: manager.modifiedFiles(udid: backup.udid))
        }
        .alert(wtLang.tr("Delete this file?"), isPresented: $showDeleteFileConfirm) {
            Button(wtLang.tr("Delete"), role: .destructive) {
                deleteFile()
            }
            Button(wtLang.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(wtLang.tr("This deletes %@ from the edited backup only. The pristine backup is never touched. It cannot be undone.", "\(entry.domain)/\(entry.relativePath)"))
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func loadBlob() {
        let dir = manager.hasEditedCopy(for: backup.udid)
            ? manager.editedDir(for: backup.udid)
            : manager.pristineDir(for: backup.udid)
        DispatchQueue.global(qos: .userInitiated).async {
            var data = try? Data(contentsOf: FullBackupManifestReader.blobURL(backupDir: dir, fileID: entry.fileID))
            if data == nil {
                data = FullBackupManifestReader.fileBlob(backupDir: dir, fileID: entry.fileID)
            }
            let loaded = data
            Task { @MainActor in
                self.blobData = loaded
                self.blobMissing = loaded == nil
            }
        }
    }

    /// Prepare the edited duplicate, then open the blob
    /// inside it in the general PlistEditor engine.
    private func openInPlistEditor() {
        prepareError = nil
        isPreparingCopy = true
        manager.prepareEditedCopy(for: backup.udid) { result in
            Task { @MainActor in
                self.isPreparingCopy = false
                switch result {
                case .success(let dir):
                    self.editedBlobPath = FullBackupManifestReader.blobURL(backupDir: dir, fileID: entry.fileID).path
                    self.showPlistEditor = true
                case .failure(let message):
                    self.prepareError = message.message
                }
            }
        }
    }

    /// Save the edit into the backup: sync Manifest.db's Size
    /// to the edited blob's byte count (FullBackupManifestWriter
    /// does the write). On success the "Ready to restore?"
    /// popup offers the restore flow for this backup.
    private func commitEdit() {
        guard !isCommitting else { return }
        isCommitting = true
        commitMessage = nil
        commitFailed = false
        let dir = manager.editedDir(for: backup.udid)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FullBackupManifestWriter.commitEditedBlob(backupDir: dir, fileID: entry.fileID)
            Task { @MainActor in
                self.isCommitting = false
                switch result {
                case .success(let message):
                    self.commitMessage = message
                    self.commitFailed = false
                    print("[FullBackup] commit: \(message)")
                    self.showRestorePrompt = true
                case .failure(let error):
                    self.commitMessage = error.message
                    self.commitFailed = true
                    print("[FullBackup] commit failed: \(error.message)")
                }
            }
        }
    }

    /// Delete this file from the edited duplicate (the
    /// edited copy is prepared first when it does not exist
    /// yet, exactly like Open in Plist Editor). On success
    /// the detail view dismisses — the browser re-reads the
    /// manifest on appear, so the deleted file is gone from
    /// the list and Add File accepts the path again.
    private func deleteFile() {
        guard !isDeletingFile else { return }
        isDeletingFile = true
        deleteFileMessage = nil
        deleteFileFailed = false
        let domain = entry.domain
        let relativePath = entry.relativePath
        manager.prepareEditedCopy(for: backup.udid) { result in
            switch result {
            case .failure(let error):
                Task { @MainActor in
                    self.isDeletingFile = false
                    self.deleteFileMessage = error.message
                    self.deleteFileFailed = true
                }
            case .success(let dir):
                DispatchQueue.global(qos: .userInitiated).async {
                    let deleteResult = FullBackupManifestWriter.deleteFile(
                        backupDir: dir, domain: domain, relativePath: relativePath
                    )
                    Task { @MainActor in
                        self.isDeletingFile = false
                        switch deleteResult {
                        case .success(let message):
                            self.deleteFileMessage = message
                            self.deleteFileFailed = false
                            print("[FullBackup] delete file: \(message)")
                            self.dismiss()
                        case .failure(let error):
                            self.deleteFileMessage = error.message
                            self.deleteFileFailed = true
                            print("[FullBackup] delete file failed: \(error.message)")
                        }
                    }
                }
            }
        }
    }

    /// Text when the blob decodes as UTF-8 and holds no NUL
    /// bytes (a binary file that happens to decode is not
    /// shown as text).
    private func isTextData(_ data: Data) -> Bool {
        guard !data.isEmpty, !data.contains(0),
              String(data: data, encoding: .utf8) != nil else { return false }
        return true
    }
}

// MARK: - Plain text viewer

struct FullBackupTextViewerView: View {
    let title: String
    let data: Data

    var body: some View {
        ScrollView {
            Text(String(data: data, encoding: .utf8) ?? "")
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Add file to the edited backup
//
// New blob + new Manifest.db row. The content comes from a
// file the user picks (Choose File) — its RAW BYTES become
// the blob, so a .plist arrives byte-exact. There is no
// copy-paste in this flow: the tester saves the file to
// Files first (for example from Telegram), then picks it
// here. The add writes into the edited copy for real;
// whether the device accepts it on restore is unverified
// until a restore is tested.

struct FullBackupAddFileSheet: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    let backup: FullBackupSummary

    @Environment(\.dismiss) private var dismiss
    @State private var domain = "HomeDomain"
    @State private var relativePath = ""
    @State private var chosenFileName: String? = nil
    @State private var chosenData: Data? = nil
    @State private var showFileImporter = false
    @State private var message: String? = nil
    @State private var failed = false
    @State private var isWorking = false
    @State private var isPreparingCopy = false
    @State private var showRestorePrompt = false
    @State private var showRestoreConfirm = false

    var body: some View {
        NavigationStack {
            WTGlassPage {
                WTSectionCard(
                    header: wtLang.tr("Add File"),
                    footer: wtLang.tr("Save the file to Files first (for example from Telegram), then choose it here. This edit is saved into the backup. Whether the device accepts it on restore is unverified until a restore is tested.")
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        TextField("HomeDomain", text: $domain)
                            .disableAutocorrection(true)
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        Divider().padding(.leading, 14)
                        TextField("Library/Preferences/com.example.plist", text: $relativePath)
                            .disableAutocorrection(true)
                            .textInputAutocapitalization(.never)
                            .font(.system(.body, design: .monospaced))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        Divider().padding(.leading, 14)
                        Button {
                            showFileImporter = true
                        } label: {
                            HStack {
                                Image(systemName: "doc.badge.plus")
                                    .foregroundStyle(.secondary)
                                Text(chosenFileName ?? wtLang.tr("Choose File"))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .foregroundStyle(chosenFileName == nil ? .secondary : .primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let data = chosenData {
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .wtMenuTopDropIn()

                if let message {
                    WTSectionCard {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(failed ? .orange : .secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                WTSectionCard {
                    Button {
                        addFile()
                    } label: {
                        Text(isWorking ? wtLang.tr("Saving…") : wtLang.tr("Add File"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(isWorking || isPreparingCopy || chosenData == nil
                        || domain.trimmingCharacters(in: .whitespaces).isEmpty
                        || relativePath.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                // Generate the verified Global.plist in-app —
                // no file to pick, no paste: the app writes the
                // exact bytes itself (see generateGlobalPlist).
                WTSectionCard(
                    header: wtLang.tr("Generate Global.plist"),
                    footer: wtLang.tr("Creates the verified Global.plist that turns Liquid Glass off and adds it as SystemPreferencesDomain / FeatureFlags/Global.plist.")
                ) {
                    Button {
                        generateGlobalPlist()
                    } label: {
                        Text(isWorking ? wtLang.tr("Saving…") : wtLang.tr("Generate Global.plist"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(isWorking || isPreparingCopy)
                }
            }
            .navigationTitle(wtLang.tr("Add File"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(wtLang.tr("Cancel")) { dismiss() }
                }
            }
            // Any file can be picked — Add File is generic.
            // The writer validates the bytes (empty refused;
            // a .plist target must parse as a property list)
            // before writing anything.
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    readChosenFile(url)
                case .failure(let error):
                    message = "Could not open the file picker (\(error.localizedDescription))."
                    failed = true
                }
            }
            // Same "Ready to restore?" popup as after Save
            // (hardcoded English, exactly as the user worded
            // it — not via WTLang). "Later" dismisses only;
            // "Now" opens the restore confirm sheet.
            .alert("Ready to restore?", isPresented: $showRestorePrompt) {
                Button("Later", role: .cancel) {}
                Button("Now") { showRestoreConfirm = true }
            }
            .sheet(isPresented: $showRestoreConfirm) {
                FullBackupRestoreConfirmView(backup: backup, modifiedFiles: manager.modifiedFiles(udid: backup.udid))
            }
        }
    }

    /// Read the picked file's raw bytes into the sheet.
    /// An empty file is refused at pick time (the writer
    /// refuses it again — this is only the early message).
    /// A .plist target is validated by the writer on Add.
    private func readChosenFile(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            message = "Could not read the chosen file."
            failed = true
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = try? Data(contentsOf: url) else {
            message = "Could not read the chosen file."
            failed = true
            return
        }
        guard !data.isEmpty else {
            message = "The chosen file is empty — choose a file with content."
            failed = true
            return
        }
        chosenFileName = url.lastPathComponent
        chosenData = data
        message = nil
        failed = false
    }

    /// Shared edited-copy write for Add File and Generate:
    /// prepare the edited duplicate, run the writer on a
    /// background queue, report the result. On success the
    /// "Ready to restore?" popup offers the restore flow.
    private func runEditedWrite(_ work: @escaping (URL) -> Result<String, FullBackupManifestError>, logLabel: String) {
        guard !isWorking else { return }
        isWorking = true
        isPreparingCopy = true
        message = nil
        failed = false
        manager.prepareEditedCopy(for: backup.udid) { result in
            switch result {
            case .failure(let error):
                Task { @MainActor in
                    self.isWorking = false
                    self.isPreparingCopy = false
                    self.message = error.message
                    self.failed = true
                }
            case .success(let dir):
                DispatchQueue.global(qos: .userInitiated).async {
                    let writeResult = work(dir)
                    Task { @MainActor in
                        self.isWorking = false
                        self.isPreparingCopy = false
                        switch writeResult {
                        case .success(let message):
                            self.message = message
                            self.failed = false
                            print("[FullBackup] \(logLabel): \(message)")
                            self.showRestorePrompt = true
                        case .failure(let error):
                            self.message = error.message
                            self.failed = true
                            print("[FullBackup] \(logLabel) failed: \(error.message)")
                        }
                    }
                }
            }
        }
    }

    private func addFile() {
        guard let data = chosenData, !data.isEmpty else {
            message = "Choose a file first."
            failed = true
            return
        }
        let domain = domain.trimmingCharacters(in: .whitespaces)
        let relativePath = relativePath.trimmingCharacters(in: .whitespaces)
        runEditedWrite({ dir in
            FullBackupManifestWriter.addFile(
                backupDir: dir, domain: domain, relativePath: relativePath, data: data
            )
        }, logLabel: "add file")
    }

    /// Generate the verified Global.plist in-app and add it
    /// as SystemPreferencesDomain / FeatureFlags/Global.plist
    /// (same write path as Add File). Refuses honestly when
    /// the file already exists — delete it first, then
    /// generate again.
    private func generateGlobalPlist() {
        runEditedWrite({ dir in
            FullBackupManifestWriter.generateGlobalPlist(backupDir: dir)
        }, logLabel: "generate Global.plist")
    }
}

// MARK: - Create folder in the edited backup
//
// New Manifest.db directory row, no blob file on disk.
// The folder is created in the edited copy for real;
// whether the device accepts it on restore is unverified
// until a restore is tested.

struct FullBackupCreateFolderSheet: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    let backup: FullBackupSummary

    @Environment(\.dismiss) private var dismiss
    @State private var domain = "SystemPreferencesDomain"
    @State private var folderPath = ""
    @State private var message: String? = nil
    @State private var failed = false
    @State private var isWorking = false
    @State private var isPreparingCopy = false
    @State private var showRestorePrompt = false
    @State private var showRestoreConfirm = false

    var body: some View {
        NavigationStack {
            WTGlassPage {
                WTSectionCard(
                    header: wtLang.tr("Create Folder"),
                    footer: wtLang.tr("This edit is saved into the backup. Whether the device accepts it on restore is unverified until a restore is tested.")
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        TextField("SystemPreferencesDomain", text: $domain)
                            .disableAutocorrection(true)
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        Divider().padding(.leading, 14)
                        TextField("FeatureFlags", text: $folderPath)
                            .disableAutocorrection(true)
                            .textInputAutocapitalization(.never)
                            .font(.system(.body, design: .monospaced))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                    }
                }
                .wtMenuTopDropIn()

                if let message {
                    WTSectionCard {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(failed ? .orange : .secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                WTSectionCard {
                    Button {
                        createFolder()
                    } label: {
                        Text(isWorking ? wtLang.tr("Saving…") : wtLang.tr("Create Folder"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(isWorking || isPreparingCopy
                        || domain.trimmingCharacters(in: .whitespaces).isEmpty
                        || folderPath.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle(wtLang.tr("Create Folder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(wtLang.tr("Cancel")) { dismiss() }
                }
            }
            // Same "Ready to restore?" popup as after Save
            // (hardcoded English, exactly as the user worded
            // it — not via WTLang). "Later" dismisses only;
            // "Now" opens the restore confirm sheet.
            .alert("Ready to restore?", isPresented: $showRestorePrompt) {
                Button("Later", role: .cancel) {}
                Button("Now") { showRestoreConfirm = true }
            }
            .sheet(isPresented: $showRestoreConfirm) {
                FullBackupRestoreConfirmView(backup: backup, modifiedFiles: manager.modifiedFiles(udid: backup.udid))
            }
        }
    }

    private func createFolder() {
        guard !isWorking else { return }
        isWorking = true
        isPreparingCopy = true
        message = nil
        failed = false
        let domain = domain.trimmingCharacters(in: .whitespaces)
        var folderPath = folderPath.trimmingCharacters(in: .whitespaces)
        while folderPath.hasSuffix("/") { folderPath.removeLast() }
        guard !folderPath.isEmpty else {
            isWorking = false
            isPreparingCopy = false
            message = "Enter a folder path — nothing was created."
            failed = true
            return
        }
        guard !folderPath.hasPrefix("/") else {
            isWorking = false
            isPreparingCopy = false
            message = "Folder paths are relative — do not start with \"/\". Nothing was created."
            failed = true
            return
        }
        guard !folderPath.split(separator: "/").contains("..") else {
            isWorking = false
            isPreparingCopy = false
            message = "Folder paths cannot contain \"..\". Nothing was created."
            failed = true
            return
        }
        manager.prepareEditedCopy(for: backup.udid) { result in
            switch result {
            case .failure(let error):
                Task { @MainActor in
                    self.isWorking = false
                    self.isPreparingCopy = false
                    self.message = error.message
                    self.failed = true
                }
            case .success(let dir):
                DispatchQueue.global(qos: .userInitiated).async {
                    let addResult = FullBackupManifestWriter.addFolder(
                        backupDir: dir, domain: domain, relativePath: folderPath
                    )
                    Task { @MainActor in
                        self.isWorking = false
                        self.isPreparingCopy = false
                        switch addResult {
                        case .success(let message):
                            self.message = message
                            self.failed = false
                            print("[FullBackup] create folder: \(message)")
                            self.showRestorePrompt = true
                        case .failure(let error):
                            self.message = error.message
                            self.failed = true
                            print("[FullBackup] create folder failed: \(error.message)")
                        }
                    }
                }
            }
        }
    }
}
