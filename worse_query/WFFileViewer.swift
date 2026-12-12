//  WFFileViewer.swift
//  Ported from WorkFile (FileViewer.swift).
//
import SwiftUI

struct WFFileViewer: View {
    let filePath: String

    @State private var content = "Loading..."
    @State private var image: UIImage?
    @State private var fileSize: Int64 = 0

    /// Batas baca supaya file besar tidak membuat app kehabisan memori.
    private let maxReadBytes = 512 * 1024

    var body: some View {
        ScrollView {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding()
            } else {
                Text(content)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle((filePath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    UIPasteboard.general.string = filePath
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("\(ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))  •  \(filePath)")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
        .task { await readFile() }
    }

    private func readFile() async {
        await WFBlobSwap.grant(path: filePath)

        let path = filePath
        let limit = maxReadBytes
        let result = await Task.detached(priority: .userInitiated) { () -> (text: String, image: UIImage?, size: Int64) in
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: path)
                let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0

                let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
                defer { try? handle.close() }
                let data = try handle.read(upToCount: limit) ?? Data()

                let ext = (path as NSString).pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "heic", "gif", "webp"].contains(ext),
                   size <= 20 * 1024 * 1024,
                   let fullData = try? Data(contentsOf: URL(fileURLWithPath: path)),
                   let uiImage = UIImage(data: fullData) {
                    return ("", uiImage, size)
                }

                if let string = String(data: data, encoding: .utf8),
                   !string.contains("\0") {
                    let suffix = size > Int64(data.count)
                        ? "\n\n[Ditampilkan \(data.count) byte pertama dari \(size) byte]"
                        : ""
                    return (string + suffix, nil, size)
                }

                return (Self.hexDump(data: data, totalSize: size), nil, size)
            } catch {
                return ("Gagal membaca file:\n\(error.localizedDescription)", nil, 0)
            }
        }.value

        content = result.text
        image = result.image
        fileSize = result.size
    }

    private static func hexDump(data: Data, totalSize: Int64) -> String {
        let shown = data.prefix(16 * 1024)
        var lines: [String] = ["[Binary File / Hex Dump]", ""]

        for offset in stride(from: 0, to: shown.count, by: 16) {
            let chunk = shown[offset..<min(offset + 16, shown.count)]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = chunk.map { byte -> String in
                (32...126).contains(byte) ? String(UnicodeScalar(byte)) : "."
            }.joined()
            lines.append(String(format: "%08x  %-47@  %@", offset, hex as NSString, ascii))
        }

        if totalSize > Int64(shown.count) {
            lines.append("")
            lines.append("[Ditampilkan \(shown.count) byte pertama dari \(totalSize) byte]")
        }
        return lines.joined(separator: "\n")
    }
}
