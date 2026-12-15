import SwiftUI
import UIKit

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
    /// Subscription deep-link results (round 2): the website
    /// sends the user back with worktweaks://subscribe?... —
    /// the handler verifies the code and posts a notice here,
    /// shown as an alert whatever screen is up (intro, tabs,
    /// or unsupported). Nil most of the time.
    @StateObject private var deepLinkNotice = SubscriptionDeepLinkHandler.shared
    /// Persists across launches: the v2.0 Welcome is shown only
    /// until the user taps "Get Started" once (and again only after
    /// a reinstall, which wipes the app's defaults). A new key for
    /// v2.0, so everyone sees the new Welcome once after updating.
    @AppStorage("wt.welcomeV2Seen") private var welcomeSeen = false
    /// Liquid Glass on/off (same key as the Sandbox toggle and
    /// WTGlassCard). ON = the tab bar keeps its default glass
    /// appearance exactly as-is; OFF = solid opaque tab bar.
    @AppStorage("wt.liquidGlassEnabled") private var liquidGlassEnabled = true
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
    /// Animation Speed staged flow (2026-12-14): after
    /// Apply resprings, the next app open checks the
    /// value on disk and shows the result + restart
    /// popup here.
    @State private var animationCheckAlert: String?

    var body: some View {
        Group {
            if !welcomeSeen {
                // 1. Intro gate (first launch of v2.0): Welcome
                // pages, then the setup gating (Mobile Gestalt
                // backup, Thermal backup, TikTok link) — the
                // app opens only after the sequence.
                IntroView { welcomeSeen = true }
            } else if SupportInfo.isSupported {
                // 2. Supported build → the app itself. The
                // Welcome NEVER appears here: it is once-only
                // behind wt.welcomeV2Seen above (fix round 9,
                // item 5 — the round-5 WelcomeIntroReplayView
                // overlay that reproduced the Welcome page on
                // every launch is deleted; the user reported
                // it kept appearing and it must show exactly
                // once, at first install). No replay, no
                // overlay: the tab view IS the screen on later
                // launches, and the only motion left is the
                // main content's own entrance (the per-tab
                // hero drop-in, fix round 9 item 7) — no
                // Welcome page, no Get Started button, ever.
                // The overlay's removal is also the fix round
                // 9, item 6 handover fix: the tab view no
                // longer loads underneath a fading Welcome
                // overlay, so the menus can never show through
                // behind or before the intro again.
                tabView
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
        // Subscription deep-link notice (round 2): success
        // ("Plus/Pro activated") or a specific error from
        // the website's return link. Dismissing clears it.
        .alert(deepLinkNotice.notice?.title ?? "", isPresented: Binding(
            get: { deepLinkNotice.notice != nil },
            set: { if !$0 { deepLinkNotice.notice = nil } }
        )) {
            Button(langStore.tr("OK")) { deepLinkNotice.notice = nil }
        } message: {
            Text(deepLinkNotice.notice?.message ?? "")
        }
        .alert(langStore.tr("Animation Speed"), isPresented: Binding(
            get: { animationCheckAlert != nil },
            set: { if !$0 { animationCheckAlert = nil } }
        )) {
            Button(langStore.tr("OK")) { animationCheckAlert = nil }
        } message: {
            Text(animationCheckAlert ?? "")
        }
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
                       onOpenSandbox: { selectedTab = .sandbox },
                       onOpenExtra: { selectedTab = .extra },
                       onOpenBackup: { selectedTab = .backup })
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
        // Liquid Glass OFF also solids the tab bar (live, no
        // restart); ON restores the default glass appearance.
        .onChange(of: liquidGlassEnabled) { _, enabled in
            Self.applyTabBarAppearance(liquidGlassEnabled: enabled)
        }
        // Tab switches animate with the intro's spring
        // (item 19): the same `.introLiquid` glide as the
        // intro entrance, replacing the short 0.25s menu
        // ease — the crossfade now settles instead of
        // snapping, and each tab's hero drops in again on
        // arrival (WTPageHeader's `.wtHeroDropIn()`).
        .animation(.introLiquid, value: selectedTab)
        .onAppear {
            Self.applyTabBarAppearance(liquidGlassEnabled: liquidGlassEnabled)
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
            // Animation Speed stage 2: check the pending
            // value after the Apply respring, then show
            // the restart popup (once per launch).
            WTAnimationSpeedView.checkPendingAfterRespring(lang: langStore) { message in
                animationCheckAlert = message
            }
            // Arm the tab-switch sound after this appearance pass:
            // any selection "change" before now is TabView's own
            // initial sync, not a tap.
            DispatchQueue.main.async { tabSoundArmed = true }
        }
    }

    /// Tab bar follows the Liquid Glass toggle. ON: clear any
    /// custom appearance so the system glass tab bar renders
    /// exactly as before. OFF: opaque solid appearance (no
    /// blur/transparency) for both the standard and the
    /// scroll-edge states. Applied to the appearance proxy
    /// (future tab bars) and every live tab bar in the app's
    /// windows, so flipping the toggle switches live.
    private static func applyTabBarAppearance(liquidGlassEnabled: Bool) {
        let standard: UITabBarAppearance
        let scrollEdge: UITabBarAppearance?
        if liquidGlassEnabled {
            // System default appearance: the glass tab bar
            // exactly as it renders untouched.
            let glass = UITabBarAppearance()
            glass.configureWithDefaultBackground()
            standard = glass
            scrollEdge = nil
        } else {
            let solid = UITabBarAppearance()
            solid.configureWithOpaqueBackground()
            solid.backgroundColor = .systemBackground
            solid.backgroundEffect = nil
            standard = solid
            scrollEdge = solid
        }
        UITabBar.appearance().standardAppearance = standard
        UITabBar.appearance().scrollEdgeAppearance = scrollEdge
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                applyTabBarAppearance(in: window, standard: standard, scrollEdge: scrollEdge)
            }
        }
    }

    private static func applyTabBarAppearance(
        in view: UIView,
        standard: UITabBarAppearance,
        scrollEdge: UITabBarAppearance?
    ) {
        if let tabBar = view as? UITabBar {
            tabBar.standardAppearance = standard
            tabBar.scrollEdgeAppearance = scrollEdge
        }
        for subview in view.subviews {
            applyTabBarAppearance(in: subview, standard: standard, scrollEdge: scrollEdge)
        }
    }
}
