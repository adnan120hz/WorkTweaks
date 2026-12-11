import SwiftUI

// MARK: - Adnan.120hz Repository
//
// A built-in catalog of Deploy packages, installable in-app
// through the existing Deploy engine or saved to Files.
//
// The 25 zips live in the app bundle as resources. Display
// data is read from each zip's own manifest.json at runtime
// (via DeployManager.loadPackage) — the manifest is the
// source of truth; nothing about the packages is hardcoded
// here except the bundled file names. Package names and
// descriptions come from the manifests (English) and stay
// untranslated, like CacheExtra stays English.
//
// Install registers the package into the Deploy store
// ("My Packages") and takes the user to App Data, where
// App Data's ••• menu → Deploy Package lists it for
// applying through the normal Deploy Method picker
// (Normal or Airlift). Install itself applies nothing.
// The preview below still offers the direct in-place
// Deploy flow whole: manifest, files, target resolution,
// Apply and result — same as importing this zip in Deploy.
// Save to Files shares the bundled zip through UIKit
// directly (DeploySharePresenter) — a SwiftUI `.sheet`
// wrapping a UIActivityViewController never appears on
// device (LogView, fix round 5).

// MARK: - Store

enum RepositoryStore {
    /// Bundled zip file names (without extension), in the
    /// order they are listed. The zips sit next to the
    /// sources in worse_query/ and ship in the app bundle.
    static let zipFileNames = [
        // Converted 3105 patches (bundleID + paths proven from
        // the decoded .3105 packages; see 3105-PATCH_GUIDE.md).
        "3105-capcut-pro",
        "3105-dazz-cam-pro",
        "3105-fimo",
        "3105-hangrong",
        "3105-iscreen",
        "3105-iscreen-appgroup",
        "3105-locket",
        "3105-pvz",
        "3105-subway-surf",
        "3105-wbf",
        "3105-widgy",
                                                                "3105-pubg-46-owen-basic-global",
        "3105-pubg-46-owen-basic-kr",
        "3105-pubg-46-owen-basic-vng",
        "3105-pubg-46-owen-basic-imobile",
        "3105-pubg-46-owen-basic-rekoo",
        "3105-pubg-free-v1-46-global",
        "3105-pubg-free-v1-46-kr",
        "3105-pubg-free-v1-46-vng",
        "3105-pubg-free-v2-global",
        "3105-pubg-free-v2-kr",
        "3105-pubg-free-v2-vng",
        "3105-mod-skin-lq-6-9",
        "3105-mod-skin-lq-14-9",
    ]

    struct Entry: Identifiable {
        let fileName: String
        let zipURL: URL
        let zipSize: Int64
        let package: LoadedDeployPackage
        var id: String { fileName }
    }

    /// Load every bundled package. A zip that fails to load
    /// is skipped (and logged) — the list never blocks on
    /// one bad entry.
    static func loadAll() -> [Entry] {
        var entries: [Entry] = []
        for name in zipFileNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "zip") else {
                print("[Repository] missing bundled zip: \(name).zip")
                continue
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            switch DeployManager.loadPackage(from: url) {
            case .success(let package):
                entries.append(Entry(fileName: name, zipURL: url, zipSize: size, package: package))
            case .failure(let error):
                print("[Repository] bundled zip failed to load: \(name).zip — \(error.message)")
            }
        }
        return entries
    }

    /// The Deploy History receipt for this package's target
    /// app, when it was installed before. Matching is by
    /// bundle ID — the one app a package may touch.
    static func installedReceipt(for entry: Entry) -> DeployReceipt? {
        DeployManager.loadHistory().first { $0.receipt.bundleID == entry.package.bundleID }?.receipt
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
    @State private var entries: [RepositoryStore.Entry] = []
    @State private var installedBundleIDs: Set<String> = []

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                Text(wtLang.tr("Packages by Adnan.120hz — tap one to install it into its app, or save its zip in Files."))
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
                    Text(wtLang.tr("No packages could be loaded from the app bundle."))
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
            entries = RepositoryStore.loadAll()
            installedBundleIDs = Set(DeployManager.loadHistory().map { $0.receipt.bundleID })
        }
    }
}

// MARK: - Detail (install via Deploy + save to Files)

struct RepositoryDetailView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let entry: RepositoryStore.Entry

    @StateObject private var deployManager = DeployManager()
    @State private var package: LoadedDeployPackage?
    @State private var resolveRequest = UUID()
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
                    if isInstalling {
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
                .disabled(isInstalling)

                Divider()
                    .padding(.leading, 14)

                Button {
                    SoundEffects.playTap()
                    DeploySharePresenter.present(items: [entry.zipURL])
                } label: {
                    Label(wtLang.tr("Save to Files"), systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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

            // Direct deploy in place (unchanged): the Deploy
            // flow whole — manifest, files, target resolution,
            // Apply and result — same as importing this zip
            // in Deploy. The Install button above does not
            // use this; it registers the package in the store
            // and takes the user to App Data instead.
            DeployPreviewSection(
                appDataManager: AppDataManager.shared,
                package: $package,
                deployManager: deployManager,
                resolveRequest: $resolveRequest
            )
        }
        .navigationTitle(entry.package.name ?? entry.fileName)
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
        .onAppear {
            // Present the bundled package into the Deploy
            // preview exactly the way a fresh import lands
            // there — resolving starts by itself.
            if package == nil {
                package = entry.package
                resolveRequest = UUID()
            }
        }
    }

    /// Install = load the package into the Deploy store and
    /// take the user to App Data. It applies nothing: the
    /// package lands in "My Packages" (DeployStoreSection
    /// reads the same store on appear), and applying happens
    /// from there through the normal Deploy Method picker.
    /// A package already in the store (same bundle ID) is
    /// not copied twice — Install just navigates.
    private func install() {
        guard !isInstalling else { return }
        SoundEffects.playTap()
        isInstalling = true
        installError = nil
        let zipURL = entry.zipURL
        let bundleID = entry.package.bundleID
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<StoredDeployPackage, DeployError> in
                if let existing = DeployManager.loadStoredPackages().first(where: { $0.bundleID == bundleID }) {
                    return .success(existing)
                }
                return DeployManager.importIntoStore(from: zipURL)
            }.value
            await MainActor.run {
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
}
