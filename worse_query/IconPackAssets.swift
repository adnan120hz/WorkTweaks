import Foundation

// MARK: - iOS 18 icon pack: the one icon catalog
//
// THE ONLY place that maps a bundle ID to its bundled
// iOS 18 icon. Every other file in the feature (engine,
// menu) reads from here — no other file hard-codes an
// imageset name or a bundle ID list. If an imageset is
// renamed, change it here and nowhere else.
//
// Source: the Beta release of catwithabaloon/iOS-18-icon-pack
// (IOS.18.Icons.Light.zip) — 35 PNGs named by bundle ID,
// 1024x1024 each, staged as Xcode imagesets in
// Assets.xcassets (see BUILD-NOTES-ICONPACK.md §3 for the
// naming scheme: "IconPack" + bundle ID with dots removed
// and each segment's first letter capitalised, e.g.
// com.apple.mobilephone -> IconPackComAppleMobilephone).
// com.apple.camera.png was 1024x1021 in the pack and was
// padded to 1024x1024 (never stretched) — see
// BUILD-NOTES-ICONPACK.md §2.
//
// Display names are the apps' English Home Screen labels.
// They are used for two things:
//   1. The .webclip folder name
//      "Cowabunga_<bundleID>,<displayName>.webclip"
//      (Cowabunga Lite, ThemingManager.swift:131) — the
//      display name there is the app's CURRENT Home
//      Screen name. WorkTweaks cannot read the device's
//      localized Home Screen names (Cowabunga reads them
//      via sbservices icon state; this app has no such
//      enumeration), so the English label is used. The
//      WebClip still targets the app by bundle ID
//      (ApplicationBundleIdentifier in Info.plist), so
//      the icon applies regardless of the name part.
//   2. The Title key in Info.plist (the label shown under
//      the icon) — same English label, or "" when "Hide
//      Display Names" is on.
// The 8 non-bundle-ID files from the Beta pack (Apple TV,
// FaceTime, Files, Health, Home, Settings, Tips,
// Translate) are NOT in this catalog: they have no
// bundle-ID mapping, so no per-app WebClip can be built
// for them without guessing. See BUILD-NOTES-ICONPACK.md §4.

/// One themed app: its bundle ID, its English Home Screen
/// label, and the asset-catalog imageset holding its icon.
struct IconPackApp: Identifiable, Hashable {
    /// e.g. "com.apple.mobilesafari".
    let bundleID: String
    /// English Home Screen label, e.g. "Safari".
    let displayName: String
    /// Asset catalog imageset name, e.g.
    /// "IconPackComAppleMobilesafari".
    let imagesetName: String

    var id: String { bundleID }
}

/// The 35 apps in the Beta pack, in the order they are
/// listed in BUILD-NOTES-ICONPACK.md §1 (pack order).
enum IconPackAssets {

    /// All 35 apps. The engine and the menu iterate this
    /// list — never a second copy of it.
    static let all: [IconPackApp] = [
        IconPackApp(bundleID: "com.apple.AppStore", displayName: "App Store", imagesetName: "IconPackComAppleAppStore"),
        IconPackApp(bundleID: "com.apple.Bridge", displayName: "Watch", imagesetName: "IconPackComAppleBridge"),
        IconPackApp(bundleID: "com.apple.FinalCutCamera", displayName: "Final Cut Camera", imagesetName: "IconPackComAppleFinalCutCamera"),
        IconPackApp(bundleID: "com.apple.FinalCutPro", displayName: "Final Cut Pro", imagesetName: "IconPackComAppleFinalCutPro"),
        IconPackApp(bundleID: "com.apple.FindMy", displayName: "Find My", imagesetName: "IconPackComAppleFindMy"),
        IconPackApp(bundleID: "com.apple.Fitness", displayName: "Fitness", imagesetName: "IconPackComAppleFitness"),
        IconPackApp(bundleID: "com.apple.Journal", displayName: "Journal", imagesetName: "IconPackComAppleJournal"),
        IconPackApp(bundleID: "com.apple.Keynote", displayName: "Keynote", imagesetName: "IconPackComAppleKeynote"),
        IconPackApp(bundleID: "com.apple.Maps", displayName: "Maps", imagesetName: "IconPackComAppleMaps"),
        IconPackApp(bundleID: "com.apple.MobileSMS", displayName: "Messages", imagesetName: "IconPackComAppleMobileSMS"),
        IconPackApp(bundleID: "com.apple.MobileStore", displayName: "iTunes Store", imagesetName: "IconPackComAppleMobileStore"),
        IconPackApp(bundleID: "com.apple.Music.Classical", displayName: "Classical", imagesetName: "IconPackComAppleMusicClassical"),
        IconPackApp(bundleID: "com.apple.Music", displayName: "Music", imagesetName: "IconPackComAppleMusic"),
        IconPackApp(bundleID: "com.apple.Notes", displayName: "Notes", imagesetName: "IconPackComAppleNotes"),
        IconPackApp(bundleID: "com.apple.Numbers", displayName: "Numbers", imagesetName: "IconPackComAppleNumbers"),
        IconPackApp(bundleID: "com.apple.Pages", displayName: "Pages", imagesetName: "IconPackComApplePages"),
        IconPackApp(bundleID: "com.apple.Passbook", displayName: "Wallet", imagesetName: "IconPackComApplePassbook"),
        IconPackApp(bundleID: "com.apple.Passwords", displayName: "Passwords", imagesetName: "IconPackComApplePasswords"),
        IconPackApp(bundleID: "com.apple.TestFlight", displayName: "TestFlight", imagesetName: "IconPackComAppleTestFlight"),
        IconPackApp(bundleID: "com.apple.calculator", displayName: "Calculator", imagesetName: "IconPackComAppleCalculator"),
        IconPackApp(bundleID: "com.apple.camera", displayName: "Camera", imagesetName: "IconPackComAppleCamera"),
        IconPackApp(bundleID: "com.apple.configurator", displayName: "Apple Configurator", imagesetName: "IconPackComAppleConfigurator"),
        IconPackApp(bundleID: "com.apple.freeform", displayName: "Freeform", imagesetName: "IconPackComAppleFreeform"),
        IconPackApp(bundleID: "com.apple.mail", displayName: "Mail", imagesetName: "IconPackComAppleMail"),
        IconPackApp(bundleID: "com.apple.mobilegarageband", displayName: "GarageBand", imagesetName: "IconPackComAppleMobilegarageband"),
        IconPackApp(bundleID: "com.apple.mobilephone", displayName: "Phone", imagesetName: "IconPackComAppleMobilephone"),
        IconPackApp(bundleID: "com.apple.mobilesafari", displayName: "Safari", imagesetName: "IconPackComAppleMobilesafari"),
        IconPackApp(bundleID: "com.apple.mobileslideshow", displayName: "Photos", imagesetName: "IconPackComAppleMobileslideshow"),
        IconPackApp(bundleID: "com.apple.mobiletimer", displayName: "Clock", imagesetName: "IconPackComAppleMobiletimer"),
        IconPackApp(bundleID: "com.apple.podcasts", displayName: "Podcasts", imagesetName: "IconPackComApplePodcasts"),
        IconPackApp(bundleID: "com.apple.reminders", displayName: "Reminders", imagesetName: "IconPackComAppleReminders"),
        // com.apple.rsvp is Apple Invites (Apple's bundle-ID
        // list: "Invites | com.apple.rsvp"). The Home Screen
        // label is "Invites".
        IconPackApp(bundleID: "com.apple.rsvp", displayName: "Invites", imagesetName: "IconPackComAppleRsvp"),
        IconPackApp(bundleID: "com.apple.shortcuts", displayName: "Shortcuts", imagesetName: "IconPackComAppleShortcuts"),
        IconPackApp(bundleID: "com.apple.stocks", displayName: "Stocks", imagesetName: "IconPackComAppleStocks"),
        IconPackApp(bundleID: "com.apple.weather", displayName: "Weather", imagesetName: "IconPackComAppleWeather"),
    ]

    /// Lookup by bundle ID, for callers that hold one.
    static func app(bundleID: String) -> IconPackApp? {
        all.first { $0.bundleID == bundleID }
    }
}
