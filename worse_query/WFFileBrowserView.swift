//  WFFileBrowserView.swift
//  Ported from WorkFile (FileBrowserView.swift).
//
import SwiftUI

struct WFFileBrowserView: View {
    let path: String

    @State private var items: [WFFileItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var accessDenied = false
    @State private var showHidden = false
    @State private var searchText = ""

    private var visibleItems: [WFFileItem] {
        guard !searchText.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        List {
            if isLoading && items.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("Membaca direktori...")
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if let errorMessage, items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(accessDenied ? "Akses Ditolak Sistem" : "Gagal Membuka Folder")
                        .font(.headline)
                        .foregroundStyle(.red)
                    if accessDenied {
                        Text("BlobSwap mungkin tidak memiliki izin untuk folder ini.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("Lihat Log untuk log (bs) dan [BlobSwap] GAGAL mendapatkan akses.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Button("Coba Lagi") { Task { await load() } }
                        .buttonStyle(.bordered)
                }
                .padding(.vertical)
            } else if visibleItems.isEmpty {
                if searchText.isEmpty && accessDenied {
                    VStack(spacing: 8) {
                        Image(systemName: "lock.shield")
                            .font(.largeTitle)
                            .foregroundStyle(.gray)
                        Text("Folder Kosong / Akses Ditolak")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("BlobSwap tidak memiliki izin baca untuk folder ini.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                        Button("Coba Lagi") { Task { await load() } }
                            .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    ContentUnavailableView(
                        searchText.isEmpty ? "Folder Kosong" : "Tidak Ada Hasil",
                        systemImage: "folder",
                        description: Text(searchText.isEmpty ? path : "Tidak ada file yang cocok dengan \"\(searchText)\".")
                    )
                }
            } else {
                ForEach(visibleItems) { item in
                    if item.isDirectory {
                        NavigationLink(value: WFBrowserPath(path: item.path)) {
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
        .searchable(text: $searchText, prompt: "Cari file")
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Toggle(isOn: $showHidden) {
                        Label("Show Hidden Files", systemImage: "eye")
                    }
                    Button {
                        UIPasteboard.general.string = path
                    } label: {
                        Label("Copy Path", systemImage: "doc.on.doc")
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
        errorMessage = nil
        accessDenied = false
        defer { isLoading = false }

        // Minta akses via BlobSwap sebelum membaca
        let granted = await WFBlobSwap.grant(path: path)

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
            accessDenied = !granted && items.isEmpty
        } catch {
            items = []
            accessDenied = !granted
            errorMessage = error.localizedDescription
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
                Label("Copy Path", systemImage: "doc.on.doc")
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
