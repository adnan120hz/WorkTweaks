import SwiftUI
import Combine

// MARK: - iOS 18 icon pack menu (WebClip, hotd0g delivery)
//
// FREE for everyone (user order 2026-12-13): no
// subscription, no quota. The only requirements are the
// signing ones below (iCloud Drive sync, paid developer
// certificate, Siri entitlement).
//
// Delivery CHANGED 2026-12-13 (user order): NOT a partial
// restore anymore and NOT high risk. The same WebClip
// payload is written directly to
// /private/var/mobile/Library/WebClips through a hotd0g /
// Facet grant (WebClipHotd0gRunner in WebClipIconPack.swift).
// So this menu shows NO HIGH RISK label, NO pairing/VPN
// transport gate, NO Find My / encrypted-backup warnings
// and NO iOS 27 photo/video backup warnings — none of that
// applies to a direct write. (The Sandbox row badge and any
// photo-backup gate outside this file are the integrator's
// to remove; see the handoff notes.)
//
// Requirements, shown in the menu itself and never blocking
// opening it: iCloud Drive sync ON, paid developer
// certificate with matching bundle ID, Siri entitlement.
// If a requirement is missing the grant fails and Apply
// says so honestly in the UI and Log.
//
// The menu applies a USER-SELECTED SUBSET of the 35 apps,
// not all-or-nothing. The two Cowabunga toggles are exposed:
// "Hide Display Names" (Title "") and "As App Clips"
// (IsAppClip).
//
// Removal: NOT built and NOT offered here. The menu says so
// honestly instead of shipping a remove button that has not
// been device-tested.
//
// Language: English source strings via wtLang.tr(...), the
// Indonesian values in newStringsIconPackHotd0gID at the
// bottom of this file for the coordinator to merge into the
// "id" table in WTLang.swift (same pattern as
// newStringsStatusBarID). Until merged, Indonesian falls
// back to English for the new strings — visible, not broken.

// MARK: - Requirements + credit card

/// Credit (catwithabaloon icons + Cowabunga Lite method,
/// both GPL-3.0) and the hotd0g requirements, shown in the
/// menu itself for everyone. This card never blocks
/// opening the menu; it only
/// states honestly what Apply needs to succeed.
struct IconPackWarningCard: View {
    @EnvironmentObject private var wtLang: WTLangStore

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.secondary)
                    Text(wtLang.tr("Requirements for iOS 18 Icon"))
                        .font(.subheadline.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(wtLang.tr("iCloud Drive sync must be turned on."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("This app must be signed with a paid developer certificate, and its bundle ID must match that certificate."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("The Siri entitlement must be present in the signing."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("If any requirement is missing, Apply fails honestly and says so — nothing is written."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text(wtLang.tr("No partial restore, no pairing file and no VPN tunnel are needed for this feature. No photo or video backup is needed either."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Icons are written directly as WebClips. If a write cannot be verified, everything from that run is rolled back."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text(wtLang.tr("Method by Cowabunga Lite (leminlimez) — GPL-3.0"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Icons by catwithabaloon — GPL-3.0"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

// MARK: - Apply section (hotd0g direct write)

/// Apply button with confirmation, progress, and result.
/// No transport gate: delivery is a direct hotd0g write, so
/// there is no pairing file or VPN to check. Free for
/// everyone — no subscription, no quota.
struct IconPackApplySection: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let selectedApps: [IconPackApp]
    let hideDisplayNames: Bool
    let asAppClips: Bool
    @State private var showConfirm = false
    @State private var isRunning = false
    @State private var progressText: String?
    @State private var resultMessage: String?
    @State private var resultIsError = false

    private var canApply: Bool {
        !selectedApps.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(wtLang.tr("Apply")) {
                SoundEffects.playTap()
                showConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunning || !canApply)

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
        .alert(wtLang.tr("Apply iOS 18 Icon?"), isPresented: $showConfirm) {
            Button(wtLang.tr("Cancel"), role: .cancel) {}
            Button(wtLang.tr("Apply")) { runApply() }
        } message: {
            Text(wtLang.tr("The selected icons are written directly as WebClips. Make sure iCloud Drive sync is on and the app is signed with a paid developer certificate."))
        }
    }

    private func runApply() {
        guard !isRunning else { return }
        // First line on disk immediately on tap, before any
        // background work (same pattern as Status Bar), so a
        // Log copied at any point proves Apply was pressed.
        Console.logLineSync("[hotd0g-iconpack] apply tapped apps=\(selectedApps.count) hideDisplayNames=\(hideDisplayNames) asAppClips=\(asAppClips)")
        isRunning = true
        resultMessage = nil
        progressText = wtLang.tr("Applying…")
        let apps = selectedApps
        let hideNames = hideDisplayNames
        let appClips = asAppClips
        DispatchQueue.global(qos: .userInitiated).async {
            let result = WebClipHotd0gRunner.run(
                apps: apps,
                hideDisplayNames: hideNames,
                asAppClips: appClips,
                progress: { done, total, stage in
                    Task { @MainActor in
                        progressText = stage.isEmpty
                            ? wtLang.tr("Applying…")
                            : "\(wtLang.tr("Applying…")) \(stage) (\(done + 1)/\(total))"
                    }
                },
                log: { line in
                    print("[hotd0g-iconpack] \(line)")
                }
            )
            Task { @MainActor in
                isRunning = false
                progressText = nil
                switch result {
                case .success(let message):
                    Console.logLineSync("[hotd0g-iconpack] apply finished ok=true: \(message)")
                    resultIsError = false
                    resultMessage = wtLang.tr("Icons written. If they do not appear on the Home Screen, respring or restart your iPhone.")
                case .failure(let error):
                    let detail: String
                    switch error {
                    case .message(let message): detail = message
                    }
                    Console.logLineSync("[hotd0g-iconpack] apply finished ok=false: \(detail)")
                    resultIsError = true
                    resultMessage = wtLang.tr("Apply failed — see Log.") + "\n" + detail
                }
            }
        }
    }
}


// MARK: - iOS 18 icon pack menu

/// Free menu for everyone: Before/After photos, the app
/// list with per-app iOS 18 icon previews and selection,
/// the two Cowabunga toggles, and Apply via hotd0g direct
/// write. No subscription, no quota, no lock.
struct IconPackView: View {
    @EnvironmentObject private var wtLang: WTLangStore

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

            Group {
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

// MARK: - iOS 18 Icon hotd0g strings (Indonesian)
//
// COORDINATOR: merge `newStringsIconPackHotd0gID` into the
// "id" table in WTLang.swift, same pattern as
// newStringsStatusBarID:
//   "id": id.merging(...).merging(newStringsIconPackHotd0gID) { _, new in new },
// English needs no table — the key is the string. Other
// languages fall back to English for these strings until
// translated. The two IconPackCredit descriptions are
// included because their English source changed with the
// hotd0g delivery (no more "through a partial restore").

extension WTStrings {
    static let newStringsIconPackHotd0gID: [String: String] = [
        "Requirements for iOS 18 Icon": "Syarat iOS 18 Icon",
        "iCloud Drive sync must be turned on.": "Sinkronisasi iCloud Drive wajib dinyalakan.",
        "This app must be signed with a paid developer certificate, and its bundle ID must match that certificate.": "Aplikasi ini harus ditandatangani dengan sertifikat developer berbayar, dan bundle ID-nya harus sama dengan sertifikat tersebut.",
        "The Siri entitlement must be present in the signing.": "Entitlement Siri harus ada di penandatanganannya.",
        "If any requirement is missing, Apply fails honestly and says so — nothing is written.": "Kalau ada syarat yang kurang, Terapkan akan gagal secara jujur dan mengatakannya — tidak ada yang ditulis.",
        "No partial restore, no pairing file and no VPN tunnel are needed for this feature. No photo or video backup is needed either.": "Fitur ini tidak butuh partial restore, pairing file, atau VPN tunnel. Backup foto dan video juga tidak diperlukan.",
        "Icons are written directly as WebClips. If a write cannot be verified, everything from that run is rolled back.": "Ikon ditulis langsung sebagai WebClip. Kalau penulisan tidak bisa diverifikasi, semua hasil proses itu dibatalkan kembali.",
        "Apply iOS 18 Icon?": "Terapkan iOS 18 Icon?",
        "The selected icons are written directly as WebClips. Make sure iCloud Drive sync is on and the app is signed with a paid developer certificate.": "Ikon yang dipilih ditulis langsung sebagai WebClip. Pastikan sinkronisasi iCloud Drive menyala dan aplikasi ditandatangani dengan sertifikat developer berbayar.",
        "Icons written. If they do not appear on the Home Screen, respring or restart your iPhone.": "Ikon sudah ditulis. Kalau belum muncul di Home Screen, respring atau restart iPhone kamu.",
        "Apply failed — see Log.": "Gagal menerapkan — cek Log.",
        "Replace your home-screen app icons with the iOS 18 icon set, applied as WebClip bookmarks.": "Ganti ikon aplikasi di Home Screen kamu dengan set ikon iOS 18, diterapkan sebagai bookmark WebClip.",
        "This pack contains 35 iOS 18 app icons, one per app, applied as WebClip bookmarks on your Home Screen. Your original apps stay installed — the bookmarks open the same apps with the new icons.": "Paket ini berisi 35 ikon aplikasi iOS 18, satu per aplikasi, diterapkan sebagai bookmark WebClip di Home Screen kamu. Aplikasi aslinya tetap terpasang — bookmark-nya membuka aplikasi yang sama dengan ikon baru.",
    ]
}
