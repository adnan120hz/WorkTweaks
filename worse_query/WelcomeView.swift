import SwiftUI

// MARK: - Welcome (v7.0 four-page Introducing, redesigned)
//
// Shown exactly once per install: the first time WorkTweaks is
// opened. Four swipeable pages with a smooth slide per page,
// and the introducing text on each page drops in from the
// top (a short downward slide + fade) whenever the page
// changes — the user asked for a smooth top-to-bottom
// transition on the intro text. 1. the developer (Adnan,
// GitHub, TikTok), 2. Terms & Conditions (English only, with
// the sign-in notice for the official web page), 3. every
// feature in v7.0, 4. license & credits. "Next" advances, and
// on the last page it becomes "Get Started" — that is the only
// way out. There is NO Skip anywhere: the user asked for the
// Skip menu to be gone entirely, so the welcome must be
// walked through page by page. Either button records that the
// welcome has been seen (UserDefaults key wt.welcomeV2Seen,
// see RootView) and it never appears again — unless the app
// is deleted and reinstalled. The gating is unchanged from
// v2.0.
//
// DESIGN (redesigned 2026-11-24, replacing the f2395fcb
// layout): there is NO bottom bar and NO background panel
// behind the buttons at all — the old .ultraThinMaterial
// bar covered the bottom of the developer card, which is
// what the user objected to. Instead a single floating pill
// button (Next / Get Started) plus a row of three page dots
// hovers over the content with transparent surroundings —
// just the pill, with a soft shadow so it reads over any
// content scrolling underneath. Every page's ScrollView
// carries bottom padding taller than the floating control,
// so the last card is never hidden behind it. Pages are
// leading-aligned and content-first: a hero block (icon +
// title + subtitle) then glass section cards. No big emoji
// headers, no centered avatar card.
//
// Every string goes through wtLang.tr, so the pages follow the
// app language (English default). The feature rows use custom
// blue icons (a solid blue tile + white SF Symbol, made for
// this app) — NO stock Unicode emoji anywhere in the welcome,
// by the user's order; the rest of the app stays emoji-free.
// Dynamic Type: scalable TextStyle
// fonts only, no fixed heights, rows wrap instead of
// truncating.

struct WelcomeView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    /// Called when the user taps "Get Started" — the parent
    /// marks the welcome as seen and moves on to the support
    /// check.
    var onStart: () -> Void

    @State private var page = 0
    @State private var showLicense = false

    /// Mascot master switch (fix round 10, Task F).
    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "8.0"
        return "WorkTweaks v\(v)"
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $page) {
                DeveloperPage(versionText: versionText, isActive: page == 0)
                    .tag(0)
                TermsPage(isActive: page == 1)
                    .tag(1)
                FeaturesPage(isActive: page == 2)
                    .tag(2)
                CreditsPage(onShowFullLicense: { showLicense = true }, isActive: page == 3)
                    .tag(3)
            }
            // The system page dots are off: the floating
            // control below draws its own four dots, so the
            // dots and the pill move as one unit with no bar.
            .tabViewStyle(.page(indexDisplayMode: .never))
            // The slide between pages is the animation the user
            // asked for: one smooth ease per page, swipe or tap.
            .animation(.easeInOut(duration: 0.35), value: page)
            // Room at the top for the corner mascots below:
            // without it the top pair would sit on the hero
            // icon and the page titles.
            .padding(.top, 40)

            // Six mascots — Tweaky plus his friends, a
            // different character in each spot, the lineup
            // rotating with the page (WTCardMascotRow's
            // rotation, fix round 1) so every page shows a
            // different six of the five slots — never the old
            // uniform 4x-Tweaky frame. Three across the top
            // band, three across the bottom (fix round 9,
            // item 4 — more friends in the intro too; four
            // used to sit one per corner). Decoration only,
            // never intercepting taps. The top row sits in
            // the band the TabView's top padding leaves open;
            // the bottom row floats just above the floating
            // pill and dots. Hidden entirely when mascots are
            // off (fix round 10, Task F). The intro keeps its
            // corners (fix round 6, item 3): unlike the
            // cards, the intro HAS reserved bands top and
            // bottom, so the friends never sit on text here.
            if mascotsEnabled {
                let kinds = WTCardMascotRow.kinds(for: page)
                VStack {
                HStack {
                    MascotFriendView(kind: kinds[0], size: 30)
                    Spacer()
                    MascotFriendView(kind: kinds[1], size: 30)
                    Spacer()
                    MascotFriendView(kind: kinds[2], size: 30)
                }
                Spacer()
                HStack {
                    MascotFriendView(kind: kinds[3], size: 30)
                    Spacer()
                    MascotFriendView(kind: kinds[4], size: 30)
                    Spacer()
                    MascotFriendView(kind: kinds[5], size: 30)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 118)
            .allowsHitTesting(false)
            }

            floatingControls
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showLicense) {
            NavigationStack {
                LicenseView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button(wtLang.tr("Close")) { showLicense = false }
                        }
                    }
            }
        }
    }

    // MARK: Floating controls — no bar, no background

    /// The only navigation: four dots plus one pill button,
    /// floating over the page content with transparent
    /// surroundings. No material, no solid color, no panel —
    /// nothing behind the button can cover content, because
    /// there is nothing behind it at all.
    private var floatingControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: 7)
                        .animation(.easeInOut(duration: 0.25), value: page)
                        .accessibilityHidden(true)
                }
            }

            if page < 3 {
                Button {
                    SoundEffects.playTap()
                    page += 1
                } label: {
                    HStack(spacing: 8) {
                        Text(wtLang.tr("Next"))
                        Image(systemName: "arrow.right")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            } else {
                Button {
                    SoundEffects.playTap()
                    onStart()
                } label: {
                    HStack(spacing: 8) {
                        Text(wtLang.tr("Get Started"))
                        Image(systemName: "arrow.right")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 14)
    }
}

// MARK: - Intro hero drop-in
//
// The introducing text on every page (title + subtitle)
// drops in from the top when its page becomes current: it
// starts 28pt above its final place, transparent and blurred
// (liquid glass), and slides down into place with a smooth
// easeOut — the blur clears as it lands, a little slower
// than the TabView's 0.35s page slide, so the text settles
// just after the page lands. When the page is not current
// the hero sits up and faded, so the next page's text always
// enters from the top, swipe or tap, forward or back. The
// rest of the page (cards, rows) keeps the plain horizontal
// page slide — only the introducing text gets the vertical
// drop, as the user asked.

private struct IntroDropIn: ViewModifier {
    var isActive: Bool

    func body(content: Content) -> some View {
        content
            .offset(y: isActive ? 0 : -28)
            .opacity(isActive ? 1 : 0)
            .blur(radius: isActive ? 0 : 10)
            .animation(.easeOut(duration: 0.5), value: isActive)
    }
}

// MARK: - Page 1: Developer
//
// Leading-aligned hero (icon, title, subtitle) then one
// glass card: the developer's name and role, one intro line,
// and two full-width tappable link rows showing the actual
// handles (@adnan.120hz, adnan120hz) with an external-link
// chevron — instead of the old centered avatar card with two
// side-by-side buttons.

private struct DeveloperPage: View {
    @EnvironmentObject private var wtLang: WTLangStore

    var versionText: String
    var isActive: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // The real icon artwork for the current language —
                // same PNGs as the home-screen alternate icons.
                Image(uiImage: WTHeaderIcon.image(for: wtLang.language))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .accessibilityLabel("WorkTweaks")
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("Welcome to WorkTweaks"))
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("A MobileGestalt tweak tool for iOS 26 & 27 — unlock your device's hidden features without a jailbreak, powered by the worse_query sandbox escape."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .modifier(IntroDropIn(isActive: isActive))

                WTSectionCard(header: wtLang.tr("Meet the Developer")) {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Adnan")
                                .font(.title3.weight(.bold))
                            Text(wtLang.tr("Developer"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider()
                            .padding(.leading, 14)

                        Text(wtLang.tr("WorkTweaks is built by Adnan — find him on GitHub and TikTok."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                        Divider()
                            .padding(.leading, 14)

                        Link(destination: URL(string: "https://www.tiktok.com/@adnan.120hz")!) {
                            linkRow(
                                systemImage: "music.note",
                                title: "TikTok",
                                handle: "@adnan.120hz"
                            )
                        }
                        .buttonStyle(.plain)

                        Divider()
                            .padding(.leading, 14)

                        Link(destination: URL(string: "https://github.com/adnan120hz")!) {
                            linkRow(
                                systemImage: "chevron.left.forwardslash.chevron.right",
                                title: "GitHub",
                                handle: "adnan120hz"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(wtLang.tr("Follow for updates, demos and new tweaks."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            // Taller than the floating pill + dots, so the
            // version line at the end is never hidden behind
            // them — the old bar covered the card's bottom.
            .padding(.bottom, 120)
        }
    }

    private func linkRow(systemImage: String, title: String, handle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(handle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "arrow.up.forward.app")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: - Page 2: Terms & Conditions
//
// English only, by the user's order — the title and the whole
// content are hardcoded in TermsContent, with no wtLang.tr
// calls and no WTLang keys. The page shares TermsContent with
// the standalone TermsView (linked from the Tweaks tab footer),
// so the wording never drifts. This is NOT a login gate: the
// sign-in notice is about the official web page, and the app
// itself never signs anyone in.

private struct TermsPage: View {
    var isActive: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Terms & Conditions")
                    .font(.largeTitle.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                    .modifier(IntroDropIn(isActive: isActive))

                TermsContent()
            }
            .padding(.horizontal, 20)
            // Taller than the floating pill + dots, so the
            // last clause is never hidden behind them.
            .padding(.bottom, 120)
        }
    }
}

// MARK: - Page 3: Features
//
// The same 18 v7.0 features, now grouped into four glass
// cards instead of one flat list — Tweaks & System, Files &
// Data, Look & Feel, Setup & More. The rows themselves are
// unchanged (custom blue icon, title, one-line description), so every
// existing translation key still applies; only the four
// group headers are new keys.

private struct FeaturesPage: View {
    @EnvironmentObject private var wtLang: WTLangStore

    var isActive: Bool

    /// Every v7.0 feature, one short row each, grouped by
    /// what it does. Titles reuse the app's existing
    /// translation keys where they exist; the one-line
    /// descriptions are Introducing keys.
    private var groups: [(title: String, features: [(icon: String, title: String, desc: String)])] {
        [
            ("Tweaks & System", [
                ("slider.horizontal.3", "Tweaks", "24 catalog tweaks — Dynamic Island, iPadOS Mode, custom region and more."),
                ("lock.open.fill", "Sandbox Escape", "Reach system folders the sandbox normally hides."),
                ("battery.100", "Battery & Thermal", "Battery health, cycle count and temperature — read-only."),
                ("memorychip", "Jetsam & Crash", "See why apps were killed, with crash logs you can delete."),
                ("person.badge.shield.checkmark", "Configuration Profiles", "List installed profiles, read-only — no fake supervision."),
            ]),
            ("Files & Data", [
                ("folder.fill", "App Data", "Browse any app's container, edit files, and build portable patches."),
                ("archivebox.fill", "Save Vault", "Back up an app's save data and restore it after a reinstall."),
                ("wifi", "Wi-Fi File Sharing", "Share files with your PC over Wi-Fi, protected by a PIN."),
                ("tablecells.fill", "SQLite / plist editor", "Edit app databases and preference files in place."),
                ("mic.fill", "Voice Memos & AI Cache", "Export voice memos and check Apple Intelligence cache size."),
                ("trash.fill", "Cache Data Cleaner", "Free space by cleaning app caches, safely."),
            ]),
            ("Look & Feel", [
                ("photo.fill", "PosterBoard", "Make lock-screen wallpapers from your photos and videos."),
                ("shield.fill", "Splash Ad Cache Lock", "Lock ad splash-screen caches so apps open without the splash ad."),
                ("menubar.rectangle", "Status Bar", "Custom carrier, clock, bars and hidden icons — requires iCloud Drive Sync ON and a paid developer certificate."),
                ("display", "Custom Resolution (Pro)", "THE FIRST APP THAT CAN CUSTOM RESOLUTION — change the virtual screen resolution, Pro feature."),
                ("person.badge.key", "Buy A Certificate", "Buy a paid developer certificate for Status Bar, iOS 18 Icon and Custom Resolution — Rp60.000 via PayPal."),
            ]),
            ("Setup & More", [
                ("airplane", "Airlift", "Flash passcode themes and wallet card skins over the pairing tunnel."),
                ("key.fill", "Get Pairing File", "Pair this iPhone on-device and unlock Airlift."),
                ("externaldrive.fill", "Backup", "Snapshots of your tweaks, plus All Data Backup for photos and videos."),
                ("terminal.fill", "Log", "Every action, logged — send it when something goes wrong."),
                ("globe", "Languages", "English, Indonesian, Chinese, Vietnamese and Russian — the UI follows you."),
            ]),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("Features"))
                        .font(.largeTitle.weight(.bold))
                    Text(wtLang.tr("Everything in WorkTweaks, at a glance."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 16)
                .modifier(IntroDropIn(isActive: isActive))

                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    WTSectionCard(header: wtLang.tr(group.title)) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(group.features.enumerated()), id: \.offset) { index, feature in
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                                featureRow(icon: feature.icon, title: feature.title, desc: feature.desc)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                WTSectionCard(header: wtLang.tr("What's New")) {
                    Text(wtLang.tr("New: Custom Resolution (Pro) — the first app that can do it. New: Buy A Certificate menu. New: SpringBoard Appearance (Passcode Theme via passthm without VPN or pairing file, Hide Icon). Fixed: Hide Icon selection (one tap = one icon, one Apply, webclips filtered). Fixed: file import when installed via KSign / ESign. Improved: container scan has no time limit, shows progress, and stops as soon as your app is found. Silent icon guide now jumps straight to line 101 and highlights it."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }

                WTSectionCard(header: wtLang.tr("Status Bar & iOS 18 Icon — Requirements")) {
                    Text(wtLang.tr("These features use the hotd0g escape. They require iCloud Drive Sync turned ON (Settings → your name → iCloud → iCloud Drive → Sync this iPhone) and the app signed with a paid developer certificate whose bundle ID matches the app. With a free certificate, or iCloud Drive off, they will not work."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 0)
            // Taller than the floating pill + dots, so the
            // last group's bottom row is never hidden behind
            // them.
            .padding(.bottom, 120)
        }
    }

    private func featureRow(icon: String, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Custom blue icon (made for this app — NO stock
            // Unicode emoji): a solid blue tile with a white
            // SF Symbol. Fixed size: row icons don't scale
            // with Dynamic Type.
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255))
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(wtLang.tr(title))
                    .font(.subheadline.weight(.semibold))
                Text(wtLang.tr(desc))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Page 4: License & Credits
//
// Mirrors LicenseView.swift: the same projects, the same
// licenses, the same role wording. LicenseView stays the full
// list (it also holds Aircard, CAPlayground, respring and the
// compatibility table) — this page links out to it.

private struct CreditsPage: View {
    @EnvironmentObject private var wtLang: WTLangStore

    var onShowFullLicense: () -> Void
    var isActive: Bool

    /// Same rows as LicenseView's License card.
    private var licenseRows: [(name: String, license: String)] {
        [
            ("WorkTweaks", "AGPL-3.0"),
            ("worse_query — ForceQuit OS", "GPL-3.0"),
            ("hotd0g — Simon Münch (lostfnm)", "GPL-3.0"),
            ("Facet — huamidev", "GPL-3.0"),
            ("mond — rooootdev", "AGPL-3.0"),
            ("Nugget — leminlimez", "AGPL-3.0"),
            ("Pocket Poster — leminlimez", "GPL-3.0"),
            ("Erosion-CN — Kianuni", "GPL-3.0"),
            ("WCMigrate — yangokok886", "GPL-3.0"),
            ("3105 — YangJiii", "GPL-3.0"),
        ]
    }

    /// Same rows as LicenseView's credit cards, same wording.
    /// mond is credited ONLY for CacheExtra key knowledge —
    /// WorkTweaks is Adnan's original app, never a port.
    private var creditRows: [(name: String, role: String)] {
        [
            ("ForceQuit OS — worse_query", "The core system: the sandbox escape and MobileGestalt access this whole app is built on."),
            ("hotd0g — by Simon Münch (lostfnm)", "The sandbox escape behind Status Bar customization and iOS 18 Icon delivery."),
            ("Facet — by huamidev", "The Status Bar system: archive encoding and hotd0g grant flow."),
            ("LSNguyen", "Told us iCloud Drive Sync must be ON for the hotd0g Status Bar features."),
            ("mond — by rooootdev", "The CacheExtra key knowledge — the tweak-key research the WorkTweaks tweak catalog is built on."),
            ("Nugget — by leminlimez", "The file-based CacheData pattern method used by Enable iPadOS Mode (MobileGestaltCacheDataTweak)."),
            ("Pocket Poster — leminlimez", "Reference — video-to-wallpaper (CAML) builder used by the PosterBoard wallpaper maker."),
            ("Erosion-CN — Kianuni", "Reference — Splash Ad Cache Lock mechanism (ad SDK cache lock, save vault, diagnostics, Wi-Fi file sharing, Voice Memos export, AI cache probes)."),
            ("WCMigrate — yangokok886", "Reference — APFS save-vault idea (clonefile staging, atomic swap with rollback)."),
            ("3105 — YangJiii", "Reference & Patch Files"),
            ("Xo File", "Reference — cache data cleaner"),
            ("Siri AI Method — Toto", "Reference — turn on new Siri AI (CacheData line edit + device spoof)"),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wtLang.tr("License & Credits"))
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(wtLang.tr("A MobileGestalt tweak app for iOS 26/27, built on the open-source projects credited below. Use at your own risk — tweaks modify system files."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 16)
                .modifier(IntroDropIn(isActive: isActive))

                WTSectionCard(header: wtLang.tr("License"), footer: wtLang.tr("Free and open source — the projects below made it possible.")) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(licenseRows.enumerated()), id: \.offset) { index, row in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            LabeledContent(row.name, value: row.license)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                        }
                    }
                }

                WTSectionCard(header: wtLang.tr("Credits")) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(creditRows.enumerated()), id: \.offset) { index, row in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                            creditRow(name: row.name, role: row.role)
                        }
                    }
                    .padding(.vertical, 4)
                }

                WTSectionCard {
                    Button {
                        onShowFullLicense()
                    } label: {
                        Label(wtLang.tr("View Full License & Credits"), systemImage: "doc.text")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 20)
            // Taller than the floating pill + dots, so the
            // full-license row is never hidden behind them.
            .padding(.bottom, 120)
        }
    }

    private func creditRow(name: String, role: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RowIcon(systemImage: "cube")
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Text(wtLang.tr(role))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
