import SwiftUI

// MARK: - Dynamic Island phone frame (fix round 3, item 25)
//
// Every phone-frame image in the partial-restore menus
// must show a Dynamic Island — never a notch, never a
// bare screenshot. The menus covered:
//   * Disable Thermal + Enable Thermal + Disable Dynamic
//     Island — via ThermalDIWarningCard (shared card, so
//     Disable Thermal is covered by the same fix).
//   * Show / Disable Supervision Mode — their own cards.
//   * iOS 18 Icon Pack — IconPackWarningCard + the
//     Before/After slots.
//   * Disable OTA — the menu + its Before/After assets are
//     built by another builder in this round (items 22/24)
//     and do NOT exist in this base; see
//     ScreenPhotoInDynamicIslandFrame below for the exact
//     one-line application.
//
// How it works, without redrawing or inventing a phone:
//   * The frame is the bezel the app already draws for the
//     icon-pack slots (IconPackPhoneSlot): a rounded
//     rectangle — BLACK in both modes for the restore
//     screen (fix round 6, item 2: the user says the
//     frame is black in light mode too, "frame nya hitam
//     ya kalau mode light"). The black bezel lives ONLY
//     on this restore-screen path: RestoreModeInDynamic-
//     IslandFrame passes blackBezel: true. The generic
//     frame keeps the old rule (black in dark mode,
//     white in light mode) for its other caller, the
//     Disable OTA after slot (ScreenPhotoInDynamicIsland-
//     Frame), and IconPackPhoneSlot is a different view
//     entirely and is untouched.
//   * The Dynamic Island is a plain black capsule laid
//     over the top centre of the screen — the same shape a
//     real Dynamic Island is, in the same place and
//     proportions (width 32% of the frame, height 30% of
//     its own width, top ~11 pt below the screen top on a
//     393 pt-wide phone). It is black on every screen,
//     like the real island.
//   * The screen content is never stretched: screenshots
//     are shown scaledToFill and clipped to the screen
//     rect (their own aspect is within ~2% of the frame's,
//     so the fill trims blank edge, never content).
//   * The RestoreMode photo is a NOTCH iPhone, so the
//     photo itself is never shown: only its white screen
//     (Apple logo + progress bar) is cropped out of it at
//     runtime, below the notch, and put inside this frame.
//     The asset file is untouched, no new asset is added.
//
// Sizing is deliberately neutral: the frame keeps the
// screen's own aspect (1170:2532) with scaledToFit and
// sets NO fixed width, so the item-23 shrink (a frame /
// maxWidth at the call site) applies on top of it
// unchanged.

// MARK: - The island pill

/// The Dynamic Island itself: a black capsule sized from
/// whatever container it overlays (the whole phone frame
/// — bezel included — so the same geometry works for the
/// generic frame and for the icon-pack slots, whose
/// bezel is drawn by IconPackPhoneSlot itself).
/// Width 32% of the container, height 30% of its width,
/// centre 10.5% of the container width below the top —
/// that puts the pill top ~11 pt below the screen top on
/// a 393 pt-wide phone, where the real island sits.
struct DynamicIslandPill: View {
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let pillWidth = width * 0.32
            Capsule()
                .fill(.black)
                .frame(width: pillWidth, height: pillWidth * 0.30)
                .position(x: width / 2, y: width * 0.105)
        }
    }
}

// MARK: - The generic frame

/// A bare screen image inside a Dynamic Island phone
/// frame. `image` is the screen content only (a
/// screenshot, or the cropped RestoreMode screen) —
/// never a photo of a phone.
///
/// The bezel follows the system appearance by default —
/// black in dark mode, white in light mode, same rule as
/// IconPackPhoneSlot — EXCEPT when `blackBezel` is true:
/// then the bezel is black in both modes. Only the
/// restore screen asks for that (fix round 6, item 2 —
/// the user wants the frame black in light mode too).
/// When `image` is nil (asset absent) the frame renders
/// empty — never a faked or invented image.
struct DynamicIslandPhoneFrame: View {
    @Environment(\.colorScheme) private var colorScheme

    let image: UIImage?

    /// Black bezel in both modes (restore screen only).
    /// False keeps the appearance-based bezel.
    var blackBezel: Bool = false

    /// The bezel color: black in dark mode, white in
    /// light mode — read from the system every render —
    /// unless this is the restore screen, whose bezel
    /// is black in both modes.
    private var bezelColor: Color {
        if blackBezel { return .black }
        return colorScheme == .dark ? .black : .white
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // Bezel thickness, as a fraction of the frame
            // width: 3% each side, so the screen rect is
            // 94% wide and the island geometry in
            // DynamicIslandPill (measured from the frame
            // top) lands on the screen in the right place.
            let bezel = width * 0.03
            ZStack {
                RoundedRectangle(cornerRadius: width * 0.11, style: .continuous)
                    .fill(bezelColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: width * 0.11, style: .continuous)
                            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                    )
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width - bezel * 2, height: geo.size.height - bezel * 2)
                        .clipShape(RoundedRectangle(cornerRadius: width * 0.085, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: width * 0.085, style: .continuous)
                        .fill(Color(.systemGroupedBackground))
                        .frame(width: width - bezel * 2, height: geo.size.height - bezel * 2)
                }
                DynamicIslandPill()
            }
        }
        .aspectRatio(1170.0 / 2532.0, contentMode: .fit)
    }
}

// MARK: - The RestoreMode screen, notch removed

/// The user's restore-mode photo, asset "RestoreMode",
/// is a NOTCH iPhone on the white Apple-logo restore
/// screen — so the photo is never displayed as-is.
/// Only its screen is used: cropped out at runtime,
/// below the notch and inside the bezel.
///
/// Measured on RestoreMode.jpg (640x1318, the asset
/// catalog file): the white screen runs x 56...585, the
/// notch hangs down to y 137, the bottom bezel starts at
/// y 1203, and the photo is tilted ~1 degree (the left
/// bezel edge drifts ~19 px from top to bottom). This
/// rect stays inside the screen on all sides with
/// margin, so no bezel sliver and no notch survives it.
/// The crop keeps the Apple logo + progress bar — the
/// whole screen content that belongs there.
enum RestoreModeScreen {
    static let screenRect = CGRect(x: 80, y: 160, width: 480, height: 1020)

    static func croppedImage() -> UIImage? {
        guard let image = UIImage(named: "RestoreMode"),
              let cgImage = image.cgImage,
              let cropped = cgImage.cropping(to: screenRect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// The restore screen inside a Dynamic Island phone
/// frame. Drop-in replacement for the old bare
/// `Image("RestoreMode")` at every warning-card site.
/// The cropped screen is computed once and cached.
/// The frame's bezel is BLACK in both modes (fix round
/// 6, item 2 — the user wants the frame black in light
/// mode too); the screen content itself (Apple logo +
/// progress bar) is unchanged.
struct RestoreModeInDynamicIslandFrame: View {
    private static let screenImage: UIImage? = RestoreModeScreen.croppedImage()

    var body: some View {
        DynamicIslandPhoneFrame(image: Self.screenImage, blackBezel: true)
    }
}

// MARK: - Bare screenshots (Disable OTA)

/// A bare screenshot asset — a full-screen capture with
/// no phone in it — shown inside the Dynamic Island
/// phone frame. For the Disable OTA menu (items 22/24,
/// built by another builder in this round):
///
///   * AFTER slot only — wrap the after asset:
///         ScreenPhotoInDynamicIslandFrame(assetName: "<OTA after asset>")
///     The after photo (5A0B4FD0, "iOS is up to date")
///     is a bare 1170x2532 screenshot: no frame, no
///     island. This puts it in the frame with the island
///     over its status-bar centre, where the real island
///     sits. Its screen content is untouched.
///   * BEFORE slot — do NOT wrap it. The before photo
///     (C2356E9D, "iOS 26.7.1" update available) is
///     already a photo of a Dynamic Island iPhone — it
///     shows the island itself. Wrapping it would
///     double-frame it (a phone inside a phone).
///   * The before photo's outer background is item 24's
///     job ("remove outer background so only the phone
///     frame + Dynamic Island show"), not this view's.
struct ScreenPhotoInDynamicIslandFrame: View {
    /// Asset catalog image name of the bare screenshot.
    let assetName: String

    var body: some View {
        DynamicIslandPhoneFrame(image: UIImage(named: assetName))
    }
}
