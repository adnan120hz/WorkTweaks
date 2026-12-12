import SwiftUI

// MARK: - Adnan.120hz Repository
//
// A built-in catalog of Deploy packages, installable in-app
// through the existing Deploy engine.
//
// The package zips no longer ship in the app bundle: they
// live in a private repo and download on install through
// the package endpoint (PackageCatalog.swift). What ships
// is package-catalog.json — the previews below render from
// it (name, bundle ID, file count, size), in catalog order,
// exactly as the bundled-zip rows did. Package names come
// from the manifests (English) and stay untranslated, like
// CacheExtra stays English.
//
// Install downloads the one zip the user chose, registers
// it into the Deploy store ("My Packages") and takes the
// user to App Data, where App Data's ••• menu → Deploy
// Package lists it for applying through the normal Deploy
// Method picker (Normal or Airlift). Install itself applies
// nothing — and burns no deploy quota; quota still counts
// only successful Applies. The detail page also offers the
// direct in-place Deploy flow whole (manifest, files,
// target resolution, Apply and result) once the package
// is downloaded — same as importing this zip in Deploy.
// There is no Save to Files for repo packages anymore:
// the zip is fetched for install/deploy, not handed out.

// MARK: - Store helpers

enum RepositoryStore {
    /// The Deploy History receipt for this package's target
    /// app, when it was installed before. Matching is by
    /// bundle ID — the one app a package may touch.
    static func installedReceipt(for entry: PackageCatalogEntry) -> DeployReceipt? {
        DeployManager.loadHistory().first { $0.receipt.bundleID == entry.bundleID }?.receipt
    }

    /// Human date for a receipt timestamp (ISO8601 in the
    /// receipt; the raw string when it does not parse).
    static func displayDate(_ receipt: DeployReceipt) -> String {
        if let date = ISO8601DateFormatter().date(from: receipt.timestamp) {
            return DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
        }
        return receipt.timestamp
    }
}

// MARK: - List

struct RepositoryView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var entries: [PackageCatalogEntry] = []
    @State private var installedBundleIDs: Set<String> = []

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Packages by Adnan.120hz — tap one to install it into its app. Packages download when you install them."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                Divider()
                    .padding(.leading, 14)

                Link(destination: URL(string: "https://github.com/adnan120hz")!) {
                    Text(wtLang.tr("adnan120hz"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
            .wtMenuTopDropIn()

            if entries.isEmpty {
                WTSectionCard {
                    Text(wtLang.tr("No packages could be loaded."))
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
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                        }
                    }
                }
            }
        }
        // The "Installed" badge animates in instead of
        // snapping (v8.0 menu motion).
        .animation(.wtMenu, value: installedBundleIDs)
        .navigationTitle("Adnan.120hz Repository")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            entries = PackageCatalog.entries(repo: .free)
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }
}

// MARK: - Detail (download on install + direct deploy)

struct RepositoryDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let entry: PackageCatalogEntry

    @StateObject private var deployManager = DeployManager()
    @State private var package: LoadedDeployPackage?
    @State private var resolveRequest = UUID()
    /// Download state: nil = not downloading, otherwise the
    /// 0...1 fraction. One download serves both Install and
    /// the direct Deploy preview below.
    @State private var downloadProgress: Double?
    @State private var downloadError: String?
    /// The downloaded zip in the temp directory, kept while
    /// this page is open so Install can import it without
    /// downloading twice. Deleted on disappear.
    @State private var downloadedZipURL: URL?
    @State private var downloadTask: Task<Void, Never>?
    /// Install state: the store import runs off the main
    /// thread (payload copies for a big zip take a visible
    /// moment), so the button shows a loading state until
    /// the package is registered.
    @State private var isInstalling = false
    @State private var installError: String?
    @State private var installDone = false
    /// Drives the automatic push to App Data once the
    /// package is registered in the store.
    @State private var navigateToAppData = false
    /// WorkFile method: Install goes straight to the Deploy
    /// menu (the second menu) with this package presented,
    /// where the staged status starts at Pending.
    @State private var navigateToDeploy = false

    private var isDownloading: Bool { downloadProgress != nil }
    private var isBusy: Bool { isDownloading || isInstalling }

    var body: some View {
        WTGlassPage {
            if let receipt = RepositoryStore.installedReceipt(for: entry) {
                WTSectionCard {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wtLang.tr("Installed"))
                                .font(.subheadline.weight(.semibold))
                            Text(wtLang.tr("Installed on %@", RepositoryStore.displayDate(receipt)))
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
                        Label(wtLang.tr("Install"), systemImage: "square.and.arrow.down.on.square")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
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

            if package != nil {
                // Direct deploy in place: the Deploy flow
                // whole — manifest, files, target resolution,
                // Apply and result — same as importing this
                // zip in Deploy. The Install button above
                // does not use this; it registers the package
                // in the store and takes the user to App Data
                // instead. Quota counts successful Applies
                // only, exactly as before the download step
                // existed.
                DeployPreviewSection(
                    appDataManager: AppDataManager.shared,
                    package: $package,
                    deployManager: deployManager,
                    resolveRequest: $resolveRequest
                )
            } else {
                // Pre-download preview from the catalog: the
                // same manifest and files the Deploy preview
                // shows after the download, so the user sees
                // exactly what the package is before fetching
                // it.
                catalogPreviewCards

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
                                Label(wtLang.tr("Download Package"), systemImage: "arrow.down.circle")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isBusy)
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
        .navigationTitle(entry.displayName)
        .navigationBarTitleDisplayMode(.inline)
        // Install pushes App Data on top of this detail page
        // (same hidden-NavigationLink pattern AppDataView uses
        // for its Airlift entry): the user lands on the App
        // Data screen, one ••• tap from the Deploy page whose
        // My Packages list now holds this package.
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
                    initialPackage: package
                ),
                isActive: $navigateToDeploy
            ) {
                EmptyView()
            }
        )
        .onDisappear {
            // Leaving the page cancels any download and
            // removes the temp zip. The loaded package (if
            // any) stays in memory for a return visit; a
            // later Install re-downloads only if the store
            // does not already hold the package.
            downloadTask?.cancel()
            downloadTask = nil
            if let downloadedZipURL {
                try? FileManager.default.removeItem(at: downloadedZipURL)
                self.downloadedZipURL = nil
            }
        }
    }

    /// Manifest + Files cards rendered from the catalog,
    /// mirroring DeployPreviewSection's cards.
    @ViewBuilder
    private var catalogPreviewCards: some View {
        WTSectionCard(header: wtLang.tr("Manifest")) {
            VStack(alignment: .leading, spacing: 0) {
                if let name = entry.name {
                    LabeledContent(wtLang.tr("Name"), value: name)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                }
                LabeledContent(wtLang.tr("Bundle ID"), value: entry.bundleID)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                Divider()
                    .padding(.leading, 14)
                LabeledContent(wtLang.tr("Scope"), value: entry.scope)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
            }
        }

        WTSectionCard(header: wtLang.tr("Files (%d)", entry.files.count)) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entry.files.enumerated()), id: \.offset) { index, file in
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

    // MARK: Download + install

    /// Make sure the zip is on disk and loaded into the
    /// Deploy preview, downloading it first when needed.
    /// Returns the temp zip URL for the store import.
    /// Throws a user-facing message on any failure — a
    /// failed download or a rejected code loads nothing,
    /// so no quota can be burned downstream.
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
            zipURL = try await PackageDownloader.download(entry) { fraction in
                // Late progress callbacks can land after the
                // defer below cleared the state — ignore them
                // so the buttons never stick disabled.
                if downloadProgress != nil {
                    downloadProgress = fraction
                }
            }
        } catch let error as PackageDownloadError {
            if error == .cancelled { throw CancellationError() }
            throw DeployError(message: wtLang.tr(error.messageKey))
        }
        // Cancelled while the transfer was finishing (page
        // left): drop the file instead of orphaning it.
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: zipURL)
            throw CancellationError()
        }
        // Validate through the regular loader before
        // anything else touches the file — a corrupt or
        // swapped download is rejected whole, and the
        // preview below only ever shows a real package.
        switch DeployManager.loadPackage(from: zipURL) {
        case .success(let loaded):
            downloadedZipURL = zipURL
            package = loaded
            resolveRequest = UUID()
            return zipURL
        case .failure(let error):
            try? FileManager.default.removeItem(at: zipURL)
            throw error
        }
    }

    /// Download only, to open the direct Deploy preview.
    private func downloadForPreview() {
        guard !isBusy else { return }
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
    /// and take the user to App Data. It applies nothing:
    /// the package lands in "My Packages" (DeployStoreSection
    /// reads the same store on appear), and applying happens
    /// from there through the normal Deploy Method picker.
    /// A package already in the store (same bundle ID) is
    /// not downloaded or copied twice — Install just
    /// navigates.
    private func install() {
        guard !isBusy else { return }
        SoundEffects.playTap()
        isInstalling = true
        installError = nil
        let bundleID = entry.bundleID
        downloadTask = Task { @MainActor in
            // Already in the store: no download, just go.
            if let stored = DeployManager.loadStoredPackages().first(where: { $0.bundleID == bundleID }) {
                if package == nil, case .success(let loaded) = DeployManager.loadPackage(from: stored.folderURL) {
                    package = loaded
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
    /// Scanning → …). Normal/Airlift keep the v8.0 landing
    /// on App Data, unchanged.
    private func navigateAfterInstall() {
        if DeployMethod.persistedOrDefault() == .workFile {
            navigateToDeploy = true
        } else {
            navigateToAppData = true
        }
    }
}
