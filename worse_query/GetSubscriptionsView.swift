import SwiftUI

// MARK: - Get Subscriptions (v8.0 Premium)
//
// The Premium sheet: what Premium unlocks, the Rp 5,000
// price (≈ $0.27), manual payment via QRIS, the 4-step
// WhatsApp flow, and the redeem-code field. Opened from the
// Sandbox "Get Subscriptions" row and from the Airlift
// paywall (when the 2 free Deploy-via-Airlift uses are spent
// — paywall: true shows the "you've used your 2 free uses"
// line at the top).
//
// Payment is MANUAL: the user chats Adnan on WhatsApp, pays
// via QRIS, and gets a redeem code back. The app never takes
// payment itself and holds no account. Redeem codes are
// verified offline (PremiumRedeem.swift, HMAC-SHA256 spec
// v1); a valid code unlocks Premium in UserDefaults
// (wt.premiumUnlocked), so it survives restarts.

struct GetSubscriptionsView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Environment(\.dismiss) private var dismiss

    /// Premium state, observed so the sheet flips to the
    /// unlocked state the moment a code redeems.
    @AppStorage("wt.premiumUnlocked") private var isPremium = false

    /// True when opened from the Airlift paywall.
    var paywall: Bool = false

    /// Optional paywall message key, set by callers that open this
    /// sheet for a spent Thermal / Dynamic Island free use. When set,
    /// the banner shows it instead of the Airlift line.
    var paywallMessageKey: String? = nil

    @State private var code = ""
    @State private var showInvalid = false

    /// The exact WhatsApp link Adnan gave — never altered.
    private let whatsAppURL = URL(string: "https://wa.me/message/BXRJINLRDEXDI1")!

    private var steps: [String] {
        [
            "1. Chat Adnan on WhatsApp.",
            "2. Pay Rp 5,000 via QRIS.",
            "3. He sends you a redeem code.",
            "4. Enter the code below to unlock Premium.",
        ]
    }

    var body: some View {
        NavigationStack {
            WTGlassPage {
                if paywall && !isPremium {
                    WTSectionCard {
                        Text(wtLang.tr(paywallMessageKey ?? "You've used your 2 free Deploy via Airlift uses — get Premium to keep deploying."))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }

                WTSectionCard(header: wtLang.tr("Premium")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("Premium unlocks unlimited Deploy Package via Airlift — deploy as many times as you want."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr(ThermalDIFreeUse.Action.disableThermal.limitMessageKey))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr(ThermalDIFreeUse.Action.enableThermal.limitMessageKey))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr(ThermalDIFreeUse.Action.disableDynamicIsland.limitMessageKey))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("The iOS 18 icon pack is Premium only — there is no free use."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        // The price stays exactly "Rp 5,000
                        // (≈ $0.27)" in every language — a
                        // number, not a translated sentence.
                        Text(wtLang.tr("Deploy Package File Subscriptions are Premium-only — subscribers get every new game and camera package."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Rp 5,000 (≈ $0.27)")
                            .font(.title2.weight(.bold))
                        Text(wtLang.tr("The US dollar price is approximate — 1 USD ≈ Rp 18,360 (December 2026)."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                WTSectionCard(header: wtLang.tr("Payment")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(wtLang.tr("Payment is manual via QRIS — Indonesia's national QR payment, also accepted in Thailand, Malaysia, Singapore, Japan, South Korea, and China."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(wtLang.tr("Outside those countries, contact Adnan on WhatsApp to arrange payment."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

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

                Link(destination: whatsAppURL) {
                    Label(wtLang.tr("Chat on WhatsApp"), systemImage: "message.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                WTSectionCard(header: wtLang.tr("Redeem code")) {
                    VStack(alignment: .leading, spacing: 10) {
                        if isPremium {
                            Label(wtLang.tr("Premium unlocked — thank you! Deploy via Airlift is now unlimited."), systemImage: "checkmark.seal.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            TextField("WT-XXXXXX-XXXXXX", text: $code)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled(true)
                                .font(.system(.body, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            Button {
                                SoundEffects.playTap()
                                if PremiumStore.redeem(code: code) {
                                    showInvalid = false
                                    code = ""
                                } else {
                                    showInvalid = true
                                }
                            } label: {
                                Text(wtLang.tr("Redeem"))
                                    .fontWeight(.semibold)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if showInvalid {
                                Text(wtLang.tr("Invalid redeem code — check the code and try again."))
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .navigationTitle(wtLang.tr("Get Subscriptions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(wtLang.tr("Done")) { dismiss() }
                }
            }
        }
    }
}
