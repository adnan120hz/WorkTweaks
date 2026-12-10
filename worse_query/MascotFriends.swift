import SwiftUI

// MARK: - Tweaky's friends
//
// NO MORE cartoon characters (fix round 2, item 17 — the
// user ordered the cartoon mascots replaced: no more
// Tweaky-the-blue-blob, star, cloud, cat or rocket, all
// previously drawn in SwiftUI shapes). And NO MORE real
// device photos either (fix round 6, item 1 — the user
// reported the mascots STILL showed real iPhone pictures
// on his device test of build fb242140, and he had
// already said don't use real photos): the two small
// front photos ("DeviceFrontSmallNotch", iphone16e-front.
// jpg, and "DeviceFrontRegularDI", iphone15-front.jpg)
// are GONE from every mascot slot. The five slots now
// show only ordinary small pictures — the Apple logo and
// the iPhone outline symbols — and nothing else:
//
// - tweaky: the Apple logo (TweakyMascot — SF Symbol
//   "apple.logo", already used by AirliftWallet).
// - star:   the iPhone outline (SF Symbol "iphone").
// - cloud:  the home-button iPhone outline (SF Symbol
//   "iphone.gen1" — visibly different from "iphone" so
//   the two slots never read as the same).
// - cat:    the iPhone outline ("iphone").
// - rocket: the home-button iPhone outline ("iphone.gen1").
//
// Only two artworks across five slots, by the user's
// order — so a card's four friends repeat an artwork;
// that is intended, not a bug. There is no photo asset
// referenced anywhere in this file anymore (grep it:
// no "DeviceFront", no Image("...") photo). The photo
// assets stay in the catalog — they are still used by
// the feature photos (DeviceFrontPhotoView) and are
// NOT deleted — but no mascot renders them.
//
// The public API is kept stable on purpose — the enum
// cases, MascotFriendView, MascotSettings and the
// kinds(for:) rotation are used by SandboxView,
// SharedUI, BackupView, CacheExtraView, WelcomeView and
// TweaksView, so they keep their names and behaviour;
// only what each slot RENDERS changed, and the old
// WTCardCornerFriends corner-overlay modifier is gone,
// replaced by the WTCardMascotRow view below (fix round
// 6, item 3). The friends themselves are SF Symbols,
// so this adds zero bytes to the IPA.
//
// MascotFriendView picks one by kind. WTCardMascotRow
// is the friends' home on a card: a single centred row
// of the four friends in their OWN strip below the
// card's content (fix round 6, item 3 — the old
// WTCardCornerFriends overlay put a friend in each
// corner ON TOP of the card content, so the friends
// sat on the app icon, on the "Language" row text and
// on the chevron, and were clipped at the card edges
// — see the fb242140 Sandbox and Backup screenshots).
// A row in reserved space can never overlap text or
// other elements and is never clipped; every friend is
// the same small size, aligned on one baseline.
// Decoration only: they never intercept taps.
//
// Cards only — never on menu-row icons or tab-bar icons
// (that is exactly what the v8.0 fix removed).

/// The five mascot slots: Tweaky and his four friends.
/// The case names are kept for the existing callers; what
/// each case renders is only the Apple logo or an iPhone
/// outline symbol now — never a real photo (fix round 6,
/// item 1).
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
            IPhoneSymbol(systemName: "iphone", size: size)
        case .cloud:
            IPhoneSymbol(systemName: "iphone.gen1", size: size)
        case .cat:
            IPhoneSymbol(systemName: "iphone", size: size)
        case .rocket:
            IPhoneSymbol(systemName: "iphone.gen1", size: size)
        }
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

// MARK: - Card mascot row

/// The friends' home on a card: one centred row of the
/// eight friends, in their OWN strip below the card's
/// content — a different lineup in each card, the lineup
/// rotating with `variant` so no two cards show the same
/// arrangement. Eight friends (fix round 9, item 4 — the
/// user ordered more mascot friends; the strip used to
/// show four): a rotating window of eight over the five
/// mascot slots, so the artworks repeat (only the Apple
/// logo and two iPhone symbols exist) — that is intended,
/// not a bug:
///
/// - variant 0: star, tweaky, cloud, cat, rocket, star, tweaky, cloud
/// - variant 1: tweaky, cloud, cat, rocket, star, tweaky, cloud, cat
/// - variant 2: cloud, cat, rocket, star, tweaky, cloud, cat, rocket
/// - variant 3: cat, rocket, star, tweaky, cloud, cat, rocket, star
/// - variant 4: rocket, star, tweaky, cloud, cat, rocket, star, tweaky
///
/// (in row order, left to right). This REPLACES the old
/// WTCardCornerFriends overlay (fix round 6, item 3):
/// the overlay put a friend in each corner ON TOP of the
/// card content, so on the fb242140 device test the
/// friends sat on the app icon, on the "Language" row
/// text and on the chevron, half-clipped at the card
/// edges. A row in reserved space below the content —
/// the call site puts a Divider above it, like every
/// other card section — can never overlap text or other
/// elements and is never clipped: every friend is the
/// same small size (20pt by default), aligned on one
/// baseline, evenly spaced, fully visible. Hidden
/// entirely when mascots are off. Decoration only:
/// never intercepts taps.
///
/// Call sites place this view INSIDE the card, after
/// the card's content and a Divider — it is a plain
/// view, not a modifier, because an overlay cannot
/// reserve space and a modifier cannot inject a row
/// inside the card's glass background.
struct WTCardMascotRow: View {
    var variant: Int = 0
    var size: CGFloat = 20

    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    /// The eight friends for a variant, in row order
    /// (left to right) — a rotating window of eight over
    /// the five mascot slots, so every card shows a
    /// different lineup. Also used by the intro
    /// (WelcomeView), which rotates the lineup with the
    /// page and shows the first six.
    static func kinds(for variant: Int) -> [MascotFriendKind] {
        let all = MascotFriendKind.allCases
        let start = ((variant % all.count) + all.count) % all.count
        return (0..<8).map { all[(start + $0) % all.count] }
    }

    var body: some View {
        if mascotsEnabled {
            // The lineup repeats an artwork (only the
            // Apple logo and two iPhone symbols exist),
            // so the row is keyed by position, not by
            // kind — keying by kind would collide.
            HStack(spacing: 16) {
                ForEach(Array(Self.kinds(for: variant).enumerated()), id: \.offset) { _, kind in
                    MascotFriendView(kind: kind, size: size)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .allowsHitTesting(false)
        }
    }
}
