import SwiftUI

// MARK: - Tweaky's friends
//
// NO MORE cartoon characters (fix round 2, item 17 — the
// user ordered the cartoon mascots replaced: no more
// Tweaky-the-blue-blob, star, cloud, cat or rocket, all
// previously drawn in SwiftUI shapes). The five mascot
// slots now show real Apple / iPhone artwork, and nothing
// else — no image is drawn or guessed:
//
// - tweaky: the Apple logo (TweakyMascot — SF Symbol
//   "apple.logo", already used by AirliftWallet).
// - star:   a cute SMALL iPhone front photo — the bundled
//   small-notch photo ("DeviceFrontSmallNotch",
//   iphone16e-front.jpg), shown small.
// - cloud:  a cute SMALL iPhone front photo — the bundled
//   regular-Dynamic-Island photo ("DeviceFrontRegularDI",
//   iphone15-front.jpg), shown small.
// - cat:    real iPhone SF Symbol artwork ("iphone").
// - rocket: real iPhone SF Symbol artwork ("iphone.gen1",
//   the home-button iPhone — visibly different from
//   "iphone" so the two slots never read as the same).
//
// The public API is unchanged on purpose — the enum cases,
// MascotFriendView, MascotSettings, WTCardCornerFriends
// and wtCardCornerFriends are used by SandboxView,
// SharedUI, BackupView, CacheExtraView, WelcomeView and
// TweaksView, so they keep their names and behaviour; only
// what each slot RENDERS changed. The photos are the
// already-bundled DeviceFront imagesets, so this adds zero
// bytes to the IPA. The photos keep a thin border so their
// white background reads on light cards.
//
// MascotFriendView picks one by kind. WTCardCornerFriends
// decorates a card's empty corners — a different artwork
// in each corner, the lineup rotating with `variant` so no
// two cards show the same arrangement. The artworks sit
// FULLY INSIDE the card, inset from the edges with padding
// (fix round 4, item 17): the old layout pushed them about
// half outside the card with negative offsets, so the card
// edge — or the neighbouring view — clipped them and the
// small iPhone photos were unreadable. Decoration only:
// they never intercept taps.
//
// Cards only — never on menu-row icons or tab-bar icons
// (that is exactly what the v8.0 fix removed).

/// The five mascot slots: Tweaky and his four friends.
/// The case names are kept for the existing callers; what
/// each case renders is real Apple / iPhone artwork now.
enum MascotFriendKind: CaseIterable {
    case tweaky, star, cloud, cat, rocket
}

/// Master mascot switch (wt.mascotsEnabled, off by default) —
/// the Sandbox tab toggle next to Sound Effects (fix round 10,
/// Task F). Views read it through @AppStorage so toggling
/// re-renders them; the getter is for non-view code.
enum MascotSettings {
    static let enabledKey = "wt.mascotsEnabled"
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? false
    }
}

/// One mascot slot, rendered at the given size.
struct MascotFriendView: View {
    var kind: MascotFriendKind
    var size: CGFloat = 24

    var body: some View {
        switch kind {
        case .tweaky:
            TweakyMascot(size: size)
        case .star:
            SmallIPhonePhoto(assetName: "DeviceFrontSmallNotch", size: size)
        case .cloud:
            SmallIPhonePhoto(assetName: "DeviceFrontRegularDI", size: size)
        case .cat:
            IPhoneSymbol(systemName: "iphone", size: size)
        case .rocket:
            IPhoneSymbol(systemName: "iphone.gen1", size: size)
        }
    }
}

/// A bundled iPhone front photo, shown small: the photo is
/// portrait, so in a square `size` frame it renders
/// `size` tall and narrower — a cute small iPhone picture.
/// A thin border keeps its white background visible on
/// light cards. Falls back to the iPhone SF Symbol if the
/// asset is ever absent (never a drawn replacement).
private struct SmallIPhonePhoto: View {
    var assetName: String
    var size: CGFloat = 24

    var body: some View {
        Group {
            if UIImage(named: assetName) != nil {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.secondary.opacity(0.35), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "iphone")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A real iPhone SF Symbol, sized to the mascot slot.
private struct IPhoneSymbol: View {
    var systemName: String
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: systemName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(.primary)
            .accessibilityHidden(true)
    }
}

// MARK: - Card-corner friends

/// Decorates a card's four corners with the mascots: the
/// Apple logo, the two small iPhone photos and the two
/// iPhone symbols — a different artwork in each corner.
/// `variant` rotates the lineup through the five slots, so
/// each card shows a different arrangement:
///
/// - variant 0: star, tweaky, cloud, cat
/// - variant 1: tweaky, cloud, cat, rocket
/// - variant 2: cloud, cat, rocket, star
/// - variant 3: cat, rocket, star, tweaky
/// - variant 4: rocket, star, tweaky, cloud
///
/// (corners in top-leading / top-trailing / bottom-leading /
/// bottom-trailing order). The artworks sit FULLY INSIDE
/// the card, inset from each edge by the corner padding, so
/// nothing is cut off at the card edge and no mascot floats
/// half outside the card (fix round 4, item 17 — the old
/// negative offsets pushed them half outside, where the
/// card edge clipped them). Small (24pt by default) and
/// never intercepting taps.
struct WTCardCornerFriends: ViewModifier {
    var variant: Int = 0
    var size: CGFloat = 24

    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    /// The four artworks for a variant, in corner order
    /// (top-leading, top-trailing, bottom-leading,
    /// bottom-trailing) — a rotating window over the five
    /// mascot slots, so every corner shows different artwork.
    static func kinds(for variant: Int) -> [MascotFriendKind] {
        let all = MascotFriendKind.allCases
        let start = ((variant % all.count) + all.count) % all.count
        return (0..<4).map { all[(start + $0) % all.count] }
    }

    func body(content: Content) -> some View {
        // Group (a @ViewBuilder) so the two branches may return
        // different view types; a bare if/else cannot.
        Group {
            if mascotsEnabled {
                let kinds = Self.kinds(for: variant)
                // Each mascot is inset from the card edges by
                // cornerPadding on both axes: the overlay
                // child's padded frame aligns to the card
                // corner, so the artwork itself renders fully
                // inside the card — never half outside the
                // edge, never clipped by the card or its
                // neighbours. (Fix round 4, item 17: the old
                // .offset(x: ±10, y: ±12) pushed every mascot
                // half outside the card, where it was cut off
                // — see the Cache Extra screenshot, where the
                // Apple logo and the small iPhone photos are
                // sliced at the Add Key card's edges.)
                let cornerPadding: CGFloat = 8
                content
                    .overlay(alignment: .topLeading) {
                        MascotFriendView(kind: kinds[0], size: size)
                            .padding(cornerPadding)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .topTrailing) {
                        MascotFriendView(kind: kinds[1], size: size)
                            .padding(cornerPadding)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottomLeading) {
                        MascotFriendView(kind: kinds[2], size: size)
                            .padding(cornerPadding)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        MascotFriendView(kind: kinds[3], size: size)
                            .padding(cornerPadding)
                            .allowsHitTesting(false)
                    }
            } else {
                content
            }
        }
    }
}

extension View {
    /// Fills a card's empty corners with the Apple logo,
    /// small iPhone photos and iPhone symbols — different
    /// artwork in each corner, the lineup rotating with
    /// `variant`. Cards only: never on menu-row icons or
    /// tab-bar icons.
    func wtCardCornerFriends(variant: Int = 0, size: CGFloat = 24) -> some View {
        modifier(WTCardCornerFriends(variant: variant, size: size))
    }
}
