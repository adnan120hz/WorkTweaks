import SwiftUI

/// The five main tabs, Sandbox first: it is the app's front door
/// (it holds the "Start Tweaks Feature" master switch). RootView
/// owns the selection so other views (e.g. the locked Tweaks tab)
/// can ask to jump to a specific tab. Exactly five tabs, so iOS
/// never builds a "More" tab.
enum AppTab: Hashable {
    case sandbox, tweaks, extra, backup, log
}

struct RootView: View {
    @StateObject private var console = Console()
    @StateObject private var gestalt = GestaltManager.shared
    @StateObject private var respringCenter = RespringCenter.shared
    /// Language store (v7.0): drives the flag theme and every
    /// translated string. Shared singleton, also injected into
    /// the environment by WorkTweaksApp.
    @StateObject private var langStore = WTLangStore.shared
    /// Persists across launches: the v2.0 Welcome is shown only
    /// until the user taps "Get Started" once (and again only after
    /// a reinstall, which wipes the app's defaults). A new key for
    /// v2.0, so everyone sees the new Welcome once after updating.
    @AppStorage("wt.welcomeV2Seen") private var welcomeSeen = false
    /// Fix round 5, item 2: the Welcome intro entrance
    /// replays on EVERY launch — deliberately plain @State,
    /// NOT @AppStorage: it resets when the process starts,
    /// so the replay shows once per launch and never
    /// persists. (Persisting it is exactly what made the
    /// intro play once.) It gates only the replay overlay
    /// below; the once-only setup gating still lives on
    /// wt.welcomeV2Seen above and is untouched.
    @State private var welcomeReplayDone = false
    @State private var selectedTab: AppTab = .sandbox
    /// Armed only after the tab view has finished its first
    /// appearance pass. TabView writes its initial selection back
    /// through the binding when it first appears, which fires
    /// `.onChange` with no user tap — that was the automatic swipe
    /// sound at launch (and right after the Welcome intro's
    /// "Get Started"). A real tab tap can only arrive after the
    /// first appearance completes, so gating on this flag keeps
    /// the swipe sound on user switches only.
    @State private var tabSoundArmed = false

    var body: some View {
        Group {
            if !welcomeSeen {
                // 1. Intro gate (first launch of v2.0): Welcome
                // pages, then the setup gating (Mobile Gestalt
                // backup, Thermal backup, TikTok link) — the
                // app opens only after the sequence.
                IntroView { welcomeSeen = true }
            } else if SupportInfo.isSupported {
                // 2. Supported build → the app itself, with
                // the Welcome intro entrance replayed once
                // per launch on top of it (fix round 5,
                // item 2 — WelcomeIntroReplayView). The replay
                // is an overlay, so the tab view loads
                // underneath at launch and the animation
                // costs no load time. This is NOT the intro
                // gate: IntroGating never runs here,
                // wt.welcomeV2Seen is untouched, and no
                // backup prompt appears.
                tabView
                    .overlay {
                        if !welcomeReplayDone {
                            WelcomeIntroReplayView {
                                withAnimation(.introLiquid) { welcomeReplayDone = true }
                            }
                            .transition(.opacity)
                        }
                    }
            } else {
                // 3. Unsupported build → no tab UI, ever.
                UnsupportedView()
            }
        }
        // The tint follows the selected language's theme
        // color (blue for English, red for Indonesian/
        // Chinese/Vietnamese, dark blue for Russian) — it
        // drives toggles, the selected tab, the segmented
        // picker and links app-wide.
        .tint(langStore.theme.accent)
        .environmentObject(langStore)
        // mond: root overlay presenting the respring web view.
        .overlay {
            if respringCenter.show {
                ZStack {
                    RespringView()
                        .brightness(-1.0)
                        .ignoresSafeArea()

                    if respringCenter.canDismiss {
                        VStack {
                            Spacer()
                            Text(langStore.tr("Respring did not trigger on this device."))
                                .font(.footnote)
                                .foregroundStyle(.white)
                            Button(langStore.tr("Close — reboot manually instead")) {
                                respringCenter.dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.bottom, 40)
                        }
                    }
                }
            }
        }
    }

    private var tabView: some View {
        TabView(selection: $selectedTab) {
            SandboxView(console: console)
                .tabItem { Label("Sandbox", systemImage: "shippingbox") }
                .tag(AppTab.sandbox)

            TweaksView(console: console, manager: gestalt,
                       onOpenSandbox: { selectedTab = .sandbox })
                .tabItem { Label("Tweaks", systemImage: "slider.horizontal.3") }
                .tag(AppTab.tweaks)

            CacheExtraView(manager: gestalt)
                .tabItem { Label(langStore.tr("Extra"), systemImage: "key") }
                .tag(AppTab.extra)

            BackupView(manager: gestalt)
                .tabItem { Label(langStore.tr("Backup"), systemImage: "externaldrive.badge.timemachine") }
                .tag(AppTab.backup)

            LogView(console: console)
                .tabItem { Label("Log", systemImage: "terminal") }
                .tag(AppTab.log)
        }
        .onChange(of: selectedTab) { _, _ in
            guard tabSoundArmed else { return }
            SoundEffects.playSwipe()
        }
        // Tab switches animate with the intro's spring
        // (item 19): the same `.introLiquid` glide as the
        // intro entrance, replacing the short 0.25s menu
        // ease — the crossfade now settles instead of
        // snapping, and each tab's hero drops in again on
        // arrival (WTPageHeader's `.wtHeroDropIn()`).
        .animation(.introLiquid, value: selectedTab)
        .onAppear {
            console.start()
            // Fix round 8: install the Rust library's global log
            // subscriber so al_device_udid / restore steps reach the
            // app Log (before this, wtb_log_init was never called and
            // every Rust log line was silently discarded).
            WTRustLog.install()
            gestalt.load()
            // Automatic update detection (fix round 10, Task H):
            // once per launch, compare the latest GitHub release
            // with the running version. Silent on failure.
            UpdateChecker.shared.checkIfNeeded()
            // Arm the tab-switch sound after this appearance pass:
            // any selection "change" before now is TabView's own
            // initial sync, not a tap.
            DispatchQueue.main.async { tabSoundArmed = true }
        }
    }
}
