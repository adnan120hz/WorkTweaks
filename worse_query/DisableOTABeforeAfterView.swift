import SwiftUI

// MARK: - Disable OTA: Before / After
//
// Wired into the Disable OTA menu by the round-3
// integration (DisableOTAView body, below the
// description / above the action rows). The Disable
// OTA menu itself is built by another builder in this
// same round (fix round 3, item 22); this file only
// supplies the cropped assets and the Before/After
// section that slots into that menu.
//
// Both photos are REAL user-supplied screenshots,
// embedded in the asset catalog:
//   Before — "DisableOTABefore" (640x1394): Indonesian
//     Software Update screen, iOS 26.7.1 update
//     available, "Perbarui Sekarang". The source was a
//     PHOTO of the physical phone (657x1294); it was
//     cropped to the screen only — pixel-measured screen
//     bounds x 35...608, y 21...1270 — which removes the
//     dark outer background strips (left x 0...7, right
//     x 636...656) and the physical bezel. The real
//     Dynamic Island pill is INSIDE the screen crop, so
//     it is kept. Resized with aspect preserved (never
//     stretched), JPEG q62, 44,469 bytes.
//   After  — "DisableOTAAfter" (640x1385): English
//     Software Update screen, Automatic Updates Off,
//     "iOS is up to date", iOS 27.0.1. The source was
//     already a flat iOS screenshot (1170x2532), i.e.
//     screen only with no outer background and no phone
//     frame — nothing to crop. Resized with aspect
//     preserved (never stretched), JPEG q72, 20,651
//     bytes. A flat screenshot contains NO Dynamic
//     Island pill (iOS screenshots never capture the
//     hardware pill); the shared slot draws one over
//     the AFTER slot (item 25) — but NOT over the
//     BEFORE slot, whose photo already has a real
//     pill baked in (see the DOUBLE-PILL NOTE on
//     DisableOTABeforeAfterView below).
// Display size is small on purpose (same discipline as
// item 23: the RestoreMode asset is 640x1318, ~36 KB).
//
// The phone frame comes from the SHARED slot below:
// this view reuses IconPackPhoneSlot from
// IconPackBeforeAfterView.swift directly — same bezel
// (black in dark mode, white in light mode, thin
// border), same neat rounded corners, same
// "Before"/"After" labels from the language tables.
// No frame code is duplicated here; if the frame style
// changes, it changes in the one shared slot.
//
// If an asset is ever absent (e.g. stripped from a
// build), that slot shows a CLEAR empty phone frame +
// label — never a faked or invented image (the shared
// slot's own fallback).
//
// INTEGRATION (for the coordinator):
//   1. The other builder's Disable OTA menu file does
//      NOT exist in this worktree's base (a82d3e1c) —
//      it is created on their branch. Do NOT invent a
//      menu here.
//   2. In that menu's body, where the Before/After
//      section belongs (with the other menu content,
//      below the description / above the action rows),
//      drop in exactly one line:
//          DisableOTABeforeAfterView()
//      No arguments, no state, no bindings. The view
//      reads its images from the asset catalog by name
//      ("DisableOTABefore" / "DisableOTAAfter") and its
//      labels from the language tables ("Before" /
//      "After").
//   3. Requirement: the menu must already provide the
//      WTLangStore as an @EnvironmentObject, as every
//      other menu does — the shared slot reads labels
//      through it. No other dependency.

/// Two side-by-side Before/After slots for the Disable
/// OTA menu. Drop this view into that menu (see
/// INTEGRATION above); it takes no arguments.
///
/// DOUBLE-PILL NOTE (fix round 3 integration): the
/// shared IconPackPhoneSlot draws a Dynamic Island pill
/// (item 25) — right for the AFTER slot, whose asset is
/// a bare screenshot with no pill in it, but WRONG for
/// the BEFORE slot, whose photo already contains a real
/// pill. So Before passes showDynamicIslandPill false
/// and shows only its real pill; After keeps the drawn
/// pill.
struct DisableOTABeforeAfterView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            IconPackPhoneSlot(assetName: "DisableOTABefore", labelKey: "Before", showDynamicIslandPill: false)
            IconPackPhoneSlot(assetName: "DisableOTAAfter", labelKey: "After")
        }
    }
}
