import SwiftUI

// MARK: - Get Subscriptions (Plus / Pro)
//
// The subscription sheet: Plus (Rp 5.000) and Pro
// (Rp 10.000) cards, manual payment via QRIS, Adnan
// verifying the payment photo himself (max 1x24 jam).
//
// Round 2 (2026-12-11): there is NO Google Sign-In and NO
// redeem-code field in the app anymore — login force-closed
// on device. The flow is APP -> WEB -> APP: the Plus / Pro
// cards open the subscription website in Safari
// (https://worktweaks-subscription.vercel.app?tier=...),
// the user signs in with Google there, and the website
// sends them back with a worktweaks://subscribe?... deep
// link that verifies the code (spec v2,
// WSSubscription.swift) and unlocks the tier. A valid code
// activates its tier in UserDefaults
// ("wt.subscriptionTier"), so it survives restarts. The
// app never takes payment itself and holds no account.
//
// Opened from the Sandbox "Get Subscriptions" pill, from
// the subscription intro's "View the subscription intro
// again" button, and from paywalls (paywall: true shows
// the "you've used your free uses" line at the top;
// paywallMessageKey overrides that line, e.g. for a spent
// Thermal / Dynamic Island free use).
//
// Perk strings use the EXACT same English keys as the
// subscription intro screen (SubscriptionIntroView.swift),
// so the two screens never drift. All UI strings go
// through wtLang.tr (English is the fallback in languages
// without a translation yet — no WTLang files are touched
// here).

struct GetSubscriptionsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Environment(\.dismiss) private var dismiss

    /// Active tier, observed so the sheet flips to the
    /// subscribed state the moment a deep-link code redeems.
    @AppStorage("wt.subscriptionTier") private var tierRaw = ""

    /// True when opened from a paywall.
    var paywall: Bool = false

    /// Optional paywall message key, set by callers that open this
    /// sheet for a spent Thermal / Dynamic Island free use. When set,
    /// the banner shows it instead of the Airlift line.
    var paywallMessageKey: String? = nil

    @State private var showSubscriptionIntro = false

    /// The exact WhatsApp / Telegram links Adnan gave —
    /// never altered.
    private let whatsAppURL = URL(string: "https://wa.me/message/BXRJINLRDEXDI1")!
    private let telegramURL = URL(string: "https://t.me/adnan120hzz")!

    private var tier: SubscriptionTier {
        SubscriptionTier(rawValue: tierRaw) ?? .none
    }

    /// The Plus perks — the EXACT English keys used by the
    /// subscription intro screen. Do not reword them here.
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
    /// subscription intro screen. Do not reword them here.
    private var proPerks: [String] {
        [
            "Unlimited Deploy Package via Airlift",
            "Unlimited Deploy Package via normal",
            "Unlimited Disable Thermal",
            "Unlimited iOS 18 Icon",
            "Pro-only repo — 50 Deploy packages",
        ]
    }

    private var steps: [String] {
        [
            "1. Chat Adnan on WhatsApp or Telegram.",
            "2. Pay via QRIS (or ask him for another payment method).",
            "3. He verifies your payment and sends you a code (max 1x24 hours).",
            "4. Tap Get Plus or Get Pro below — the website signs you in with the Gmail you paid with, then sends you back here with your plan activated.",
        ]
    }

    var body: some View {
        NavigationStack {
            WTGlassPage {
                if paywall && (tier == .none || paywallMessageKey != nil) {
                    WTSectionCard {
                        Text(wtLang.tr(paywallMessageKey ?? "You've used your 2 free Deploy via Airlift uses — get a subscription to keep deploying."))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                // MARK: Current status
                WTSectionCard(header: wtLang.tr("Your subscription")) {
                    VStack(alignment: .leading, spacing: 8) {
                        if tier == .none {
                            Label(wtLang.tr("You are not subscribed yet."), systemImage: "person.crop.circle.badge.questionmark")
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Label(wtLang.tr("%@ active — thank you!", tier.displayName), systemImage: "checkmark.seal.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                                .fixedSize(horizontal: false, vertical: true)
                            if let bound = SubscriptionStore.boundEmail {
                                Text(wtLang.tr("Code bound to %@", bound))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let left = SubscriptionStore.airliftUsesLeft {
                                Text(wtLang.tr("Airlift deploys left: %d", left))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button(wtLang.tr("View the subscription intro again")) {
                            SoundEffects.playTap()
                            showSubscriptionIntro = true
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .font(.subheadline)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                // MARK: Plus card
                planCard(
                    tier: .plus,
                    name: "Plus",
                    price: "Rp 5.000",
                    usdNote: "≈ $0.27",
                    perks: plusPerks,
                    isActive: tier == .plus,
                    ctaKey: "Get Plus"
                )

                // MARK: Pro card
                planCard(
                    tier: .pro,
                    name: "Pro",
                    price: "Rp 10.000",
                    usdNote: "≈ $0.54",
                    perks: proPerks,
                    isActive: tier == .pro,
                    ctaKey: "Get Pro"
                )

                // MARK: Payment
                WTSectionCard(header: wtLang.tr("Payment")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("Payment is manual via QRIS — Indonesia's national QR payment, also accepted in Thailand, Malaysia, Singapore, Japan, South Korea, and China."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("Adnan verifies your payment himself — max 1x24 hours — then sends you 1 code."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("Outside those countries, contact Adnan on WhatsApp or Telegram to arrange payment."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("The US dollar price is approximate — 1 USD ≈ Rp 18,360 (December 2026)."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                // MARK: How it works
                WTSectionCard(header: wtLang.tr("How it works")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                            Text(wtLang.tr(step))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                // MARK: Already paid?
                WTSectionCard(header: wtLang.tr("Already paid?")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("Send your transfer proof and sender name to Adnan — he will send your code."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 16) {
                            Link(wtLang.tr("Telegram"), destination: telegramURL)
                            Link(wtLang.tr("WhatsApp"), destination: whatsAppURL)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                // MARK: Not Work? Chat here
                WTSectionCard(header: wtLang.tr("Not Work? Chat here")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("If the code does not work, or payment is stuck, chat Adnan — send your Gmail and transfer proof."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 16) {
                            Link(wtLang.tr("Telegram"), destination: telegramURL)
                            Link(wtLang.tr("WhatsApp"), destination: whatsAppURL)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                Link(destination: whatsAppURL) {
                    Label(wtLang.tr("Chat on WhatsApp"), systemImage: "message.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .navigationTitle(wtLang.tr("Get Subscriptions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(wtLang.tr("Done")) { dismiss() }
                }
            }
            .sheet(isPresented: $showSubscriptionIntro) {
                SubscriptionIntroView { showSubscriptionIntro = false }
            }
        }
    }

    // MARK: - Plan card

    /// Opens the subscription website in Safari, pre-picked
    /// to this tier (APP -> WEB -> APP, round 2). The web
    /// signs the user in with Google and sends them back
    /// with a worktweaks://subscribe deep link.
    private func openSubscriptionWebsite(tier: SubscriptionTier) {
        let urlString = "\(SubscriptionDeepLinkHandler.webBaseURL)?tier=\(tier.codeValue)"
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }

    private func planCard(tier: SubscriptionTier, name: String, price: String, usdNote: String, perks: [String], isActive: Bool, ctaKey: String) -> some View {
        WTSectionCard(header: wtLang.tr(name)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(price)
                        .font(.title2.weight(.bold))
                    Text(usdNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if isActive {
                        Label(wtLang.tr("Active"), systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                ForEach(perks, id: \.self) { perk in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.top, 3)
                        Text(wtLang.tr(perk))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button {
                    SoundEffects.playTap()
                    openSubscriptionWebsite(tier: tier)
                } label: {
                    Text(wtLang.tr(ctaKey))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
