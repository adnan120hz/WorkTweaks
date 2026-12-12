import SwiftUI
import Combine

// MARK: - App Data, v8.0 page (Normal / Airlift methods)
//
// Restored from the v8.0 source (a2b3e634) for the
// three-method App Data page. The container in
// AppDataView.swift owns the method picker and the
// navigation title; this view is forced to ONE scan method
// (Normal or Airlift) by its caller, so the v8.0 internal
// Normal/Airlift picker is gone — each tab runs only its own
// scan system and shows only its own results (see
// visibleContainers).
//
// Browse the app data containers under
// /var/mobile/Containers/Data/Application, open their files,
// edit text files in place, and add new files and folders.
// All access goes through the Gestalt-Tweak fork's machinery
// (ContainerSupport.swift + SandboxBridge): the Normal list
// is a pathleak scan, the Airlift list is one resolve per
// bundle ID over the pairing + VPN tunnel, and each opened
// container is browsed under a single consumeExtension grant
// on its directory.

struct AppDataV8View: View {
    /// The scan method this instance is locked to, chosen by
    /// the container's three-method picker. There is no
    /// in-page method switch anymore.
    let forcedMethod: AppDataManager.ScanMethod

    @EnvironmentObject private var wtLang: WTLangStore
    // The shared, session-persistent manager: its completed
    // scan stays cached across navigation for the whole app
    // session (a per-view manager would forget it on every
    // pop and rescan for a minute each time).
    @ObservedObject private var manager = AppDataManager.shared
    @State private var transportStatus = TransportGate.check()
    @State private var airliftBundleID = ""
    @State private var historyBundleIDs: [String] = []
    /// Subscription state, observed so the Airlift menu row shows
    /// the free uses left and opens the paywall once they are
    /// spent. The tier is read from "wt.subscriptionTier"
    /// (SubscriptionStore) — the old "wt.premiumUnlocked"
    /// flag is gone.
    @AppStorage("wt.subscriptionTier") private var subscriptionTierRaw = ""
    @AppStorage("wt.airliftDeployCount") private var airliftDeployCount = 0
    @State private var showAirliftDeploy = false
    @State private var showSubscriptions = false

    /// Display name of the forced method, for error states
    /// that must name the method that failed.
    private var methodName: String {
        wtLang.tr(forcedMethod == .normal ? "Normal Method" : "Airlift Method")
    }

    /// Only this method's own results — no cross-contamination
    /// between tabs. The manager is a shared session cache:
    /// a Normal/LS scan fills `containers`, and Airlift
    /// resolves merge into the same array so they survive a
    /// rescan. The Airlift tab therefore shows only
    /// Airlift-resolved containers, and the Normal tab shows
    /// the scan result (which, once a scan has completed,
    /// legitimately includes any Airlift-resolved containers
    /// the scan merged in — they are real containers the scan
    /// confirmed; before any scan completes it shows none of
    /// the Airlift tab's results as its own).
    private var visibleContainers: [AppContainer] {
        switch forcedMethod {
        case .airlift:
            return manager.containers.filter { manager.airliftResolvedIDs.contains($0.bundleID) }
        case .normal:
            return manager.didScan ? manager.containers : []
        }
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: wtLang.tr("Containers"), footer: wtLang.tr(forcedMethod == .airlift
                ? "Containers are resolved over the Airlift tunnel by bundle ID — one at a time."
                : "Containers are enumerated with the fork's pathleak scan — the kernel refuses a grant on the container root itself, so there is no faster way to list them.")) {
                VStack(alignment: .leading, spacing: 10) {
                    // Forced method (chosen in the container's
                    // picker above): show its iOS range only.
                    // Availability is decided by the container,
                    // which shows an explanation card instead
                    // of this page when the method cannot run
                    // on this iOS — this page never starts a
                    // scan that is known to be blocked.
                    Text(forcedMethod == .normal
                        ? "iOS 26.0 – iOS 27.3 beta 1"
                        : "iOS 17 / 18 / 26 / 27 · iOS 27 up to 27.2 beta 2")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Group {
                    if forcedMethod == .airlift {
                        // The Airlift tab never runs the Normal
                        // scan, so it must not show that scan's
                        // phase/summary as its own state.
                        Text(visibleContainers.isEmpty
                            ? wtLang.tr("No containers resolved over Airlift yet. Resolve one by bundle ID below.")
                            : wtLang.tr("%d container(s) resolved over Airlift.", visibleContainers.count))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if manager.isScanning {
                        HStack(spacing: 10) {
                            ProgressView()
                            VStack(alignment: .leading, spacing: 3) {
                                Text(manager.scanPhase)
                                    .font(.subheadline)
                                Text(wtLang.tr("The pathleak scan reads inodes one by one — this can take a few minutes."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if let summary = manager.scanSummary {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(summary)
                                .font(.subheadline)
                            if visibleContainers.isEmpty && forcedMethod == .normal {
                                Text(wtLang.tr("The scan of %@ found no containers. The scan's baseline and counts are in the Log.", AppDataManager.rootPath))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(wtLang.tr("If %@ keeps failing, try another method above — WorkFile or Airlift.", methodName))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(wtLang.tr("Preparing the container scan…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            // Via Airlift: resolve containers one bundle ID at a
            // time over the pairing + VPN tunnel. Shown only in
            // Airlift mode; the transport card above it lists
            // exactly what is missing when the tunnel is down.
            if forcedMethod == .airlift && !transportStatus.isReady {
                TransportGateCard(status: transportStatus) {
                    transportStatus = TransportGate.check()
                }
            }

            if forcedMethod == .airlift {
                WTSectionCard(header: wtLang.tr("Via Airlift")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(wtLang.tr("Enter a bundle ID, or pick one from Deploy History."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            TextField(wtLang.tr("Bundle ID"), text: $airliftBundleID)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                            Button(wtLang.tr("Resolve")) {
                                SoundEffects.playTap()
                                manager.resolveContainerViaAirlift(bundleID: airliftBundleID)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(airliftBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || manager.isResolvingAirlift || !transportStatus.isReady || !SupportInfo.airliftDeployAvailable)
                        }
                        if manager.isResolvingAirlift {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(wtLang.tr("Resolving over Airlift…"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let message = manager.airliftResolveMessage {
                            Text(wtLang.tr(message, manager.airliftResolveMessageArg ?? ""))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !historyBundleIDs.isEmpty {
                            Text(wtLang.tr("From Deploy History"))
                                .font(.subheadline.weight(.semibold))
                            ForEach(historyBundleIDs, id: \.self) { id in
                                Button {
                                    SoundEffects.playTap()
                                    airliftBundleID = id
                                    manager.resolveContainerViaAirlift(bundleID: id)
                                } label: {
                                    HStack {
                                        Text(id)
                                            .font(.subheadline)
                                        Spacer(minLength: 0)
                                        if manager.airliftResolvedIDs.contains(id) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.green)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(manager.isResolvingAirlift || !transportStatus.isReady || !SupportInfo.airliftDeployAvailable)
                            }
                        }
                        Text(wtLang.tr("Airlift resolves one container per bundle ID — there is no list-all-containers call in the Airlift interface."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            // Instruction: Deploy resolves its target app from
            // this scan, so the scan must finish before deploying.
            WTSectionCard {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Color.accentColor)
                    Text(wtLang.tr("Before you deploy a package, let the container scan finish here first. Deploy finds its target app from this scan."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            if !visibleContainers.isEmpty {
                WTSectionCard {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleContainers.enumerated()), id: \.element.id) { index, container in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            NavigationLink {
                                AppDataDirectoryView(
                                    manager: manager,
                                    container: container,
                                    path: container.path,
                                    title: container.bundleID,
                                    methodName: methodName
                                )
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(container.bundleID)
                                            .font(.subheadline.weight(.semibold))
                                        Text(containerSubtitle(container))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .toolbar {
            if forcedMethod == .normal {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(wtLang.tr("Rescan")) {
                        manager.rescan()
                    }
                    .disabled(manager.isScanning)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NavigationLink {
                        DeployView(appDataManager: manager)
                    } label: {
                        Label(wtLang.tr("Deploy Package…"), systemImage: "shippingbox")
                    }
                    NavigationLink {
                        PackageBuilderView(appDataManager: manager)
                    } label: {
                        Label(wtLang.tr("Package Builder"), systemImage: "hammer")
                    }
                    NavigationLink {
                        DeployHistoryView(appDataManager: manager)
                    } label: {
                        Label(wtLang.tr("Deploy History"), systemImage: "clock.arrow.circlepath")
                    }
                    // Deploy via Airlift is free for 2 uses per
                    // install, then needs a subscription: with free
                    // uses / tier quota left this opens the Airlift
                    // deploy page; spent, it opens Get Subscriptions
                    // instead. The row shows the free uses left
                    // while the user is not subscribed.
                    Button {
                        SoundEffects.playTap()
                        if SubscriptionStore.canUseAirliftDeploy {
                            showAirliftDeploy = true
                        } else {
                            showSubscriptions = true
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(wtLang.tr("Deploy Package via Airlift…"), systemImage: "paperplane")
                            if (SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none) == .none {
                                Text(wtLang.tr("Free Airlift deploys left: %d of 2", max(0, SubscriptionStore.freeAirliftUses - airliftDeployCount)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            // Back at the list: any browsing grant is released.
            manager.leaveContainer()
            manager.scanMethod = forcedMethod
            // Only the Normal tab runs the container scan. The
            // Airlift tab must not trigger the Normal/LS scan
            // (a minute-long scan whose results are not its
            // own); it resolves containers one bundle ID at a
            // time instead.
            if forcedMethod == .normal {
                manager.scanIfNeeded()
            }
            transportStatus = TransportGate.check()
            historyBundleIDs = Array(Set(DeployManager.loadHistory().map { $0.receipt.bundleID })).sorted()
        }
        .background(
            NavigationLink(destination: DeployView(appDataManager: manager, forcedMethod: .airlift, zipImportOnly: true), isActive: $showAirliftDeploy) {
                EmptyView()
            }
        )
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(paywall: true)
        }
    }

    private func containerSubtitle(_ container: AppContainer) -> String {
        var parts: [String] = []
        if container.bundleID != container.directoryName {
            parts.append(container.directoryName)
        }
        if let count = container.itemCount {
            parts.append(wtLang.tr(count == 1 ? "%d item" : "%d items", count))
        }
        return parts.joined(separator: " • ")
    }
}

// MARK: - Directory browser
//
// One page per directory under the opened container, all under
// the container's single grant. Folders push another page of
// the same view; files push the file view.

struct AppDataDirectoryView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var manager: AppDataManager
    let container: AppContainer
    let path: String
    let title: String
    /// Which App Data method opened this container, named in
    /// the grant-failed state so the failure is attributable.
    var methodName: String = ""

    @State private var entries: [AppDataEntry] = []
    @State private var grantFailed = false
    @State private var showAddFile = false
    @State private var showAddFolder = false
    @State private var newName = ""
    @State private var newFilePath: String?

    var body: some View {
        WTGlassPage {
            if grantFailed {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(wtLang.tr("Couldn't open this container"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(wtLang.tr("The sandbox extension for this container's directory was refused — the result code is in the Log."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !methodName.isEmpty {
                            Text(wtLang.tr("This was the %@. Go back and try another method above — the other methods reach containers a different way.", methodName))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else {
                WTSectionCard(header: wtLang.tr("Contents"), footer: path) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            if entry.isDirectory {
                                NavigationLink {
                                    AppDataDirectoryView(
                                        manager: manager,
                                        container: container,
                                        path: entry.path,
                                        title: entry.name,
                                        methodName: methodName
                                    )
                                } label: {
                                    entryRow(entry)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    AppDataFileView(
                                        manager: manager,
                                        path: entry.path,
                                        name: entry.name,
                                        isNew: false,
                                        knownSize: entry.size
                                    )
                                } label: {
                                    entryRow(entry)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        newName = ""
                        showAddFile = true
                    } label: {
                        Label(wtLang.tr("Add File"), systemImage: "doc.badge.plus")
                    }
                    Button {
                        newName = ""
                        showAddFolder = true
                    } label: {
                        Label(wtLang.tr("Add Folder"), systemImage: "folder.badge.plus")
                    }
                    Divider()
                    NavigationLink {
                        AppDataLargestFilesView(container: container)
                    } label: {
                        Label(wtLang.tr("Largest Files"), systemImage: "arrow.down.circle")
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(grantFailed)
            }
        }
        .alert(wtLang.tr("Add File"), isPresented: $showAddFile) {
            TextField(wtLang.tr("Filename"), text: $newName)
                .disableAutocorrection(true)
                .textInputAutocapitalization(.never)
            Button(wtLang.tr("Create")) {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard isValidName(name) else { return }
                newFilePath = (path as NSString).appendingPathComponent(name)
            }
            Button(wtLang.tr("Cancel"), role: .cancel) { }
        } message: {
            Text(wtLang.tr("Opens an empty editor; the file is created when you save."))
        }
        .alert(wtLang.tr("Add Folder"), isPresented: $showAddFolder) {
            TextField(wtLang.tr("Folder name"), text: $newName)
                .disableAutocorrection(true)
                .textInputAutocapitalization(.never)
            Button(wtLang.tr("Create")) {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard isValidName(name) else { return }
                if manager.createFolder(path: (path as NSString).appendingPathComponent(name)) {
                    reload()
                }
            }
            Button(wtLang.tr("Cancel"), role: .cancel) { }
        }
        .navigationDestination(item: $newFilePath) { filePath in
            AppDataFileView(
                manager: manager,
                path: filePath,
                name: (filePath as NSString).lastPathComponent,
                isNew: true
            )
        }
        .onAppear {
            if manager.enterContainer(container) {
                grantFailed = false
                reload()
            } else {
                grantFailed = true
            }
        }
    }

    private func entryRow(_ entry: AppDataEntry) -> some View {
        HStack(spacing: 10) {
            RowIcon(systemImage: entry.isDirectory ? "folder" : "doc")
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if !entry.isDirectory {
                    Text(wtFormatSize(entry.size))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func isValidName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && name != "." && name != ".."
    }

    private func reload() {
        entries = manager.listDirectory(path)
    }
}

// MARK: - File view / editor
//
// A file that decodes as UTF-8 text (up to 1 MB) opens in the
// editor and saves back in place. Anything else gets an info
// page; a readable non-text file up to 1 MB can also be edited
// byte-by-byte in the hex editor (length-preserving, with a
// pristine backup taken before the first edit). A file reached
// through Add File starts empty and is created on save.

struct AppDataFileView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var manager: AppDataManager
    let path: String
    let name: String
    let isNew: Bool
    /// The size from the directory listing, when the listing
    /// could stat the file (0 = not known). Only used by the
    /// read-failure page, where the real size is unavailable.
    var knownSize: Int64 = 0

    @State private var loaded = false
    @State private var fileExists = false
    @State private var isText = false
    @State private var text = ""
    @State private var size: Int64 = 0
    @State private var hexPreview = ""
    @State private var readFailed = false
    @State private var saved = false
    @State private var saveFailed = false
    @State private var hasBackup = false
    @State private var showRestoreConfirm = false
    @State private var restoreFailed = false

    var body: some View {
        WTGlassPage {
            if !loaded {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Reading…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if readFailed {
                WTSectionCard(header: wtLang.tr("File"), footer: path) {
                    VStack(alignment: .leading, spacing: 0) {
                        LabeledContent(wtLang.tr("Name"), value: name)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        if knownSize > 0 {
                            Divider()
                                .padding(.leading, 14)
                            LabeledContent(wtLang.tr("Size"), value: wtFormatSize(knownSize))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                        }
                    }
                }

                WTSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(wtLang.tr("Couldn't read this file."), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(readFailureNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if isText {
                WTSectionCard(header: wtLang.tr("Contents"), footer: path) {
                    TextEditor(text: $text)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 280)
                        .padding(6)
                        .onChange(of: text) { _, _ in
                            saved = false
                        }
                }

                if isPlistFile {
                    WTSectionCard(footer: wtLang.tr("Opens the property list as an editable key/type/value table, with a backup taken before the first save.")) {
                        NavigationLink {
                            PlistEditorView(manager: manager, path: path, name: name)
                        } label: {
                            HStack(spacing: 12) {
                                Text(wtLang.tr("Open as Property List"))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                WTSectionCard(footer: wtLang.tr("Saving writes the file in place, under the container's sandbox extension.")) {
                    Button {
                        if manager.saveText(path: path, text: text, isNew: !fileExists) {
                            fileExists = true
                            saved = true
                        } else {
                            saveFailed = true
                        }
                    } label: {
                        Text(saved ? wtLang.tr("Saved") : wtLang.tr("Save"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
            } else {
                WTSectionCard(header: wtLang.tr("File"), footer: path) {
                    VStack(alignment: .leading, spacing: 0) {
                        LabeledContent(wtLang.tr("Name"), value: name)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        Divider()
                            .padding(.leading, 14)
                        LabeledContent(wtLang.tr("Size"), value: wtFormatSize(size))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                    }
                }

                if !hexPreview.isEmpty {
                    WTSectionCard(header: wtLang.tr("First Bytes")) {
                        Text(hexPreview)
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                WTSectionCard {
                    Text(size <= 1_048_576
                         ? wtLang.tr("This file isn't UTF-8 text, so it can't be edited as text. It can be edited byte-by-byte in the hex editor below.")
                         : wtLang.tr("This file isn't UTF-8 text, so it can't be edited here. Nothing is ever written to it from this page."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }

                if size <= 1_048_576 {
                    WTSectionCard(footer: wtLang.tr("Edits replace byte values only — the file's length never changes. A backup of the original is saved before the first edit.")) {
                        NavigationLink {
                            AppDataHexEditorView(manager: manager, path: path, name: name)
                        } label: {
                            HStack(spacing: 12) {
                                Text(wtLang.tr("Edit Bytes"))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if isSQLiteFile {
                    WTSectionCard(footer: wtLang.tr("Opens the database as editable tables, with a backup taken before the first save. Close the owning app before editing.")) {
                        NavigationLink {
                            SQLiteEditorView(manager: manager, path: path, name: name)
                        } label: {
                            HStack(spacing: 12) {
                                Text(wtLang.tr("Open as SQLite Database"))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if isPlistFile {
                    WTSectionCard(footer: wtLang.tr("Opens the property list as an editable key/type/value table, with a backup taken before the first save.")) {
                        NavigationLink {
                            PlistEditorView(manager: manager, path: path, name: name)
                        } label: {
                            HStack(spacing: 12) {
                                Text(wtLang.tr("Open as Property List"))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if hasBackup {
                    WTSectionCard(footer: wtLang.tr("Copies the backup taken before the first byte edit back over this file, in place.")) {
                        Button(role: .destructive) {
                            showRestoreConfirm = true
                        } label: {
                            Text(wtLang.tr("Restore Backup"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .alert(wtLang.tr("Couldn't Save"), isPresented: $saveFailed) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(wtLang.tr("Writing the file failed — the details are in the Log."))
        }
        .confirmationDialog(wtLang.tr("Restore the backup?"), isPresented: $showRestoreConfirm) {
            Button(wtLang.tr("Restore Backup"), role: .destructive) {
                if manager.restoreHexBackup(path: path) {
                    loaded = false
                    load()
                } else {
                    restoreFailed = true
                }
            }
        } message: {
            Text(wtLang.tr("The current file is overwritten in place with the backup taken before the first byte edit."))
        }
        .alert(wtLang.tr("Couldn't Restore"), isPresented: $restoreFailed) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(wtLang.tr("Restoring the backup failed — the details are in the Log."))
        }
        .onAppear {
            load()
        }
    }

    /// Whether the file looks like a SQLite database
    /// (.sqlite / .db / .sqlite3) — offered the table editor.
    private var isSQLiteFile: Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".sqlite") || lower.hasSuffix(".db") || lower.hasSuffix(".sqlite3")
    }

    /// Whether the file is a property list — offered the
    /// key/type/value table editor.
    private var isPlistFile: Bool {
        name.lowercased().hasSuffix(".plist")
    }

    /// Why a file may be unreadable, shown on the read-failure
    /// page. The container-manager metadata plist present at
    /// every container root is system-managed: iOS does not let
    /// other processes read its contents at all.
    private var readFailureNote: String {
        if name == ".com.apple.mobile_container_manager.metadata.plist" {
            return wtLang.tr("This is the container's system-managed metadata file. iOS doesn't allow other processes to read its contents, so it can't be opened or edited here.")
        }
        return wtLang.tr("The file couldn't be read under the container's sandbox extension — the details are in the Log. Nothing was written to it.")
    }

    private func load() {
        guard !loaded else { return }
        if isNew {
            // Add File: nothing exists yet; the editor starts
            // empty and Save creates the file.
            fileExists = false
            isText = true
            loaded = true
            return
        }
        fileExists = true
        guard let data = manager.readFileData(path) else {
            readFailed = true
            loaded = true
            return
        }
        size = Int64(data.count)
        hasBackup = manager.hexBackupURL(forSourcePath: path) != nil
        if data.count <= 1_048_576, let decoded = String(data: data, encoding: .utf8) {
            text = decoded
            isText = true
        } else {
            hexPreview = data.prefix(64)
                .map { String(format: "%02x", $0) }
                .joined(separator: " ")
            isText = false
        }
        loaded = true
    }
}

// MARK: - Hex editor
//
// Length-preserving byte editor for files that read fine but
// are not UTF-8 text. Sixteen bytes per row: offset on the
// left, hex pairs in the middle, an ASCII gutter on the right
// (non-printable bytes shown as "·"). Tapping a byte selects
// it and its two hex digits can be edited in the Byte card.
// Edits only ever replace byte values — the file's length can
// never change. Before the first save the manager stores a
// pristine backup in our App Group container and refuses to
// save without one; saving writes in place and verifies by
// re-reading. Same 1 MB ceiling as the text editor.

struct AppDataHexEditorView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var manager: AppDataManager
    let path: String
    let name: String

    @State private var loaded = false
    @State private var loadFailed = false
    @State private var original: [UInt8] = []
    @State private var bytes: [UInt8] = []
    @State private var selectedOffset: Int? = nil
    @State private var editHex = ""
    @State private var saved = false
    @State private var saveFailed = false
    @State private var failureMessage = ""

    private var isDirty: Bool { bytes != original }
    private var rowCount: Int { (bytes.count + 15) / 16 }

    var body: some View {
        WTGlassPage {
            if !loaded {
                WTSectionCard {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(wtLang.tr("Reading…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            } else if loadFailed {
                WTSectionCard {
                    Label(wtLang.tr("Couldn't read this file."), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            } else {
                WTSectionCard(header: wtLang.tr("Hex Editor"), footer: path) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(wtLang.tr("%d bytes — length-preserving edits only: byte values can change, the file's length never does.", bytes.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(wtLang.tr("Warning: raw byte edits have no structure validation — a wrong byte can corrupt this file or the owning app's data. A backup of the original is saved before the first edit."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if let selectedOffset {
                    WTSectionCard(header: wtLang.tr("Byte")) {
                        HStack(spacing: 12) {
                            Text(String(format: "0x%08X", selectedOffset))
                                .font(.system(.subheadline, design: .monospaced))
                            TextField("HH", text: $editHex)
                                .font(.system(.body, design: .monospaced))
                                .textInputAutocapitalization(.characters)
                                .disableAutocorrection(true)
                                .frame(width: 64)
                                .onChange(of: editHex) { _, newValue in
                                    applyEditHex(newValue, at: selectedOffset)
                                }
                            Spacer()
                            Button(wtLang.tr("Done")) {
                                self.selectedOffset = nil
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                WTSectionCard {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(0..<rowCount, id: \.self) { row in
                                hexRow(row)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }

                WTSectionCard(footer: wtLang.tr("Saving writes the file in place and verifies the result by re-reading it.")) {
                    Button {
                        save()
                    } label: {
                        Text(saved && !isDirty ? wtLang.tr("Saved") : wtLang.tr("Save"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(!isDirty)
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .alert(wtLang.tr("Couldn't Save"), isPresented: $saveFailed) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(failureMessage)
        }
        .onAppear {
            load()
        }
    }

    private func hexRow(_ row: Int) -> some View {
        let start = row * 16
        let end = min(start + 16, bytes.count)
        return HStack(spacing: 10) {
            Text(String(format: "%08X", start))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            HStack(spacing: 5) {
                ForEach(start..<end, id: \.self) { offset in
                    Text(String(format: "%02X", bytes[offset]))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(byteColor(at: offset))
                        .padding(.horizontal, 2)
                        .background(byteBackground(at: offset))
                        .onTapGesture {
                            selectedOffset = offset
                            editHex = String(format: "%02X", bytes[offset])
                        }
                }
                if end - start < 16 {
                    ForEach(end..<(start + 16), id: \.self) { _ in
                        Text("  ")
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 2)
                    }
                }
            }
            Text(asciiGutter(start: start, end: end))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private func byteColor(at offset: Int) -> Color {
        if offset == selectedOffset { return .white }
        return bytes[offset] != original[offset] ? .orange : .primary
    }

    private func byteBackground(at offset: Int) -> Color {
        offset == selectedOffset ? Color.accentColor : .clear
    }

    private func asciiGutter(start: Int, end: Int) -> String {
        var result = ""
        for offset in start..<end {
            let byte = bytes[offset]
            if byte >= 32 && byte <= 126 {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result.append("·")
            }
        }
        return result
    }

    private func applyEditHex(_ newValue: String, at offset: Int) {
        let filtered = String(newValue.uppercased().filter { $0.isHexDigit }.prefix(2))
        if filtered != editHex {
            editHex = filtered
        }
        if filtered.count == 2, let value = UInt8(filtered, radix: 16), offset < bytes.count {
            bytes[offset] = value
            saved = false
        }
    }

    private func load() {
        guard !loaded else { return }
        guard let data = manager.readFileData(path), data.count <= 1_048_576 else {
            loadFailed = true
            loaded = true
            return
        }
        original = [UInt8](data)
        bytes = original
        loaded = true
    }

    private func save() {
        guard isDirty else { return }
        guard manager.makeHexBackupIfNeeded(path: path) else {
            failureMessage = wtLang.tr("The backup of the original file couldn't be written, so nothing was saved.")
            saveFailed = true
            return
        }
        if manager.saveHexData(path: path, data: Data(bytes)) {
            original = bytes
            saved = true
        } else {
            failureMessage = wtLang.tr("Writing or verifying the file failed — the details are in the Log.")
            saveFailed = true
        }
    }
}
