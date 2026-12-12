//  WFFileBrowserView.swift
//  Ported from WorkFile (FileBrowserView.swift).
//
import SwiftUI

struct WFFileBrowserView: View {
    let path: String

    @EnvironmentObject private var wtLang: WTLangStore
    @State private var items: [WFFileItem] = []
    @State private var isLoading = false
    /// Grant outcome of the last load. Nil until the first
    /// load finishes. A denied/unsupported grant is ALWAYS
    /// shown on screen (see errorSection) — never folded
    /// into "empty folder" and never hidden behind a partial
    /// listing.
    @State private var grantOutcome: WFGrantOutcome?
    /// Listing failure of the last load, if the directory
    /// could not be read at all.
    @State private var listingError: String?
    @State private var showHidden = false
    @State private var searchText = ""

    private var visibleItems: [WFFileItem] {
        guard !searchText.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    /// The honest failure line for the last load, or nil when
    /// the grant succeeded and the listing read fine. Names
    /// the method (WorkFile) and the exact failure, so a
    /// failed tap never looks like an empty folder.
    private var failureMessage: String? {
        switch grantOutcome {
        case .unsupportedPath:
            return wtLang.tr("WorkFile Method cannot open this path: BlobSwap only grants folders inside /private/var/mobile/Media or /private/var/mobile/Containers/..., so no grant was requested.")
        case .denied:
            if let listingError {
                return wtLang.tr("WorkFile Method failed here: the BlobSwap grant was refused and the folder could not be read (%@).", listingError)
            }
            if items.isEmpty {
                return wtLang.tr("WorkFile Method failed here: the BlobSwap grant was refused, so this folder shows as empty — it is not necessarily empty.")
            }
            return wtLang.tr("WorkFile Method warning: the BlobSwap grant was refused. What is listed below may be incomplete.")
        case .granted:
            if let listingError {
                return wtLang.tr("WorkFile Method failed here: access was granted, but reading the folder failed (%@).", listingError)
            }
            return nil
        case nil:
            return nil
        }
    }

    var body: some View {
        List {
            if let failureMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(wtLang.tr("WorkFile Method — couldn't open this folder"),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(failureMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(path)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("Try again, or go back and try another method — Normal or Airlift reach containers a different way. The (bs) and [BlobSwap] lines are in the Log."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(wtLang.tr("Try Again")) { Task { await load() } }
                            .buttonStyle(.bordered)
                            .disabled(isLoading)
                    }
                    .padding(.vertical, 4)
                }
            }

            if isLoading && items.isEmpty && grantOutcome == nil {
                HStack {
                    Spacer()
                    ProgressView(wtLang.tr("Reading directory…"))
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if visibleItems.isEmpty {
                if failureMessage == nil && !isLoading {
                    // Grant succeeded and the listing read
                    // fine: this folder really is empty (or
                    // the search matched nothing).
                    ContentUnavailableView(
                        searchText.isEmpty ? wtLang.tr("Empty Folder") : wtLang.tr("No Results"),
                        systemImage: "folder",
                        description: Text(searchText.isEmpty ? path : wtLang.tr("No file matches \"%@\".", searchText))
                    )
                }
            } else {
                ForEach(visibleItems) { item in
                    if item.isDirectory {
                        // Destination-style link, like the
                        // rest of the app: no
                        // navigationDestination registration
                        // to depend on, so a tap always
                        // pushes (the old value-based link
                        // could silently only highlight).
                        NavigationLink {
                            WFFileBrowserView(path: item.path)
                        } label: {
                            WFFileRow(item: item)
                        }
                    } else {
                        NavigationLink {
                            WFFileViewer(filePath: item.path)
                        } label: {
                            WFFileRow(item: item)
                        }
                    }
                }
            }
        }
        .navigationTitle((path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: wtLang.tr("Search files"))
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Toggle(isOn: $showHidden) {
                        Label(wtLang.tr("Show Hidden Files"), systemImage: "eye")
                    }
                    Button {
                        UIPasteboard.general.string = path
                    } label: {
                        Label(wtLang.tr("Copy Path"), systemImage: "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task(id: showHidden) { await load() }
    }

    private func load() async {
        isLoading = true
        listingError = nil
        defer { isLoading = false }

        // Minta akses via BlobSwap sebelum membaca. Hasilnya
        // dibedakan (granted / unsupportedPath / denied) dan
        // selalu ditampilkan kalau gagal — tidak boleh diam.
        let outcome = await WFBlobSwap.grantDetailed(path: path)
        grantOutcome = outcome
        print("[BlobSwap] hasil grant untuk \(path): \(outcome)")

        guard outcome != .unsupportedPath else {
            items = []
            return
        }

        let directory = path
        let includeHidden = showHidden
        do {
            items = try await Task.detached(priority: .userInitiated) {
                let options: FileManager.DirectoryEnumerationOptions =
                    includeHidden ? [] : [.skipsHiddenFiles]
                let contents = try FileManager.default.contentsOfDirectory(
                    at: URL(fileURLWithPath: directory),
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                    options: options
                )
                return contents.map { fileURL in
                    let values = try? fileURL.resourceValues(
                        forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
                    )
                    return WFFileItem(
                        name: fileURL.lastPathComponent,
                        path: fileURL.path,
                        isDirectory: values?.isDirectory ?? false,
                        size: Int64(values?.fileSize ?? 0),
                        modified: values?.contentModificationDate
                    )
                }
                .sorted {
                    if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            }.value
        } catch {
            items = []
            listingError = error.localizedDescription
            print("[BlobSwap] gagal membaca \(path): \(error.localizedDescription)")
        }
    }
}

struct WFFileItem: Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?
}

struct WFFileRow: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let item: WFFileItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .foregroundStyle(item.isDirectory ? .blue : .gray)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline)
                    .lineLimit(1)
                if !item.isDirectory {
                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = item.path
            } label: {
                Label(wtLang.tr("Copy Path"), systemImage: "doc.on.doc")
            }
        }
    }

    private var iconName: String {
        if item.isDirectory { return "folder.fill" }
        switch (item.name as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "gif", "webp":
            return "photo"
        case "mp4", "mov", "m4v":
            return "film"
        case "mp3", "m4a", "wav", "aac":
            return "music.note"
        case "plist", "json", "xml":
            return "list.bullet.rectangle"
        case "db", "sqlite", "sqlite3":
            return "cylinder"
        case "zip", "ipa", "tar", "gz":
            return "archivebox"
        default:
            return "doc.text.fill"
        }
    }
}
