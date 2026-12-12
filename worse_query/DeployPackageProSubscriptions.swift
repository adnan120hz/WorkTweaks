import SwiftUI

// MARK: - Deploy Package Pro Subscriptions (Pro tier only)
//
// The Pro repo previews live INSIDE the app
// (package-catalog.json): 50 Deploy packages listed from
// the catalog, while the zips themselves sit in a private
// repo and download on install through the package
// endpoint, which verifies the Pro code server-side
// before signing a URL (PackageCatalog.swift). The user
// never sees a repo; the app fetches the one file the
// user chose. The lock is VIEW-LEVEL, not row-level: only
// tier Pro ever sees the package list. Plus subscribers
// and non-subscribers see a lock screen instead (lock
// icon + text + a Get Subscriptions button that opens
// the paywall sheet) — they never see the 50 package
// names at all. Same paywall-card + sheet pattern as
// DeployPackageFileSubscriptionsView.
//
// The 50 packages were validated 2026-12-11 with a Python
// mirror of DeployManager.loadPackage (stored/deflate only,
// no password, no ZIP64, no entry over 256 MB, manifest.json
// at the top level with a single bundleID + Application /
// AppGroup / InternalDaemon scope, every payload present):
// 50/50 pass, 0 name collisions with the other repos'
// packages. Sources + author credit live in each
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

// MARK: - List (Pro-gated)

struct DeployPackageProSubscriptionsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    /// Active tier, observed so the list unlocks the moment
    /// a code redeems in the sheet.
    @AppStorage("wt.subscriptionTier") private var subscriptionTierRaw = ""
    @State private var entries: [PackageCatalogEntry] = []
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
                Text(wtLang.tr("Pro-only Deploy packages — game and camera tweaks. Pro subscribers can install them."))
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
            entries = PackageCatalog.entries(repo: .pro)
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }

    /// One package row: name, Installed badge when it was
    /// deployed before, bundle ID, file count and zip size.
    /// Same row shape as RepositoryView. No lock badge here:
    /// only tier Pro ever reaches this row (view-level lock).
    @ViewBuilder
    private func proRow(entry: PackageCatalogEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.displayName)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if installedBundleIDs.contains(entry.bundleID) {
                        Text(wtLang.tr("Installed"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.15), in: Capsule())
                    }
                }
                Text(entry.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Files (%d)", entry.files.count) + " • " + wtFormatSize(entry.zipSize))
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
