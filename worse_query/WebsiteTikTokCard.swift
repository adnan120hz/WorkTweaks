import SwiftUI

/// Fix round 4, item 5 — website first + TikTok, below the
/// backup sections.
///
/// One shared card, used under the three backup sections:
/// Backup Mobile Gestalt (BackupView, under Back Up Now),
/// Backup Thermal (ThermalDILockBoxesView, under the lock
/// boxes) and Backup Supervision (SupervisionLockBoxesView,
/// under the lock boxes). The lock-box views are shared by
/// two menus each (Disable Thermal + Disable Dynamic Island,
/// Show + Disable Supervision), so both menus get the card.
///
/// Row 1 is the WorkTweaks website — the official tutorials
/// page, the same URL TermsView's "Go to Website" opens
/// (https://worktweaks-group.vercel.app). The card footer
/// tells the user to visit it FIRST to read the tutorials.
/// Row 2 is the developer's TikTok with his actual profile
/// picture, bundled as the AdnanTikTokAvatar asset (his
/// @adnan.120hz avatar, retrieved 2026-12-10) shown round.
/// Both rows are plain tap-to-open links — NOT a paywall
/// and NOT a lock: nothing is gated behind them.
struct WTWebsiteTikTokCard: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// The official WorkTweaks website — the same URL the
    /// app already uses for "Go to Website" (TermsView).
    private static let websiteURL = URL(string: "https://worktweaks-group.vercel.app")!
    private static let tiktokURL = URL(string: "https://www.tiktok.com/@adnan.120hz")!

    var body: some View {
        WTSectionCard(footer: wtLang.tr("Visit the WorkTweaks website first to read the tutorials.")) {
            VStack(alignment: .leading, spacing: 0) {
                Link(destination: Self.websiteURL) {
                    HStack(spacing: 10) {
                        RowIcon(systemImage: "globe")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wtLang.tr("WorkTweaks Website"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("worktweaks-group.vercel.app")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.forward.app")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                    .padding(.leading, 14)

                Link(destination: Self.tiktokURL) {
                    HStack(spacing: 10) {
                        Image("AdnanTikTokAvatar")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TikTok")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("@adnan.120hz • \(wtLang.tr("Follow for updates, demos and new tweaks."))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.forward.app")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("TikTok @adnan.120hz")
            }
        }
    }
}
