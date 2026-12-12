import SwiftUI

// MARK: - Shared UI pieces
//
// One visual language across every screen — "quiet pro tool":
// native inset-grouped lists with real separators, plain SF Symbol
// row icons in a single accent color at a single size and weight,
// native section headers, and no decorative gradients, floating
// cards, or colored icon chips anywhere.

/// A plain SF Symbol row icon. Every row icon in the app renders
/// through this view, so they all share one size, one weight, and
/// one color. Tweaks keep their own unique symbol (see
/// TweakCatalog.presentation) — only the rendering is uniform.
// MARK: - Large Text layout
//
// One trigger for the whole app: Dynamic Type .xxLarge and
// above, including .xxxLarge and every Accessibility size
// (.accessibility1–.accessibility5). The threshold was
// .xxxLarge (commit 5cd716bd) but the user's on-device
// screenshot proved the two-column Tweaks layout already
// breaks at .xxLarge: the 150pt Sections column wraps every
// multi-word label to two lines, the giant large title
// overlaps the first cards, and the non-scrolling right
// column's Menus card slides behind the floating tab bar —
// while the trigger never fired, so the single-column
// fallback never ran. At .xxLarge and up, fixed-width side
// columns and two-column layouts squeeze their labels until
// they truncate or overlap, so layouts that read this flag
// collapse to a single column and let their labels wrap
// (see TweaksView.libraryView and the keypad below).
// Default sizes are untouched.

extension DynamicTypeSize {
    /// True from .xxLarge up, including .xxxLarge and all
    /// Accessibility sizes.
    var wtIsLargeText: Bool { self >= .xxLarge }
}

// MARK: - Shared menu motion (v8.0)
//
// One motion language for every small menu in the app:
// a short ease-in-out, fast enough to never feel laggy
// and gentle enough to never bounce. Every animated
// state change uses `.animation(.wtMenu, value: <the
// state that changed>)` — never the deprecated
// value-less `.animation()` — so motion triggers only
// on real changes.

extension Animation {
    /// The app's menu animation: ease-in-out, 0.25s.
    static var wtMenu: Animation { .easeInOut(duration: 0.25) }
}

// MARK: - Liquid Glass card surface
//
// Every card in the app renders on the iOS 26 Liquid Glass
// surface — the same material as the floating tab bar — via
// this one modifier, so the look stays identical everywhere.
// The REGULAR glass variant only: no added transparency and
// no tint, so cards stay essentially solid and text keeps its
// full contrast. (The Log tab is excluded on purpose: it
// keeps its plain console appearance.)

struct WTGlassCard: ViewModifier {
    var cornerRadius: CGFloat = 16
    /// Liquid Glass on/off (user order 2026-12-12: keep the
    /// current rendering, only add the turn-off toggle).
    /// Default ON = the exact surface below, unchanged.
    /// OFF = plain solid grouped-card background in the same
    /// shape, so layout/colors/readability stay and only the
    /// glass rendering goes away. @AppStorage in the one
    /// central modifier makes every card app-wide switch
    /// live, no restart, no call-site changes.
    @AppStorage("wt.liquidGlassEnabled") private var liquidGlassEnabled = true

    func body(content: Content) -> some View {
        if !liquidGlassEnabled {
            content.background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            // iOS 17–25: no Liquid Glass API — same shape, regular
            // material background instead so cards stay readable.
            content.background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        }
    }
}

extension View {
    /// Applies the shared Liquid Glass card surface with the
    /// given corner radius (the app's cards use 14 or 16; a
    /// radius of 999 renders a capsule).
    func wtGlassCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(WTGlassCard(cornerRadius: cornerRadius))
    }
}

// MARK: - Glowing card edge (all features, 2026-12-12)
//
// Every card/box keeps its glass surface and gains a neat
// light-blue glowing edge: layered light-blue gradient
// strokes (halo + core, no shadow — see lag fix below).
// Born on the Sandbox home; now the
// default on WTSectionCard so Tweaks-adjacent feature menus,
// Extra, Backup, Deploy, Community, App Data, Daemons /
// Thermal and every other section card match exactly, and
// custom cards opt in with `.wtGlowEdge(...)` directly
// (LogView's console card). Tasteful in light and dark mode
// — the stroke is a mid light blue at partial opacity, never
// a saturated neon.
//
// LAG FIX (2026-12-12, device report on build 0a404f94:
// "animasi after efek cahaya malah jadi lag"): NO shadow
// at all anymore. History: Sandbox original stacked TWO
// shadows (radius 8 + 16); the first cheapening kept ONE
// (radius 6 @ 0.30) and it still lagged. Why: `.shadow`
// here was applied to the whole card CONTENT (glass
// surface + every row), so Core Animation must render the
// card into an offscreen buffer, extract its alpha and
// blur it — per card (Sandbox home alone mounts 10
// WTSectionCards; ~390 call sites app-wide). That buffer
// cannot be reused while the card is animating: the
// scroll-reveal offset/opacity spring, the tab-switch
// crossfade and (Sandbox) the scroll-scale transform all
// invalidate it every frame, on top of each card's Liquid
// Glass backdrop pass. The glow look does not need it:
// two layered gradient STROKES — a wide faint halo stroke
// under the original bright 1.2pt core stroke — read as
// the same light-blue glowing edge, but a stroke is plain
// vector drawing composited with the card's layer: no
// offscreen buffer, no blur pass, nothing to re-rasterise
// per frame. No `.drawingGroup()` either — that would
// flatten the Liquid Glass backdrop and the text with it.

struct WTGlowEdge: ViewModifier {
    var cornerRadius: CGFloat = 16
    var enabled: Bool = true

    // SMOOTHNESS FIX (2026-12-12, user: "semenjak ada light
    // animasi ga smooth"): ONE static solid-color stroke.
    // The previous version stacked TWO LinearGradient strokes
    // (halo + core) in a ZStack overlay on every card; each
    // gradient stroke is its own layer that the compositor
    // re-rasters while the card's reveal/drop-in/crossfade
    // animates opacity+offset over the Liquid Glass backdrop.
    // A single solid stroke is plain vector drawing cached
    // with the card layer — the light-blue glowing edge stays
    // visible on every card, it just no longer costs a
    // gradient pass per card per animated frame. Trade-off:
    // the halo/gradient falloff is gone; the edge is a clean
    // uniform light-blue line (smoothness wins, per user).
    private static let edgeColor = Color(red: 0.40, green: 0.72, blue: 1.0).opacity(0.55)

    func body(content: Content) -> some View {
        if enabled {
            content.overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Self.edgeColor, lineWidth: 1.4)
                    .allowsHitTesting(false)
                    // The glow itself never animates: no
                    // inherited animation may re-raster it.
                    .transaction { $0.animation = nil }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Light-blue glowing edge (see WTGlowEdge above), for
    /// custom cards that don't go through WTSectionCard.
    func wtGlowEdge(cornerRadius: CGFloat = 16) -> some View {
        modifier(WTGlowEdge(cornerRadius: cornerRadius))
    }
}

// MARK: - Glass page scaffolding
//
// Since v3.8 every page shares the Tweaks page's construction:
// a ScrollView holding a vertical stack of free-standing glass
// cards over the grouped background, instead of List/Form
// section containers. A former List/Form section maps to one
// WTSectionCard: the section header becomes a small caption
// above the card (the "Sections" / "Menus" label style), the
// rows live inside the card, and the section footer becomes a
// caption below it.

// MARK: - Landscape tab-bar clearance (v8.0 fix round 4, item 18)
//
// Every scrolling page ends with a clear spacer so the last
// card can scroll above the floating tab bar. In portrait
// the existing spacers already clear it, so portrait keeps
// its exact values. In landscape (compact vertical size
// class) the viewport is short, the pill covers a much
// bigger share of it, and the home-indicator safe area
// stacks underneath the pill — so landscape needs a taller
// spacer: ~50pt pill + ~21pt home indicator + breathing
// room, taller still at Large Text, where the bar itself
// grows with the scaled labels. One helper so every page
// agrees on the number; each call site passes its own
// portrait value, so portrait never changes.

enum WTTabBarClearance {
    static func height(verticalSizeClass: UserInterfaceSizeClass?, dynamicTypeSize: DynamicTypeSize, portrait portraitHeight: CGFloat) -> CGFloat {
        guard verticalSizeClass == .compact else { return portraitHeight }
        return dynamicTypeSize.wtIsLargeText ? 112 : 96
    }
}

/// The scrolling page shell: a stack of section cards over the
/// system grouped background, with the Tweaks page's margins.
/// No logos in the background: plain grouped background only.
/// The flag theme lives in accent colors/gradients only —
/// no flag graphics anywhere in the UI.

/// Wraps page content in a GlassEffectContainer on iOS 26
/// (shared backdrop pass for many glass cards = the render
/// path Apple recommends for multiple glass effects);
/// identity on older iOS.
private struct WTGlassContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 8) { content() }
        } else {
            content()
        }
    }
}

private func wtGlassContainer<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
    WTGlassContainer(content: content)
}

struct WTGlassPage<Content: View>: View {
    @EnvironmentObject private var lang: WTLangStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Scroll-driven scale (v8.0 fix round 4, item 2): when
    /// true, the page content shrinks subtly as the user
    /// scrolls down and grows back as they scroll up
    /// (WTScrollScaleEffect in WTMotion.swift). DISABLED
    /// everywhere since the 2026-12-12 lag fix — Sandbox
    /// was the only opt-in and now passes false too,
    /// because a per-frame scale re-rasterises every glass
    /// card under it (see WTMotion.swift). Declared BEFORE
    /// `content` on
    /// purpose: the memberwise init lists properties in
    /// declaration order, and `content` must stay last so
    /// trailing-closure calls (`WTGlassPage { ... }`)
    /// keep compiling.
    var scrollScaleEffect: Bool = false
    /// Edge mascots REMOVED (fix round 10, item 3): the
    /// round-9 top/bottom eight-friend strips on every menu
    /// page are gone — the user said they are ugly at the
    /// edges of the boxes. No edgeMascots parameter anymore;
    /// pages render their cards only.

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
          // SMOOTHNESS FIX: one GlassEffectContainer for the
          // whole page stack (iOS 26) so the ~10-17 glass
          // cards share one backdrop pass instead of each
          // sampling independently. Spacing 8 < card gap 20,
          // so cards never merge/blend. iOS <26: plain stack.
          wtGlassContainer {
            VStack(alignment: .leading, spacing: 20) {
                content()

                // Bottom clearance so the last card is never
                // hidden behind the floating tab bar — taller
                // in landscape, where the short viewport
                // leaves the pill covering more of the page
                // (see WTTabBarClearance); portrait keeps its
                // exact values (24pt, 56pt at Large Text).
                Color.clear.frame(height: WTTabBarClearance.height(verticalSizeClass: verticalSizeClass, dynamicTypeSize: dynamicTypeSize, portrait: dynamicTypeSize.wtIsLargeText ? 56 : 24))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Item 2: the scroll-driven scale reads this
            // stack's frame in the scroll space below.
            // Render-only (`.visualEffect` + `.scaleEffect`),
            // so layout and scroll bounds never move.
            .wtScrollScaleEffect(enabled: scrollScaleEffect)
          }
        }
        .background(Color(.systemGroupedBackground))
        // Named scroll space for the scale effect above;
        // inert when the effect is off.
        .coordinateSpace(name: "wtGlassPageScroll")
    }
}

/// One page section as a glass card, with the section's header
/// as a caption above it and its footer as a caption below it.
/// Rows are padded inside the card; multi-row cards separate
/// their rows with Divider(), like the lists they replace.
struct WTSectionCard<Content: View>: View {
    var header: String? = nil
    /// Optional small accent icon shown before the header
    /// caption (v8.0 revamp) — the friendly, icon-forward
    /// section headers. Nil keeps the plain caption.
    var headerIcon: String? = nil
    var footer: String? = nil
    /// Light-blue glowing edge around the card itself.
    /// Default TRUE since 2026-12-12 (glow in all features):
    /// every section card in the app glows unless a call site
    /// explicitly passes glowEdge: false. Sandbox's explicit
    /// glowEdge: true sites are now redundant but harmless.
    /// The modifier (WTGlowEdge / wtGlowEdge()) lives above
    /// in this file — shadow-free layered-stroke version,
    /// see its MARK comment for the lag reasoning.
    var glowEdge: Bool = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                HStack(spacing: 5) {
                    if let headerIcon {
                        Image(systemName: headerIcon)
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(header)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Every button inside a section card inherits the
            // plain style: a default-style Button or Link on
            // the glass surface renders as a filled blue
            // capsule on iOS 26, which reads as decoration,
            // not as a row. A button that sets its own style
            // (.bordered, .borderedProminent) closer to itself
            // still wins — the environment value only reaches
            // buttons that don't declare one.
            .buttonStyle(.plain)
            .wtGlassCard(cornerRadius: 16)
            // Glow wraps the card surface only — never the
            // header caption above it or the footer below.
            .modifier(WTGlowEdge(cornerRadius: 16, enabled: glowEdge))

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Item 19: every section card reveals (offset −18,
        // opacity, short card spring) when it scrolls into
        // view — down or back up — and replays on page
        // entry. Default 0.08s behind the page hero, the
        // intro's first stagger step, so a page reads
        // hero-then-cards top to bottom. No blur, no
        // per-card GeometryReader (scroll performance —
        // see WTMotion.swift).
        .wtScrollReveal()
    }
}

// MARK: - Per-tab page header (v8.0 fix)
//
// The real layout redesign: every tab opens with a text
// header block — a small-caps kicker in the language-theme
// accent, a big bold title, and a one- or two-line subtitle
// — instead of the large navigation title plus a hero card.
// Built fresh on the v7.0 material (current fonts, accent
// color, no colored chips, no gradients); only the grouping
// is Library/Sileo-like. A mascot friend may peek from the
// header's trailing side (one character per tab, passed in
// by the tab). The subtitle should reuse an existing
// translated string where one fits, so the header adds no
// new translation keys.

struct WTPageHeader: View {
    var kicker: String
    var title: String
    var subtitle: String
    /// One mascot friend peeking from the header's trailing
    /// side. Nil keeps the header text-only. Fix round 9,
    /// item 8: the header's LEADING side shows the next
    /// friend in the rotation too (see leadingFriend), so
    /// the menu has mascots at both edges of its top.
    var friend: MascotFriendKind? = nil

    /// Mascot master switch (fix round 10, Task F): the header
    /// friend hides with the rest of the mascots when off.
    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    /// The friend at the header's leading side: the next
    /// kind after `friend` in the rotation, so the two
    /// sides never show the same character.
    private var leadingFriend: MascotFriendKind? {
        guard let friend else { return nil }
        let all = MascotFriendKind.allCases
        let idx = all.firstIndex(of: friend) ?? 0
        return all[(idx + 1) % all.count]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let leadingFriend, mascotsEnabled {
                MascotFriendView(kind: leadingFriend, size: 30)
                    .padding(.top, 4)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(kicker)
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.system(size: 34, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let friend, mascotsEnabled {
                MascotFriendView(kind: friend, size: 30)
                    .padding(.top, 4)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Item 19: the header is the page hero — it drops in
        // with the menu-switch gravity motion (fix round 9,
        // item 7: offset −28, opacity, blur 10 → 0, gravity
        // scale 0.96 → 1.0, `.introLiquid` spring) on every
        // appearance: tab switch, push, pop, cover dismiss.
        // Top only — never the whole page, never the scroll.
        .wtMenuTopDropIn()
    }
}

// MARK: - Manual restart guide
//
// Choosing "Restart Device" anywhere in the app (after Apply,
// after a Revert or Backup restore, after a footnote write)
// presents this guide: the app never restarts the device
// itself — iOS gives apps no way to do that — so the user
// restarts by hand. One shared copy, so every flow shows
// identical text.

enum ManualRestartGuide {
    static let title = "Restart Manually"
    static let message = "Restart manually: press Volume Up, then Volume Down, then hold the Side button until the Apple logo appears — or go to Settings > General > Shut Down, slide to power off, then turn the device back on."
}

struct RowIcon: View {
    let systemImage: String
    var color: Color = .accentColor

    var body: some View {
        Image(systemName: systemImage)
            // Scalable: .body is 17pt at default size and
            // grows with Dynamic Type, like the text it sits
            // beside. A fixed .system(size:) would not scale.
            .font(.body)
            .foregroundStyle(color)
            // minWidth, not a fixed width: at Large Text the
            // scaled icon needs more than 30pt, and a fixed
            // frame would clip it.
            .frame(minWidth: 30)
    }
}

// MARK: - Potential-supported color
//
// iOS 27.3 Beta 2 / Beta 3 / RC are labelled "Potential
// Supported" in a faded/pale green (2026-12-12) — softer than
// the full-support green, clearly not the orange partial
// label. Adaptive so it stays readable on the light card in
// light mode and pale (not neon) in dark mode. On the dark
// Sandbox banner gradient the slide uses its own fixed pale
// green instead, since this adaptive color would resolve to
// the darker light-mode value there.

extension Color {
    static var wtPotentialSupported: Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.62, green: 0.88, blue: 0.66, alpha: 1)
                : UIColor(red: 0.30, green: 0.62, blue: 0.38, alpha: 1)
        })
    }
}

// MARK: - Supported releases table
//
// Renders SupportInfo.supportedReleases with the four columns
// (Version / Build / Notes / Release Date) as plain list rows.
// Used in License & Credits and on the unsupported screen.

struct SupportedReleaseRow: View {
    @EnvironmentObject private var wtLang: WTLangStore
    let release: SupportedRelease

    // iOS 27.3 Beta 2 / Beta 3 / RC (24C5049d, 24C5049f, 24C5058a,
    // 24C65): worse_query is patched from beta 2 and there is NO
    // Airlift on these builds, but the WorkFile App Data method
    // can work here — so since 2026-12-12 these rows are labelled
    // "Potential Supported" in faded green (partial restore runs,
    // App Data may work) instead of the orange partial label.
    // Every other partial row (iOS 17/18/26) really is "Only App
    // Data & Airlift" and keeps the old key and orange, untouched.
    private var partialSupportLabelKey: String {
        release.isPotentialSupported
            ? "Potential Supported — Partial Restore, App Data May Work"
            : "Partially Supported — Only App Data & Airlift"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(release.version)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(release.build)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text("\(release.notes) • \(release.releaseDate)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if release.partial {
                Text(wtLang.tr(partialSupportLabelKey))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(release.isPotentialSupported ? Color.wtPotentialSupported : Color.orange)
            }
        }
        .padding(.vertical, 2)
    }
}
