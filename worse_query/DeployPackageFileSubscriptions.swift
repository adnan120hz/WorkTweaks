import SwiftUI

// MARK: - Deploy Package File Subscriptions (Plus / Pro)
//
// A standalone subscription-only menu for Deploy packages
// that do NOT exist in the Adnan.120hz Repository: new game
// and camera tweak packages, subscription-exclusive. Non-subscribers
// see the packages listed as locked, with a prompt to
// subscribe; tapping a locked row opens Get Subscriptions
// instead of the package detail. Subscribers open the
// normal Repository detail (DeployPreviewSection install,
// same as the Repository), so resolve, backup, receipt and
// Deploy History behave exactly like any other package.
//
// TIER REPOS — Plus sees the Plus repo, Pro sees both
// repos (Pro includes everything Plus has):
//   Plus repo: 20 Deploy packages (SubscriptionStore.plusRepoURL)
//   Pro repo:  50 Deploy packages (SubscriptionStore.proRepoURL)
// TODO (needs the user's decision — NOT VERIFIED): neither
// repo has been verified to exist yet — the URLs are
// placeholders in the expected shape. Until Adnan confirms
// / creates them, the 28 bundled zips below stay available
// to ANY subscriber (both tiers), and the repo cards just
// link out to the repo pages.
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

    /// The paywall message for a locked subscription
    /// package, shown by GetSubscriptionsView.
    static let paywallMessageKey = "Deploy Package File Subscriptions are for Plus and Pro subscribers only."

    /// Which tier repos this install may open: Plus sees
    /// the Plus repo, Pro sees both repos.
    private var canOpenPlusRepo: Bool { tier == .plus || tier == .pro }
    private var canOpenProRepo: Bool { tier == .pro }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Subscription-only Deploy packages — game and camera tweaks. Subscribers can install them."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            // Tier repos: Plus sees the Plus repo, Pro sees
            // both. A locked repo opens Get Subscriptions.
            repoCard(
                titleKey: "Plus-only repo — 20 Deploy packages",
                url: SubscriptionStore.plusRepoURL,
                canOpen: canOpenPlusRepo
            )
            repoCard(
                titleKey: "Pro-only repo — 50 Deploy packages",
                url: SubscriptionStore.proRepoURL,
                canOpen: canOpenProRepo
            )

            if tier == .none {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("These packages are for Plus and Pro subscribers only. Get a subscription to install them."))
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
                            // by hiding the row: non-subscribers
                            // see the locked row and get the
                            // paywall; subscribers get the
                            // normal install detail. Same pattern
                            // as DeployView's Airlift Apply button.
                            Group {
                                if tier != .none {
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

    /// One tier repo card: the repo name + package count,
    /// and a link that opens it. Locked repos show a lock
    /// badge instead of the link; tapping one opens Get
    /// Subscriptions. The repo URLs live in
    /// SubscriptionStore and are NOT VERIFIED to exist yet
    /// (see the TODO there) — the cards link out, they do
    /// not claim the repos are confirmed.
    private func repoCard(titleKey: String, url: URL, canOpen: Bool) -> some View {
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
                    Link(wtLang.tr("Open the repo"), destination: url)
                        .font(.subheadline.weight(.semibold))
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
    /// deployed before, Subscription lock badge while the user is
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
                    if tier == .none {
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
