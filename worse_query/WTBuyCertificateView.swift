//
//  WTBuyCertificateView.swift
//  WorkTweaks
//
//  Buy A Certificate menu (2026-12-13): explains why a paid
//  developer certificate is needed (Status Bar, iOS 18 Icon,
//  Custom Resolution — all hotd0g features), the price, and
//  how to order. Payment itself happens on the subscription
//  web page (PayPal); the UDID is read with the profile
//  there; Adnan verifies the payment proof himself via
//  Telegram / WhatsApp. No supplier name anywhere.
//

import SwiftUI

struct WTBuyCertificateView: View {
    @EnvironmentObject private var lang: WTLangStore
    @Environment(\.openURL) private var openURL

    private static let webURL = URL(string: "https://worktweaks-subscription.vercel.app")!
    private static let telegramURL = URL(string: "https://t.me/adnan120hzz")!
    private static let whatsAppURL = URL(string: "https://wa.me/message/BXRJINLRDEXDI1")!

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                whyCard
                priceCard
                udidCard
                orderCard
            }
            .padding(16)
        }
        .navigationTitle(lang.tr("Buy A Certificate"))
    }

    private var whyCard: some View {
        WTSectionCard(header: lang.tr("Why you need a certificate"), headerIcon: "person.badge.key") {
            Text(lang.tr("Status Bar, iOS 18 Icon and Custom Resolution use the hotd0g escape. They need the app signed with a paid developer certificate (bundle ID matching the certificate App ID, with the Siri entitlement) and iCloud Drive Sync turned ON (Settings > your name > iCloud > Drive > Sync this iPhone). The certificate is also used for signing and installing other apps. One certificate works on one device (one UDID) for 12 months, with a 40-day revoke warranty."))
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var priceCard: some View {
        WTSectionCard(header: lang.tr("Price"), headerIcon: "dollarsign.circle") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Rp60.000 (≈ $3.26 USD)")
                    .font(.title3.weight(.bold))
                Text(lang.tr("Payment is by PayPal only (Plus / Pro subscriptions stay on QRIS). Scan the PayPal QR on the web page and enter the amount yourself."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    openURL(Self.webURL)
                } label: {
                    Label(lang.tr("Open the Buy Certificate web page"), systemImage: "safari")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var udidCard: some View {
        WTSectionCard(header: lang.tr("Get your UDID"), headerIcon: "iphone") {
            VStack(alignment: .leading, spacing: 8) {
                Text(lang.tr("1. Open the web page above and tap the Get UDID profile button.\n2. Install the profile (Settings > General > VPN & Device Management). It only reads your UDID — it changes nothing, and you can delete it after.\n3. Safari reopens the web page showing your UDID. Tap Copy UDID.\n4. Double-check the UDID: one certificate is for one device and cannot be moved."))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var orderCard: some View {
        WTSectionCard(header: lang.tr("Order"), headerIcon: "paperplane") {
            VStack(alignment: .leading, spacing: 10) {
                Text(lang.tr("After paying, send your UDID and the PayPal payment proof screenshot via Telegram or WhatsApp. Adnan verifies it himself within 24 hours (up to 2 days depending on your continent / timezone), then sends your certificate. On WhatsApp an AI assistant replies first — verification is still done by Adnan himself."))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    openURL(Self.telegramURL)
                } label: {
                    Label("Telegram", systemImage: "paperplane.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    openURL(Self.whatsAppURL)
                } label: {
                    Label("WhatsApp", systemImage: "message.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
