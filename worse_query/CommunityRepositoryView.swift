import SwiftUI

// MARK: - Community Repository
//
// Deploy packages made by users on the package-builder web
// (worktweaks-subscription.vercel.app/community) and stored
// in the private community repo. Unlike the three curated
// repositories, this list is LIVE: it is fetched from the
// web on every visit, so a package someone uploads appears
// here with no app update. Nothing is bundled and no
// subscription code is sent — the download endpoint hands
// out a signed URL for the one file the user chose, same
// shape as the free repository.
//
// Quota (user decision, 2026-12-12): 7 Community installs
// total, counted only on a successful deploy Apply inside
// DeployPreviewSection (communityInstall mode) — a failed
// download or a failed deploy burns nothing, exactly like
// the subscription deploy quotas. A plain temporary code
// (entered in the header below, no server check, no HMAC)
// unlocks unlimited Community installs on this install.

/// One community package as the list endpoint returns it.
/// Field names match api/community.js catalog entries.
struct CommunityPackage: Decodable, Identifiable {
    let id: String
    /// Zip file name in the community repo,
    /// e.g. "community-a1b2c3.zip".
    let file: String
    let name: String?
    let bundleID: String
    /// "Application" | "AppGroup" | "InternalDaemon"
    let scope: String
    /// Zip size in bytes — row display and the
    /// download-progress denominator.
    let zipSize: Int64
    let files: [PackageCatalogFile]
    /// Uploader's Google display name — the only uploader
    /// identity shown. The server records the Gmail for
    /// moderation but strips it from the public list, and
    /// the app never shows it (user order 2026-12-12).
    /// Nil for packages uploaded before names were captured.
    let uploaderName: String?
    /// ISO8601 upload timestamp.
    let createdAt: String?

    var displayName: String {
        name ?? (file as NSString).deletingPathExtension
    }
}

enum CommunityAPI {
    static let endpoint = URL(string: "https://worktweaks-subscription.vercel.app/api/community")!

    /// GET ?action=list — newest first, straight from the
    /// server. Throws PackageDownloadError so the list can
    /// show the same honest messages as the other repos.
    static func fetchList() async throws -> [CommunityPackage] {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "action", value: "list")]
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
        struct Reply: Decodable { let packages: [CommunityPackage] }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw PackageDownloadError.server
        }
        return reply.packages
    }

    /// Download one community zip to a temporary file and
    /// return its URL. The caller owns the file and must
    /// delete it when done. Progress is 0...1, delivered
    /// on the main actor — same contract as
    /// PackageDownloader.download.
    static func download(
        _ package: CommunityPackage,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        let signedURL = try await requestSignedURL(for: package)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("wt-package-\(UUID().uuidString).zip")
        let transfer = PackageFileTransfer(
            url: signedURL,
            destination: destination,
            expectedSize: package.zipSize,
            progress: progress
        )
        return try await transfer.run()
    }

    /// POST {action: "download", file} — no subscription
    /// code, no tier: community packages are free to fetch,
    /// the 7-install quota gates deploying them instead.
    private static func requestSignedURL(for package: CommunityPackage) async throws -> URL {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "action": "download",
            "file": package.file,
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

// MARK: - List

struct CommunityRepositoryView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @AppStorage("wt.communityInstallsUsed") private var communityInstallsUsed = 0
    @AppStorage("wt.communityUnlimited") private var communityUnlimited = false

    @State private var packages: [CommunityPackage] = []
    @State private var installedBundleIDs: Set<String> = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var codeText = ""
    @State private var codeError = false

    private var installsLeft: Int {
        max(0, CommunityQuota.freeInstalls - communityInstallsUsed)
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("Packages made by the community on the WorkTweaks package builder — tap one to install it into its app. Packages download when you install them."))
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

                        HStack(spacing: 8) {
                            TextField(wtLang.tr("Unlimited code"), text: $codeText)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button(wtLang.tr("Unlock")) {
                                redeemCode()
                            }
                            .buttonStyle(.bordered)
                            .disabled(codeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if codeError {
                            Label(wtLang.tr("That code is not correct."), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            if isLoading {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Loading community packages…"))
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
                    Text(wtLang.tr("No community packages yet"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            } else {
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

    private func load() {
        isLoading = true
        loadError = nil
        Task { @MainActor in
            do {
                packages = try await CommunityAPI.fetchList()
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

    /// The temporary unlimited code: exact match after
    /// trimming + lowercasing. Wrong code only shows the
    /// error — no penalty, no lockout.
    private func redeemCode() {
        SoundEffects.playTap()
        let entered = codeText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if entered == CommunityQuota.unlimitedCode {
            communityUnlimited = true
            codeText = ""
            codeError = false
        } else {
            codeError = true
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
                Divider()
                    .padding(.leading, 14)
                LabeledContent(wtLang.tr("Scope"), value: package.scope)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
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
            if DeployManager.loadStoredPackages().contains(where: { $0.bundleID == bundleID }) {
                isInstalling = false
                installDone = true
                navigateToAppData = true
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
                navigateToAppData = true
            case .failure(let error):
                installError = error.message
            }
        }
    }
}
