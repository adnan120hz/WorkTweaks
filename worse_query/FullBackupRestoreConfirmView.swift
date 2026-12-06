import SwiftUI

// MARK: - Restore confirmation (Phase 3)
//
// Confirms a FULL restore of the MODIFIED backup only —
// the backup with the user's saved edits. A raw/unmodified
// backup can never reach this view: the Restore section in
// FullBackupView lists only backups with saved modifications
// (manager.hasSavedModifications), and the pre-restore checks
// below refuse a backup that was not modified.
//
// On appear the view runs FullBackupRestore.preRestoreChecks
// on a background queue against the EDITED duplicate
// (manager.editedDir) and shows any failure honestly, with
// the Confirm button disabled. Confirm calls
// manager.startRestore(backup:) and observes the manager's
// restore state: progress (bytes/files/stage) while
// isRestoring, the success message when restoreStatusMessage
// is set, the error when restoreError is set.
//
// Restore is whole-backup-or-nothing and does NOT reboot the
// device — the user restarts it manually after the restore
// finishes; the High Risk warning on this screen states the
// worst case in plain language. Restore has never run on any
// device — the first restore on the test phone is the real
// test, and whether the device accepts the updated Size is
// answered only by that test.

struct FullBackupRestoreConfirmView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var manager = FullBackupManager.shared
    @Environment(\.dismiss) private var dismiss

    let backup: FullBackupSummary
    let modifiedFiles: [FullBackupModifiedFile]

    @State private var isChecking = false
    @State private var checksPassed = false
    @State private var checkError: String? = nil
    @State private var checksRun = false

    private var canConfirm: Bool {
        checksPassed && !modifiedFiles.isEmpty && !manager.isRestoring
    }

    var body: some View {
        NavigationStack {
            WTGlassPage {
                WTSectionCard(header: backup.deviceName, headerIcon: "externaldrive.fill") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("iOS \(backup.productVersion) · \(backup.formattedSize)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let date = backup.date {
                            Text(date, format: .dateTime.day().month().year().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(wtLang.tr(backup.finished ? "Finished" : "Unfinished"))
                            .font(.caption)
                            .foregroundStyle(backup.finished ? Color.secondary : Color.orange)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                WTSectionCard(header: wtLang.tr("Modified files"), headerIcon: "doc.text") {
                    if modifiedFiles.isEmpty {
                        Text(wtLang.tr("No modified files in this backup."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(modifiedFiles.enumerated()), id: \.element.id) { pair in
                                let index = pair.offset
                                let file = pair.element
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(file.domain)/\(file.relativePath)")
                                        .font(.system(.caption, design: .monospaced))
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Text(file.isAdded ? wtLang.tr("Added") : wtLang.tr("Edited"))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(file.isAdded ? Color.green : Color.orange)
                                        Text(ByteCountFormatter.string(fromByteCount: file.newSize, countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                WTSectionCard {
                    Text(wtLang.tr("This restore uses the MODIFIED backup — the one with your saved edits."))
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }

                WTSectionCard {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wtLang.tr("High Risk"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text(wtLang.tr("Restoring a backup replaces everything on this iPhone with the backup. The iPhone does NOT reboot by itself — restart it manually after the restore finishes. In the worst case, the iPhone will not boot and needs a recovery-mode firmware restore, which erases everything."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if isChecking {
                    WTSectionCard {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(wtLang.tr("Checking…"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                if let checkError {
                    WTSectionCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wtLang.tr("Pre-restore checks failed"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                            Text(checkError)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                if manager.isRestoring {
                    WTSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                ProgressView()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(wtLang.tr("Restoring…"))
                                        .font(.subheadline.weight(.semibold))
                                    if !manager.restoreStage.isEmpty {
                                        Text(manager.restoreStage)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if manager.restoreBytesTotal > 0 {
                                ProgressView(value: Double(manager.restoreBytesDone), total: Double(manager.restoreBytesTotal))
                                Text(wtLang.tr("Restored: %@", ByteCountFormatter.string(fromByteCount: Int64(manager.restoreBytesDone), countStyle: .file)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(wtLang.tr("Files: %d", Int(manager.restoreFilesDone)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                if let status = manager.restoreStatusMessage {
                    WTSectionCard {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                if let error = manager.restoreError {
                    WTSectionCard {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                WTSectionCard {
                    Button(role: .destructive) {
                        SoundEffects.playTap()
                        manager.startRestore(backup: backup)
                    } label: {
                        Text(manager.isRestoring ? wtLang.tr("Restoring…") : wtLang.tr("Restore Backup"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canConfirm)
                }
            }
            .navigationTitle(wtLang.tr("Restore"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(wtLang.tr("Cancel")) { dismiss() }
                        .disabled(manager.isRestoring)
                }
            }
            .onAppear {
                runPreChecks()
            }
        }
    }

    /// Run the pre-restore checks once, off the main thread,
    /// against the EDITED duplicate — never the pristine
    /// backup. Any failure is shown honestly and leaves
    /// Confirm disabled.
    private func runPreChecks() {
        guard !checksRun else { return }
        checksRun = true
        isChecking = true
        checkError = nil
        checksPassed = false
        let dir = manager.editedDir(for: backup.udid)
        let udid = backup.udid
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FullBackupRestore.preRestoreChecks(backupDir: dir, udid: udid)
            Task { @MainActor in
                self.isChecking = false
                switch result {
                case .success:
                    self.checksPassed = true
                    print("[FullBackup] pre-restore checks passed for \(udid)")
                case .failure(let error):
                    self.checkError = self.restoreErrorMessage(error)
                    print("[FullBackup] pre-restore checks failed for \(udid): \(self.checkError ?? "")")
                }
            }
        }
    }

    /// FullBackupRestore.RestoreError carries its message as
    /// an associated String on every case and has no message
    /// accessor — this local mapping extracts it without
    /// touching that file.
    private func restoreErrorMessage(_ error: FullBackupRestore.RestoreError) -> String {
        switch error {
        case .preCheckFailed(let message), .restoreFailed(let message):
            return message
        }
    }
}
