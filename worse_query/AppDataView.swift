import SwiftUI

// MARK: - App Data page (three methods)
//
// App Data has three independent ways to reach app
// containers, and this container page is where the user
// picks one — tapping App Data always lands here first,
// never straight inside a method:
//
//   Normal Method   — the v8.0 page: pathleak scan through
//                     the worse_query escape.
//                     iOS 26.0 – 27.3 beta 1 only.
//   WorkFile Method — direct Deploy Package only: identify
//                     the target by bundle ID from the
//                     official app list (metadata-plist scan
//                     as fallback), then deploy straight
//                     to the target. NO file browsing here
//                     (no Quick Access / Media / App Groups).
//                     No escape needed, so it can work on
//                     iOS 27.3 beta 2 / 3 / RC too.
//   Airlift Method  — the v8.0 page forced to its Airlift
//                     scan: one container per bundle ID over
//                     the pairing + VPN tunnel.
//                     iOS 17 / 18 / 26 / 27 (27 up to
//                     27.2 beta 2), pairing file + VPN needed.
//
// Each method keeps its own scan system and its own results
// (AppDataV8View filters the shared manager per method;
// WorkFile has no list at all — its tab explains the direct
// deploy and jumps to Deploy with WorkFile preselected),
// so switching methods never shows another method's list as
// its own. A method that cannot run on this iOS shows an
// explanation card here instead of a scan that is known to
// fail. The selected method persists in UserDefaults
// ("wt.appDataMethod"); the first visit defaults to Normal
// where the escape works, otherwise WorkFile (the only
// method with no version gate).

enum AppDataMethod: String, CaseIterable, Identifiable {
    case normal
    case workFile
    case airlift

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .normal: return "internaldrive"
        case .workFile: return "folder"
        case .airlift: return "paperplane"
        }
    }

    /// English source string; translated through tr().
    var titleKey: String {
        switch self {
        case .normal: return "Normal Method"
        case .workFile: return "WorkFile Method"
        case .airlift: return "Airlift Method"
        }
    }

    /// One honest line about how this method reaches
    /// containers and what it needs. English source string;
    /// translated through tr().
    var descriptionKey: String {
        switch self {
        case .normal:
            return "Scans every app container on this iPhone through the worse_query escape. Works on iOS 26.0 – 27.3 beta 1."
        case .workFile:
            return "Direct Deploy Package only: scans containers with the worse_query system (pathleak + bundle ID identifier), then deploys straight to the target. No file browsing in this method."
        case .airlift:
            return "Resolves one app container at a time by bundle ID over the pairing + VPN tunnel. Needs the pairing file and the VPN connected. iOS 17 / 18 / 26 / 27, iOS 27 up to 27.2 beta 2."
        }
    }

    /// Why this method cannot run on this iOS, or nil when it
    /// can. WorkFile has no version gate — its grant either
    /// works on the device or fails honestly during deploy.
    /// English source string; translated through tr().
    var unavailableReasonKey: String? {
        switch self {
        case .normal:
            switch SupportInfo.normalDeployGate {
            case .available:
                return nil
            case .belowMinimum:
                return "Normal Method needs iOS 26.0 or later — the escape does not exist on this iOS. Try Airlift Method or WorkFile Method instead."
            case .aboveMaximum:
                return "Normal Method is blocked on this iOS: worse_query is patched in iOS 27.3 beta 2, so the escape scan cannot run. Try WorkFile Method instead."
            case .unknownBuild:
                return "Could not read this iPhone's iOS build number, so Normal Method cannot check whether the escape works here. Try WorkFile Method instead."
            }
        case .airlift:
            switch SupportInfo.airliftDeployGate {
            case .available:
                return nil
            case .belowMinimum:
                return "Airlift Method needs iOS 17 or later. Try WorkFile Method instead."
            case .aboveMaximum:
                return "Airlift Method is blocked above iOS 27.2 beta 2 on this iOS. Try WorkFile Method instead."
            case .unknownBuild:
                return "Could not read this iPhone's iOS build number, so Airlift Method cannot check whether it works here. Try WorkFile Method instead."
            }
        case .workFile:
            return nil
        }
    }
}

struct AppDataView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @AppStorage("wt.appDataMethod") private var storedMethod = ""

    /// The selected method. Before the user ever picks one
    /// (empty stored value) the default is Normal where the
    /// escape works, otherwise WorkFile. The picker is shown
    /// either way — the default only decides which method's
    /// page is under it.
    private var method: AppDataMethod {
        if let stored = AppDataMethod(rawValue: storedMethod) {
            return stored
        }
        return SupportInfo.normalDeployAvailable ? .normal : .workFile
    }

    var body: some View {
        VStack(spacing: 0) {
            methodPicker
            methodDescription
            Divider()
            methodContent
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(wtLang.tr("App Data"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Picker + description

    private var methodPicker: some View {
        HStack(spacing: 8) {
            ForEach(AppDataMethod.allCases) { candidate in
                Button {
                    SoundEffects.playTap()
                    storedMethod = candidate.rawValue
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: candidate.icon)
                            .font(.body)
                        Text(wtLang.tr(candidate.titleKey))
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if candidate.unavailableReasonKey != nil {
                            Text(wtLang.tr("Not on this iOS"))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(candidate == method
                                  ? Color.accentColor.opacity(0.18)
                                  : Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(candidate == method ? Color.accentColor : Color.clear,
                                    lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(candidate == method ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var methodDescription: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(wtLang.tr(method.descriptionKey))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let reasonKey = method.unavailableReasonKey {
                Label(wtLang.tr(reasonKey), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    // MARK: Method pages

    @ViewBuilder
    private var methodContent: some View {
        if method.unavailableReasonKey != nil {
            // Known-blocked on this iOS: the explanation above
            // is the whole page. No scan is started, so there
            // is no broken/empty result to misread.
            unavailableCard
        } else {
            switch method {
            case .normal:
                AppDataV8View(forcedMethod: .normal)
            case .workFile:
                AppDataWorkFileView()
            case .airlift:
                AppDataV8View(forcedMethod: .airlift)
            }
        }
    }

    private var unavailableCard: some View {
        ScrollView {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label(wtLang.tr("%@ is not available on this iOS (%@).",
                                     wtLang.tr(method.titleKey),
                                     SupportInfo.deviceSummary),
                          systemImage: "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Nothing was scanned and nothing was changed. Pick another method above — each method reaches containers a different way, so one being blocked does not block the others."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .padding(16)
        }
    }
}

// MARK: - WorkFile method page
//
// WorkFile is ONLY a direct-deploy method: Deploy scans the
// containers (BlobSwap grant on the scope root + each
// container's metadata plist) and deploys straight to the
// package's target — there is no file browsing in this
// method, so this tab opens no browser (no Quick Access, no
// Media / App Groups roots, no manual path). It explains
// that and jumps to the Deploy page with WorkFile forced /
// preselected. The old WF browser files may stay in the
// target unused; nothing in the UI reaches them anymore.
// Browsing stays Normal / Airlift only, unchanged.

struct AppDataWorkFileView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var apps: [WTInstalledApp] = []
    @State private var loaded = false
    @State private var search = ""
    @State private var scanProgress: Double?

    private var filteredApps: [WTInstalledApp] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.lowercased().contains(query) || $0.bundleID.lowercased().contains(query)
        }
    }

    var body: some View {
        ScrollView {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label(wtLang.tr("WorkFile is for direct deploy only"),
                          systemImage: "shippingbox")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("This method does not browse files — there is no Quick Access, Media or App Groups browser here. Choose a Deploy Package and WorkFile scans the containers (worse_query pathleak + bundle ID identifier), finds the package's target, and deploys directly. To browse files, use Normal Method or Airlift Method above."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // New string, no language-file entry
                    // yet: EN + ID inline, shown as-is.
                    Label("Identify the target by bundle ID (BlobSwap + hotd0g scan) / Identifikasi target lewat bundle ID (scan BlobSwap + hotd0g)",
                          systemImage: "magnifyingglass")
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.caption)
                    Label(wtLang.tr("Deploy directly to the target container"),
                          systemImage: "arrow.down.circle")
                        .font(.caption)
                    Label(wtLang.tr("No browsing, no manual path"),
                          systemImage: "folder.badge.minus")
                        .font(.caption)
                    Divider()
                    NavigationLink {
                        DeployView(appDataManager: AppDataManager.shared,
                                   forcedMethod: .workFile)
                    } label: {
                        Label(wtLang.tr("Open Deploy Package (WorkFile)"),
                              systemImage: "shippingbox")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .padding(16)

            // Bundle-ID app list: name + bundle ID from the
            // official app list, never UUID folder names.
            // This is the identification Deploy WorkFile
            // uses; a row without a container path says so.
            WTSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Installed apps (bundle ID) / Aplikasi terpasang (bundle ID)",
                          systemImage: "app.badge")
                        .font(.subheadline.weight(.semibold))
                    TextField("Search name or bundle ID", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    if !loaded {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView()
                            Text("Scanning all containers (BlobSwap + hotd0g). This scan takes a long time and depends on how many apps are on your iPhone — it only needs scanning time, please wait until it finishes. / Memindai semua container (BlobSwap + hotd0g). Scan ini memang lama dan menyesuaikan dengan jumlah aplikasi di iPhone kamu — ini hanya butuh waktu untuk scanning, tunggu sampai selesai ya.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let fraction = scanProgress {
                                ProgressView(value: fraction)
                                Text("\(Int(fraction * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if filteredApps.isEmpty {
                        Text("No apps could be listed by bundle ID on this iOS. See the Log tab. / Tidak ada aplikasi yang bisa didaftar lewat bundle ID di iOS ini. Lihat tab Log.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(filteredApps) { app in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                    .font(.subheadline.weight(.medium))
                                Text(app.bundleID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                if app.containerPath.isEmpty {
                                    Text("No data container listed for this app. / Container data aplikasi ini tidak terdaftar.")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .onAppear {
            guard !loaded else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let list = wtInstalledApps(progress: { fraction, _, _, _, _ in
                    DispatchQueue.main.async { scanProgress = fraction }
                })
                DispatchQueue.main.async {
                    apps = list
                    loaded = true
                    scanProgress = nil
                    print("[AppData][WorkFile] bundle-ID app list shown: \(list.count) app(s)")
                }
            }
        }
    }
}
