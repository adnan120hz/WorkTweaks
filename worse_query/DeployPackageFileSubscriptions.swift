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
// (DeployPreviewSection install, same as the Repository), so
// resolve, backup, receipt and Deploy History behave exactly
// like any other package.
//
// TIER REPOS — both repos live INSIDE the app. There
// is no GitHub repo and no link out:
//   Plus repo: the 28 bundled zips below, open to Plus
//   and Pro subscribers — the package list in this view
//   IS the Plus repo.
//   Pro repo: an in-app menu (DeployPackageProSubscriptionsView),
//   50 bundled zips, Pro subscribers only.
//
// The registry below was EMPTY until fix round 4 (2026-12-10):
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
// package in the .deploy format first.
//
// Gating reuses the subscription tier store
// (WSSubscription.swift): SubscriptionStore.tier, stored in
// UserDefaults "wt.subscriptionTier". No new payment system,
// no new counter. The Airlift 2-free-use gate inside
// DeployPreviewSection is untouched — it still applies to
// the Airlift method exactly as for Repository packages
// (free uses first, then the tier quota).

// MARK: - Registry

enum SubscriptionPackageStore {
    /// Bundled zip file names (without extension), in the
    /// order they are listed. The zips sit next to the
    /// sources in worse_query/ and ship in the app bundle —
    /// the same arrangement as RepositoryStore.zipFileNames.
    /// 28 verified packages since fix round 4 (see the
    /// header note above for sources and rules).
    static let premiumOnlyZipFileNames: [String] = [
        // CHABA — RoV (Realm of Valor, com.garena.game.kgth),
        // from Seedzzzz01/chaba-3105-repo. The two repo.json
        // entries (Clean SessionKey, MenuStudio AuthTheme) plus
        // three TEST variants from the same tree.
        "chaba-clean-sessionkey-1641",
        "chaba-clean-percent-test-1641",
        "chaba-commands-changelog-1641",
        "chaba-menustudio-auththeme-1641",
        "chaba-menustudio-gesture-1641",
        // Free Fire / Free Fire MAX headshot + persona patches,
        // from the bundled patches of ms6719987-spec/3105-ios
        // (ThreeOneOSSix, GPL-3.0).
        "ff-hs-alto-ffmax",
        "ff-hs-alto-antena-ffmax",
        "ff-hs-alto-antena",
        "ff-hs-alto-pescoco",
        "ff-hs-alto",
        "ff-hs-cabeca-antena",
        "ff-hs-peito-ffmax",
        "ff-hs-peito-antena",
        "ff-hs-peito",
        "ff-hs-pescoco-ffmax",
        "ff-hs-pescoco-antena",
        "ff-hs-pescoco",
        "ff-pers-alok2",
        "ff-pers-alok22",
        "ff-pers-dimitri",
        "ff-pers-santino-2",
        // Free Fire MAX aim lock, from ShinnCheatCode/Hakai.
        "hakai-aim-lock-v1-ffm",
        // Locket (photo app), from nkhanhlnt08/3105-repo.
        // The two repo.json entries (Locket panda, Locket 2305)
        // and the Streak Editor used its declared password
        // "3105"; the three unlisted RemoteConfig variants are
        // unprotected.
        "locket-streak-editor",
        "locket-remoteconfig-panda",
        "locket-remoteconfig-2305",
        "locket-remoteconfig-1-1",
        "locket-remoteconfig-1",
        "locket-remoteconfig-2",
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

// MARK: - List (subscription-gated)

struct DeployPackageFileSubscriptionsView: View {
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

    /// The paywall message for the Plus repo, shown by
    /// GetSubscriptionsView.
    static let paywallMessageKey = "Plus repo is for Plus and Pro subscribers only."

    /// Which tier repo this install may open: the Pro
    /// repo (in-app menu) is Pro only. The Plus repo is
    /// the package list in this view, open to Plus and Pro.
    private var canOpenProRepo: Bool { tier == .pro }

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

            // Pro repo: an in-app menu, Pro only. A locked
            // repo opens Get Subscriptions. (The Plus repo
            // is the package list below, open to Plus
            // and Pro, so it needs no card.)
            repoCard(
                titleKey: "Pro-only repo — 50 Deploy packages",
                canOpen: canOpenProRepo
            )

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
            entries = SubscriptionPackageStore.loadAll()
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }

    /// The Pro repo card: the repo name + package count,
    /// and a link into the in-app Pro repo menu
    /// (DeployPackageProSubscriptionsView, 50 bundled
    /// zips). Locked for non-Pro tiers: shows a lock
    /// badge instead, and tapping it opens Get
    /// Subscriptions.
    private func repoCard(titleKey: String, canOpen: Bool) -> some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(wtLang.tr(titleKey))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if !canOpen {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                            Text(wtLang.tr("Subscription"))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                    }
                }
                if canOpen {
                    NavigationLink {
                        DeployPackageProSubscriptionsView()
                    } label: {
                        Text(wtLang.tr("Open the Pro repo"))
                            .font(.subheadline.weight(.semibold))
                    }
                } else {
                    Button(wtLang.tr("Get Subscriptions")) {
                        SoundEffects.playTap()
                        showSubscriptions = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    /// One package row: name, Installed badge when it was
    /// deployed before, bundle ID, file count and zip size.
    /// Same row shape as RepositoryView. Rows only render
    /// for Plus / Pro subscribers (the view-level lock hides
    /// the whole list from non-subscribers), so there is no
    /// lock badge here.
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
