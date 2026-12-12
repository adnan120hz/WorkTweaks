import SwiftUI

// MARK: - Plus repo
//
// A standalone subscription-only menu for Deploy packages
// that do NOT exist in the Adnan.120hz Repository: new game
// and camera tweak packages, subscription-exclusive. The
// package list in this view IS the Plus repo. Non-subscribers
// see ONLY the lock / paywall screen — the package list is
// not shown to them at all (view-level lock, not row-level);
// tapping Get Subscriptions opens the subscription sheet.
// Subscribers open the normal Repository detail
// (download-on-install + DeployPreviewSection, same as the
// Repository), so resolve, backup, receipt and Deploy
// History behave exactly like any other package.
//
// TIER REPOS — the previews live in the app
// (package-catalog.json), the zips do not: they sit in
// private repos and download on install through the
// package endpoint, which verifies the subscription code
// server-side before signing a URL (PackageCatalog.swift).
// The user never sees a repo; the app fetches the one
// file the user chose.
//   Plus repo: the 28 catalog entries below, open to Plus
//   and Pro subscribers. Reached from the Sandbox "Plus" row.
//   Pro repo: an in-app menu (DeployPackageProSubscriptionsView),
//   50 catalog entries, Pro subscribers only. Reached from
//   the Sandbox "Pro" row — NOT from inside this view
//   anymore (round 2, 2026-12-11): the two repos are
//   parallel menus, and the Pro repo's name never shows
//   on the Plus screen.
//
// The registry was EMPTY until fix round 4 (2026-12-10):
// the 3105 sweep found zero new game/camera packages, and the
// only missing game files were password-protected with no
// declared password. Fix round 4 filled it from OTHER sources
// (not 3105) — 28 verified packages, each decoded from a
// freely available, unprotected .3105 file and converted to
// the .deploy format (manifest.json + payloads, stored/deflated
// only, no encryption, no ZIP64), with no password guessed and
// no payload invented. Every entry was checked against the 24
// Repository packages by (bundleID, scope, file paths + SHA256)
// — none duplicates one. The 17 dialer / pass themes the user
// deliberately removed from the Repository on 2026-11-28 were
// NOT re-created (the MinePass Rainbow pass theme found in the
// nkhanhlnt08 tree was excluded on that rule), and no
// password-protected file was used (5 nkhanhlnt08 RemoteConfig
// variants and all 15 Owen V12 + 4 Denrindz game files stay
// skipped). Sources + licenses are in License & Credits.
// A package lands here only when its source publishes a
// decodable patch and it is verified as a new game/camera
// package in the .deploy format first. The catalog order is
// the old bundled-zip list order: CHABA RoV x5, Free Fire /
// FFMAX headshot + persona x16, Hakai aim lock, Locket x6.
//
// Gating reuses the subscription tier store
// (WSSubscription.swift): SubscriptionStore.tier, stored in
// UserDefaults "wt.subscriptionTier". No new payment system,
// no new counter. The Airlift 2-free-use gate inside
// DeployPreviewSection is untouched — it still applies to
// the Airlift method exactly as for Repository packages
// (free uses first, then the tier quota).

// MARK: - List (subscription-gated)

struct DeployPackageFileSubscriptionsView: View {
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

    /// The paywall message for the Plus repo, shown by
    /// GetSubscriptionsView.
    static let paywallMessageKey = "Plus repo is for Plus and Pro subscribers only."

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Plus repo — Deploy packages, game and camera tweaks. Plus and Pro subscribers can install them."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            if tier == .none {
                // View-level lock: non-subscribers see ONLY
                // this paywall screen — the 28-package Plus
                // repo list is not shown to them at all.
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.secondary)
                            Text(wtLang.tr("The Plus repo is for Plus and Pro subscribers only. Get a subscription to install them."))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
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
            } else if entries.isEmpty {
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
                            // The list below only renders for
                            // Plus / Pro (see the tier == .none
                            // branch above), so every row opens
                            // the normal install detail.
                            NavigationLink {
                                RepositoryDetailView(entry: entry)
                            } label: {
                                subscriptionRow(entry: entry)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                        }
                    }
                }
            }
        }
        .animation(.wtMenu, value: installedBundleIDs)
        .navigationTitle("Plus")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(paywall: true, paywallMessageKey: Self.paywallMessageKey)
                .environmentObject(wtLang)
        }
        .onAppear {
            entries = PackageCatalog.entries(repo: .plus)
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }

    /// One package row: name, Installed badge when it was
    /// deployed before, bundle ID, file count and zip size.
    /// Same row shape as RepositoryView. Rows only render
    /// for Plus / Pro subscribers (the view-level lock hides
    /// the whole list from non-subscribers), so there is no
    /// lock badge here.
    @ViewBuilder
    private func subscriptionRow(entry: PackageCatalogEntry) -> some View {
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
