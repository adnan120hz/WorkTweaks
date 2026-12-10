import SwiftUI

// MARK: - Intro host (v8.0 fix round 2, items 11 + 12)
//
// IntroView is the first-launch intro again — it hosts the
// existing four-page WelcomeView (item 11: content and page
// order unchanged) and then the new setup gating (item 12)
// before the app opens:
//
//   phase 1 — WelcomeView's pages, walked through exactly
//     as before. Its "Get Started" no longer opens the app:
//     it advances to phase 2.
//   phase 2 — IntroGatingView: back up Mobile Gestalt,
//     back up Thermal, open the TikTok link. Only when all
//     three are done does the final "Get Started" appear,
//     and only that calls onComplete.
//
// Wiring (one line, in RootView — this file does not touch
// RootView): replace
//     WelcomeView { welcomeSeen = true }
// with
//     IntroView { welcomeSeen = true }
// so completion still goes through the existing intro "seen"
// mechanism (UserDefaults key wt.welcomeV2Seen). The
// sequence then never re-runs on later launches, and a
// reinstall (which wipes defaults) shows it once again.
//
// Item 11 motion: the whole intro enters from the top with
// a smooth spring and a liquid-glass blur that clears as it
// lands (offset + opacity + blur, below), and every gating
// step uses IntroLiquidDrop — the same top-to-bottom drop,
// smooth easing and blur on the animated text. The four
// Welcome pages keep their existing per-page hero drop-in
// (WelcomeView's private IntroDropIn, untouched here);
// applying `.introLiquidDrop(isActive:)` to those four hero
// blocks is a 4-line change in WelcomeView.swift if the
// merge wants the blur treatment on them too — the modifier
// is public in this file for exactly that.

struct IntroView: View {
    /// Called only after the whole intro + gating sequence
    /// is done — the parent marks the intro seen and opens
    /// the app. Never called early.
    var onComplete: () -> Void

    private enum Phase {
        case pages
        case gating
    }

    @State private var phase: Phase = .pages
    @State private var appeared = false

    var body: some View {
        Group {
            if phase == .pages {
                WelcomeView {
                    withAnimation(.introLiquid) { phase = .gating }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity),
                    removal: .opacity
                ))
            } else {
                IntroGatingView(onComplete: onComplete)
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .animation(.introLiquid, value: phase)
        // Item 11 — the intro itself arrives from the top:
        // it starts 24pt above, transparent and blurred
        // (liquid glass), then settles into place with one
        // smooth spring. `appeared` stays true afterwards,
        // so the phase change above is not re-animated.
        .offset(y: appeared ? 0 : -24)
        .opacity(appeared ? 1 : 0)
        .blur(radius: appeared ? 0 : 10)
        .onAppear {
            withAnimation(.introLiquid) { appeared = true }
        }
    }
}

// MARK: - Item 11: top-to-bottom liquid-blur entrance
//
// The intro's motion treatment, shared by the gating steps
// (and offered to WelcomeView's hero blocks at merge time):
// the text starts above its final place, transparent and
// blurred like liquid glass, then drops smoothly into
// place — one unhurried spring, no snap, no bounce. The
// blur is the liquid part: it is strongest while the text
// is still moving and clears exactly as the text lands.
// `delay` staggers rows so the page reads top to bottom.

struct IntroLiquidDrop: ViewModifier {
    var isActive: Bool
    var delay: Double = 0

    func body(content: Content) -> some View {
        content
            .offset(y: isActive ? 0 : -28)
            .opacity(isActive ? 1 : 0)
            .blur(radius: isActive ? 0 : 10)
            .animation(.introLiquid.delay(delay), value: isActive)
    }
}

extension View {
    /// Top-to-bottom entrance with smooth easing and a
    /// liquid-glass blur. Pass false while the content is
    /// off-stage (page not current / not yet appeared).
    func introLiquidDrop(isActive: Bool, delay: Double = 0) -> some View {
        modifier(IntroLiquidDrop(isActive: isActive, delay: delay))
    }
}

// MARK: - Fix round 5, item 2: welcome intro replays every launch
//
// The Welcome intro entrance (item 11, above) used to play
// exactly once per install: RootView showed IntroView only
// while wt.welcomeV2Seen was false, and once the user tapped
// "Get Started" the intro — and its drop-in — never came
// back. The user wants that first-open animation to keep
// playing THE SAME way every time the app opens, even after
// the app has been closed many times.
//
// The fix separates the ANIMATION from the GATING:
//   * The animation — this view — replays on every launch.
//     It is the same entrance, verbatim: the whole view
//     starts 24pt above, transparent and blurred (radius
//     10), then settles with the same `.introLiquid` spring
//     (response 0.65s, damping 0.85). No parameter changed.
//     Its content mirrors WelcomeView page 1 (DeveloperPage):
//     the same language icon (88pt, corner radius 22), the
//     same "Welcome to WorkTweaks" title + subtitle strings
//     (same wtLang.tr keys), the same version line — so what
//     drops in is the welcome the user saw on first install.
//   * The gating — IntroGatingView (Mobile Gestalt backup,
//     Thermal backup, TikTok step) — does NOT re-run. It
//     stays once-only behind wt.welcomeV2Seen, untouched in
//     RootView: this view never touches IntroGating,
//     GestaltManager, ThermalBackupStore, TikTok, or any
//     @AppStorage key, and it creates no backup and asks
//     for nothing.
//   * The replay is momentary, not a gate: it dismisses
//     by itself ~1.6s after appearing (0.65s spring +
//     0.5s settle margin, the same settle note WTMotion
//     uses, + a short hold so the settled welcome is
//     actually seen), or sooner on any tap / "Get Started".
//     The tab view loads underneath it at launch, so the
//     replay costs no load time.
//   * The replay flag lives in RootView as plain @State,
//     deliberately NOT @AppStorage: it resets when the
//     process starts, so the replay shows once per launch
//     and never persists. Returning from the background
//     does not replay it (RootView stays mounted) — one
//     replay per launch, exactly like the first open.

struct WelcomeIntroReplayView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Called when the replay is done (auto or by tap) —
    /// the parent hides the overlay and shows the tab view.
    var onDone: () -> Void

    @State private var appeared = false
    @State private var dismissed = false

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "8.0"
        return "WorkTweaks v\(v)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.systemGroupedBackground).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                // Same hero as WelcomeView page 1: the real
                // icon artwork for the current language.
                Image(uiImage: WTHeaderIcon.image(for: wtLang.language))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .accessibilityLabel("WorkTweaks")
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("Welcome to WorkTweaks"))
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("A MobileGestalt tweak tool for iOS 26 & 27 — unlock your device's hidden features without a jailbreak, powered by the worse_query sandbox escape."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Button {
                    SoundEffects.playTap()
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Text(wtLang.tr("Get Started"))
                        Image(systemName: "arrow.right")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Item 11 entrance, verbatim (see IntroView above):
        // 24pt above, transparent, blurred — one smooth
        // spring into place. Nothing here changes it.
        .offset(y: appeared ? 0 : -24)
        .opacity(appeared ? 1 : 0)
        .blur(radius: appeared ? 0 : 10)
        .onAppear {
            withAnimation(.introLiquid) { appeared = true }
            // Auto-dismiss once the entrance has settled
            // and the welcome has been seen (~1.6s). No
            // @State is read in this closure: onDone is
            // idempotent in the parent (setting the replay
            // flag true twice is a no-op), so a stale timer
            // after a manual dismiss is harmless.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                withAnimation(.introLiquid) { onDone() }
            }
        }
        // Tap anywhere to skip the replay early.
        .onTapGesture { dismiss() }
    }

    /// Manual dismiss (tap / "Get Started"). Guarded so a
    /// tap landing on both the button and the whole-view
    /// gesture dismisses once.
    private func dismiss() {
        guard !dismissed else { return }
        dismissed = true
        withAnimation(.introLiquid) { onDone() }
    }
}

extension Animation {
    /// The intro's motion: one smooth, unhurried spring.
    /// Response 0.65s, barely underdamped — the text
    /// glides down and settles without overshoot.
    static var introLiquid: Animation {
        .spring(response: 0.65, dampingFraction: 0.85, blendDuration: 0)
    }
}
