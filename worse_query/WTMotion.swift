import SwiftUI

// MARK: - In-app motion (v8.0 fix round 3, item 19)
//
// The intro's motion (item 11, IntroView.swift) brought
// inside the app: the same spring, the same top-to-bottom
// drop, the same liquid blur — no second motion language.
//
// The intro's parameters, reused verbatim:
//   * spring: `.introLiquid` — response 0.65s, damping 0.85
//   * whole-view entrance: offset −24, opacity, blur 10 → 0
//   * hero text: offset −28, opacity, blur 10 → 0
//   * stagger: steps 0.08s apart (intro uses 0.08–0.32s)
//
// Two helpers, one per scale:
//
//   * `.wtHeroDropIn()` — the full intro treatment for a
//     single hero element (page header, locked-state title,
//     search bar). Offset −28, opacity, blur 10 → 0, the
//     intro spring. It replays on every appearance: the
//     state resets when the view disappears and drops in
//     again when it returns — tab switch, push, pop, cover
//     dismiss, all the same motion.
//   * `.wtScrollReveal()` — the card treatment for lists
//     of glass cards. Offset −24, opacity, the intro
//     spring, one fixed 0.08s step behind the hero (the
//     intro's first stagger step, so a page still reads
//     hero-then-cards, top to bottom). A card reveals the
//     first time its top edge enters the viewport —
//     scrolling down AND scrolling back up use the same
//     drop, because the trigger is the viewport, not the
//     scroll direction. Once revealed a card stays
//     revealed: it never snaps back, and scrolling past it
//     again costs no animation at all.
//
// SYMMETRY (both directions, "dari atas ke bawah, dari
// bawah ke atas"): the hero animates BOTH ways with the
// same spring — appearing drops down in, disappearing
// lifts back up — exactly like WelcomeView's IntroDropIn
// (`.animation(..., value: isActive)` on both edges), so
// there is no one-way-only offset that snaps back. The
// card reveal is one-way by design (revealed cards stay
// put), but its trigger is direction-free: a card that
// has never been seen reveals with the same drop whether
// it scrolls in from the bottom (scrolling down) or from
// the top (scrolling back up).
//
// DELIBERATE DIFFERENCES from the intro, both for scroll
// performance, both documented here so nobody "fixes"
// them back:
//   * Cards skip the blur. A blur animating on every card
//     in a scrolling list is the classic scroll-jank
//     source (each blurred glass card re-renders every
//     frame while it moves); the blur stays on the single
//     hero element per page, where it costs one layer.
//     Offset + opacity + the same spring carry the motion.
//   * No per-row reveal inside LazyVStack lists (tweak
//     rows, CacheExtra keys, snapshot rows). A lazy row's
//     state is discarded when it scrolls off-screen, so a
//     per-row reveal would replay on every re-entry —
//     flicker while scrolling, not smoothness. Rows get
//     their motion from their card (WTSectionCard) or from
//     the page hero instead.
//   * WTGlassPage keeps its plain VStack on purpose.
//     Swapping it for a LazyVStack would destroy the
//     @State of cards scrolled off-screen and re-fire
//     their onAppear loads (AppData rows, diagnostics)
//     on every scroll pass — the opposite of smooth.
//     The reveal above gives scroll-in motion without
//     laziness.

// MARK: - Hero drop-in (full intro treatment, replays)

/// One hero element dropping in from the top with the
/// intro's liquid blur — the same −28 offset, opacity and
/// blur 10 → 0, the same `.introLiquid` spring. Replays on
/// every appearance: `active` resets (animated, same
/// spring — no snap) when the view disappears, so a tab
/// switch, a pop back, or a cover dismiss drops the hero
/// in again, exactly like the first time.
struct WTHeroDropIn: ViewModifier {
    var delay: Double = 0

    @State private var active = false

    func body(content: Content) -> some View {
        content
            .offset(y: active ? 0 : -28)
            .opacity(active ? 1 : 0)
            .blur(radius: active ? 0 : 10)
            .animation(.introLiquid.delay(delay), value: active)
            .onAppear { active = true }
            .onDisappear { active = false }
    }
}

// MARK: - Scroll reveal (card treatment, latched)

/// A glass card (or any section block) gliding in the
/// first time it scrolls into view — offset −24, opacity,
/// the intro spring, 0.08s behind the page hero by default
/// (the intro's first stagger step). The trigger is the
/// card's top edge entering the viewport, so scrolling
/// down and scrolling back up reveal unseen cards with
/// the identical drop. Latched: once revealed the card
/// stays put, so scrolling past it again is free.
struct WTScrollReveal: ViewModifier {
    var delay: Double = 0.08

    @State private var revealed = false

    func body(content: Content) -> some View {
        content
            .offset(y: revealed ? 0 : -24)
            .opacity(revealed ? 1 : 0)
            .animation(.introLiquid.delay(delay), value: revealed)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { check(proxy.frame(in: .global)) }
                        .onChange(of: proxy.frame(in: .global)) { _, frame in
                            check(frame)
                        }
                }
            )
    }

    /// Reveals when any part of the card is inside the
    /// viewport (top edge below the screen bottom, bottom
    /// edge below the screen top). The offset/opacity
    /// modifiers never move the layout frame, so reading
    /// the frame cannot feed back into itself.
    private func check(_ frame: CGRect) {
        guard !revealed else { return }
        let viewportHeight = UIScreen.main.bounds.height
        if frame.maxY > 0 && frame.minY < viewportHeight {
            revealed = true
        }
    }
}

extension View {
    /// Full intro hero entrance (offset −28, opacity, blur
    /// 10 → 0, `.introLiquid` spring), replayed on every
    /// appearance. For page headers and other single hero
    /// elements — not for lists of cards.
    func wtHeroDropIn(delay: Double = 0) -> some View {
        modifier(WTHeroDropIn(delay: delay))
    }

    /// Scroll reveal for a section card or block: drops in
    /// (offset −24, opacity, `.introLiquid` spring) the
    /// first time it enters the viewport, scrolling down or
    /// back up, then stays put. Default delay 0.08s — the
    /// intro's first stagger step behind the page hero. No
    /// blur — see WTMotion's header for why cards skip it.
    func wtScrollReveal(delay: Double = 0.08) -> some View {
        modifier(WTScrollReveal(delay: delay))
    }
}
