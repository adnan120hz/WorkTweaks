import SwiftUI

struct LogView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var console: Console
    /// Landscape detection (v8.0 fix round 4, item 18): the
    /// tab-bar clearance below is taller in landscape
    /// (compact vertical size class); portrait never reads it.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Item 14 (fix round 4): the exported .plist file for the
    // share sheet, built when the Share Log button is tapped.
    @State private var shareURL: URL?
    @State private var isShowingShareSheet = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Header block (v8.0 fix): kicker + big
                        // title + subtitle, replacing the hero
                        // card. The console itself stays plain.
                        WTPageHeader(
                            kicker: "WORKTWEAKS • LOG",
                            title: wtLang.tr("Log"),
                            subtitle: wtLang.tr("Live console output — newest lines at the bottom."),
                            friend: .cat
                        )

                        Text(console.output)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .wtGlassCard(cornerRadius: 16)
                            .id("log-bottom")
                            // Item 19: the log card reveals with
                            // the intro spring like every section
                            // card (LogView builds its own ScrollView,
                            // not WTGlassPage, so no WTSectionCard
                            // covers it here).
                            .wtScrollReveal()

                        // Clearance so the last log lines are never
                        // hidden behind the floating tab bar — taller
                        // in landscape, where the short viewport
                        // leaves the pill covering more of the page
                        // (see WTTabBarClearance); portrait keeps
                        // its 32pt.
                        Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: 32))
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle(wtLang.tr("Log"))
                // Always inline: the page carries its own header
                // block (kicker + big title).
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            shareLog()
                        } label: {
                            Label(wtLang.tr("Share Log"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.plain)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(wtLang.tr("Clear")) {
                            console.output = ""
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sheet(isPresented: $isShowingShareSheet) {
                    if let url = shareURL {
                        LogShareSheet(items: [url])
                    }
                }
                .onChange(of: console.output) { _, _ in
                    // Item 19: the follow-scroll uses the short
                    // menu ease, not the 0.65s intro spring — a
                    // new log line arrives often, and stacking a
                    // long spring per line would lag behind the
                    // output.
                    withAnimation(.wtMenu) {
                        proxy.scrollTo("log-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    /// Item 14: serialize the console transcript as a .plist and
    /// open the system share sheet on it. The log model is a
    /// single flat string (Console.output), so the plist is a
    /// dictionary with the export metadata plus one line per
    /// entry — no timestamp/level parsing, the lines carry
    /// whatever the console printed. An empty log still exports
    /// a valid plist with an empty Lines array.
    private func shareLog() {
        var lines = console.output.components(separatedBy: "\n")
        // Drop the empty tail left by a trailing newline; blank
        // lines inside the log are kept.
        if lines.last == "" { lines.removeLast() }
        let plist: [String: Any] = [
            "App": "WorkTweaks",
            "ExportedAt": Date(),
            "LineCount": lines.count,
            "Lines": lines,
        ]
        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: 0
        ) else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkTweaks-Log.plist")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return
        }
        shareURL = url
        isShowingShareSheet = true
    }
}

/// The iOS share sheet (UIActivityViewController), same shape as
/// the ShareSheet in PhotoBackupView / DeployShareSheet.
private struct LogShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
