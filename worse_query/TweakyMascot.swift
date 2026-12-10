import SwiftUI

// MARK: - Tweaky, the WorkTweaks mascot
//
// Tweaky is NO LONGER a cartoon character (fix round 2,
// item 17 — the user ordered the cartoon mascots replaced).
// Tweaky is now the Apple logo: the SF Symbol "apple.logo"
// — real Apple artwork, already used elsewhere in the app
// (AirliftWallet's .appleCard case). There is no Apple-logo
// image asset in the bundle (the old logo watermark was
// removed), so the system symbol is the artwork; nothing
// is drawn or guessed.
//
// The view is sized by `size` (the body is square now —
// the old 1.24x height was room for the cartoon antenna).
// The logo uses .primary so it reads in light and dark
// mode. Decoration only: hidden from VoiceOver.

struct TweakyMascot: View {
    /// Logo size in points. The onboarding corners use 30;
    /// the Tweaks tab uses 64.
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: "apple.logo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(.primary)
            .accessibilityHidden(true)
    }
}
