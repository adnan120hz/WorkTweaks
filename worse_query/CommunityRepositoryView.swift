import SwiftUI

// MARK: - Community Repository
//
// Community is a marketplace of user repositories
// ("folders") made on the package-builder web
// (worktweaks-subscription.vercel.app/community) and
// stored server-side. This list is LIVE: fetched on
// every visit, so a repository someone creates appears
// here with no app update. Each repository has a custom
// name, a profile picture, a credit name, optional
// TikTok/YouTube links (Pro and up), deploy packages
// and PosterBoard .tindes files — Free table first,
// Paid table below. Paid packages are locked for
// everyone; buying happens on the seller's page (the
// app only shows the lock and the price for now).
// Limits and tiers are enforced server-side; the app
// only displays what the server returns.
//
// Quota (user decision, 2026-12-12): 7 Community installs
// total, counted only on a successful deploy Apply inside
// DeployPreviewSection (communityInstall mode) — a failed
// download or a failed deploy burns nothing, exactly like
// the subscription deploy quotas. A plain temporary code
// (entered in the header below, no server check, no HMAC)
// unlocks unlimited Community installs on this install.
//
// Fallback: if the repositories endpoint fails (older
// server not deployed yet), the screen falls back to the
// previous flat package list (action=list) so nothing
// breaks before the server update lands.

/// One community package as the flat list endpoint
/// returns it. Field names match api/community.js
/// catalog entries.
struct CommunityPackage: Decodable, Identifiable {
    let id: String
    /// Zip file name in the community repo,
    /// e.g. "community-a1b2c3.zip".
    let file: String
    let name: String?
    let bundleID: String
    /// "Application" | "AppGroup" | "InternalDaemon";
    /// empty when the repository endpoint does not send it.
    let scope: String
    /// Zip size in bytes — row display and the
    /// download-progress denominator.
    let zipSize: Int64
    let files: [PackageCatalogFile]
    /// Uploader credit shown publicly — the front part of
    /// the Gmail, never the full address (user order
    /// 2026-12-12). Nil for older packages.
    let uploaderName: String?
    /// ISO8601 upload timestamp.
    let createdAt: String?

    var displayName: String {
        name ?? (file as NSString).deletingPathExtension
    }
}

/// Social links a repository owner may show (Pro+).
/// Either may be missing/null.
struct CommunitySocials: Decodable {
    let tiktok: String?
    let youtube: String?
}

/// One user repository ("folder") in the Community list.
struct CommunityRepository: Decodable, Identifiable {
    let id: String
    let name: String
    let ownerName: String?
    /// Profile picture URL, or null.
    let avatar: String?
    let socials: CommunitySocials?
    /// "free" | "plus" | "pro" | "ultra" (server-decided).
    let tier: String?
    let packageCount: Int?
    let paidCount: Int?
}

/// One package inside a repository. Free packages come
/// first, Paid below (server-sorted).
struct CommunityRepoPackage: Decodable, Identifiable {
    let id: String
    let name: String?
    let bundleId: String?
    let description: String?
    let paid: Bool?
    /// Price in rupiah for Paid packages, else null.
    let price: Int?
    let file: String
    let size: Int64?
    /// "deploy" | "tindes"
    let kind: String?

    var isPaid: Bool { paid ?? false }
    var isTindes: Bool { (kind ?? "deploy") == "tindes" }
    var displayName: String {
        name ?? (file as NSString).deletingPathExtension
    }

    /// Adapt to the existing install/detail flow. The
    /// repository endpoint sends no file list or scope,
    /// so those stay empty and the detail hides them.
    func asCommunityPackage(ownerName: String?) -> CommunityPackage {
        CommunityPackage(
            id: id,
            file: file,
            name: name,
            bundleID: bundleId ?? "",
            scope: "",
            zipSize: size ?? 0,
            files: [],
            uploaderName: ownerName,
            createdAt: nil
        )
    }
}

enum CommunityAPI {
    static let endpoint = URL(string: "https://worktweaks-subscription.vercel.app/api/community")!

    /// GET ?action=repos — the repository folders.
    static func fetchRepositories() async throws -> [CommunityRepository] {
        struct Reply: Decodable { let repositories: [CommunityRepository] }
        let reply: Reply = try await get(query: [URLQueryItem(name: "action", value: "repos")])
        return reply.repositories
    }

    /// GET ?action=repo&id=… — one repository with its
    /// packages, free first then paid.
    static func fetchRepository(id: String) async throws -> (CommunityRepository, [CommunityRepoPackage]) {
        struct Reply: Decodable {
            let repository: CommunityRepository
            let packages: [CommunityRepoPackage]
        }
        let reply: Reply = try await get(query: [
            URLQueryItem(name: "action", value: "repo"),
            URLQueryItem(name: "id", value: id),
        ])
        return (reply.repository, reply.packages)
    }

    /// GET ?action=list — the previous flat package list,
    /// kept as the fallback while the repositories
    /// endpoint is not live yet.
    static func fetchList() async throws -> [CommunityPackage] {
        struct Reply: Decodable { let packages: [CommunityPackage] }
        let reply: Reply = try await get(query: [URLQueryItem(name: "action", value: "list")])
        return reply.packages
    }

    private static func get<T: Decodable>(query: [URLQueryItem]) async throws -> T {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = query
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: components.url!)
        } catch {
            throw PackageDownloadError.from(error)
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw PackageDownloadError.server
        }
        guard let reply = try? JSONDecoder().decode(T.self, from: data) else {
            throw PackageDownloadError.server
        }
        return reply
    }

    /// Download one community file to a temporary file and
    /// return its URL. The caller owns the file and must
    /// delete it when done. Progress is 0...1, delivered
    /// on the main actor — same contract as
    /// PackageDownloader.download. Only ever called for
    /// free files; Paid files are never requested (the
    /// server answers 402 for them).
    static func download(
        file: String,
        expectedSize: Int64,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        let signedURL = try await requestSignedURL(file: file)
        let ext = (file as NSString).pathExtension
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("wt-community-\(UUID().uuidString)" + (ext.isEmpty ? "" : ".\(ext)"))
        let transfer = PackageFileTransfer(
            url: signedURL,
            destination: destination,
            expectedSize: expectedSize,
            progress: progress
        )
        return try await transfer.run()
    }

    static func download(
        _ package: CommunityPackage,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        try await download(file: package.file, expectedSize: package.zipSize, progress: progress)
    }

    /// POST {action: "download", file} — no subscription
    /// code, no tier: free community files are free to
    /// fetch, the 7-install quota gates deploying them.
    private static func requestSignedURL(file: String) async throws -> URL {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "action": "download",
            "file": file,
        ])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw PackageDownloadError.from(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw PackageDownloadError.server
        }
        switch http.statusCode {
        case 200:
            struct Reply: Decodable { let url: String }
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
                  let url = URL(string: reply.url)
            else {
                throw PackageDownloadError.server
            }
            return url
        case 404:
            throw PackageDownloadError.notFound
        default:
            throw PackageDownloadError.server
        }
    }
}

/// Community quota constants + the temporary unlimited
/// code. The counters themselves live in UserDefaults and
/// are read/written with literal keys at the call sites
/// (@AppStorage in the views, matching the subscription
/// counters' pattern).
enum CommunityQuota {
    static let freeInstalls = 7
    /// Plain temporary code by user order — compared
    /// trimmed + lowercased, checked nowhere else.
    static let unlimitedCode = "com.collab.wt"
}

/// "Rp 10.000" formatting for Paid prices.
func wtFormatRupiah(_ amount: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = "."
    formatter.usesGroupingSeparator = true
    let grouped = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
    return "Rp \(grouped)"
}

// MARK: - Shared bits

/// Repository profile picture: circle at the left,
/// AsyncImage when the server sent a URL, otherwise the
/// owner's initial on a tinted circle.
struct CommunityAvatarView: View {
    let avatar: String?
    let name: String
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let avatar, let url = URL(string: avatar) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var fallback: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.18))
            Text(String(name.prefix(1)).uppercased())
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
    }
}

/// Plus/Pro/Ultra badge; free (or unknown) shows nothing.
struct CommunityTierBadge: View {
    let tier: String?

    var body: some View {
        if let tier, ["plus", "pro", "ultra"].contains(tier.lowercased()) {
            Text(tier.capitalized)
                .font(.caption.weight(.bold))
                .foregroundStyle(.purple)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.purple.opacity(0.15), in: Capsule())
        }
    }
}

// MARK: - Repository list

struct CommunityRepositoryView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Environment(\.openURL) private var openURL
    @AppStorage("wt.communityInstallsUsed") private var communityInstallsUsed = 0
    @AppStorage("wt.communityUnlimited") private var communityUnlimited = false

    @State private var repositories: [CommunityRepository] = []
    /// Flat-list fallback (older server): non-nil only
    /// when action=repos failed and action=list answered.
    @State private var fallbackPackages: [CommunityPackage]?
    @State private var installedBundleIDs: Set<String> = []
    @State private var isLoading = true
    @State private var loadError: String?

    private var installsLeft: Int {
        max(0, CommunityQuota.freeInstalls - communityInstallsUsed)
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("Repositories made by the community — open one to install its packages. Packages download when you install them."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if communityUnlimited {
                        Label(wtLang.tr("Unlimited Community installs unlocked"), systemImage: "infinity")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        Text(wtLang.tr("Community installs left: %d of 7", installsLeft))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(installsLeft > 0 ? Color.primary : Color.orange)
                    }

                    // Delete/manage lives on the web: the app has
                    // no Google sign-in, so it cannot prove
                    // ownership here. The builder page does.
                    Divider()
                    Button {
                        SoundEffects.playTap()
                        if let url = URL(string: "https://worktweaks-subscription.vercel.app/community") {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Label(wtLang.tr("Manage / Delete my repository"), systemImage: "trash")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text(wtLang.tr("Delete your own packages or repository on the web — sign in with the Google account that uploaded them."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            if isLoading {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Loading community repositories…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if let loadError {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(loadError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            SoundEffects.playTap()
                            load()
                        } label: {
                            Label(wtLang.tr("Try Again"), systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if let fallbackPackages {
                if fallbackPackages.isEmpty {
                    emptyCard
                } else {
                    flatPackageList(fallbackPackages)
                }
            } else if repositories.isEmpty {
                emptyCard
            } else {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(repositories.enumerated()), id: \.element.id) { index, repository in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            NavigationLink {
                                CommunityRepoDetailView(repository: repository)
                            } label: {
                                repositoryRow(repository)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                        }
                    }
                }
            }
        }
        .animation(.wtMenu, value: installedBundleIDs)
        .navigationTitle(wtLang.tr("Community"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    SoundEffects.playTap()
                    load()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
        }
        .onAppear {
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
            load()
        }
    }

    private var emptyCard: some View {
        WTSectionCard {
            Text(wtLang.tr("No community repositories yet"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
    }

    private func repositoryRow(_ repository: CommunityRepository) -> some View {
        HStack(spacing: 12) {
            CommunityAvatarView(
                avatar: repository.avatar,
                name: repository.ownerName ?? repository.name
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(repository.name)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    CommunityTierBadge(tier: repository.tier)
                }
                if let ownerName = repository.ownerName {
                    Text(wtLang.tr("by %@", ownerName))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    if let packageCount = repository.packageCount {
                        Text(wtLang.tr("%d packages", packageCount))
                    }
                    if let paidCount = repository.paidCount, paidCount > 0 {
                        Label(wtLang.tr("%d paid", paidCount), systemImage: "lock.fill")
                    }
                }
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

    /// Previous flat list, shown only while the server
    /// has no repositories endpoint yet.
    private func flatPackageList(_ packages: [CommunityPackage]) -> some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(packages.enumerated()), id: \.element.id) { index, package in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 14)
                    }
                    NavigationLink {
                        CommunityPackageDetailView(package: package)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(package.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                    if installedBundleIDs.contains(package.bundleID) {
                                        Text(wtLang.tr("Installed"))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.15), in: Capsule())
                                    }
                                }
                                Text(package.bundleID)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(wtLang.tr("Files (%d)", package.files.count) + " • " + wtFormatSize(package.zipSize))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let uploaderName = package.uploaderName {
                                    Text(wtLang.tr("by %@", uploaderName))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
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
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                }
            }
        }
    }

    private func load() {
        isLoading = true
        loadError = nil
        Task { @MainActor in
            do {
                repositories = try await CommunityAPI.fetchRepositories()
                fallbackPackages = nil
                isLoading = false
            } catch {
                // Older server without repositories yet —
                // fall back to the flat list so Community
                // keeps working until the server deploys.
                do {
                    fallbackPackages = try await CommunityAPI.fetchList()
                    repositories = []
                    isLoading = false
                } catch let error as PackageDownloadError {
                    isLoading = false
                    loadError = wtLang.tr(error.messageKey)
                } catch {
                    isLoading = false
                    loadError = wtLang.tr(PackageDownloadError.server.messageKey)
                }
            }
        }
    }
}

// MARK: - Repository detail (Free table, then Paid)

struct CommunityRepoDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Environment(\.openURL) private var openURL
    let repository: CommunityRepository

    @State private var detail: CommunityRepository?
    @State private var packages: [CommunityRepoPackage] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var paidNotice: CommunityRepoPackage?

    private var shown: CommunityRepository { detail ?? repository }
    private var freePackages: [CommunityRepoPackage] { packages.filter { !$0.isPaid } }
    private var paidPackages: [CommunityRepoPackage] { packages.filter { $0.isPaid } }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        CommunityAvatarView(
                            avatar: shown.avatar,
                            name: shown.ownerName ?? shown.name,
                            size: 56
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(shown.name)
                                    .font(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                CommunityTierBadge(tier: shown.tier)
                            }
                            if let ownerName = shown.ownerName {
                                Text(wtLang.tr("by %@", ownerName))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    if let socials = shown.socials,
                       socials.tiktok != nil || socials.youtube != nil {
                        HStack(spacing: 8) {
                            if let tiktok = socials.tiktok, let url = URL(string: tiktok) {
                                Button {
                                    SoundEffects.playTap()
                                    openURL(url)
                                } label: {
                                    Label("TikTok", systemImage: "music.note")
                                }
                                .buttonStyle(.bordered)
                            }
                            if let youtube = socials.youtube, let url = URL(string: youtube) {
                                Button {
                                    SoundEffects.playTap()
                                    openURL(url)
                                } label: {
                                    Label("YouTube", systemImage: "play.rectangle.fill")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .wtMenuTopDropIn()

            if isLoading {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Loading packages…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if let loadError {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(loadError, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            SoundEffects.playTap()
                            load()
                        } label: {
                            Label(wtLang.tr("Try Again"), systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if packages.isEmpty {
                WTSectionCard {
                    Text(wtLang.tr("No packages in this repository yet"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            } else {
                if !freePackages.isEmpty {
                    packageSection(title: wtLang.tr("Free"), packages: freePackages)
                }
                if !paidPackages.isEmpty {
                    packageSection(title: wtLang.tr("Paid"), packages: paidPackages)
                }
            }
        }
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $paidNotice) { package in
            Alert(
                title: Text(package.displayName),
                message: Text(paidMessage(package)),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear { load() }
    }

    private func paidMessage(_ package: CommunityRepoPackage) -> String {
        if let price = package.price {
            return wtLang.tr("This is a paid package (%@). Buying from the seller is coming soon — it cannot be installed from here yet.", wtFormatRupiah(price))
        }
        return wtLang.tr("This is a paid package. Buying from the seller is coming soon — it cannot be installed from here yet.")
    }

    private func packageSection(title: String, packages: [CommunityRepoPackage]) -> some View {
        WTSectionCard(header: title) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(packages.enumerated()), id: \.element.id) { index, package in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 14)
                    }
                    if package.isPaid {
                        // Locked for everyone — no install
                        // attempt is ever made for Paid.
                        Button {
                            SoundEffects.playTap()
                            paidNotice = package
                        } label: {
                            packageRow(package)
                        }
                        .buttonStyle(.plain)
                    } else if package.isTindes {
                        NavigationLink {
                            CommunityTindesDetailView(package: package, ownerName: shown.ownerName)
                        } label: {
                            packageRow(package)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                    } else {
                        NavigationLink {
                            CommunityPackageDetailView(
                                package: package.asCommunityPackage(ownerName: shown.ownerName)
                            )
                        } label: {
                            packageRow(package)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                    }
                }
            }
        }
    }

    private func packageRow(_ package: CommunityRepoPackage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: package.isPaid
                ? "lock.fill"
                : (package.isTindes ? "photo.on.rectangle.angled" : "shippingbox.fill"))
                .foregroundStyle(package.isPaid ? Color.orange : Color.accentColor)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(package.displayName)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if package.isTindes {
                    Text(wtLang.tr("PosterBoard (.tindes)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let bundleId = package.bundleId {
                    Text(bundleId)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let description = package.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let size = package.size {
                    Text(wtFormatSize(size))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if package.isPaid {
                if let price = package.price {
                    Text(wtFormatRupiah(price))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func load() {
        isLoading = true
        loadError = nil
        Task { @MainActor in
            do {
                let (repository, packages) = try await CommunityAPI.fetchRepository(id: repository.id)
                detail = repository
                self.packages = packages
                isLoading = false
            } catch let error as PackageDownloadError {
                isLoading = false
                loadError = wtLang.tr(error.messageKey)
            } catch {
                isLoading = false
                loadError = wtLang.tr(PackageDownloadError.server.messageKey)
            }
        }
    }
}

// MARK: - PosterBoard (.tindes) detail
//
// A .tindes is a PosterBoard wallpaper file, not a
// deploy package: download it and hand it to the share
// sheet so the user can save it to Files / open it in
// PosterBoard tooling. No quota is burned.

struct CommunityTindesDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let package: CommunityRepoPackage
    let ownerName: String?

    @State private var downloadProgress: Double?
    @State private var downloadError: String?
    @State private var downloadTask: Task<Void, Never>?

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    Label(wtLang.tr("PosterBoard (.tindes)"), systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                    if let description = package.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let ownerName {
                        Text(wtLang.tr("by %@", ownerName))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let size = package.size {
                        Text(wtFormatSize(size))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(wtLang.tr("Download the .tindes file, then save it to Files or open it with your PosterBoard tool."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let downloadProgress {
                        ProgressView(value: downloadProgress)
                        Text(wtLang.tr("Downloading… %d%%", Int(downloadProgress * 100)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            download()
                        } label: {
                            Label(wtLang.tr("Download .tindes"), systemImage: "arrow.down.circle")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if let downloadError {
                        Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()
        }
        .navigationTitle(package.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            downloadTask?.cancel()
            downloadTask = nil
        }
    }

    private func download() {
        guard downloadProgress == nil else { return }
        SoundEffects.playTap()
        downloadError = nil
        downloadProgress = 0
        downloadTask = Task { @MainActor in
            do {
                let fileURL = try await CommunityAPI.download(
                    file: package.file,
                    expectedSize: package.size ?? 0
                ) { fraction in
                    if downloadProgress != nil {
                        downloadProgress = fraction
                    }
                }
                downloadProgress = nil
                // Rename to the real file name so Files /
                // PosterBoard see a .tindes, then share.
                let namedURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(package.file)
                try? FileManager.default.removeItem(at: namedURL)
                try? FileManager.default.moveItem(at: fileURL, to: namedURL)
                DeploySharePresenter.present(items: [namedURL])
            } catch let error as PackageDownloadError {
                downloadProgress = nil
                if error != .cancelled {
                    downloadError = wtLang.tr(error.messageKey)
                }
            } catch {
                downloadProgress = nil
                downloadError = wtLang.tr(PackageDownloadError.server.messageKey)
            }
        }
    }
}

// MARK: - Detail (download on install + direct deploy)
//
// Mirrors RepositoryDetailView (free repository) with the
// community quota on top: when the 7 installs are spent
// and unlimited is not unlocked, Install / Download lock
// with the reason shown; the direct Deploy preview's
// Apply is gated by the same quota inside
// DeployPreviewSection, which is also where a successful
// deploy burns one install.

struct CommunityPackageDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let package: CommunityPackage

    @AppStorage("wt.communityInstallsUsed") private var communityInstallsUsed = 0
    @AppStorage("wt.communityUnlimited") private var communityUnlimited = false

    @StateObject private var deployManager = DeployManager()
    @State private var loadedPackage: LoadedDeployPackage?
    @State private var resolveRequest = UUID()
    @State private var downloadProgress: Double?
    @State private var downloadError: String?
    @State private var downloadedZipURL: URL?
    @State private var downloadTask: Task<Void, Never>?
    @State private var isInstalling = false
    @State private var installError: String?
    @State private var installDone = false
    @State private var navigateToAppData = false
    /// WorkFile method: Install goes straight to the Deploy
    /// menu with this package presented (Community quota
    /// gate kept), staged status starting at Pending.
    @State private var navigateToDeploy = false

    private var isDownloading: Bool { downloadProgress != nil }
    private var isBusy: Bool { isDownloading || isInstalling }
    private var quotaExhausted: Bool {
        !communityUnlimited && communityInstallsUsed >= CommunityQuota.freeInstalls
    }

    var body: some View {
        WTGlassPage {
            if quotaExhausted {
                WTSectionCard {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wtLang.tr("Community install quota used up"))
                                .font(.subheadline.weight(.semibold))
                            Text(wtLang.tr("You have used all 7 free Community installs. Enter the unlimited code in the Community menu to keep installing."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            WTSectionCard {
                Button {
                    install()
                } label: {
                    if let downloadProgress, isInstalling {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(wtLang.tr("Downloading… %d%%", Int(downloadProgress * 100)))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    } else if isInstalling {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(wtLang.tr("Installing…"))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    } else {
                        Label(wtLang.tr("Install"), systemImage: quotaExhausted ? "lock.fill" : "square.and.arrow.down.on.square")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(isBusy || quotaExhausted)
            }

            if let installError {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(wtLang.tr("Something went wrong"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(installError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            if installDone {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(wtLang.tr("Installed"))
                                    .font(.subheadline.weight(.semibold))
                                Text(wtLang.tr("Installed — find it under My Packages in App Data → Deploy Package."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider()
                            .padding(.leading, 14)

                        Button {
                            SoundEffects.playTap()
                            navigateToAppData = true
                        } label: {
                            Label(wtLang.tr("Open App Data"), systemImage: "folder")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if loadedPackage != nil {
                // Direct deploy in place, same as the free
                // repository — except Apply is gated by the
                // Community quota (7 installs / unlimited
                // code) instead of the subscription quotas,
                // and a successful deploy burns one
                // Community install, not a subscription use.
                DeployPreviewSection(
                    appDataManager: AppDataManager.shared,
                    package: $loadedPackage,
                    deployManager: deployManager,
                    resolveRequest: $resolveRequest,
                    communityInstall: true
                )
            } else {
                previewCards

                WTSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("This package downloads when you install or deploy it — it is not stored in the app."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let downloadProgress, !isInstalling {
                            ProgressView(value: downloadProgress)
                            Text(wtLang.tr("Downloading… %d%%", Int(downloadProgress * 100)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Button {
                                downloadForPreview()
                            } label: {
                                Label(wtLang.tr("Download Package"), systemImage: quotaExhausted ? "lock.fill" : "arrow.down.circle")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isBusy || quotaExhausted)
                        }

                        if let downloadError {
                            Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .navigationTitle(package.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .background(
            NavigationLink(destination: AppDataView(), isActive: $navigateToAppData) {
                EmptyView()
            }
        )
        .background(
            NavigationLink(
                destination: DeployView(
                    appDataManager: AppDataManager.shared,
                    forcedMethod: .workFile,
                    initialPackage: loadedPackage,
                    communityInstall: true
                ),
                isActive: $navigateToDeploy
            ) {
                EmptyView()
            }
        )
        .onDisappear {
            downloadTask?.cancel()
            downloadTask = nil
            if let downloadedZipURL {
                try? FileManager.default.removeItem(at: downloadedZipURL)
                self.downloadedZipURL = nil
            }
        }
    }

    /// Manifest + Files cards rendered from the live list
    /// entry, mirroring the free repository's catalog
    /// preview, plus who uploaded it and when.
    @ViewBuilder
    private var previewCards: some View {
        WTSectionCard(header: wtLang.tr("Manifest")) {
            VStack(alignment: .leading, spacing: 0) {
                if let name = package.name {
                    LabeledContent(wtLang.tr("Name"), value: name)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                }
                LabeledContent(wtLang.tr("Bundle ID"), value: package.bundleID)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                if !package.scope.isEmpty {
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent(wtLang.tr("Scope"), value: package.scope)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
                if let uploaderName = package.uploaderName {
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent(wtLang.tr("Uploaded by"), value: uploaderName)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
                if let createdAt = package.createdAt {
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent(wtLang.tr("Uploaded"), value: Self.displayDate(createdAt))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
            }
        }

        if !package.files.isEmpty {
        WTSectionCard(header: wtLang.tr("Files (%d)", package.files.count)) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(package.files.enumerated()), id: \.offset) { index, file in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 14)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.path)
                            .font(.subheadline)
                        Text(wtLang.tr("%@ — from %@", wtFormatSize(file.size), file.source))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
        }
        }
    }

    /// Human date for the catalog's ISO8601 timestamp (the
    /// raw string when it does not parse).
    private static func displayDate(_ timestamp: String) -> String {
        if let date = ISO8601DateFormatter().date(from: timestamp) {
            return DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
        }
        return timestamp
    }

    // MARK: Download + install

    /// Make sure the zip is on disk and loaded into the
    /// Deploy preview, downloading it first when needed.
    /// Throws a user-facing message on any failure — a
    /// failed download loads nothing, so no Community
    /// install can be burned downstream.
    @MainActor
    private func ensureDownloaded() async throws -> URL {
        if let downloadedZipURL,
           FileManager.default.fileExists(atPath: downloadedZipURL.path) {
            return downloadedZipURL
        }
        downloadError = nil
        downloadProgress = 0
        defer { downloadProgress = nil }
        let zipURL: URL
        do {
            zipURL = try await CommunityAPI.download(package) { fraction in
                if downloadProgress != nil {
                    downloadProgress = fraction
                }
            }
        } catch let error as PackageDownloadError {
            if error == .cancelled { throw CancellationError() }
            throw DeployError(message: wtLang.tr(error.messageKey))
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: zipURL)
            throw CancellationError()
        }
        switch DeployManager.loadPackage(from: zipURL) {
        case .success(let loaded):
            downloadedZipURL = zipURL
            loadedPackage = loaded
            resolveRequest = UUID()
            return zipURL
        case .failure(let error):
            try? FileManager.default.removeItem(at: zipURL)
            throw error
        }
    }

    /// Download only, to open the direct Deploy preview.
    private func downloadForPreview() {
        guard !isBusy, !quotaExhausted else { return }
        SoundEffects.playTap()
        downloadTask = Task { @MainActor in
            do {
                _ = try await ensureDownloaded()
            } catch is CancellationError {
                // Left the page mid-download — nothing to show.
            } catch let error as DeployError {
                downloadError = error.message
            } catch {
                downloadError = wtLang.tr(PackageDownloadError.server.messageKey)
            }
        }
    }

    /// Install = download the package (unless the store
    /// already holds it), register it in the Deploy store
    /// and take the user to App Data — same as the free
    /// repository. It applies nothing and burns no quota;
    /// one Community install is counted only when a deploy
    /// from this page's Deploy preview succeeds.
    private func install() {
        guard !isBusy, !quotaExhausted else { return }
        SoundEffects.playTap()
        isInstalling = true
        installError = nil
        let bundleID = package.bundleID
        downloadTask = Task { @MainActor in
            if let stored = DeployManager.loadStoredPackages().first(where: { $0.bundleID == bundleID }) {
                if loadedPackage == nil, case .success(let loaded) = DeployManager.loadPackage(from: stored.folderURL) {
                    loadedPackage = loaded
                }
                isInstalling = false
                installDone = true
                navigateAfterInstall()
                return
            }
            let zipURL: URL
            do {
                zipURL = try await ensureDownloaded()
            } catch is CancellationError {
                isInstalling = false
                return
            } catch let error as DeployError {
                isInstalling = false
                installError = error.message
                return
            } catch {
                isInstalling = false
                installError = wtLang.tr(PackageDownloadError.server.messageKey)
                return
            }
            let result = await Task.detached(priority: .userInitiated) {
                DeployManager.importIntoStore(from: zipURL)
            }.value
            isInstalling = false
            switch result {
            case .success:
                installDone = true
                navigateAfterInstall()
            case .failure(let error):
                installError = error.message
            }
        }
    }

    /// Where Install lands: with the WorkFile method chosen,
    /// straight to the Deploy menu with the package
    /// presented and its staged status running (Pending →
    /// Scanning → …), Community quota gate kept.
    /// Normal/Airlift keep the App Data landing, unchanged.
    private func navigateAfterInstall() {
        if DeployMethod.persistedOrDefault() == .workFile {
            navigateToDeploy = true
        } else {
            navigateToAppData = true
        }
    }
}
