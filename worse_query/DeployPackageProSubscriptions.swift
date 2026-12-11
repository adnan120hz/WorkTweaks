import SwiftUI

// MARK: - Deploy Package Pro Subscriptions (Pro tier only)
//
// The Pro repo lives INSIDE the app: 50 Deploy packages
// bundled as zips in worse_query/ (same arrangement as the
// Repository zips and the Plus subscription zips), so Pro
// subscribers install them with no download and no repo
// URL. The lock is VIEW-LEVEL, not row-level: only tier Pro
// ever sees the package list. Plus subscribers and
// non-subscribers see a lock screen instead (lock icon +
// text + a Get Subscriptions button that opens the
// paywall sheet) — they never see the 50 package names at
// all. Same paywall-card + sheet pattern as
// DeployPackageFileSubscriptionsView.
//
// The 50 zips were validated 2026-12-11 with a Python
// mirror of DeployManager.loadPackage (stored/deflate only,
// no password, no ZIP64, no entry over 256 MB, manifest.json
// at the top level with a single bundleID + Application /
// AppGroup / InternalDaemon scope, every payload present):
// 50/50 pass, 0 name collisions with the zips already in
// worse_query/. Sources + author credit live in each
// package's own manifest.json — PACKAGES.md was NOT copied
// into the app.
//
// Gating reuses the subscription tier store
// (WSSubscription.swift): SubscriptionStore.tier, stored in
// UserDefaults "wt.subscriptionTier". No new payment system,
// no new counter. The Airlift 2-free-use gate inside
// DeployPreviewSection is untouched — it still applies to
// the Airlift method exactly as for Repository packages
// (free uses first, then the tier quota).

// MARK: - Registry

enum ProPackageStore {
    /// Bundled zip file names (without extension), in the
    /// order they are listed in the Pro repo's repo.json.
    /// The zips sit next to the sources in worse_query/ and
    /// ship in the app bundle — the same arrangement as
    /// RepositoryStore.zipFileNames. 50 verified packages
    /// (see the header note above for sources and rules).
    static let proOnlyZipFileNames: [String] = [
        "localdevvpn-tunnel",
        "shinn-hzmodv8-rov",
        "shinn-mod-skin-nv-nam-ob55-ffth",
        "shinn-mod-skin-nv-nam-ob55-ffm",
        "shinn-ffmax-avatar",
        "pmn-espaim-ffth",
        "tinhbatluc-nhe-tam-ffvn",
        "shinn-aim-body-ffth",
        "shinn-aim-chest-ffth",
        "shinn-aim-drag-ffth",
        "shinn-aim-magic-ffth",
        "shinn-aim-neck-ffth",
        "shinn-aim-body-ffm",
        "shinn-aim-rob-ffm",
        "shinn-espaim-ffth",
        "shinn-espaim-ffm",
        "shinn-espaim-v2-ffth",
        "shinn-espaim-ffm-v2",
        "shinn-menu-ffth",
        "shinn-menu-ffm",
        "shinn-menu-fix-crash-ffth",
        "shinn-menu-fix-crash-ffm",
        "shinn-menu-fix-crash-delta-ffth",
        "shinn-menu-fix-crash-delta-ffm",
        "shinn-mod-alok-fft",
        "shinn-mod-fft-alok",
        "shinn-mod-fft-dam",
        "shinn-mod-fft-tvc1-2",
        "shinn-mod-ffth-prolayer",
        "shinn-mod-gojo-ffm",
        "shinn-mod-vip-fft",
        "shinn-spider-ffm",
        "shinn-spider-fft",
        "shinn-mod-ffm-tvc1-2",
        "shinn-lien-quan-mobile",
        "shinncheat-mod-ignis-fft",
        "shinncheat-rob-fft",
        "shinncheat-mod-tho-ffm",
        "scmhieuu-dinh-vi-sung-ffth",
        "scmhieuu-dinh-vi-sung-ffm",
        "scmhieuu-patch-bat-buoc-ffth",
        "scmhieuu-patch-goc-fft",
        "repov3-aim-body-ffm",
        "repov3-aim-cheat-ffth",
        "repov3-antiband-ffm",
        "repov3-bypass-ffth",
        "repov3-chams-sung-ffth",
        "repov3-holo-sung-ffth",
        "sccheat-ashok-ffth",
        "sccheat-liqi-rov",
    ]

    /// Load every registered Pro-only package. A zip that
    /// fails to load is skipped (and logged) — the list
    /// never blocks on one bad entry. Same shape as
    /// SubscriptionPackageStore.loadAll().
    static func loadAll() -> [RepositoryStore.Entry] {
        var entries: [RepositoryStore.Entry] = []
        for name in proOnlyZipFileNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "zip") else {
                print("[ProPackages] missing bundled zip: \(name).zip")
                continue
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            switch DeployManager.loadPackage(from: url) {
            case .success(let package):
                entries.append(RepositoryStore.Entry(fileName: name, zipURL: url, zipSize: size, package: package))
            case .failure(let error):
                print("[ProPackages] bundled zip failed to load: \(name).zip — \(error.message)")
            }
        }
        return entries
    }
}

// MARK: - List (Pro-gated)

struct DeployPackageProSubscriptionsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    /// Active tier, observed so the list unlocks the moment
    /// a code redeems in the sheet.
    @AppStorage("wt.subscriptionTier") private var subscriptionTierRaw = ""
    @State private var entries: [RepositoryStore.Entry] = []
    @State private var installedBundleIDs: Set<String> = []
    @State private var showSubscriptions = false

    private var tier: SubscriptionTier {
        SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none
    }

    /// The paywall message for a locked Pro package, shown
    /// by GetSubscriptionsView.
    static let paywallMessageKey = "Pro-only Deploy packages are for Pro subscribers only."

    /// Only tier Pro may open a Pro package.
    private var canOpen: Bool { tier == .pro }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Pro-only Deploy packages — game and camera tweaks bundled inside the app. Pro subscribers can install them."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            if canOpen {
                if entries.isEmpty {
                    WTSectionCard {
                        Text(wtLang.tr("No Pro packages yet — new Pro packages will appear here when they are ready."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                } else {
                    WTSectionCard {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                NavigationLink {
                                    RepositoryDetailView(entry: entry)
                                } label: {
                                    proRow(entry: entry)
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                            }
                        }
                    }
                }
            } else {
                // View-level lock: non-Pro users never see the
                // package list — only this lock screen, with
                // Get Subscriptions opening the paywall sheet.
                // Same paywall-card pattern as
                // DeployPackageFileSubscriptionsView.
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                            Text(wtLang.tr("Pro Repo"))
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(wtLang.tr("These packages are for Pro subscribers only. Get a subscription to install them."))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            SoundEffects.playTap()
                            showSubscriptions = true
                        } label: {
                            Text(wtLang.tr("Get Subscriptions"))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .animation(.wtMenu, value: installedBundleIDs)
        .navigationTitle(wtLang.tr("Pro Repo"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(paywall: true, paywallMessageKey: Self.paywallMessageKey)
                .environmentObject(wtLang)
        }
        .onAppear {
            entries = ProPackageStore.loadAll()
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }

    /// One package row: name, Installed badge when it was
    /// deployed before, bundle ID, file count and zip size.
    /// Same row shape as RepositoryView. No lock badge here:
    /// only tier Pro ever reaches this row (view-level lock).
    @ViewBuilder
    private func proRow(entry: RepositoryStore.Entry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.package.name ?? entry.fileName)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if installedBundleIDs.contains(entry.package.bundleID) {
                        Text(wtLang.tr("Installed"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.15), in: Capsule())
                    }
                }
                Text(entry.package.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Files (%d)", entry.package.files.count) + " • " + wtFormatSize(entry.zipSize))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
}
