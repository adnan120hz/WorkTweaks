import SwiftUI
import UIKit

struct LogView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var console: Console
    /// Landscape detection (v8.0 fix round 4, item 18): the
    /// tab-bar clearance below is taller in landscape
    /// (compact vertical size class); portrait never reads it.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Item 3 (fix round 5): no @State drives the share sheet
    // anymore — round 4's `.sheet` wrapping a
    // UIActivityViewController never appeared on device (see
    // presentLogShareSheet), so Share Log presents the activity
    // controller through UIKit directly.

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
                            // Glow like every other card
                            // (2026-12-12): custom card, so the
                            // modifier goes on directly instead
                            // of via WTSectionCard(glowEdge:).
                            .wtGlowEdge(cornerRadius: 16)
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

    /// Item 14 (fix round 4): serialize the console transcript
    /// as a .plist and open the system share sheet on it. The
    /// log model is a single flat string (Console.output), so
    /// the plist is a dictionary with the export metadata plus
    /// one line per entry — no timestamp/level parsing, the
    /// lines carry whatever the console printed. An empty log
    /// still exports a valid plist with an empty Lines array.
    ///
    /// Item 3 (fix round 5): the export itself is unchanged —
    /// only the presentation changed. Round 4 drove the share
    /// sheet from a SwiftUI `.sheet` wrapping a
    /// UIActivityViewController, and on device tapping Share Log
    /// never showed it: the button is one of two text-bearing
    /// `.navigationBarTrailing` items, so iOS collapses them
    /// into the "•••" overflow pop-up menu, and the tap fires
    /// while that menu is dismissing — the `.sheet`
    /// presentation races the in-flight dismissal and UIKit
    /// silently drops it. Presenting the activity controller
    /// through UIKit from the topmost view controller, on the
    /// next runloop after the menu has settled, bypasses that
    /// race entirely.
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
        presentLogShareSheet(url: url)
    }

    /// Item 3 (fix round 5): present the iOS share sheet
    /// (UIActivityViewController) on the exported .plist through
    /// UIKit, from the key window's topmost view controller —
    /// instead of the SwiftUI `.sheet` that never appeared on
    /// device (see shareLog). The hop to the next runloop lets
    /// a toolbar overflow-menu dismissal settle before UIKit is
    /// asked to present, so the presentation can no longer be
    /// dropped as colliding with it. The popover anchor is for
    /// iPad, which presents the activity controller in a popover
    /// and crashes without one; iPhone ignores it.
    private func presentLogShareSheet(url: URL) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
                  let window = scene.windows.first(where: { $0.isKeyWindow }),
                  let presenter = topmostViewController(of: window.rootViewController)
            else { return }
            let activity = UIActivityViewController(
                activityItems: [url], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.midY,
                    width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            presenter.present(activity, animated: true)
        }
    }

    /// The topmost presented view controller starting from
    /// `root`, so the share sheet presents above whatever is
    /// currently on screen.
    private func topmostViewController(of root: UIViewController?) -> UIViewController? {
        var top = root
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
