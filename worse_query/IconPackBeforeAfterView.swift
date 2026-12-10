import SwiftUI

// MARK: - iOS 18 icon pack: Before / After
//
// STANDALONE reusable view — NOT wired into any
// icon-pack menu. The icon-pack feature itself is not
// built (its repo has no verifiable mechanism), so this
// view slots in later when the feature lands (see
// PATCHES-A.md §8 for the slot note).
//
// Both photos are REAL user-supplied screenshots, now
// embedded in the asset catalog:
//   Before — "IconPackBefore" (1170x2532): home screen
//     with the current iOS 26/27 icons.
//   After  — "IconPackAfter" (1170x2532): home screen
//     with iOS 18-style icons applied.
// Each photo is displayed INSIDE A PHONE FRAME ONLY:
// the photo clipped to a neat rounded rectangle,
// surrounded by a phone-bezel frame. The frame color
// follows the system appearance via
// @Environment(\.colorScheme) — BLACK in dark mode,
// WHITE in light mode, never hardcoded. A thin border
// keeps a white frame visible on light backgrounds.
// If an asset is ever absent (e.g. stripped from a
// build), that slot shows a CLEAR empty phone frame +
// label — never a faked or invented image.

/// One Before/After slot: label above, photo inside a
/// phone-bezel frame below.
struct IconPackPhoneSlot: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Environment(\.colorScheme) private var colorScheme

    /// Asset catalog image name ("IconPackBefore" /
    /// "IconPackAfter").
    let assetName: String
    /// Label key: "Before" / "After".
    let labelKey: String
    /// Fix round 3 integration: whether to draw the
    /// Dynamic Island pill over the slot. True by
    /// default (the icon-pack screenshots are bare
    /// captures with no island baked in). The Disable
    /// OTA BEFORE photo already contains a REAL
    /// Dynamic Island pill in the photo, so that slot
    /// passes `false` — otherwise it would show two
    /// pills. The OTA AFTER asset is a bare
    /// screenshot, so it keeps the drawn pill.
    var showDynamicIslandPill: Bool = true

    /// The bezel color: black in dark mode, white in
    /// light mode — read from the system every render.
    private var bezelColor: Color {
        colorScheme == .dark ? .black : .white
    }

    var body: some View {
        VStack(alignment: .center, spacing: 8) {
            Text(wtLang.tr(labelKey))
                .font(.subheadline.weight(.semibold))
            ZStack {
                // The phone bezel: a rounded rectangle in
                // the appearance color, with a thin border
                // so a white bezel reads on light screens.
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(bezelColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                    )
                // The photo, clipped to neat rounded
                // corners inside the bezel. Aspect ratio
                // 1170:2532 is the screenshots' own ratio
                // — the photo is never stretched.
                if let image = UIImage(named: assetName) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .padding(6)
                } else {
                    // Empty phone frame: no image is
                    // invented when the asset is absent.
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(.systemGroupedBackground))
                        .padding(6)
                        .aspectRatio(1170.0 / 2532.0, contentMode: .fit)
                }
                // Fix round 3, item 25: the Dynamic Island.
                // The screenshots are bare captures — no
                // notch, no island baked in — so the island
                // is drawn as a black pill over the
                // status-bar centre, where it sits on a
                // real Dynamic Island iPhone (see
                // DynamicIslandPhoneFrame.swift).
                // Opt-out: the Disable OTA BEFORE photo
                // already has a real pill baked in, so
                // that slot passes showDynamicIslandPill
                // false (see DisableOTABeforeAfterView).
                if showDynamicIslandPill {
                    DynamicIslandPill()
                }
            }
        }
    }
}

/// Two side-by-side Before/After slots. Drop this view
/// into any menu when the icon-pack feature lands.
struct IconPackBeforeAfterView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            IconPackPhoneSlot(assetName: "IconPackBefore", labelKey: "Before")
            IconPackPhoneSlot(assetName: "IconPackAfter", labelKey: "After")
        }
    }
}
