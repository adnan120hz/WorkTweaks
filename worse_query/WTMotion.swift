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
//     hero-then-cards, top to bottom). The reveal is a
//     LIVE visibility state, not a latch (fix round 4 —
//     see below): a card drops in whenever any part of it
//     enters the viewport — scrolling down AND scrolling
//     back up use the same drop, because the trigger is
//     the viewport, not the scroll direction — and hides
//     again when it scrolls fully out, so scrolling back
//     replays the drop instead of showing a card that
//     revealed once on fresh install and never moved
//     again. Leaving the page (tab switch, push) hides
//     the cards too, so coming back replays them.
//
//   * `.wtScrollScaleEffect(enabled:)` — the Sandbox
//     scroll scale (fix round 4, item 2): content shrinks
//     subtly while scrolling down and grows back while
//     scrolling up, as a pure function of the scroll
//     offset (see WTScrollScaleEffect).
//
// FIX ROUND 4 (v8.0, item 1) — the latch is gone, and the
// blur is dropped from scrolling content:
//   * Round 3 latched the card reveal (`revealed` never
//     reset), so cards animated exactly once per install.
//     The latch is removed: `revealed` now tracks whether
//     the card is in the viewport (with 32pt of hysteresis
//     past the edge so a card sitting on the boundary does
//     not flicker), and `.onDisappear` resets it when the
//     page is left. Animations therefore replay on every
//     menu entry/switch AND while staying in a menu
//     (scroll a card out, scroll back, it drops in again).
//   * The hero's blur filter is dropped once the entrance
//     spring has settled (WTHeroDropIn): a `.blur(radius:)`
//     modifier stays attached to the layer even at radius
//     0, so the hero carried a blur filter for every scroll
//     frame after its entrance. The filter now leaves the
//     layer ~1.15s after appearance (spring settled +
//     margin), when its radius is already ~0, so the
//     removal is invisible — and the hero scrolls as a
//     plain layer from then on. The entrance look is
//     unchanged: blur 10 → 0 still animates on every
//     appearance.
//   * Lag audit (fix round 4): no per-row reveals exist
//     anywhere — reveals are section-card/block level
//     only (WTSectionCard, TweaksView sections, LogView
//     log card) — so there is no per-row flicker to
//     remove. Console output was already capped (60k
//     chars, flushed ≤10×/s) in an earlier fix, so the
//     Log card's Text no longer re-lays out an unbounded
//     transcript on the main thread. The tab-switch
//     crossfade keeps the round-3 `.introLiquid` spring
//     (approved motion language); its cost is cut by the
//     blur drop and by the reveal staying offset+opacity
//     only (no blur, no re-layout — offset never moves
//     the layout frame).
//
// SYMMETRY (both directions, "dari atas ke bawah, dari
// bawah ke atas"): the hero animates BOTH ways with the
// same spring — appearing drops down in, disappearing
// lifts back up — exactly like WelcomeView's IntroDropIn
// (`.animation(..., value: isActive)` on both edges), so
// there is no one-way-only offset that snaps back. The
// card reveal is two-way as well (fix round 4): it drops
// in when it enters the viewport and lifts back out when
// it leaves, with the same spring both ways, whether it
// scrolls in from the bottom (scrolling down) or from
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
///
/// Blur settle (fix round 4, lag): the blur filter is
/// dropped from the layer once the entrance spring has
/// settled, so the hero does not carry a blur filter
/// through every scroll frame after its entrance. At that
/// point the radius is already ~0, so removing the
/// modifier is invisible; the entrance itself still
/// animates blur 10 → 0 on every appearance.
struct WTHeroDropIn: ViewModifier {
    var delay: Double = 0

    @State private var active = false
    /// True once the entrance spring has settled — the
    /// blur filter can then leave the layer entirely.
    @State private var blurSettled = false
    /// Guards the settle timer against a quick disappear
    /// + re-appear: a stale timer must not strip the blur
    /// mid-entrance. (@State storage is shared across
    /// struct copies, so reading it in the delayed
    /// closure sees the current generation, not the
    /// capture-time one.)
    @State private var appearGeneration = 0

    func body(content: Content) -> some View {
        Group {
            if blurSettled {
                // Entrance finished: same offset/opacity, no
                // blur filter at all — the hero scrolls as a
                // plain layer from here on.
                content
                    .offset(y: active ? 0 : -28)
                    .opacity(active ? 1 : 0)
                    .animation(.introLiquid.delay(delay), value: active)
            } else {
                content
                    .offset(y: active ? 0 : -28)
                    .opacity(active ? 1 : 0)
                    .blur(radius: active ? 0 : 10)
                    .animation(.introLiquid.delay(delay), value: active)
            }
        }
        .onAppear {
            appearGeneration += 1
            let generation = appearGeneration
            blurSettled = false
            active = true
            // The spring's response is 0.65s; +0.5s margin
            // covers its settle tail (damping 0.85 overshoots
            // slightly). At that point the radius is ~0, so
            // dropping the filter is invisible.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65 + delay + 0.5) {
                if generation == appearGeneration && active {
                    blurSettled = true
                }
            }
        }
        .onDisappear {
            active = false
            blurSettled = false
        }
    }
}

// MARK: - Scroll reveal (card treatment, live visibility)

/// A glass card (or any section block) gliding in whenever
/// it scrolls into view — offset −24, opacity, the intro
/// spring, 0.08s behind the page hero by default (the
/// intro's first stagger step). The trigger is the card's
/// top edge entering the viewport, so scrolling down and
/// scrolling back up reveal unseen cards with the
/// identical drop.
///
/// Live visibility, NOT latched (fix round 4): `revealed`
/// tracks whether the card is in the viewport right now.
/// A card that scrolls fully out hides again (same spring,
/// back up), so scrolling back replays the drop — and
/// leaving the page (tab switch, push) hides the cards
/// too, so coming back replays them like the first time.
/// The round-3 latch (`revealed` never reset) animated
/// each card exactly once per install; that is gone.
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
            // Replay on menu entry/switch: leaving the page
            // hides the cards again, so returning drops them
            // in like the first time. (Scrolling off-screen
            // does NOT fire this — a non-lazy VStack keeps
            // its cards mounted — so the scroll-out hide
            // below is what replays the drop while staying
            // in a menu.)
            .onDisappear { revealed = false }
    }

    /// Reveals when any part of the card is inside the
    /// viewport (top edge below the screen bottom, bottom
    /// edge below the screen top); hides only once it is
    /// fully out AND 32pt past the edge. The 32pt
    /// hysteresis band stops a card sitting exactly on the
    /// viewport edge from flickering between revealed and
    /// hidden on scroll jitter. The offset/opacity
    /// modifiers never move the layout frame, so reading
    /// the frame cannot feed back into itself, and the
    /// state only flips at a boundary — scrolling itself
    /// costs a few float compares per card per frame.
    private func check(_ frame: CGRect) {
        let viewportHeight = UIScreen.main.bounds.height
        let hideMargin: CGFloat = 32
        let inView = frame.maxY > 0 && frame.minY < viewportHeight
        let wellOutOfView = frame.maxY < -hideMargin || frame.minY > viewportHeight + hideMargin
        if inView {
            if !revealed { revealed = true }
        } else if wellOutOfView {
            if revealed { revealed = false }
        }
    }
}

// MARK: - Menu-switch top drop-in (fix round 9, item 7)
//
// The top-only gravity motion from the user's tab-switch
// video (Sandbox → Extra → Backup): when the menu changes,
// ONLY the top part — the page header (kicker + big title +
// subtitle) — drops in from the top with the intro's liquid
// blur clearing and a slight gravity scale (0.96 → 1.0,
// anchored at the top so it settles downward), on the same
// `.introLiquid` spring. The rest of the page does NOT get
// a new animation: the cards keep their existing scroll
// reveal, and the scroll itself keeps the round-4 scroll
// scale exactly as it is (the user ordered the scroll
// animation untouched — "animasi scroll ke atas ke bawah ga
// usah di ubah pake yang udah ada aja"). So this modifier
// is for top elements only (WTPageHeader, the Sandbox
// header, and the top block of pushed menu pages) — never
// for a whole page, never for scrolling content.
//
// Same replay rule as the hero drop-in: the state resets
// when the view disappears, so the top drops in again on
// every menu switch, tab switch, push and pop. Same blur
// settle: the blur filter leaves the layer ~1.15s after
// appearance, when its radius is already ~0.

struct WTMenuTopDropIn: ViewModifier {
    var delay: Double = 0

    @State private var active = false
    /// True once the entrance spring has settled — the
    /// blur filter can then leave the layer entirely.
    @State private var blurSettled = false
    /// Guards the settle timer against a quick disappear
    /// + re-appear: a stale timer must not strip the blur
    /// mid-entrance.
    @State private var appearGeneration = 0

    func body(content: Content) -> some View {
        Group {
            if blurSettled {
                // Entrance finished: same offset/opacity/
                // scale, no blur filter at all — the header
                // scrolls as a plain layer from here on.
                content
                    .offset(y: active ? 0 : -28)
                    .opacity(active ? 1 : 0)
                    .scaleEffect(active ? 1.0 : 0.96, anchor: .top)
                    .animation(.introLiquid.delay(delay), value: active)
            } else {
                content
                    .offset(y: active ? 0 : -28)
                    .opacity(active ? 1 : 0)
                    .scaleEffect(active ? 1.0 : 0.96, anchor: .top)
                    .blur(radius: active ? 0 : 10)
                    .animation(.introLiquid.delay(delay), value: active)
            }
        }
        .onAppear {
            appearGeneration += 1
            let generation = appearGeneration
            blurSettled = false
            active = true
            // The spring's response is 0.65s; +0.5s margin
            // covers its settle tail (damping 0.85 overshoots
            // slightly). At that point the radius is ~0, so
            // dropping the filter is invisible.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65 + delay + 0.5) {
                if generation == appearGeneration && active {
                    blurSettled = true
                }
            }
        }
        .onDisappear {
            active = false
            blurSettled = false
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

    /// Menu-switch top motion (fix round 9, item 7): the
    /// top of a menu drops in from above with the intro's
    /// liquid blur clearing and a gravity scale (0.96 →
    /// 1.0, anchored at the top), on the `.introLiquid`
    /// spring, replayed on every appearance. TOP ONLY —
    /// apply it to a page header or a pushed page's top
    /// block, never to a whole page and never to scrolling
    /// content (the scroll animation stays the round-4
    /// one, untouched).
    func wtMenuTopDropIn(delay: Double = 0) -> some View {
        modifier(WTMenuTopDropIn(delay: delay))
    }

    /// Scroll reveal for a section card or block: drops in
    /// (offset −24, opacity, `.introLiquid` spring) whenever
    /// it enters the viewport, scrolling down or back up,
    /// and hides again when it scrolls fully out — so the
    /// drop replays on scroll-back, on menu entry and on
    /// tab switch, not just once on fresh install.
    /// Default delay 0.08s — the intro's first stagger step
    /// behind the page hero. No blur — see WTMotion's
    /// header for why cards skip it.
    func wtScrollReveal(delay: Double = 0.08) -> some View {
        modifier(WTScrollReveal(delay: delay))
    }

    /// Sandbox scroll scale (fix round 4, item 2): when
    /// enabled, the page content shrinks subtly as the
    /// user scrolls down and grows back as they scroll up.
    /// Sandbox only — pass `false` (the default) anywhere
    /// else and the view is untouched.
    func wtScrollScaleEffect(enabled: Bool = false) -> some View {
        modifier(WTScrollScaleEffect(enabled: enabled))
    }
}

// MARK: - Sandbox scroll scale (v8.0 fix round 4, item 2)
//
// In the Sandbox menu the content shrinks smoothly while
// scrolling DOWN and grows smoothly back while scrolling
// UP — smooth in BOTH directions, because the scale is a
// pure function of the scroll offset, evaluated every
// frame in the render pass:
//
//   * The content stack's minY in the page's named scroll
//     space (`wtGlassPageScroll`, declared on WTGlassPage's
//     ScrollView) is 0 at rest, negative while scrolled
//     down, positive on the top overscroll bounce.
//   * progress = clamped scroll-down distance / 300pt —
//     full shrink after 300pt of scrolling.
//   * smoothstep easing (3t² − 2t³) gives the spring-like
//     ease in/out without any time-based animation: a
//     time-based spring on a scroll-driven value would
//     chase the finger, lag behind it and overshoot on
//     reversal. This tracks the scroll exactly and
//     reverses instantly when the scroll does.
//   * scale = 1.0 → 0.97, anchored at the top: the header
//     stays pinned, the cards below compress slightly
//     toward it. Subtle by design — nothing becomes
//     unreadable.
//
// Cheap by construction: `.visualEffect` runs in the
// render pass (no @State, no re-layout, no view-body
// re-evaluation per scroll frame), and `.scaleEffect` is
// render-only, so the layout and the scroll bounds never
// move. Motion only: no layout, content, or wording
// change. iOS 17+ (deployment target is 17.0).

struct WTScrollScaleEffect: ViewModifier {
    var enabled: Bool = false

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { content, proxy in
                let offset = proxy.frame(in: .named("wtGlassPageScroll")).minY
                let progress = min(max(-offset / 300, 0), 1)
                let eased = progress * progress * (3 - 2 * progress)
                let scale = 1.0 - 0.03 * eased
                return content.scaleEffect(scale, anchor: .top)
            }
        } else {
            content
        }
    }
}
