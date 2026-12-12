import SwiftUI
import UIKit

// MARK: - Tweaks tab (v8.0 fix: Library-style single column)
//
// The tab is one scrolling column, Library/Sileo-inspired but
// built fresh on the v7.0 material (WTGlassCard surfaces,
// language-theme accent, current fonts): a header block
// (kicker + big title + subtitle), a search capsule, a
// featured Dynamic Island card, category rows that open one
// category's tweaks, then the Apply / Respring / Revert
// actions and footer links. The old v3.0 two-column split —
// a scrolling tweak column beside a fixed 150pt Sections
// card — is gone: at Large Text it already broke (labels
// truncated, cards sliding behind the tab bar), and the
// v8.0 revamp left it visually unchanged. The new layout is
// single-column at every text size. Toggles mutate the
// in-memory MobileGestalt dictionary immediately; "Apply
// Tweaks" persists it. Every tweak keeps its own SF Symbol
// (see TweakCatalog.presentation), rendered uniformly as a
// plain accent-colored icon. The tab starts LOCKED until
// "Start Tweaks Feature" is turned on in the Sandbox tab
// (wt.tweaksFeatureEnabled).

/// The sections of the Tweaks tab's category rows.
/// All = the full catalog; Apply/Revert holds the action cards
/// instead of tweaks.
enum TweakSection: String, CaseIterable, Identifiable {
    case all, dynamicIsland, tweaks, appleIntelligence, addFeature, applyRevert
    case ipados, display, internalFeatures

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L("All")
        case .dynamicIsland: return "Dynamic Island"
        case .tweaks: return L("Tweaks")
        case .appleIntelligence: return "Apple Intelligence"
        case .addFeature: return L("Add feature")
        case .applyRevert: return L("Apply/Revert")
        case .ipados: return "iPadOS"
        case .display: return L("Display")
        case .internalFeatures: return L("Internal")
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .dynamicIsland: return "capsule.fill"
        case .tweaks: return "slider.horizontal.3"
        case .appleIntelligence: return "sparkles"
        case .addFeature: return "plus.circle"
        case .applyRevert: return "checkmark.circle"
        case .ipados: return "ipad"
        case .display: return "sun.max"
        case .internalFeatures: return "cpu"
        }
    }
}

/// Which section each catalog tweak belongs to — exactly one per
/// tweak, keyed by tweak id. The union of Dynamic Island /
/// Apple Intelligence / iPadOS / Display / Internal / Tweaks /
/// Add feature is the full 24-tweak catalog. The groupings only
/// regroup existing tweaks: iPadOS holds the iPad-related ones
/// (iPadOS Mode, iPad apps, Stage Manager, Apple Pencil);
/// Display holds the screen ones (Always On Display, vibrancy,
/// wallpaper parallax, Liquid Glass low-performance mode,
/// PWM); Internal holds the Apple-internal ones (Security
/// Research Device mode, internal storage view, Apple internal
/// install, internal features). Tweaks keeps the two that fit
/// no new box (boot/shutdown chime, region restrictions) next
/// to the Custom Device Name / Custom Region Model / Persist
/// cards that already live there; Add feature keeps the
/// hardware additions (Camera Control, Action Button, charge
/// limit, Tap to Wake, Collision SOS) with the Lock Screen
/// Footnote card.
enum TweakCategory {
    static let sectionByID: [String: TweakSection] = [
        // Dynamic Island
        "enable_dynamic_island_capability": .dynamicIsland,
        // Apple Intelligence
        "apple_intelligence": .appleIntelligence,
        "siri_ai_cache_patch": .appleIntelligence,
        // iPadOS
        "enable_ipados_mode": .ipados,
        "allow_ipad_apps": .ipados,
        "stage_manager_support": .ipados,
        "apple_pencil_settings": .ipados,
        // Display
        "always_on_display": .display,
        "aod_vibrancy": .display,
        "disable_wallpaper_parallax": .display,
        "enable_liquid_glass_low_performance_mode": .display,
        "disable_liquid_glass_low_performance_mode": .display,
        "pulse_width_modulation": .display,
        // Internal
        "security_research_device_mode": .internalFeatures,
        "internal_storage_view": .internalFeatures,
        "apple_internal_install": .internalFeatures,
        "internal_features": .internalFeatures,
        // Add feature
        "iphone_16_camera_control_settings": .addFeature,
        "action_button_settings": .addFeature,
        "charge_limit_menu": .addFeature,
        "tap_to_wake": .addFeature,
        "collision_sos": .addFeature,
        // Tweaks
        "boot_shutdown_chime": .tweaks,
        "disable_region_restrictions": .tweaks,
    ]

    static func section(of tweak: GestaltTweak) -> TweakSection {
        sectionByID[tweak.id] ?? .tweaks
    }
}

struct TweaksView: View {
    // Not @ObservedObject on purpose: this view never displays console
    // output (it only appends one line after Apply). Observing it made
    // every log flush re-render the whole tweak list, which re-ran
    // every tweak's read() — a self-sustaining lag/spam loop.
    let console: Console
    @ObservedObject var manager: GestaltManager
    @EnvironmentObject private var wtLang: WTLangStore
    /// Landscape detection (v8.0 fix round 4, item 18): the
    /// tab-bar clearance and the locked-state scroll safety
    /// below read the vertical size class — compact means
    /// landscape on iPhone. Portrait never reads them.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Switches the TabView to the Sandbox tab (RootView owns the
    /// selection); used by the locked state's button.
    var onOpenSandbox: () -> Void
    /// Switches the TabView to the Extra tab (RootView owns the
    /// selection); used by the Aesthetic UI's Menus card.
    var onOpenExtra: () -> Void
    /// Switches the TabView to the Backup tab (RootView owns the
    /// selection); used by the Aesthetic UI's Menus card.
    var onOpenBackup: () -> Void

    @AppStorage("atomic_write") private var atomicWrite = true
    /// Master switch for this tab, flipped in the Sandbox tab.
    @AppStorage("wt.tweaksFeatureEnabled") private var tweaksEnabled = false
    /// Tweaks UI choice, picked in the Sandbox tab (fix round 9,
    /// item 9 — the UI menu is back): "new" = New UI (v8.0
    /// library layout, the default), "aesthetic" = Aesthetic UI
    /// (v7.0 two-column layout), "simple" = Simple UI (v1.0 list
    /// layout, OldTweaksView). Applies to this tab only — every
    /// other tab is untouched. Legacy values migrate: "old"
    /// (the pre-v8.0 name for the v1 layout) reads as Simple,
    /// "library" (the v6.0 name) reads as New.
    @AppStorage("wt.tweaksUIVersion") private var uiVersionRaw = "new"

    private enum TweaksUIVersion {
        case newUI, aesthetic, simple
    }

    private var uiVersion: TweaksUIVersion {
        switch uiVersionRaw {
        case "aesthetic": return .aesthetic
        case "simple", "old": return .simple
        default: return .newUI
        }
    }

    /// Aesthetic UI metrics (restored 2026-12-12): the v9.0
    /// breathing-room pass raised every spacing / card padding
    /// / corner radius in this file a step, including the
    /// Aesthetic UI and the cards it shares with the New UI —
    /// in the narrow two-column layout that read as bloated
    /// and uneven (the Siri / Silent Icon cards, defined in
    /// MobileGestaltPlistView.swift, kept the old 14/14). The
    /// Aesthetic UI keeps its exact v8.0-era metrics (card
    /// padding 14, radius 14, stack spacing 12); the New UI
    /// keeps the v9.0 values. Shared cards below read these
    /// instead of hard-coding either set.
    private var isAestheticUI: Bool { uiVersion == .aesthetic }
    private var sharedCardPadding: CGFloat { isAestheticUI ? 14 : 16 }
    private var sharedCardRadius: CGFloat { isAestheticUI ? 14 : 16 }
    private var sharedStackSpacing: CGFloat { isAestheticUI ? 12 : 14 }

    /// The section the Aesthetic UI shows (its Sections card
    /// selects it). Scoped to that UI — the New UI browses by
    /// category instead and never reads this.
    @State private var aestheticSelectedSection: TweakSection = .all
    /// Mascot master switch (fix round 10, Task F): the locked
    /// page's Tweaky greeting hides when mascots are off.
    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    @State private var infoTitle: String?
    @State private var infoMessage: String = ""
    @State private var showRevertConfirm = false
    /// Apply celebration (v8.0 fix round 3, item 21; window
    /// fix round 4, item 1): the pop-up icons shown when
    /// Apply succeeds, bursting alongside the Respring /
    /// Restart dialog. The icons live in their own window one
    /// level above the system dialog (see
    /// ApplyCelebrationOverlay below), and that window never
    /// takes taps, so the dialog stays fully usable.
    @State private var applyCelebration = ApplyCelebrationOverlay()
    /// Search: the toolbar button presents a dedicated
    /// full-screen search cover with its own header and results
    /// list, so the page underneath is never remeasured or
    /// overlapped while searching.
    @State private var searchActive = false
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    private var showInfo: Binding<Bool> {
        Binding(
            get: { infoTitle != nil },
            set: { if !$0 { infoTitle = nil } }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if tweaksEnabled && SupportInfo.tweaksMenuUnlocked {
                    // Fix round 9, item 9: the UI menu is back —
                    // three switchable Tweaks UIs, picked in the
                    // Sandbox tab (wt.tweaksUIVersion). Same
                    // engine, same state, same actions; only the
                    // layout differs.
                    if uiVersion == .aesthetic {
                        aestheticView
                    } else if uiVersion == .simple {
                        OldTweaksView(
                            console: console,
                            manager: manager,
                            onInfo: showInfo(for:),
                            onRevert: { showRevertConfirm = true },
                            onSpoofingInfo: {
                                infoTitle = wtLang.tr("Device Spoofing Info")
                                infoMessage = wtLang.tr("Only spoof your device model if you want to download Apple Intelligence. This may break Face ID. If you decide to unspoof and want to keep Apple Intelligence, do NOT re-enter the Apple Intelligence & Siri menu in Settings.")
                            }
                        )
                    } else {
                        libraryView
                    }
                } else {
                    lockedView
                }
            }
            // Locked ↔ unlocked switch animates instead of
            // snapping (v8.0 menu motion).
            .animation(.wtMenu, value: tweaksEnabled)
            .animation(.wtMenu, value: uiVersionRaw)
            // Fix round 10, item 2: always inline, no large
            // title for any UI now. The Aesthetic UI kept the
            // v7.0 large title, but the device screenshot
            // (2026-12-10) proves it overlaps the first cards
            // at DEFAULT text size too — the two-column HStack
            // is not a ScrollView, so the large title has
            // nothing to inset against and floats over the
            // cards. The big "WorkTweaks" title now lives in
            // the content instead (aestheticTwoColumnView),
            // like the New UI's own header block. The
            // navigation bar keeps the toolbar (search /
            // refresh / tutorials / license) only; the
            // Aesthetic title is empty so it never duplicates
            // the in-content title.
            .navigationTitle(uiVersion == .aesthetic ? "" : "WorkTweaks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Search is a New/Aesthetic UI feature — the
                // Simple UI (v1) never had it (v7.0 rule). Only
                // when the menus are actually open (same gate as
                // the body: master switch AND iOS in range).
                if tweaksEnabled && SupportInfo.tweaksMenuUnlocked && uiVersion != .simple {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            SoundEffects.playTap()
                            searchActive = true
                        } label: {
                            Label(wtLang.tr("Search"), systemImage: "magnifyingglass")
                        }
                        .accessibilityLabel(wtLang.tr("Search tweaks"))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { SoundEffects.playTap(); manager.load() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(manager.isLoading)
                    NavigationLink {
                        TutorialsView()
                    } label: {
                        Image(systemName: "book")
                    }
                    .accessibilityLabel(wtLang.tr("Tutorials"))
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                    NavigationLink {
                        LicenseView()
                    } label: {
                        Image(systemName: "doc.text")
                    }
                    .accessibilityLabel(wtLang.tr("License & Credits"))
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                }
            }
            .fullScreenCover(isPresented: $searchActive) {
                searchCover
            }
            .alert(infoTitle ?? "", isPresented: showInfo) {
                Button(wtLang.tr("OK")) { infoTitle = nil }
            } message: {
                Text(infoMessage)
            }
            .alert(wtLang.tr("Notice"), isPresented: Binding(
                get: { manager.notice != nil },
                set: { if !$0 { manager.notice = nil } }
            )) {
                Button(wtLang.tr("OK")) { manager.notice = nil }
            } message: {
                Text(manager.notice ?? "")
            }
            // The Respring / Restart dialog appears directly on
            // Apply success (fix round 10, Task E: the animated
            // mascot popup is gone). Title, buttons and behavior
            // unchanged.
            .confirmationDialog(wtLang.tr("Tweaks Applied"), isPresented: Binding(
                get: { manager.showPostApplyChoice },
                set: { manager.showPostApplyChoice = $0 }
            ), titleVisibility: .visible) {
                Button(wtLang.tr("Respring")) { RespringCenter.shared.trigger() }
                Button(wtLang.tr("Restart Device")) { manager.presentManualRestartGuide() }
                Button(wtLang.tr("Later"), role: .cancel) { }
            } message: {
                Text(wtLang.tr("Some tweaks — especially Apple Intelligence — only take effect after a full restart, not a respring."))
            }
            // Apply celebration (v8.0 fix round 3, item 21;
            // window fix round 4, item 1): the icons burst the
            // moment the dialog appears and fade away on their
            // own after ~2.5s. The dialog itself is untouched
            // — same title, buttons, actions and wording.
            .onChange(of: manager.showPostApplyChoice) { _, isPresented in
                if isPresented {
                    applyCelebration.show()
                } else {
                    applyCelebration.hide()
                }
            }
            .confirmationDialog(wtLang.tr("Restart Required"), isPresented: $manager.showRestartRequired, titleVisibility: .visible) {
                Button(wtLang.tr("Restart Device")) { manager.presentManualRestartGuide() }
                Button(wtLang.tr("Later"), role: .cancel) { }
            } message: {
                Text(wtLang.tr("Revert and restore changes only take effect after a full device restart — a respring is not enough. Choosing Later just postpones it; the changes stay pending until you restart."))
            }
            .alert(manager.restartAlertTitle ?? "", isPresented: Binding(
                get: { manager.restartAlertTitle != nil },
                set: { if !$0 { manager.restartAlertTitle = nil } }
            )) {
                Button(wtLang.tr("OK")) { manager.restartAlertTitle = nil }
            } message: {
                Text(manager.restartAlertMessage)
            }
            .confirmationDialog(wtLang.tr("Revert all tweaks?"), isPresented: $showRevertConfirm) {
                Button(wtLang.tr("Revert"), role: .destructive) { manager.revert() }
            } message: {
                Text(wtLang.tr("This restores the MobileGestalt backup saved on first launch (SavedGestalt.plist)."))
            }
        }
    }

    // MARK: Apply celebration (v8.0 fix round 3, item 21;
    // window fix round 4, item 1; multiplied round 4, item 2)
    //
    // Why a separate window: .confirmationDialog is a
    // UIAlertController in its own window at .alert level, so
    // no .overlay / .zIndex inside the app window can ever
    // draw above it — round 3's five icons ended up blurred
    // behind the dialog's frosted glass (2026-12-10
    // screenshot). The celebration therefore lives in its own
    // UIWindow one level above .alert, where the icons render
    // crisp on top of the dialog. The window is
    // non-interactive (and the SwiftUI view has hit testing
    // off), so it can never swallow a tap meant for the
    // Respring / Restart dialog: the dialog stays fully
    // usable, same title, buttons, actions and wording.
    // The icons are the same five emoji — 🥳 🤑 👋 🔥 🤩 —
    // now 36 of them, scattered across the whole screen in
    // varied sizes, each springing in with a staggered delay.
    // The window hides itself after ~2.5s, or the moment the
    // dialog closes.

    /// Owns the celebration window; one instance lives in
    /// @State so it survives view re-renders.
    private final class ApplyCelebrationOverlay {
        private var window: UIWindow?
        private var hideWorkItem: DispatchWorkItem?

        /// Shows the celebration for ~2.5s, then fades it out
        /// on its own. A fresh window is built on every show,
        /// so the burst animation always replays from the
        /// start on every Apply.
        func show() {
            hideWorkItem?.cancel()
            hide()
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene }).first
            else { return }
            let window = UIWindow(windowScene: scene)
            // One level above .alert, where the system
            // confirmationDialog (UIAlertController) lives.
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
            window.backgroundColor = .clear
            // The window never takes a tap: the dialog
            // underneath stays fully tappable, and so does
            // everything else on screen.
            window.isUserInteractionEnabled = false
            let host = UIHostingController(rootView: ApplyCelebrationOverlayView())
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            window.rootViewController = host
            self.window = window
            // isHidden = false is enough to show it —
            // deliberately NOT makeKeyAndVisible, so the app
            // window keeps key status and the dialog keeps
            // working exactly as before.
            window.isHidden = false
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, let window = self.window else { return }
                UIView.animate(withDuration: 0.35, animations: { window.alpha = 0 }) { [weak self] _ in
                    // Only hide if this is still the current
                    // window — a newer show() may have replaced
                    // it while the fade was in flight.
                    guard let self, self.window === window else { return }
                    self.hide()
                }
            }
            hideWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: workItem)
        }

        func hide() {
            hideWorkItem?.cancel()
            hideWorkItem = nil
            window?.isHidden = true
            window = nil
        }
    }

    /// The full-screen icon field hosted in the overlay
    /// window. Each icon pops in from its own spot with a
    /// staggered spring; positions and sizes are fixed screen
    /// fractions, so the layout is the same on every device
    /// and fills the whole screen, dialog area included.
    private struct ApplyCelebrationOverlayView: View {
        /// (emoji, x fraction of screen width, y fraction of
        /// screen height, font size)
        private static let celebrationIcons: [(String, CGFloat, CGFloat, CGFloat)] = [
            ("🥳", 0.10, 0.07, 56), ("🔥", 0.30, 0.05, 40), ("🤩", 0.52, 0.08, 48),
            ("🤑", 0.72, 0.06, 56), ("👋", 0.90, 0.09, 44), ("🔥", 0.06, 0.20, 40),
            ("🤩", 0.22, 0.16, 34), ("🥳", 0.42, 0.18, 60), ("👋", 0.62, 0.15, 36),
            ("🤑", 0.82, 0.19, 48), ("🤩", 0.94, 0.24, 32), ("👋", 0.08, 0.34, 48),
            ("🤑", 0.26, 0.30, 36), ("🔥", 0.48, 0.32, 52), ("🥳", 0.68, 0.28, 40),
            ("🤩", 0.88, 0.33, 56), ("🥳", 0.05, 0.48, 36), ("🔥", 0.20, 0.44, 60),
            ("👋", 0.40, 0.47, 40), ("🤩", 0.60, 0.43, 48), ("🤑", 0.80, 0.47, 36),
            ("🔥", 0.93, 0.50, 44), ("🤩", 0.10, 0.62, 48), ("🤑", 0.28, 0.60, 56),
            ("🥳", 0.50, 0.63, 36), ("👋", 0.70, 0.59, 60), ("🔥", 0.88, 0.64, 40),
            ("👋", 0.06, 0.78, 40), ("🥳", 0.24, 0.76, 48), ("🤩", 0.44, 0.80, 56),
            ("🤑", 0.64, 0.77, 40), ("🔥", 0.84, 0.80, 52), ("🥳", 0.14, 0.92, 44),
            ("👋", 0.36, 0.90, 36), ("🔥", 0.58, 0.93, 48), ("🤩", 0.78, 0.91, 56),
        ]

        /// Deterministic tilt per icon, -16°…+16°.
        private static func tilt(for index: Int) -> Double {
            Double((index * 37) % 33) - 16
        }

        /// Small deterministic pop offset per icon.
        private static func popOffset(for index: Int) -> CGSize {
            CGSize(width: index.isMultiple(of: 2) ? 12 : -12, height: -14)
        }

        @State private var burst = false

        var body: some View {
            GeometryReader { proxy in
                ZStack {
                    ForEach(Array(Self.celebrationIcons.enumerated()), id: \.offset) { index, icon in
                        Text(icon.0)
                            .font(.system(size: icon.3))
                            .scaleEffect(burst ? 1 : 0.1)
                            .opacity(burst ? 1 : 0)
                            .rotationEffect(.degrees(burst ? Self.tilt(for: index) : 0))
                            .offset(burst ? Self.popOffset(for: index) : .zero)
                            .position(x: proxy.size.width * icon.1, y: proxy.size.height * icon.2)
                            .animation(
                                .spring(response: 0.55, dampingFraction: 0.55)
                                    .delay(Double(index % 12) * 0.05),
                                value: burst
                            )
                    }
                    // Fix round 9, item 10: the celebration
                    // keeps all 36 emojis exactly as they are
                    // (the array above is untouched) and adds
                    // one big slanted word in the middle —
                    // "Success", translated into all 20
                    // languages via L("Success") (the overlay
                    // is a separate window, so it reads the
                    // shared language store directly instead
                    // of the environment). Large black italic,
                    // tipped a further −6° for the slanted
                    // look, white with a dark shadow so it
                    // reads over any background, springing in
                    // just after the first emojis (0.15s).
                    Text(L("Success"))
                        .font(.system(size: 56, weight: .black).italic())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 10, x: 0, y: 4)
                        .rotationEffect(.degrees(-6))
                        .scaleEffect(burst ? 1 : 0.1)
                        .opacity(burst ? 1 : 0)
                        .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.5)
                        .animation(
                            .spring(response: 0.55, dampingFraction: 0.55)
                                .delay(0.15),
                            value: burst
                        )
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .onAppear {
                // Next runloop, so the icons start small and
                // spring out instead of appearing already burst.
                DispatchQueue.main.async { burst = true }
            }
        }
    }

    // MARK: Locked state (v2.0)

    /// The locked screen's content (mascot greeting, lock,
    /// explanation, go-to-Sandbox button) without the
    /// centering Spacers — shared by the portrait and
    /// landscape branches below, so the two can never drift.
    private var lockedContent: some View {
        Group {
            // Tweaky greets the user on the locked page
            // (v8.0 revamp) — the lock itself stays below.
            // Hidden when mascots are off (fix round 10, Task F).
            if mascotsEnabled {
                TweakyMascot(size: 64)
            }
            Image(systemName: "lock.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                Text(wtLang.tr("Tweaks are locked"))
                    .font(.title3.weight(.bold))
                if SupportInfo.tweaksMenuUnlocked {
                    Text(wtLang.tr("Go to the Sandbox tab and turn on Start Tweaks Feature to unlock the Tweaks tab."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // iOS-locked (not the master switch): the
                    // worse_query escape is patched on this iOS
                    // version, so there is nothing to turn on —
                    // no button to Sandbox, it would be a dead end.
                    Text(wtLang.tr("Tweaks need iOS 27.0 developer beta 1 through iOS 27.3 beta 1 — the worse_query escape is patched on this iOS version."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if SupportInfo.tweaksMenuUnlocked {
                Button {
                    SoundEffects.playTap()
                    onOpenSandbox()
                } label: {
                    Label(wtLang.tr("Go to Sandbox Tab"), systemImage: "shippingbox")
                        .font(.headline)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private var lockedView: some View {
        Group {
            if verticalSizeClass == .compact {
                // Landscape (v8.0 fix round 4, item 18): the
                // short viewport can clip this screen — mascots
                // on, Large Text, or a small phone — and the
                // plain VStack has no ScrollView to fall back
                // on. Scroll instead of clipping: the content
                // stays centered while it fits (minHeight +
                // Spacers) and scrolls when it doesn't, with
                // tab-bar clearance at the bottom so the
                // button can scroll clear of the pill.
                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            VStack(spacing: 18) {
                                Spacer()
                                lockedContent
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                            .padding(.horizontal, 32)
                            Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: 0))
                        }
                    }
                    .background(Color(.systemGroupedBackground))
                }
            } else {
                VStack(spacing: 18) {
                    Spacer()
                    lockedContent
                    Spacer()
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
            }
        }
        // Item 19: the locked state drops in with the full
        // intro treatment, like every other page hero.
        .wtHeroDropIn()
    }

    // MARK: Library-style layout (v8.0 fix)
    //
    // One scrolling column at every text size — no fixed side
    // column, so Large Text can never squeeze it: header block,
    // status, search capsule, featured card, category rows,
    // Apply/Revert actions and links. Same cards,
    // same toggles, same actions; only the arrangement changes.
    // The old v3.0 two-column split (a scrolling tweak column
    // beside a fixed 150pt Sections card) is gone: at Large
    // Text it already broke, and the v8.0 revamp left it
    // visually unchanged.
    // v9.0 polish: breathing-room pass (section gaps, card
    // padding, corner radii each up a step) so the menu feels
    // less cramped — structure, order and behavior unchanged.
    // New UI only: the Aesthetic UI was restored to its exact
    // v8.0-era metrics on 2026-12-12 (see isAestheticUI above);
    // shared cards branch on the selected UI.

    private var libraryView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                WTPageHeader(
                    kicker: "WORKTWEAKS • TWEAK LIBRARY",
                    title: wtLang.tr("Explore tweaks"),
                    subtitle: wtLang.tr("Pick a tweak, turn it on, then apply it."),
                    friend: .tweaky
                )

                statusCard.wtScrollReveal()

                if manager.isEmpty || !manager.isValid {
                    warningCard.wtScrollReveal()
                }

                searchCapsule.wtScrollReveal()

                featuredSection.wtScrollReveal()

                browseSection.wtScrollReveal()

                actionsSection.wtScrollReveal()

                footerLinks.wtScrollReveal()

                // Bottom clearance so the last card is never
                // hidden behind the floating tab bar — taller
                // in landscape, where the short viewport
                // leaves the pill covering more of the page
                // (see WTTabBarClearance); portrait keeps
                // its 32pt.
                Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: 32))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Aesthetic UI (v7.0 two-column layout)
    //
    // Fix round 9, item 9: the v7.0 Tweaks UI, recovered from
    // the v7.0 tag — the two-column layout (a scrolling tweak
    // column beside a fixed 150pt right column holding the
    // identity card, the Sections picker and the Menus
    // quick-access card), collapsing to one scrolling column
    // at Large Text. Same cards, same toggles, same actions as
    // the New UI: statusCard, warningCard, sectionCards(for:),
    // actionsBlock and footerLinks are the current shared
    // implementations; only identityMiniCard, sectionsCard,
    // menusCard and menuRow are restored here (they were
    // removed with the v8.0 revamp). The search toolbar stays
    // (v7.0 had it); the large navigation title returns for
    // this UI only (see the display-mode switch in body).

    @ViewBuilder
    private var aestheticView: some View {
        if dynamicTypeSize.wtIsLargeText {
            aestheticSingleColumnView
        } else {
            aestheticTwoColumnView
        }
    }

    /// The Large Text layout: every card full-width in one
    /// scrolling column, with bottom clearance taller than
    /// the floating tab bar so the last card is never hidden
    /// behind it.
    private var aestheticSingleColumnView: some View {
        ScrollView {
            VStack(spacing: 12) {
                // Fix round 10, item 5: the same top-only
                // gravity drop-in as the New UI's header.
                identityMiniCard.wtMenuTopDropIn()
                sectionsCard
                menusCard

                statusCard

                if manager.isEmpty || !manager.isValid {
                    warningCard
                }

                if aestheticSelectedSection == .applyRevert {
                    actionsBlock
                        .transition(.opacity)
                } else {
                    sectionCards(for: aestheticSelectedSection)
                        .transition(.opacity)
                }

                footerLinks

                Color.clear.frame(height: 56)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .animation(.easeInOut(duration: 0.25), value: aestheticSelectedSection)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
    }

    private var aestheticTwoColumnView: some View {
        // Fix round 10, item 2: the big title lives in the
        // content now (the large navigation title overlapped
        // the first cards — see body). Title first, then the
        // two columns below it, so both columns start clear
        // of the title at every text size.
        VStack(alignment: .leading, spacing: 12) {
            Text("WorkTweaks")
                .font(.system(size: 34, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Fix round 10, item 5: the same top-only
                // gravity drop-in the New UI's header has —
                // offset/opacity/blur/scale, top-anchored,
                // replays on appearance. Top only, never the
                // scroll.
                .wtMenuTopDropIn()
            GeometryReader { proxy in
                HStack(alignment: .top, spacing: 12) {
                    ScrollView {
                        VStack(spacing: 12) {
                            statusCard

                            if manager.isEmpty || !manager.isValid {
                                warningCard
                            }

                            if aestheticSelectedSection == .applyRevert {
                                actionsBlock
                                    .transition(.opacity)
                            } else {
                                sectionCards(for: aestheticSelectedSection)
                                    .transition(.opacity)
                            }

                            footerLinks

                            Color.clear.frame(height: 32)
                        }
                        .padding(.vertical, 16)
                        .animation(.easeInOut(duration: 0.25), value: aestheticSelectedSection)
                    }
                    .scrollIndicators(.hidden)

                    // The right column is filled top-to-bottom:
                    // a mini identity card at the top, the
                    // Sections card held in the middle by
                    // spacers, and a Menus quick-access card at
                    // the bottom. Fix round 10, item 2: the
                    // column is a ScrollView now — at its old
                    // fixed height the Menus card's "Backup" row
                    // slid behind the floating tab bar and could
                    // never be reached. The minHeight keeps the
                    // spread when the cards fit, and the bottom
                    // clearance lets the last row scroll above
                    // the tab bar when they don't.
                    ScrollView {
                        VStack(spacing: 0) {
                            identityMiniCard
                            Spacer(minLength: 12)
                            sectionsCard
                            Spacer(minLength: 12)
                            menusCard
                            Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: 96))
                        }
                        .padding(.vertical, 16)
                        .frame(minHeight: proxy.size.height - 96)
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: 150)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(Color(.systemGroupedBackground))
    }

    /// This build's version as recorded in the bundle
    /// (CFBundleShortVersionString), e.g. "3.5".
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    // Mini identity card at the top of the right column: app
    // name, version, device model, and iOS version + build.
    // Quiet and display-only — no buttons.
    private var identityMiniCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("WorkTweaks")
                .font(.subheadline.weight(.semibold))
            Text(wtLang.tr("Version %@", appVersion))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(machineName())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(SupportInfo.deviceSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: 16)
        .wtGlowEdge(cornerRadius: 16)
    }

    /// The Sections picker card: one row per section, the
    /// selected one filled in the accent color.
    private var sectionsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(wtLang.tr("Sections"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            ForEach(TweakSection.allCases) { section in
                Button {
                    SoundEffects.playTap()
                    aestheticSelectedSection = section
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: section.icon)
                            .font(.subheadline)
                            .foregroundStyle(aestheticSelectedSection == section ? Color.white : Color.accentColor)
                            // minWidth, not fixed: at Large Text the
                            // scaled icon needs more room.
                            .frame(minWidth: 22)
                        Text(section.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(aestheticSelectedSection == section ? Color.white : Color.primary)
                            // Wrap to a second line instead of
                            // truncating ("Dynamic I…") at Large Text.
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(
                        aestheticSelectedSection == section ? Color.accentColor : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .wtGlassCard(cornerRadius: 16)
        .wtGlowEdge(cornerRadius: 16)
    }

    // Menus quick-access card at the bottom of the right column:
    // navigation rows styled like the Sections rows, but plain —
    // they switch tabs instead of selecting a section. App Data
    // lives in the Sandbox tab's Utilities menu.
    private var menusCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(wtLang.tr("Menus"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            menuRow(title: wtLang.tr("App Data"), systemImage: "folder") { onOpenSandbox() }
            menuRow(title: "CacheExtra", systemImage: "key") { onOpenExtra() }
            menuRow(title: wtLang.tr("Backup"), systemImage: "externaldrive.badge.timemachine") { onOpenBackup() }
        }
        .padding(10)
        .wtGlassCard(cornerRadius: 16)
        .wtGlowEdge(cornerRadius: 16)
    }

    private func menuRow(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: { SoundEffects.playTap(); action() }) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 22)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The search capsule: a glass pill that opens the
    /// full-screen search cover (an empty query shows the full
    /// catalog). The capsule is the "All" entry point now that
    /// the Sections card is gone.
    private var searchCapsule: some View {
        Button {
            SoundEffects.playTap()
            searchActive = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                Text(wtLang.tr("Search tweaks"))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .wtGlassCard(cornerRadius: 999)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(wtLang.tr("Search tweaks"))
    }

    /// A small-caps section label, as in the Library reference.
    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
    }

    // MARK: Featured card

    /// The Dynamic Island tweak, featured at the top of the
    /// page.
    private var featuredTweak: GestaltTweak? {
        TweakCatalog.all.first { $0.id == "enable_dynamic_island_capability" }
    }

    @ViewBuilder
    private var featuredSection: some View {
        if let tweak = featuredTweak {
            VStack(alignment: .leading, spacing: 14) {
                sectionLabel(wtLang.tr("Featured"))
                featuredCard(tweak: tweak)
            }
        }
    }

    /// The featured card: the Dynamic Island tweak with its
    /// description, a toggle to turn it on right here, an
    /// arrow that opens its explanation, and the subtype
    /// picker under it.
    private func featuredCard(tweak: GestaltTweak) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 8, height: 8)
                Text(wtLang.tr("Featured"))
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                // A large Dynamic Island mark as the card's
                // visual, standing in for the reference's chip
                // illustration.
                Image(systemName: "capsule.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor.opacity(0.85))
            }
            Text(tweak.title)
                .font(.system(size: 28, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            if let info = tweak.infoMessage {
                Text(info)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                if tweak.infoMessage != nil {
                    Button {
                        SoundEffects.playTap()
                        showInfo(for: tweak)
                    } label: {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.accentColor, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Toggle("", isOn: manager.toggleBinding(for: tweak))
                    .labelsHidden()
                    .disabled(!manager.isValid || !tweak.supported())
            }
            // The Dynamic Island model picker lives under the
            // featured card, as in the old layout.
            subtypeCard
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: 22)
    }

    // MARK: Browse by category

    /// The browsable categories: every section that holds
    /// tweaks, most-used first. Apply/Revert is an action, not
    /// a category, so it gets its own section below instead of
    /// a row here. "All" lives in the search capsule (an empty
    /// query shows the full catalog).
    private var browseCategories: [TweakSection] {
        [.dynamicIsland, .appleIntelligence, .ipados, .display, .internalFeatures, .tweaks, .addFeature]
    }

    private var browseSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel(wtLang.tr("Browse by category"))
            ForEach(browseCategories) { section in
                NavigationLink {
                    categoryPage(for: section)
                } label: {
                    categoryRow(section: section)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
            }
        }
    }

    /// One category row: icon in a tinted square, title,
    /// tweak count, chevron — as in the reference. The whole
    /// row is the tap target: contentShape(Rectangle()) makes
    /// the Spacer's empty middle tappable too — without it
    /// only the icon, the texts and the chevron receive taps,
    /// so the box only opened from the chevron corner. The
    /// chevron stays as a visual indicator only.
    private func categoryRow(section: TweakSection) -> some View {
        HStack(spacing: 14) {
            Image(systemName: section.icon)
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(section.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(wtLang.tr("%d tweaks", visibleTweaks(for: section).count))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .wtGlassCard(cornerRadius: 18)
        .contentShape(Rectangle())
    }

    /// One category's page: the section's tweak cards (with
    /// their follower cards) in a single scrolling column.
    /// Pushed from a category row; the same cards the old
    /// Sections picker showed, now on their own page.
    @ViewBuilder
    private func categoryPage(for section: TweakSection) -> some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                sectionCards(for: section)

                // Bottom clearance so the last card can scroll
                // clear of the floating tab bar — pushed pages
                // keep the tab bar visible, and this list had
                // no clearance at all. Landscape only;
                // portrait keeps today's edge-to-edge list.
                if verticalSizeClass == .compact {
                    Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: 0))
                }
            }
            .padding(16)
            // Item 19: a pushed page with no WTPageHeader, so
            // the list itself drops in with the hero
            // treatment on push (one motion for the whole
            // list — per-row reveal is deliberately not used
            // inside this LazyVStack, see WTMotion.swift).
            // SMOOTHNESS FIX: no hero drop-in on the whole
            // list (animated the entire glass-card column on
            // every push).
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(section.title)
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: Apply & revert

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel(TweakSection.applyRevert.title)
            actionsBlock
        }
    }

    // MARK: Search (dedicated full-screen cover)

    /// The search presentation: a full-screen cover with its
    /// own header — a glass capsule field (magnifier, the text
    /// field, a clear button while there is text) and a Cancel
    /// button — over a single-column, full-width scrolling list
    /// of results. Search is fully isolated from the page
    /// layout: the Tweaks page underneath is never remeasured
    /// or overlapped while searching, and closing returns to
    /// it untouched.
    private var searchCover: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(wtLang.tr("Search tweaks"), text: $searchText)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                    if !searchText.isEmpty {
                        Button {
                            SoundEffects.playTap()
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(wtLang.tr("Clear search"))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .wtGlassCard(cornerRadius: 999)

                Button(wtLang.tr("Cancel")) {
                    SoundEffects.playTap()
                    closeSearch()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            // Item 19: the search bar drops in with the hero
            // treatment when the cover opens; the result rows
            // below keep the plain lazy list (per-row reveal
            // would replay on every scroll re-entry — see
            // WTMotion.swift).
            .wtHeroDropIn(delay: 0.08)

            ScrollView {
                LazyVStack(spacing: sharedStackSpacing) {
                    searchResultCards
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color(.systemGroupedBackground))
        .onAppear { searchFocused = true }
        // The info alert is attached here as well, so a result
        // card's info button presents over the cover (the base
        // page's own alert sits underneath while searching).
        .alert(infoTitle ?? "", isPresented: showInfo) {
            Button(wtLang.tr("OK")) { infoTitle = nil }
        } message: {
            Text(infoMessage)
        }
    }

    private func closeSearch() {
        searchText = ""
        searchActive = false
        searchFocused = false
    }

    /// Tweaks whose names match the query, across the whole
    /// catalog regardless of the selected section — with the
    /// same per-device conditionals as the section lists. An
    /// empty query matches everything: the cover opens on the
    /// full catalog.
    private var searchResults: [GestaltTweak] {
        TweakCatalog.all.filter { tweak in
            if tweak.id == "tap_to_wake" && !hasHomeButton() { return false }
            if tweak.id == "stage_manager_support" && UIDevice.current.userInterfaceIdiom != .pad { return false }
            return searchText.isEmpty || tweak.title.localizedCaseInsensitiveContains(searchText)
        }
    }

    @ViewBuilder
    private var searchResultCards: some View {
        if searchResults.isEmpty {
            Text(wtLang.tr("No tweaks match \"%@\".", searchText))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
        } else {
            ForEach(searchResults) { tweak in
                if tweak.id == "siri_ai_cache_patch" {
                    SiriGuideCard(manager: manager)
                    MobileGestaltPlistMenuRow(manager: manager)
                } else {
                    TweakCard(manager: manager, tweak: tweak, onInfo: showInfo(for:))
                        .disabled(tweak.id == "enable_ipados_mode" && ipadOSModeLocked)
                }

                // The follower cards behave exactly as in the
                // section views: the subtype picker under
                // Dynamic Island, the spoofing picker under
                // Apple Intelligence.
                if tweak.id == "enable_dynamic_island_capability" {
                    subtypeCard
                }
                if tweak.id == "apple_intelligence" {
                    spoofingCard
                }
            }
        }
    }

    // MARK: Status card

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: statusIcon)
                .font(.title3)
                .foregroundStyle(statusColor)
                .frame(minWidth: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.subheadline.weight(.semibold))
                Text(statusSubtitle)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if manager.grantingMG || manager.isLoading {
                Spacer()
                ProgressView()
            }
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    private var statusIcon: String {
        if manager.isEmpty { return "exclamationmark.triangle.fill" }
        if manager.isValid { return "checkmark.seal.fill" }
        return "exclamationmark.triangle.fill"
    }

    private var statusColor: Color {
        manager.isValid && !manager.isEmpty ? .green : .orange
    }

    private var statusTitle: String {
        if manager.isEmpty { return wtLang.tr("MobileGestalt is empty") }
        if manager.isValid { return wtLang.tr("MobileGestalt loaded") }
        if manager.mgGranted == false { return wtLang.tr("Sandbox access denied") }
        return wtLang.tr("Not loaded")
    }

    private var statusSubtitle: String {
        if let error = manager.lastError { return error }
        if manager.isValid { return wtLang.tr("Sandbox extension is ready (directory grant held).") }
        return wtLang.tr("Granting sandbox access…")
    }

    // "Do not reboot!" warning card (shown when the loaded
    // MobileGestalt plist is empty or invalid).
    private var warningCard: some View {
        VStack(alignment: .leading, spacing: isAestheticUI ? 6 : 8) {
            Label {
                Text(wtLang.tr("Do not reboot! Your MobileGestalt.plist seems to be %@.", wtLang.tr(manager.isEmpty ? "empty" : "invalid")))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            }
            Text(wtLang.tr("Rebooting now might cause a bootloop. Try pressing 'Revert Tweaks'."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    // MARK: Section cards (left column)

    /// The tweaks shown for the selected section, in catalog order.
    private func visibleTweaks(for section: TweakSection) -> [GestaltTweak] {
        TweakCatalog.all.filter { tweak in
            // Same device conditionals as the old list layout.
            if tweak.id == "tap_to_wake" && !hasHomeButton() { return false }
            if tweak.id == "stage_manager_support" && UIDevice.current.userInterfaceIdiom != .pad { return false }
            switch section {
            case .all:
                return true
            default:
                return TweakCategory.section(of: tweak) == section
            }
        }
    }

    @ViewBuilder
    private func sectionCards(for section: TweakSection) -> some View {
        ForEach(visibleTweaks(for: section)) { tweak in
            if tweak.id == "siri_ai_cache_patch" {
                // Manual now: the guide card instead of the auto
                // toggle, and the Mobile Gestalt.plist menu row
                // directly below it.
                SiriGuideCard(manager: manager)
                MobileGestaltPlistMenuRow(manager: manager)
            } else {
                TweakCard(manager: manager, tweak: tweak, onInfo: showInfo(for:))
                    .disabled(tweak.id == "enable_ipados_mode" && ipadOSModeLocked)
            }

            // The Dynamic Island model picker lives directly
            // under its tweak's card.
            if tweak.id == "enable_dynamic_island_capability" {
                subtypeCard
            }
            // The spoofing model picker sits next to Apple
            // Intelligence, as before — in the All section and in
            // the Apple Intelligence section itself.
            if tweak.id == "apple_intelligence" && (section == .all || section == .appleIntelligence) {
                spoofingCard
            }
        }

        if section == .tweaks || section == .all {
            deviceNameCard
            customModelCard
            regionModelCard
            persistCard
        }

        if section == .addFeature {
            footnoteCard
            SilentIconGuideCard(manager: manager)
        }
    }

    /// Lock Screen Footnote: a standalone feature card (not a
    /// catalog tweak) trailing the Add feature section — the
    /// footnote editor's only entry point.
    private var footnoteCard: some View {
        NavigationLink {
            FootnoteView()
        } label: {
            HStack(spacing: 8) {
                RowIcon(systemImage: "text.bubble")
                VStack(alignment: .leading, spacing: 2) {
                    Text(wtLang.tr("Lock Screen Footnote"))
                        .font(.subheadline.weight(.semibold))
                    Text(wtLang.tr("Custom text shown at the bottom of the Lock Screen."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(sharedCardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .wtGlassCard(cornerRadius: sharedCardRadius)
            .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
    }

    /// Enable iPadOS Mode stays locked unless the device class in
    /// CacheExtra still reads "iPhone" (unchanged from v2.0).
    private var ipadOSModeLocked: Bool {
        let extra = manager.dictNow["CacheExtra"] as? [String: Any]
        return extra?["+3Uf0Pm5F8Xy7Onyvko0vA"] as? String != "iPhone"
    }

    // MARK: Special cards (non-catalog controls)

    /// Device Artwork: the Dynamic Island subtype (model) picker.
    private var subtypeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RowIcon(systemImage: "capsule.fill")
                Text(wtLang.tr("Subtype"))
                    .font(.subheadline.weight(.semibold))
            }
            Picker(wtLang.tr("Subtype"), selection: $manager.selectedST) {
                Text(wtLang.tr("Original (%d)", manager.ogST)).tag("og")

                if isDeviceGoodForNoDynamicIsland() {
                    Text(wtLang.tr("Disable Dynamic Island")).tag("no_dynamic_island")
                }

                Text("iPhone 14 Pro").tag("14p")
                Text("iPhone 14 Pro Max").tag("14pm")
                Text("iPhone 15 Pro Max").tag("15pm")

                if doubleSystemVersion() >= 18.0 {
                    Text("iPhone 16 Pro").tag("16p")
                    Text("iPhone 16 Pro Max").tag("16pm")
                    Text("iPhone 17 Pro").tag("17p")
                    Text("iPhone 17 Pro Max").tag("17pm")
                    Text("iPhone 18 Pro (iOS 27.0.1+)").tag("18p")
                    Text("iPhone 18 Pro Max (iOS 27.0.1+)").tag("18pm")
                    Text("iPhone Duo (iOS 27.3+)").tag("duo")
                }

                if doubleSystemVersion() >= 26.0 {
                    Text("iPhone Air").tag("air")
                }

                Text("iPhone X Gestures").tag("x")
                Text("iPhone SE").tag("se")
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    /// Device Artwork: Custom Device Name toggle + field.
    private var deviceNameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $manager.enableDeviceName) {
                HStack(spacing: 8) {
                    RowIcon(systemImage: "textformat")
                    Text(wtLang.tr("Custom Device Name"))
                        .font(.subheadline.weight(.semibold))
                }
            }
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
            if manager.enableDeviceName {
                TextField(wtLang.tr("Device Name"), text: $manager.deviceName)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }
        }
        // The name field slides in/out with the toggle
        // instead of snapping (v8.0 menu motion).
        .animation(.wtMenu, value: manager.enableDeviceName)
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    /// Device Artwork: Custom Region Model toggle + field.
    /// The typed suffix (e.g. PA/A) is the sales region shown
    /// in Settings > General > About as the Model Number
    /// suffix; it is written on Apply, like Custom Device Name.
    private var regionModelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $manager.enableCustomRegion) {
                HStack(spacing: 8) {
                    RowIcon(systemImage: "globe")
                    Text(wtLang.tr("Custom Region Model"))
                        .font(.subheadline.weight(.semibold))
                }
            }
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
            if manager.enableCustomRegion {
                TextField(wtLang.tr("Region suffix (e.g. PA/A)"), text: $manager.customRegionSuffix)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .textFieldStyle(.roundedBorder)
                Text(wtLang.tr("Type the region suffix as shown in Settings > General > About, e.g. PA/A or LL/A. It changes the Model Number suffix after Apply."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        // The suffix field slides in/out with the toggle
        // instead of snapping (v8.0 menu motion).
        .animation(.wtMenu, value: manager.enableCustomRegion)
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    /// Device Artwork: Custom Model toggle + field.
    /// The typed model number (e.g. MPUA3PA/A) is the full
    /// Model Number shown in Settings > General > About;
    /// it is written on Apply, like Custom Device Name.
    private var customModelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $manager.enableCustomModel) {
                HStack(spacing: 8) {
                    RowIcon(systemImage: "iphone")
                    Text(wtLang.tr("Custom Model"))
                        .font(.subheadline.weight(.semibold))
                }
            }
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
            if manager.enableCustomModel {
                TextField(wtLang.tr("Model number (e.g. MPUA3PA/A)"), text: $manager.customModelNumber)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                Text(wtLang.tr("Type the model number as shown in Settings > General > About, e.g. MPUA3PA/A. It changes the Model Number after Apply."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        // The model field slides in/out with the toggle
        // instead of snapping (v8.0 menu motion).
        .animation(.wtMenu, value: manager.enableCustomModel)
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    /// Eligibility: the device-model spoofing picker.
    private var spoofingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RowIcon(systemImage: "iphone.gen3")
                Text(wtLang.tr("Spoofing"))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Button {
                    SoundEffects.playTap()
                    infoTitle = wtLang.tr("Device Spoofing Info")
                    infoMessage = wtLang.tr("Only spoof your device model if you want to download Apple Intelligence. This may break Face ID. If you decide to unspoof and want to keep Apple Intelligence, do NOT re-enter the Apple Intelligence & Siri menu in Settings.")
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.plain)
            }
            Picker(wtLang.tr("Spoofing"), selection: $manager.productType) {
                Text(wtLang.tr("Default")).tag(machineName())
                if UIDevice.current.userInterfaceIdiom == .pad {
                    if doubleSystemVersion() >= 17.4 {
                        Text("iPad Pro 11-inch (M4)").tag("iPad16,3")
                        Text("iPad Pro 11-inch (M4, Cellular)").tag("iPad16,4")
                    }
                    Text("iPad Pro 11-inch (4th Gen)").tag("iPad14,3")
                    Text("iPad Pro 11-inch (4th Gen, Cellular)").tag("iPad14,4")
                } else {
                    Text("iPhone 15 Pro").tag("iPhone16,1")
                    Text("iPhone 15 Pro Max").tag("iPhone16,2")
                    if doubleSystemVersion() >= 18.0 {
                        Text("iPhone 16").tag("iPhone17,3")
                        Text("iPhone 16 Plus").tag("iPhone17,4")
                        Text("iPhone 16 Pro").tag("iPhone17,1")
                        Text("iPhone 16 Pro Max").tag("iPhone17,2")
                    }
                    if doubleSystemVersion() >= 19.0 {
                        Text("iPhone 17").tag("iPhone18,3")
                        Text("iPhone 17 Pro").tag("iPhone18,1")
                        Text("iPhone 17 Pro Max").tag("iPhone18,2")
                        Text("iPhone Air").tag("iPhone18,4")
                        Text("iPhone Duo (iOS 27.3+)").tag("iPhone19,4")
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    /// Write Method: "Persist after reboot" (atomic_write).
    private var persistCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $atomicWrite) {
                HStack(spacing: 8) {
                    RowIcon(systemImage: "externaldrive.fill")
                    Text(wtLang.tr("Persist after reboot"))
                        .font(.subheadline.weight(.semibold))
                }
            }
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
            Text(wtLang.tr("When enabled, MobileGestalt is written in-place on the same inode, which (hopefully) prevents iOS from regenerating the cache on reboot. Disable to use atomic file replacement instead."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
    }

    // MARK: Actions (Apply / Respring / Revert)

    private var actionsBlock: some View {
        VStack(spacing: sharedStackSpacing) {
            actionCardButton(title: wtLang.tr("Apply Tweaks"), systemImage: "checkmark.circle") {
                manager.apply()
                console.output += "\n(mg) Apply finished — see the Log for the write result.\n"
            }
            .disabled(!manager.isValid)

            actionCardButton(title: wtLang.tr("Respring"), systemImage: "arrow.counterclockwise") {
                RespringCenter.shared.trigger()
            }

            actionCardButton(title: wtLang.tr("Revert Tweaks"), systemImage: "arrow.uturn.backward", destructive: true) {
                showRevertConfirm = true
            }
            .disabled(!manager.isValid)

            Text(wtLang.tr("WARNING: These tweaks can break features on your device or softbrick it if misused. After Apply you choose Respring or Restart; Revert and Backup restores require a full device restart."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionCardButton(title: String, systemImage: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: { SoundEffects.playTap(); action() }) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? Color.red : Color.accentColor)
            .padding(sharedCardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .wtGlassCard(cornerRadius: sharedCardRadius)
            .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Footer links + credits line

    private var footerLinks: some View {
        VStack(spacing: sharedStackSpacing) {
            NavigationLink {
                TutorialsView()
            } label: {
                footerLinkLabel(title: wtLang.tr("Tutorials"), systemImage: "book")
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })

            NavigationLink {
                LicenseView()
            } label: {
                footerLinkLabel(title: wtLang.tr("License & Credits"), systemImage: "doc.text")
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })

            // English only, like the terms themselves: the
            // standalone TermsView (same content as onboarding
            // page 2) so users can re-read the terms later.
            NavigationLink {
                TermsView()
            } label: {
                footerLinkLabel(title: "Terms & Conditions", systemImage: "doc.plaintext")
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })

            Text(wtLang.tr("Built on the worse_query core system by ForceQuit OS, with CacheExtra key knowledge from mond by rooootdev (AGPL-3.0)."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func footerLinkLabel(title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            RowIcon(systemImage: systemImage)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(sharedCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: sharedCardRadius)
        .modifier(WTGlowEdge(cornerRadius: sharedCardRadius, enabled: isAestheticUI))
        .contentShape(Rectangle())
    }

    private func showInfo(for tweak: GestaltTweak) {
        infoTitle = tweak.title
        infoMessage = tweak.infoMessage ?? ""
    }
}

// MARK: - Tweak card
//
// Compact vertical card for the two-column layout: the tweak's
// own SF Symbol as a plain accent-colored icon + an optional info
// button + the switch on the top row, then the tweak name and a
// state line ("On" / "Off", or "Requires iOS …" when the tweak
// needs a newer iOS). The switch stages changes through the same
// manager binding as before.

struct TweakCard: View {
    @ObservedObject var manager: GestaltManager
    @EnvironmentObject private var wtLang: WTLangStore
    /// Same Tweaks UI choice TweaksView reads: in the
    /// Aesthetic UI this card keeps its v8.0-era metrics
    /// (inner spacing 10, padding 14, radius 14, plus the
    /// glowing edge); the New UI keeps the v9.0 values.
    @AppStorage("wt.tweaksUIVersion") private var uiVersionRaw = "new"
    private var isAestheticUI: Bool { uiVersionRaw == "aesthetic" }
    let tweak: GestaltTweak
    let onInfo: (GestaltTweak) -> Void

    @State private var showFixStatusBarGuide = false
    @State private var showFixAppleIntelligenceGuide = false

    var body: some View {
        VStack(alignment: .leading, spacing: isAestheticUI ? 10 : 12) {
            HStack(alignment: .top, spacing: 6) {
                RowIcon(systemImage: tweak.icon)
                Spacer(minLength: 0)
                if tweak.infoMessage != nil {
                    Button { SoundEffects.playTap(); onInfo(tweak) } label: {
                        Image(systemName: tweak.infoType == .warning || tweak.infoType == .error
                              ? "exclamationmark.triangle"
                              : "info.circle")
                            .foregroundStyle(tweak.infoType == .warning || tweak.infoType == .error ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                }
                Toggle("", isOn: manager.toggleBinding(for: tweak))
                    .labelsHidden()
                    .disabled(!manager.isValid || !tweak.supported())
            }
            Text(tweak.title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(stateLine)
                    .font(.caption).foregroundStyle(.secondary)
                    // Wrap instead of truncating at Large Text.
                    .fixedSize(horizontal: false, vertical: true)
                // The status-bar fix guide lives next to the
                // "On" line of the Dynamic Island card only.
                if tweak.id == "enable_dynamic_island_capability", tweak.isOn(in: manager.dictNow) {
                    Button(wtLang.tr("Fix Status Bar!")) {
                        SoundEffects.playTap()
                        showFixStatusBarGuide = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
                // The Apple Intelligence fix guide lives next to
                // the "On" line of the Apple Intelligence card only.
                if tweak.id == "apple_intelligence", tweak.isOn(in: manager.dictNow) {
                    Button(wtLang.tr("Fix Apple Intelligence Here!")) {
                        SoundEffects.playTap()
                        showFixAppleIntelligenceGuide = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(isAestheticUI ? 14 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wtGlassCard(cornerRadius: isAestheticUI ? 14 : 16)
        .modifier(WTGlowEdge(cornerRadius: isAestheticUI ? 14 : 16, enabled: isAestheticUI))
        .alert(wtLang.tr("Fix Status Bar"), isPresented: $showFixStatusBarGuide) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(wtLang.tr("1. Use the iPhone 16 Pro subtype.\n2. Settings > Appearance > Display Zoom > Large Text, then go Back and set Text Size to Small (optional)."))
        }
        .alert(wtLang.tr("Fix Apple Intelligence"), isPresented: $showFixAppleIntelligenceGuide) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(wtLang.tr("1. Open the Translate app, delete the downloaded English (US) language, then download it again.\n2. Go to Settings > General > Language & Region, change the region from United States to another country, then change it back to United States.\n3. Turn off Low Power Mode (Settings > Battery).\n4. Connect to Wi-Fi (and keep your iPhone charging) while Apple Intelligence finishes downloading."))
        }
    }

    private var stateLine: String {
        if !tweak.supported(), let minv = tweak.minv {
            return wtLang.tr("Requires iOS %.1f+", minv)
        }
        return tweak.isOn(in: manager.dictNow) ? wtLang.tr("On") : wtLang.tr("Off")
    }
}
