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
//     and only that advances to phase 3 (it does NOT call
//     onComplete yet).
//   phase 3 — SubscriptionIntroView: the Plus / Pro offer.
//     "Later" finishes the intro and only that (or, more
//     precisely, the screen's onFinish) calls onComplete.
//     Tapping a plan card only opens the Get Subscriptions
//     sheet; closing it returns here, with "Later" still
//     available — the screen never traps the user.
//
// The subscription screen shows once per install: finishing
// it sets wt.subscriptionIntroSeen, and onComplete sets the
// existing wt.welcomeV2Seen, so the whole sequence never
// re-runs — unless the app is deleted and reinstalled,
// which wipes the defaults. If the app is killed mid-phase-3
// the intro restarts from the Welcome pages next launch,
// the same as quitting mid-gating.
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
    /// Called only after the whole intro + gating +
    /// subscription sequence is done — the parent marks the
    /// intro seen and opens the app. Never called early.
    var onComplete: () -> Void

    /// The subscription intro (phase 3) is shown once per
    /// install. Set when the user taps "Later" there; the
    /// gating step skips phase 3 if it is already set, so a
    /// half-finished intro never re-shows the offer.
    @AppStorage("wt.subscriptionIntroSeen") private var subscriptionIntroSeen = false

    private enum Phase {
        case pages
        case gating
        case subscription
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
            } else if phase == .gating {
                IntroGatingView(onComplete: {
                    // Gating done — the subscription offer is
                    // next, unless it was already seen (then
                    // the intro is done for real).
                    if subscriptionIntroSeen {
                        onComplete()
                    } else {
                        withAnimation(.introLiquid) { phase = .subscription }
                    }
                })
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .opacity
                    ))
            } else {
                SubscriptionIntroView {
                    subscriptionIntroSeen = true
                    onComplete()
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity),
                    removal: .opacity
                ))
            }
        }
        .animation(.introLiquid, value: phase)
        // Fix round 9, item 6: the introducing covers the
        // screen fully and opaquely until it finishes — an
        // opaque grouped background under the whole intro,
        // so nothing can ever show through it, including
        // during the phase change, when the outgoing page
        // fades out while the incoming one slides in from
        // the top. (The menus are not mounted yet at all
        // during the intro — RootView only mounts the tab
        // view after onComplete — so with this background
        // there is no path left for menu content to bleed
        // through the handover.)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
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

extension Animation {
    /// The intro's motion: one smooth, unhurried spring.
    /// Response 0.65s, barely underdamped — the text
    /// glides down and settles without overshoot.
    static var introLiquid: Animation {
        .spring(response: 0.65, dampingFraction: 0.85, blendDuration: 0)
    }
}
