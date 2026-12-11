import SwiftUI

// MARK: - Subscription intro (last onboarding step)
//
// The final intro screen, shown AFTER the Welcome pages and
// the setup gating (IntroView phase 3), exactly once per
// install: IntroView only runs while wt.welcomeV2Seen is
// false, and finishing this screen (the "Later" button)
// sets wt.subscriptionIntroSeen AND completes the intro,
// so the whole sequence never re-runs — unless the app is
// deleted and reinstalled, which wipes the defaults.
//
// The screen never traps the user:
//   • "Later" skips it and opens the app.
//   • Tapping a Plus / Pro card opens the subscription
//     WEBSITE in Safari (round 2, 2026-12-11 — APP ->
//     WEB -> APP): the user pays and signs in with Google
//     on the web, and the web sends them back to the app
//     with a worktweaks://subscribe?... deep link that
//     unlocks the tier (WSSubscription.swift). Tapping a
//     card never opens an in-app sheet anymore, and there
//     is no Google login in the app at all.
//   • If the app is killed mid-screen, the intro simply
//     restarts from the Welcome pages next launch (the
//     same as quitting mid-gating).
//
// Reusable on purpose: this view is standalone — the
// subscription worker can present it again later from Get
// Subscriptions with one sheet line, e.g.
//     .sheet(isPresented: $showSubscriptionIntro) {
//         SubscriptionIntroView { showSubscriptionIntro = false }
//     }
// (GetSubscriptionsView.swift itself is owned by that
// worker, so the re-open wiring lives there, not here.)
// onFinish only means "done with this screen"; the caller
// decides what "done" persists.
//
// NO Google Sign-In here — login happens on the
// subscription website (round 2). NO thermal / backup /
// aircard code is touched: tapping a card only opens
// Safari to the subscription website.
//
// Headline wording is the user's, kept exactly as written:
// "Do you Want Subscriptions And Get All Feature Without
// limit?" — including the capital W and the missing "s".
// Perk strings use the EXACT same English keys as the Get
// Subscriptions screen, so the two screens never drift.
// All UI strings go through wtLang.tr (English is the
// fallback in languages without a translation yet — no
// WTLang files are touched here).
//
// DESIGN: smooth party intro — gaussian-blurred glow behind
// the headline, plan cards on .ultraThinMaterial, and LOTS
// of tilted party emojis (🥳 🎉 🎊 ✨) scattered with
// rotations, gently swaying, in the Welcome 🥳🥳 style.

struct SubscriptionIntroView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Called when the user taps "Later" — the caller marks
    /// the intro seen and opens the app. Never called by a
    /// plan-card tap (that only opens the website in Safari).
    var onFinish: () -> Void

    private enum Tier {
        case plus, pro

        /// ?tier= value for the subscription website.
        var webValue: String {
            switch self {
            case .plus: return "plus"
            case .pro: return "pro"
            }
        }
    }

    @State private var appeared = false
    @State private var sway = false
    @State private var selectedTier: Tier? = nil

    /// Opens the subscription website in Safari, pre-picked
    /// to this tier (APP -> WEB -> APP, round 2). The web
    /// sends the user back with a worktweaks://subscribe
    /// deep link that unlocks the tier.
    private func openSubscriptionWebsite(tier: Tier) {
        let urlString = "\(SubscriptionDeepLinkHandler.webBaseURL)?tier=\(tier.webValue)"
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }

    /// The Plus perks — the EXACT English keys used by the
    /// Get Subscriptions screen. Do not reword them here.
    private var plusPerks: [String] {
        [
            "10× Deploy Package via Airlift",
            "20× Deploy Package via normal",
            "3× Disable Thermal",
            "3× iOS 18 Icon",
            "Plus-only repo — 28 Deploy packages",
        ]
    }

    /// The Pro perks — the EXACT English keys used by the
    /// Get Subscriptions screen. Do not reword them here.
    private var proPerks: [String] {
        [
            "Unlimited Deploy Package via Airlift",
            "Unlimited Deploy Package via normal",
            "Unlimited Disable Thermal",
            "Unlimited iOS 18 Icon",
            "Pro-only repo — 50 Deploy packages",
        ]
    }

    /// One scattered party emoji: tilted, sized, and gently
    /// swaying around its tilt so the screen feels alive.
    private func partyEmoji(_ emoji: String, size: CGFloat, tilt: Double, delay: Double) -> some View {
        Text(emoji)
            .font(.system(size: size))
            .rotationEffect(.degrees(tilt + (sway ? 7 : -7)))
            .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: sway)
            .introLiquidDrop(isActive: appeared, delay: delay)
            .allowsHitTesting(false)
    }

    var body: some View {
        WTGlassPage {
            VStack(alignment: .leading, spacing: 20) {
                // Party scatter above the headline — tilted
                // emojis spread across the top, swaying.
                HStack(spacing: 18) {
                    partyEmoji("🥳", size: 34, tilt: -18, delay: 0)
                    partyEmoji("🎉", size: 26, tilt: 14, delay: 0.05)
                    Spacer()
                    partyEmoji("✨", size: 24, tilt: -10, delay: 0.1)
                    partyEmoji("🎊", size: 30, tilt: 20, delay: 0.15)
                    Spacer()
                    partyEmoji("🥳", size: 28, tilt: -14, delay: 0.2)
                }
                .padding(.horizontal, 4)

                // Headline — the user's wording, exactly as
                // written — over a gaussian-blurred glow.
                VStack(alignment: .leading, spacing: 8) {
                    Text("WORKTWEAKS • SUBSCRIPTIONS")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(wtLang.theme.accent)
                    Text(wtLang.tr("Do you Want Subscriptions And Get All Feature Without limit?"))
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("Plus and Pro unlock everything — pick a plan, or skip for now."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .background {
                    // Gaussian-blurred glow: two soft color
                    // blobs behind the headline, blurred out
                    // so only a smooth haze shows through.
                    ZStack {
                        Circle()
                            .fill(Color.yellow.opacity(0.45))
                            .frame(width: 180, height: 180)
                            .blur(radius: 60)
                            .offset(x: -60, y: -30)
                        Circle()
                            .fill(wtLang.theme.accent.opacity(0.35))
                            .frame(width: 160, height: 160)
                            .blur(radius: 60)
                            .offset(x: 110, y: 40)
                    }
                    .allowsHitTesting(false)
                }
                .introLiquidDrop(isActive: appeared, delay: 0.08)

                // A tilted party pair tucked under the headline.
                HStack(spacing: 14) {
                    partyEmoji("🎉", size: 22, tilt: -22, delay: 0.16)
                    partyEmoji("🥳", size: 26, tilt: 16, delay: 0.22)
                    partyEmoji("🎊", size: 22, tilt: -12, delay: 0.28)
                    Spacer()
                    partyEmoji("✨", size: 20, tilt: 18, delay: 0.34)
                    partyEmoji("🥳", size: 24, tilt: -20, delay: 0.4)
                }
                .padding(.horizontal, 6)

                planCard(
                    tier: .plus,
                    emoji: "💎",
                    emojiTilt: -16,
                    name: "Plus",
                    price: "Rp 5.000",
                    priceColor: wtLang.theme.accent,
                    perks: plusPerks,
                    accent: wtLang.theme.accent,
                    delay: 0.16
                )

                planCard(
                    tier: .pro,
                    emoji: "👑",
                    emojiTilt: 14,
                    name: "Pro",
                    price: "Rp 10.000",
                    priceColor: .primary,
                    perks: proPerks,
                    accent: .yellow,
                    delay: 0.24
                )

                // Party scatter between the cards and Later.
                HStack(spacing: 16) {
                    Spacer()
                    partyEmoji("🎊", size: 22, tilt: 18, delay: 0.32)
                    partyEmoji("🥳", size: 26, tilt: -16, delay: 0.38)
                    partyEmoji("🎉", size: 22, tilt: 12, delay: 0.44)
                    Spacer()
                }

                Text(wtLang.tr("Tap a plan to open the subscription website."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .introLiquidDrop(isActive: appeared, delay: 0.4)

                Button {
                    SoundEffects.playTap()
                    onFinish()
                } label: {
                    Text(wtLang.tr("Later"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .introLiquidDrop(isActive: appeared, delay: 0.48)

                Text(wtLang.tr("You can open this again anytime from Get Subscriptions."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .introLiquidDrop(isActive: appeared, delay: 0.54)
            }
        }
        .onAppear {
            withAnimation(.introLiquid) { appeared = true }
            sway = true
        }
    }

    // MARK: - Plan card
    //
    // The whole card is one button: tapping it opens the
    // subscription website in Safari (round 2 — APP ->
    // WEB -> APP). The card surface is .ultraThinMaterial
    // (gaussian-blur glass) with a tinted border — gold for
    // Pro, the language accent for Plus — and a tilted party
    // emoji beside the plan name. The tapped card keeps a
    // stronger border until the user leaves the screen, so
    // they see which plan they picked.

    private func planCard(
        tier: Tier,
        emoji: String,
        emojiTilt: Double,
        name: String,
        price: String,
        priceColor: Color,
        perks: [String],
        accent: Color,
        delay: Double
    ) -> some View {
        Button {
            SoundEffects.playTap()
            selectedTier = tier
            openSubscriptionWebsite(tier: tier)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(emoji)
                        .font(.system(size: 30))
                        .rotationEffect(.degrees(emojiTilt))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.primary)
                        // The price stays exactly "Rp 5.000" /
                        // "Rp 10.000" in every language — a
                        // number, not a translated sentence.
                        Text(price)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(priceColor)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(perks, id: \.self) { perk in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.subheadline)
                            Text(wtLang.tr(perk))
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        selectedTier == tier ? accent : accent.opacity(0.45),
                        lineWidth: selectedTier == tier ? 2.5 : 1.5
                    )
            )
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .introLiquidDrop(isActive: appeared, delay: delay)
        .accessibilityLabel("\(name) — \(price)")
    }
}
