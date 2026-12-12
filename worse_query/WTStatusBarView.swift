import SwiftUI

/// Status Bar menu — its own Sandbox menu, separate from
/// Tweaks (user correction 2026-12-13: "ga ada di menu
/// tweaks ya status bar nya beda"). The guide-only silent
/// icon card in Tweaks stays manual; this menu is the
/// automatic hotd0g path (WTStatusBarHotd0g), prepared for
/// iOS 27.3 where worse_query is patched.
///
/// Flag wt.hotd0gEnabled defaults OFF: while off this menu
/// only explains the feature and makes no hotd0g call, and
/// there is no fake toggle. When the flag is on, Apply /
/// Remove run the engine (backup first, verify, rollback,
/// Log per stage) and the status line shows on/off/unknown.
struct WTStatusBarView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @AppStorage("wt.hotd0gEnabled") private var hotd0gEnabled = false
    @State private var busy = false
    @State private var status: String?
    @State private var message: String?

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: wtLang.tr("Status Bar"), headerIcon: "bell.slash", glowEdge: true) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wtLang.tr("Add the silent icon to the Status Bar automatically via hotd0g."))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("This is separate from the Tweaks menu. It makes the same one-character MobileGestalt change as the manual silent icon guide, but writes it through the hotd0g grant, which is prepared for iOS 27.3 where the old escape is patched."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if hotd0gEnabled {
                        Divider()
                        Text(wtLang.tr("hotd0g is on: apply the silent icon automatically instead of editing line 101 by hand. A backup is made first. Restart required."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let status {
                            Text(status)
                                .font(.caption.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 12) {
                            Button {
                                SoundEffects.playTap()
                                run(enabled: true)
                            } label: {
                                Label(wtLang.tr("Apply via hotd0g"), systemImage: "bell.slash")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            Button {
                                SoundEffects.playTap()
                                run(enabled: false)
                            } label: {
                                Label(wtLang.tr("Remove via hotd0g"), systemImage: "bell")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            if busy {
                                ProgressView()
                            }
                        }
                        if let message {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Divider()
                        Text(wtLang.tr("Not enabled yet. This feature is prepared for iOS 27.3 and stays off until the hotd0g write path is proven on a device. The manual silent icon guide in Tweaks still works."))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle(wtLang.tr("Status Bar"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Flag off makes no hotd0g call at all.
            if hotd0gEnabled { refreshStatus() }
        }
    }

    private func refreshStatus() {
        status = wtLang.tr("Checking status…")
        WTStatusBarHotd0g.currentState { state in
            switch state {
            case .on:
                status = wtLang.tr("Silent icon: on")
            case .off:
                status = wtLang.tr("Silent icon: off")
            case .unknown(let why):
                status = wtLang.tr("Silent icon: unknown")
                message = why
            }
        }
    }

    private func run(enabled: Bool) {
        busy = true
        message = nil
        WTStatusBarHotd0g.set(enabled: enabled) { result in
            busy = false
            message = result.message
            if result.ok { refreshStatus() }
        }
    }
}
