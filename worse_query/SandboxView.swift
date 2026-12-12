import SwiftUI

// MARK: - Sandbox tab (v3.0: utilities as their own menus)
//
// The identity header and the "Start Tweaks Feature" master
// switch stay on the Sandbox home. Each utility group — Sandbox
// Escape, Path Enumeration, App Group — is now a menu row that
// opens its own page holding exactly the controls it had when
// they were stacked sections here. The console stays on the
// home, below the menu rows.
//
// Since v3.8 the pages render as free-standing Liquid Glass
// cards over the grouped background (WTGlassPage/WTSectionCard),
// the same construction as the Tweaks tab — presentation only;
// every control behaves exactly as before.

// MARK: - Glowing card edge (Sandbox, 2026-12-12)
//
// Every Sandbox card/box keeps its 3D glass line look and gains
// a neat light-blue glowing edge: a light-blue gradient stroke
// plus a soft blue shadow glow. One reusable modifier so the
// banner slides and every Sandbox section card match exactly.
// Tasteful in light and dark mode — the stroke is a mid light
// blue at partial opacity, never a saturated neon. WTSectionCard
// (SharedUI.swift) applies it to its card surface when a call
// site passes glowEdge: true; the banner slides apply it
// directly with their larger corner radius.

struct WTGlowEdge: ViewModifier {
    var cornerRadius: CGFloat = 16
    var enabled: Bool = true

    func body(content: Content) -> some View {
        if enabled {
            content
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.85),
                                    Color(red: 0.35, green: 0.65, blue: 1.0).opacity(0.35),
                                    Color(red: 0.55, green: 0.85, blue: 1.0).opacity(0.65),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                        .allowsHitTesting(false)
                }
                .shadow(color: Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.35), radius: 8, x: 0, y: 0)
                .shadow(color: Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.16), radius: 16, x: 0, y: 2)
        } else {
            content
        }
    }
}

extension View {
    /// Light-blue glowing edge (see WTGlowEdge above).
    func wtGlowEdge(cornerRadius: CGFloat = 16) -> some View {
        modifier(WTGlowEdge(cornerRadius: cornerRadius))
    }
}

struct SandboxView: View {
    @ObservedObject var console: Console
    @EnvironmentObject private var lang: WTLangStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Banner pager page (0 identity, 1 support, 2 features).
    /// No auto-advance — the user swipes; page dots show where
    /// they are.
    @State private var bannerPage = 0
    /// Automatic update detection (fix round 10, Task H): the
    /// shared checker runs once per launch from RootView; this
    /// view only observes its result for the notice below.
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var path = "/private/var/mobile/Containers/Shared/AppGroup/"
    @State private var sandboxHandle: Int64?
    @State private var groupText = AppGroupResolver.configuredGroup
    /// Language picker sheet (v7.0 flag-themed UI).
    @State private var showLanguagePicker = false
    /// Get Subscriptions sheet (Plus / Pro).
    @State private var showSubscriptions = false
    /// Subscription tier, observed so the header pill
    /// shows the active tier ("Plus" / "Pro") or
    /// "Get Subscriptions" when not subscribed.
    @AppStorage("wt.subscriptionTier") private var subscriptionTierRaw = ""

    /// Master switch for the Tweaks tab (v2.0): the Tweaks tab
    /// stays locked until this is turned on. Shared with the
    /// Tweaks tab gate via the same AppStorage key.
    @AppStorage("wt.tweaksFeatureEnabled") private var tweaksEnabled = false
    /// Tweaks UI choice (fix round 9, item 9 — the UI menu is
    /// back): "new" = New UI (v8.0 library layout, default),
    /// "aesthetic" = Aesthetic UI (v7.0 two-column layout),
    /// "simple" = Simple UI (v1.0 list layout). Same key the
    /// Tweaks tab reads, so the choice survives relaunch.
    /// Legacy "old" reads as Simple in the Tweaks tab.
    @AppStorage("wt.tweaksUIVersion") private var tweaksUIVersion = "new"
    /// UI sounds on/off (v5.1): soft tap on menus and
    /// features, soft swipe on tab switches. On by default.
    @AppStorage("wt.soundEffectsEnabled") private var soundEffectsEnabled = true
    /// Mascots on/off (fix round 10, Task F): when off, Tweaky
    /// and friends disappear from the UI. On by default.
    @AppStorage("wt.mascotsEnabled") private var mascotsEnabled = false

    /// This build's version as recorded in the bundle
    /// (CFBundleShortVersionString), e.g. "3.7" — the same
    /// source the Tweaks tab's mini identity card reads.
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    /// Translated support line for banner slide 2, e.g.
    /// "Supported iOS • iOS 27.0.1 (24A446)". Potential is
    /// checked FIRST: iOS 27.3 beta 2 / beta 3 / RC are also
    /// isPartiallySupported (their rows stay partial for every
    /// gate), but their label is "Potential Supported".
    private var supportLine: String {
        if SupportInfo.isPotentialSupported {
            return lang.tr("Potential Supported iOS • %@", SupportInfo.deviceSummary)
        }
        if SupportInfo.isPartiallySupported {
            return lang.tr("Partially Supported iOS • %@", SupportInfo.deviceSummary)
        }
        if SupportInfo.isSupported {
            return lang.tr("Supported iOS • %@", SupportInfo.deviceSummary)
        }
        return lang.tr("Unsupported iOS • %@", SupportInfo.deviceSummary)
    }

    /// Translated support value for the device card's Support
    /// row. Potential first, same reason as supportLine.
    private var supportValue: String {
        if SupportInfo.isPotentialSupported { return lang.tr("Potential Supported") }
        if SupportInfo.isPartiallySupported { return lang.tr("Partially Supported") }
        if SupportInfo.isSupported { return lang.tr("Supported") }
        return lang.tr("Unsupported")
    }

    /// Slideable top banner (2026-12-12): a 3-slide pager
    /// (swipe, page dots, no auto-advance) replacing the single
    /// indigo/purple banner, which repeated the device card's
    /// Model / iOS / Support facts. Each fact now lives once:
    ///   slide 1 — identity + subscription only, in a light
    ///     card matching the menu cards around it (adaptive
    ///     system colors, dark-mode safe — no indigo/purple);
    ///   slide 2 — iOS support status for this device plus the
    ///     supported-range summary;
    ///   slide 3 — headline feature showcase.
    /// The device card below keeps the Model / iOS Version /
    /// Build / Support detail rows and Language. All three
    /// slides share one height and the light-blue glowing
    /// edge (wtGlowEdge). Mascot clusters (Apple logo +
    /// iPhone-outline SF Symbols only) follow the Mascots
    /// toggle exactly. Sandbox-only — WTPageHeader in
    /// SharedUI.swift is untouched, so no other tab changes.
    private var sandboxBanner: some View {
        TabView(selection: $bannerPage) {
            bannerIdentitySlide.tag(0)
            bannerSupportSlide.tag(1)
            bannerFeaturesSlide.tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        // Dots sit on their own capsule so they stay visible
        // on the light first slide as well as the gradients.
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .frame(height: bannerHeight)
    }

    /// One shared slide height, growing with Dynamic Type so
    /// slide 2's range lines never clip at Large Text (the
    /// pager needs a definite height; the slides themselves
    /// are maxHeight: .infinity inside it).
    private var bannerHeight: CGFloat {
        if dynamicTypeSize >= .accessibility1 { return 460 }
        if dynamicTypeSize >= .xxxLarge { return 360 }
        if dynamicTypeSize >= .xxLarge { return 320 }
        return 238
    }

    /// Slide 1: app icon, WorkTweaks name, version chip,
    /// language version label, update notice, and the Get
    /// Subscriptions / tier pill — on the same light card
    /// surface as the menu cards around it
    /// (secondarySystemGroupedBackground over the grouped page
    /// background, primary/secondary text), so it follows the
    /// surrounding colors in light AND dark mode. No support
    /// or device lines here anymore (slide 2 / device card).
    private var bannerIdentitySlide: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                // The real icon artwork for the current
                // language — the same PNGs as the home-screen
                // alternate icons, so the banner follows the
                // language live, in sync with the home-screen
                // icon switch.
                Image(uiImage: WTHeaderIcon.image(for: lang.language))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color(.separator).opacity(0.6), lineWidth: 1)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("WORKTWEAKS • SANDBOX")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("WorkTweaks")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(lang.language.versionLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                // Version chip, from the bundle — the same
                // source the old identity card read.
                Text("v\(appVersion)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                    .overlay {
                        Capsule()
                            .stroke(Color(.separator).opacity(0.6), lineWidth: 1)
                    }
            }

            // Update notice (fix round 10, Task H): shown
            // only when a newer release exists on GitHub.
            // Tapping opens the release page in Safari;
            // nothing is downloaded or installed.
            if updateChecker.updateAvailable, let latest = updateChecker.latestVersion {
                Button {
                    SoundEffects.playTap()
                    if let url = updateChecker.latestReleaseURL {
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(lang.tr("Update available: v%@ — tap to view the release.", latest))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.green)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 10) {
                // The pill shows the active tier ("Plus" /
                // "Pro", with a checkmark seal) when
                // subscribed, otherwise "Get Subscriptions",
                // and opens the same subscriptions sheet.
                Button {
                    SoundEffects.playTap()
                    showSubscriptions = true
                } label: {
                    HStack(spacing: 4) {
                        if SubscriptionStore.hasSubscription {
                            Image(systemName: "checkmark.seal.fill")
                        }
                        Text(SubscriptionStore.hasSubscription
                            ? (SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none).displayName
                            : lang.tr("Get Subscriptions"))
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor, in: Capsule())
                    .shadow(color: Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.35), radius: 6, x: 0, y: 3)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                // Mascot cluster, bottom-trailing: Apple logo
                // + iPhone outlines, symbols only.
                bannerMascots(color: Color.accentColor.opacity(0.65), large: true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        // Room for the page dots below the pill row.
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                // Light card surface matching the menu cards
                // around the banner; adaptive, so dark mode
                // gets the dark card, never a hardcoded white.
                Color(.secondarySystemGroupedBackground)
                // Faint light-blue wash tying the slide to the
                // glowing edge — a tint, not a colored banner.
                LinearGradient(
                    colors: [
                        Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.14),
                        Color.clear,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .wtGlowEdge(cornerRadius: 24)
        // Inset so the glow is not clipped by the pager page.
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    /// Slide 2: iOS support info — this device's support
    /// status (supportLine) and the supported-range summary,
    /// reusing SupportInfo's ranges. Blue/teal gradient (a
    /// different color from slide 1 is fine here). The
    /// potential range and, on a potential device, the status
    /// line itself render in pale green.
    private var bannerSupportSlide: some View {
        // Fixed pale green for this dark gradient: the adaptive
        // wtPotentialSupported would resolve to its darker
        // light-mode value here and lose contrast.
        let paleGreen = Color(red: 0.68, green: 0.92, blue: 0.72)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Text(lang.tr("Supported iOS Versions"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                bannerMascots(color: Color.white.opacity(0.55), large: false)
            }

            HStack(alignment: .center, spacing: 6) {
                Image(systemName: SupportInfo.isSupported ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                Text(supportLine)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(SupportInfo.isPotentialSupported ? paleGreen : Color.white)

            VStack(alignment: .leading, spacing: 5) {
                bannerRangeLine(
                    systemImage: "checkmark.circle.fill",
                    text: lang.tr("Full support: iOS 27.0 beta 1–27.3 beta 1"),
                    color: Color.white.opacity(0.88)
                )
                bannerRangeLine(
                    systemImage: "circle.lefthalf.filled",
                    text: lang.tr("Partially Supported: iOS 17, 18 and 26 — App Data & Airlift"),
                    color: Color.white.opacity(0.88)
                )
                bannerRangeLine(
                    systemImage: "sparkles",
                    text: lang.tr("Potential Supported: iOS 27.3 beta 2, beta 3 and RC — partial restore, App Data may work"),
                    color: paleGreen
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.42, blue: 0.52),
                    Color(red: 0.05, green: 0.34, blue: 0.74),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .wtGlowEdge(cornerRadius: 24)
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    /// One supported-range line on banner slide 2.
    private func bannerRangeLine(systemImage: String, text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .padding(.top, 1)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(color)
    }

    /// Slide 3: headline feature showcase — existing
    /// localized feature names with their menu SF Symbols,
    /// on an emerald gradient. Showcase only: the rows are
    /// not buttons, the real menus stay below.
    private var bannerFeaturesSlide: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Text(lang.tr("Features"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.white)
                Spacer(minLength: 0)
                bannerMascots(color: Color.white.opacity(0.55), large: false)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                ],
                spacing: 8
            ) {
                bannerFeatureChip(systemImage: "slider.horizontal.3", title: lang.tr("Tweaks"))
                bannerFeatureChip(systemImage: "cpu.fill", title: lang.tr("Daemons"))
                bannerFeatureChip(systemImage: "shippingbox.fill", title: lang.tr("Deploy Package"))
                bannerFeatureChip(systemImage: "person.2.fill", title: lang.tr("Community"))
                bannerFeatureChip(systemImage: "folder.fill", title: lang.tr("App Data"))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.50, blue: 0.36),
                    Color(red: 0.03, green: 0.38, blue: 0.48),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .wtGlowEdge(cornerRadius: 24)
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    /// One feature chip on banner slide 3.
    private func bannerFeatureChip(systemImage: String, title: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.16), in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.white.opacity(0.25), lineWidth: 1)
        }
    }

    /// Mascot cluster for a banner slide: several Apple-logo
    /// + iPhone-outline SF Symbols (symbols only, never
    /// photos), slightly overlapping on one baseline.
    /// Decoration only, hidden entirely when the Mascots
    /// toggle is off — same switch as every other mascot.
    @ViewBuilder
    private func bannerMascots(color: Color, large: Bool) -> some View {
        if mascotsEnabled {
            HStack(alignment: .bottom, spacing: large ? -5 : -4) {
                Image(systemName: "apple.logo")
                    .font(.system(size: large ? 24 : 18, weight: .medium))
                Image(systemName: "iphone.gen1")
                    .font(.system(size: large ? 30 : 22, weight: .light))
                Image(systemName: "iphone")
                    .font(.system(size: large ? 38 : 27, weight: .light))
                if large {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 18, weight: .medium))
                }
            }
            .foregroundStyle(color)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    var body: some View {
        NavigationStack {
            // Fix round 4, item 2: the Sandbox menu's content
            // shrinks subtly while scrolling down and grows
            // back while scrolling up (scroll-driven scale,
            // WTScrollScaleEffect). Motion only — no layout,
            // content, or wording change.
            WTGlassPage(scrollScaleEffect: true) {
                // Slideable top banner (2026-12-12): 3 slides —
                // identity + subscription (light card), iOS
                // support status, feature showcase — with page
                // dots and the glowing edge. Sandbox-only;
                // WTPageHeader in SharedUI.swift is untouched.
                // Item 19: same top drop-in as WTPageHeader
                // (fix round 9, item 7: the menu-switch
                // gravity motion — top only, never the whole
                // page, never the scroll).
                sandboxBanner.wtMenuTopDropIn()

                // Device card: the device detail rows live
                // here and only here (banner slide 1 is
                // identity + subscription, slide 2 is the
                // support status summary) — plus the language
                // picker row and the mascot row, unchanged.
                WTSectionCard(glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Compact device details, from the same data
                        // the support gate already computes. Rows
                        // only (v8.0 fix round 2): the front-photo
                        // preview is gone — it showed the wrong
                        // phone (iPhone 16e) for this device.
                        VStack(alignment: .leading, spacing: 6) {
                            deviceInfoRow(lang.tr("Model"), machineName())
                            deviceInfoRow(lang.tr("iOS Version"), SupportInfo.deviceVersion)
                            deviceInfoRow(lang.tr("Build"), SupportInfo.deviceBuild)
                            deviceInfoRow(
                                lang.tr("Support"),
                                supportValue,
                                // Potential Supported reads in
                                // faded green; every other status
                                // keeps the plain value color.
                                valueColor: SupportInfo.isPotentialSupported ? Color.wtPotentialSupported : nil
                            )
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)

                        Divider()
                            .padding(.leading, 14)

                        // Language picker row: language name
                        // only, no flag; tapping opens the
                        // 5-language sheet.
                        Button {
                            showLanguagePicker = true
                        } label: {
                            HStack(spacing: 10) {
                                Text(lang.tr("Language"))
                                    .font(.subheadline)
                                Spacer(minLength: 0)
                                Text(lang.language.displayName)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })

                        Divider()
                            .padding(.leading, 14)

                        // iPhone mascots back in their own row
                        // below the Language row (restored
                        // 2026-12-10 — fix round 10 removed them;
                        // the user asked for the iPhone mascot
                        // back in the Sandbox menu). The row is
                        // the Apple logo + iPhone-outline symbols
                        // only (fix round 6 rule) — never real
                        // photos — in reserved space, so it never
                        // overlaps anything. Hidden when mascots
                        // are off (the toggle below).
                        WTCardMascotRow(variant: 2)
                    }
                }
                .sheet(isPresented: $showLanguagePicker) {
                    LanguagePickerSheet()
                }

                // Master switch for the Tweaks feature. Locked
                // by iOS version (worse_query escape range):
                // the toggle is disabled and the card shows a
                // lock icon outside iOS 27.0 dev beta 1 –
                // 27.3 beta 1 — the Tweaks tab shows its locked
                // page there instead of the menus.
                WTSectionCard(header: lang.tr("Tweaks"), headerIcon: SupportInfo.tweaksMenuUnlocked ? "slider.horizontal.3" : "lock.fill", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(lang.tr("Start Tweaks Feature"), isOn: $tweaksEnabled)
                            .font(.subheadline.weight(.semibold))
                            .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                            .disabled(!SupportInfo.tweaksMenuUnlocked)
                        if SupportInfo.tweaksMenuUnlocked {
                            Text(lang.tr("Unlocks the Tweaks tab. Turn this on to start using tweaks."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(lang.tr("Tweaks are locked on this iOS version — they need iOS 27.0 developer beta 1 through iOS 27.3 beta 1."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Divider()
                            .padding(.vertical, 4)

                        // Tweaks UI choice (fix round 9, item 9 —
                        // the UI menu is back): New UI is the
                        // current v8.0 library layout, Aesthetic
                        // UI is the v7.0 two-column layout, Simple
                        // UI is the v1.0 list layout. Applies to
                        // the Tweaks tab only.
                        VStack(alignment: .leading, spacing: 6) {
                            Text(lang.tr("Tweaks UI"))
                                .font(.subheadline.weight(.semibold))
                            Picker(lang.tr("Tweaks UI"), selection: $tweaksUIVersion) {
                                Text(lang.tr("New UI")).tag("new")
                                Text(lang.tr("Aesthetic UI")).tag("aesthetic")
                                Text(lang.tr("Simple UI")).tag("simple")
                            }
                            .pickerStyle(.segmented)
                            Text(lang.tr("Applies to the Tweaks tab only."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Divider()
                            .padding(.vertical, 4)

                        // UI sounds — soft tap on menus and
                        // features, soft swipe on tab switches.
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(lang.tr("Sound Effects"), isOn: $soundEffectsEnabled)
                                .font(.subheadline.weight(.semibold))
                                .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                            Text(lang.tr("Plays a soft sound when you tap menus and features. Respects the silent switch."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Divider()
                            .padding(.vertical, 4)

                        // Mascots — Tweaky and friends on cards,
                        // page headers and the intro. Off removes
                        // them from the UI (fix round 10, Task F).
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(lang.tr("Mascots"), isOn: $mascotsEnabled)
                                .font(.subheadline.weight(.semibold))
                                .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                            Text(lang.tr("Show Tweaky and friends on cards and in the intro."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    // Master switch and sounds toggle
                    // animate instead of snapping (v8.0).
                    .animation(.wtMenu, value: tweaksEnabled)
                    .animation(.wtMenu, value: tweaksUIVersion)
                    .animation(.wtMenu, value: soundEffectsEnabled)
                    .animation(.wtMenu, value: mascotsEnabled)
                }

                // Utility menus — each opens its own page.
                // v7.0: grouped into labeled sections instead
                // of one long list; every row is still here.
                WTSectionCard(header: lang.tr("System"), headerIcon: "gearshape", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        utilityRow("Sandbox Escape", systemImage: "lock.open") {
                            SandboxEscapePage(path: $path, sandboxHandle: $sandboxHandle)
                        }
                        Divider().padding(.leading, 14)
                        utilityRow(lang.tr("Path Enumeration"), systemImage: "list.bullet.indent") {
                            PathEnumerationPage(path: path)
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("App Group", systemImage: "person.2") {
                            AppGroupPage(groupText: $groupText)
                        }
                    }
                }

                WTSectionCard(header: lang.tr("Media"), headerIcon: "photo", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            RowIcon(systemImage: "externaldrive.fill")
                            Text(lang.tr("Disable Full Liquid Glass"))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(lang.tr("(PC only)"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Image(systemName: "lock.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        Divider().padding(.leading, 14)
                        utilityRow("PosterBoard", systemImage: "photo") {
                            PosterBoardView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow(lang.tr("Cache Data Cleaner"), systemImage: "trash") {
                            CacheCleanerView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Splash Ad Cache Lock", systemImage: "shield.slash") {
                            AdCacheBlockerView()
                        }
                    }
                }

                WTSectionCard(header: lang.tr("v8.0 Feature"), headerIcon: "arrow.triangle.2.circlepath", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        highRiskUtilityRow(lang.tr("Disable Thermal"), systemImage: "thermometer") {
                            DisableThermalView()
                        }
                        Divider().padding(.leading, 14)
                        // Fix round 6, addition: Enable Thermal
                        // gets the HIGH RISK badge too, after
                        // the name like every other v8.0 Feature
                        // row (round 4, item 3) — until now it
                        // was the one row without a badge.
                        highRiskUtilityRow(lang.tr("Enable Thermal"), systemImage: "arrow.uturn.backward") {
                            EnableThermalView()
                        }
                        Divider().padding(.leading, 14)
                        highRiskUtilityRow(lang.tr("Disable Dynamic Island"), systemImage: "iphone") {
                            DisableDynamicIslandView()
                        }
                        Divider().padding(.leading, 14)
                        highRiskUtilityRow(lang.tr("Disable OTA"), systemImage: "arrow.down.circle") {
                            DisableOTAView()
                        }
                        Divider().padding(.leading, 14)
                        if SubscriptionStore.hasSubscription {
                            highRiskUtilityRow(lang.tr("iOS 18 Icon Pack"), systemImage: "square.grid.2x2") {
                                IconPackView()
                            }
                        } else {
                            // Locked 100% (v8.0 fix round 2): the
                            // row must NOT open at all for
                            // non-subscribers — no NavigationLink,
                            // no in-menu lock card. Same treatment
                            // as the Disable Full Liquid Glass
                            // "(PC only)" row above: a static row
                            // with a lock icon and no chevron.
                            // Only subscribers reach IconPackView.
                            HStack(spacing: 10) {
                                RowIcon(systemImage: "square.grid.2x2")
                                Text(lang.tr("iOS 18 Icon Pack"))
                                    .font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(lang.tr("HIGH RISK"))
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color.red, in: Capsule())
                                Spacer(minLength: 0)
                                Image(systemName: "lock.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                        }
                    }
                }

                WTSectionCard(header: lang.tr("v9.0 Feature"), headerIcon: "arrow.triangle.2.circlepath", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        // No HIGH RISK badge on this row (same
                        // treatment as the Disable OTA menu
                        // itself): utilityRow, not
                        // highRiskUtilityRow.
                        utilityRow(lang.tr("Daemons"), systemImage: "cpu.fill") {
                            DaemonsView()
                        }
                    }
                }

                WTSectionCard(header: lang.tr("Diagnostics"), headerIcon: "stethoscope", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        utilityRow("Battery & Thermal", systemImage: "battery.100") {
                            BatteryDiagnosticsView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Jetsam & Crash", systemImage: "doc.text.magnifyingglass") {
                            CrashDiagnosticsView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow(lang.tr("Configuration Profiles"), systemImage: "person.badge.key") {
                            ProfileViewerView()
                        }
                    }
                }

                WTSectionCard(header: lang.tr("Files & Sharing"), headerIcon: "folder", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        utilityRow(lang.tr("App Data"), systemImage: "folder") {
                            AppDataView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Adnan.120hz Repository", systemImage: "shippingbox") {
                            RepositoryView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Plus", systemImage: "shippingbox.fill") {
                            DeployPackageFileSubscriptionsView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Pro", systemImage: "crown.fill") {
                            DeployPackageProSubscriptionsView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow(lang.tr("Community"), systemImage: "person.2.fill") {
                            CommunityRepositoryView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Save Vault", systemImage: "archivebox") {
                            SaveVaultView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Wi-Fi File Sharing", systemImage: "wifi") {
                            WiFiShareView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Voice Memos & AI Cache", systemImage: "waveform") {
                            VoiceMemosAIView()
                        }
                    }
                }


                WTSectionCard(header: lang.tr("Pairing & Airlift"), headerIcon: "airplane", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Fix round 10, item 1: the built-in VPN
                        // menu is deleted — it needed a paid
                        // Apple Developer account. The pairing
                        // file row stays; the VPN tunnel comes
                        // from the user's own VPN app.
                        utilityRow(lang.tr("Get Pairing File"), systemImage: "key.fill") {
                            PairingView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow("Airlift", systemImage: "airplane") {
                            AirliftView()
                        }
                        Divider().padding(.leading, 14)
                        utilityRow(lang.tr("All data changed"), systemImage: "clock.arrow.circlepath") {
                            AllDataChangedView()
                        }
                    }
                }

                WTSectionCard(header: "Log", headerIcon: "terminal", glowEdge: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollViewReader { proxy in
                            ScrollView {
                                Text(console.output)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id("bottom")
                            }
                            .frame(height: 240)
                            .onChange(of: console.output) { _, _ in
                                // Item 19: the follow-scroll uses
                                // the short menu ease, not the
                                // 0.65s intro spring — a new log
                                // line arrives often, and stacking
                                // a long spring per line would lag
                                // behind the output.
                                withAnimation(.wtMenu) {
                                    proxy.scrollTo("bottom", anchor: .bottom)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 6)

                        Divider()
                            .padding(.leading, 14)

                        Button {
                            console.output = ""
                        } label: {
                            Text(lang.tr("Clear"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Sandbox")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSubscriptions) {
                GetSubscriptionsView(paywall: false)
            }
        }
    }

    /// One Sandbox home utility row: the row's label on the
    /// left, a chevron on the right, the whole row tappable.
    /// The icon is RowIcon (v8.0 fix round 4, item 4), not a
    /// bare Label: RowIcon fixes the icon slot to min 30pt
    /// at .body size, so this row's label starts at the
    /// same leading edge as the Disable Full Liquid Glass
    /// row, the locked iOS 18 Icon Pack row, and the
    /// high-risk rows — a Label icon is only as wide as
    /// its glyph, so labels used to start at different x.
    private func utilityRow<Destination: View>(_ title: String, systemImage: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 10) {
                RowIcon(systemImage: systemImage)
                Text(title)
                    .font(.subheadline)
                    // Wrap the label instead of truncating it at
                    // Large Text.
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
    }

    /// Same as utilityRow, but with a red HIGH RISK badge
    /// AFTER the row label (v8.0 fix round 4, item 2):
    /// "Name [HIGH RISK]" — the feature name stays in
    /// front, the badge goes at the back. Used for
    /// Disable Thermal, Disable Dynamic Island,
    /// iOS 18 Icon Pack, and Disable OTA (fix round 4,
    /// item 3). The icon is RowIcon, like every other
    /// Sandbox row, so the label starts at the same
    /// leading edge (fix round 4, item 4).
    private func highRiskUtilityRow<Destination: View>(_ title: String, systemImage: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 10) {
                RowIcon(systemImage: systemImage)
                Text(title)
                    .font(.subheadline)
                    // Wrap the label instead of truncating it at
                    // Large Text.
                    .fixedSize(horizontal: false, vertical: true)
                Text(lang.tr("HIGH RISK"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.red, in: Capsule())
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
    }

    /// One label/value line of the identity card's device-details
    /// block.
    private func deviceInfoRow(_ label: String, _ value: String, valueColor: Color? = nil) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                // Long values (build strings) wrap instead of
                // truncating at Large Text.
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(valueColor ?? Color.primary)
                .fontWeight(valueColor == nil ? .regular : .semibold)
        }
        .font(.caption)
    }
}

// MARK: - Sandbox Escape page
//
// Target Path field + Consume / Release Sandbox Extension, plus
// Share Contents, which acts on the same target path.

struct SandboxEscapePage: View {
    @EnvironmentObject private var lang: WTLangStore
    @Binding var path: String
    @Binding var sandboxHandle: Int64?

    private var isConsumed: Bool {
        (sandboxHandle ?? -255) > 0
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: lang.tr("Target Path"), glowEdge: true) {
                TextField(lang.tr("Target"), text: $path)
                    .disabled(isConsumed)
                    .disableAutocorrection(true)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
            }
            .wtMenuTopDropIn()

            WTSectionCard(header: lang.tr("Escape"), glowEdge: true) {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        sandboxHandle = consumeExtension(path)
                    } label: {
                        Text(lang.tr("Consume Sandbox Extension"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(path.isEmpty || isConsumed)

                    Divider()
                        .padding(.leading, 14)

                    Button {
                        if let handle = sandboxHandle {
                            releaseExtension(handle)
                        }
                        sandboxHandle = nil
                    } label: {
                        Text(lang.tr("Release Sandbox Extension"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                    .disabled(!isConsumed)
                }
                // Consume/release state changes animate
                // instead of snapping (v8.0 menu motion).
                .animation(.wtMenu, value: isConsumed)
            }

            WTSectionCard(header: lang.tr("Utilities"), glowEdge: true) {
                ShareLink(item: URL(fileURLWithPath: path)) {
                    Label(lang.tr("Share Contents"), systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                }
                .disabled(path.isEmpty)
            }
        }
        .navigationTitle("Sandbox Escape")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Path Enumeration page
//
// Enumerates the paths under the Sandbox tab's target path.

struct PathEnumerationPage: View {
    @EnvironmentObject private var lang: WTLangStore
    let path: String

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: lang.tr("Enumeration"), glowEdge: true) {
                VStack(alignment: .leading, spacing: 0) {
                    // Reliable, but insanely slow
                    Button {
                        leakPaths(path)
                    } label: {
                        Text("Get Paths (pathleak)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }

                    Divider()
                        .padding(.leading, 14)

                    // Only works on directories that can get a parent
                    // directory extension (AppGroup and System on 27.x)
                    Button {
                        listPaths(path)
                    } label: {
                        Text("Get Paths (parentdir)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
                .disabled(path.isEmpty)
            }
            .wtMenuTopDropIn()
        }
        .navigationTitle(lang.tr("Path Enumeration"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - App Group page
//
// App Group ID field + Save + Diagnostics, with the explanation
// of what error -1 means.

struct AppGroupPage: View {
    @EnvironmentObject private var lang: WTLangStore
    @Binding var groupText: String

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: "App Group", footer: lang.tr("Error -1 means the signed app cannot access its App Group container. Diagnostics reads the groups from your signed provisioning profile and probes them all. If it reports no signed groups, the IPA was signed without an App Group and must be re-signed with one — no name typed here can fix that."), glowEdge: true) {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("App Group ID", text: $groupText)
                        .disableAutocorrection(true)
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)

                    Divider()
                        .padding(.leading, 14)

                    Button {
                        AppGroupResolver.configuredGroup = groupText
                        print("[AppGroup] configured group set to: \(groupText)")
                        AppGroupResolver.logDiagnostics()
                    } label: {
                        Text(lang.tr("Save App Group ID"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }

                    Divider()
                        .padding(.leading, 14)

                    Button {
                        AppGroupResolver.logDiagnostics()
                    } label: {
                        Text(lang.tr("App Group Diagnostics"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                    }
                }
            }
            .wtMenuTopDropIn()
        }
        .navigationTitle("App Group")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Language picker sheet (v7.0)
//
// The twenty languages plus a System choice, shown by
// name text only (no flag graphics). Tapping one switches
// the language immediately — the whole app re-translates
// and re-themes with no restart. The System row carries
// the iOS Settings globe (a real SF Symbol, no PNG) and
// shows the resolved language underneath.

struct LanguagePickerSheet: View {
    @EnvironmentObject private var lang: WTLangStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(WTLanguage.allCases) { language in
                        Button {
                            lang.setLanguage(language.rawValue)
                            SoundEffects.playTap()
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                if language == .system {
                                    // The iOS Settings Language &
                                    // Region row uses a globe: the
                                    // real SF Symbol, not drawn
                                    // artwork. No PNG for this row.
                                    // Picker rows are otherwise
                                    // text-only (no flag graphics),
                                    // so the globe sits at the
                                    // leading edge in the same
                                    // HStack, at row-text size.
                                    Image(systemName: "globe")
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(lang.tr("System"))
                                            .foregroundStyle(.primary)
                                        // What System resolves to
                                        // RIGHT NOW, even when the
                                        // current selection is a
                                        // concrete language — so
                                        // this must resolve live,
                                        // not read lang.language.
                                        Text(WTSystemLanguage.resolve().displayName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } else {
                                    Text(language.displayName)
                                        .foregroundStyle(.primary)
                                }
                                Spacer()
                                // Compare the SELECTION, not the
                                // effective language: with System
                                // selected, lang.language is the
                                // resolved language, and comparing
                                // that would checkmark two rows.
                                if lang.selection == language {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(lang.theme.accent)
                                }
                            }
                        }
                    }
                } footer: {
                    Text(lang.tr("Follow the language set in iOS Settings. Falls back to English when your system language is not supported."))
                }
            }
            .navigationTitle(lang.tr("Language"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.tr("Done")) { dismiss() }
                }
            }
        }
    }
}
