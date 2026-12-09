import SwiftUI

// MARK: - Deploy Package File Subscriptions (v8.0)
//
// A standalone Premium-only menu for Deploy packages that do
// NOT exist in the Adnan.120hz Repository: new game and camera
// tweak packages, subscription-exclusive. Non-premium users
// see the packages listed as locked, with a prompt to
// subscribe; tapping a locked row opens Get Subscriptions
// instead of the package detail. Premium users open the
// normal Repository detail (DeployPreviewSection install,
// same as the Repository), so resolve, backup, receipt and
// Deploy History behave exactly like any other package.
//
// The registry below is EMPTY today (2026-12-09) — and that
// is deliberate, not an oversight. The gap analysis
// (BUILD-NOTES-DEPLOY.md) re-fetched all six 3105 sources
// and found ZERO new game or camera packages that can be
// created: every decodable patch is already one of the 24
// Repository packages, and the only missing game packages
// are password-protected .3105 files with no declared
// password (15 Owen PUBG V12 files, 4 Denrindz game files),
// which must never be guessed. Do NOT pad this registry
// with duplicates of the 24, with the dialer / pass themes
// the user deliberately removed from the Repository on
// 2026-11-28, or with guessed payloads. A package lands
// here only when its source publishes a decodable patch (or
// its password) and it is verified as a new game/camera
// package in the .deploy format first.
//
// Gating reuses the existing Premium system exactly
// (PremiumRedeem.swift): PremiumStore.isPremium,
// UserDefaults "wt.premiumUnlocked", unlocked by a
// WT-XXXXXX-XXXXXX redeem code. No new payment system, no
// new counter. The Airlift 2-free-use gate inside
// DeployPreviewSection is untouched — it still applies to
// the Airlift method exactly as for Repository packages.

// MARK: - Registry

enum SubscriptionPackageStore {
    /// Bundled zip file names (without extension), in the
    /// order they are listed. The zips sit next to the
    /// sources in worse_query/ and ship in the app bundle —
    /// the same arrangement as RepositoryStore.zipFileNames.
    /// EMPTY until a verified new game/camera package lands
    /// (see the header note above).
    static let premiumOnlyZipFileNames: [String] = [
    ]

    /// Load every registered premium-only package. A zip
    /// that fails to load is skipped (and logged) — the list
    /// never blocks on one bad entry. Same shape as
    /// RepositoryStore.loadAll().
    static func loadAll() -> [RepositoryStore.Entry] {
        var entries: [RepositoryStore.Entry] = []
        for name in premiumOnlyZipFileNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "zip") else {
                print("[SubscriptionPackages] missing bundled zip: \(name).zip")
                continue
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            switch DeployManager.loadPackage(from: url) {
            case .success(let package):
                entries.append(RepositoryStore.Entry(fileName: name, zipURL: url, zipSize: size, package: package))
            case .failure(let error):
                print("[SubscriptionPackages] bundled zip failed to load: \(name).zip — \(error.message)")
            }
        }
        return entries
    }
}

// MARK: - List (Premium-gated)

struct DeployPackageFileSubscriptionsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @AppStorage("wt.premiumUnlocked") private var isPremium = false
    @State private var entries: [RepositoryStore.Entry] = []
    @State private var installedBundleIDs: Set<String> = []
    @State private var showSubscriptions = false

    /// The paywall message for a locked subscription
    /// package. Shown by GetSubscriptionsView once
    /// PATCHES-C §1b (the paywallMessageKey property) has
    /// landed; until then the sheet opens with paywall: true
    /// and the Airlift line (see the sheet below).
    static let paywallMessageKey = "Deploy Package File Subscriptions are for Premium subscribers only."

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Premium-only Deploy packages — game and camera tweaks. Subscribers can install them."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            if !isPremium {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("These packages are for Premium subscribers only. Get a subscription to install them."))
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

            if entries.isEmpty {
                WTSectionCard {
                    Text(wtLang.tr("No subscription packages yet — new game and camera packages will appear here when they are ready."))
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
                            // The gate lives on the row tap, not
                            // by hiding the row: non-premium users
                            // see the locked row and get the
                            // paywall; Premium users get the
                            // normal install detail. Same pattern
                            // as DeployView's Airlift Apply button.
                            Group {
                                if isPremium {
                                    NavigationLink {
                                        RepositoryDetailView(entry: entry)
                                    } label: {
                                        subscriptionRow(entry: entry)
                                    }
                                    .buttonStyle(.plain)
                                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                                } else {
                                    Button {
                                        SoundEffects.playTap()
                                        showSubscriptions = true
                                    } label: {
                                        subscriptionRow(entry: entry)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .animation(.wtMenu, value: installedBundleIDs)
        .navigationTitle(wtLang.tr("Deploy Package File Subscriptions"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(paywall: true, paywallMessageKey: Self.paywallMessageKey)
                .environmentObject(wtLang)
        }
        .onAppear {
            entries = SubscriptionPackageStore.loadAll()
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }

    /// One package row: name, Installed badge when it was
    /// deployed before, Premium lock badge while the user is
    /// not premium, bundle ID, file count and zip size.
    /// Same row shape as RepositoryView.
    @ViewBuilder
    private func subscriptionRow(entry: RepositoryStore.Entry) -> some View {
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
                    if !isPremium {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                            Text(wtLang.tr("Premium"))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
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
