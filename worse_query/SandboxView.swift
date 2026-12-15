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

struct SandboxView: View {
    // Plain let, NOT @ObservedObject: log flushes (<=10x/s)
    // must not re-render the whole Sandbox page. Only the
    // extracted SandboxLogCard observes the console.
    let console: Console
    @EnvironmentObject private var lang: WTLangStore
    @Environment(\.openURL) private var openURL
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
    /// Successful Custom Resolution applies, observed so
    /// the row's lock badge flips live when the quota
    /// runs out. The row itself ALWAYS opens (2026-12-14):
    /// Restore Default inside must stay reachable for
    /// free even with the quota exhausted — only Apply
    /// is quota-gated, in WTResolutionView.
    @AppStorage("wt.resolutionApplyCount") private var resolutionApplyCount = 0
    /// SpringBoard Tweaks / SpringBoard Appearance
    /// quotas (2026-12-14): free 3x apply each, Plus
    /// 6x total each, Pro unlimited. Status Bar is
    /// fully free (2026-12-14), no quota.
    @AppStorage("wt.springBoardTweaksApplyCount") private var springBoardTweaksApplyCount = 0
    @AppStorage("wt.springBoardAppearanceApplyCount") private var springBoardAppearanceApplyCount = 0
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
    /// Liquid Glass on/off (2026-12-12): rendering stays
    /// exactly as-is when on; off swaps every glass card
    /// for a plain solid background (WTGlassCard reads the
    /// same key). On by default.
    @AppStorage("wt.liquidGlassEnabled") private var liquidGlassEnabled = true

    /// This build's version as recorded in the bundle
    /// (CFBundleShortVersionString), e.g. "3.7" — the same
    /// source the Tweaks tab's mini identity card reads.
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    /// Translated support value for the device card's Support
    /// row. Supported-via-hotd0g is checked FIRST: iOS 27.3
    /// beta 2 / beta 3 / RC are also isPartiallySupported
    /// (their rows stay partial for every gate and Tweaks stay
    /// locked), but Status Bar runs there via hotd0g, so their
    /// label is "Supported via hotd0g" (2026-12-13).
    private var supportValue: String {
        if SupportInfo.isPotentialSupported { return lang.tr("Supported via hotd0g") }
        if SupportInfo.isPartiallySupported { return lang.tr("Partially Supported") }
        if SupportInfo.isSupported { return lang.tr("Supported") }
        return lang.tr("Unsupported")
    }

    /// Sandbox-local header, restored to the v8.0 top
    /// (2026-12-12: the slideable banner is deleted by user
    /// order — "bagian banner hapus aja deh bagian atas kayak
    /// v8.0 tapi tetap dengan efek cahaya"). Mirrors
    /// WTPageHeader (13pt semibold kicker with 1.5 tracking in
    /// the accent color, 34pt bold title) with the
    /// subscription pill sitting tight beside the big title,
    /// exactly the v8.0 arrangement. The pill shows the active
    /// tier ("Plus" / "Pro", with a checkmark seal) when
    /// subscribed, otherwise "Get Subscriptions", and opens
    /// the same subscriptions sheet with the same tap sound.
    /// No support subtitle: the device card below carries the
    /// Model / iOS Version / Build / Support rows, and each
    /// fact shows once. Sandbox-only — WTPageHeader in
    /// SharedUI.swift is untouched, so no other tab changes.
    private var sandboxHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("WORKTWEAKS • SANDBOX")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(Color.accentColor)
                HStack(spacing: 8) {
                    Text("Sandbox")
                        .font(.system(size: 34, weight: .bold))
                        // One line, always — the pill beside it
                        // must not squeeze the title until it
                        // wraps; it shrinks slightly instead
                        // (v8.0 fix round 10, item 3).
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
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
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        NavigationStack {
            // Fix round 4, item 2: the Sandbox menu's content
            // shrinks subtly while scrolling down and grows
            // back while scrolling up (scroll-driven scale,
            // WTScrollScaleEffect). Motion only — no layout,
            // content, or wording change.
            WTGlassPage(scrollScaleEffect: true) {
                // Header block (v8.0 top, restored 2026-12-12
                // after the banner was deleted): kicker + big
                // "Sandbox" title + subscription pill beside
                // the title. Sandbox-only; WTPageHeader in
                // SharedUI.swift is untouched.
                // Item 19: same top drop-in as WTPageHeader
                // (fix round 9, item 7: the menu-switch
                // gravity motion — top only, never the whole
                // page, never the scroll).
                sandboxHeader.wtMenuTopDropIn()

                // Identity + device card (v8.0 front door):
                // app icon,
                // name, version, language version label and
                // the update notice on top; the device detail
                // rows live here and only here — plus the
                // language picker row and the mascot row,
                // unchanged.
                WTSectionCard() {
                    VStack(alignment: .leading, spacing: 0) {
                        // Front door identity (v8.0): app icon,
                        // name and version, "{Language} Version"
                        // under the name, and the update notice.
                        // No support line here — the Support row
                        // below carries it, once.
                        HStack(spacing: 14) {
                            // The real icon artwork for the
                            // current language — the same PNGs
                            // as the home-screen alternate
                            // icons, so the box follows the
                            // language live, in sync with the
                            // home-screen icon switch.
                            Image(uiImage: WTHeaderIcon.image(for: lang.language))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                // One Text with mixed fonts, so
                                // the version sits exactly on the
                                // "WorkTweaks" baseline. Version
                                // is a small caption (v8.0 fix
                                // round 4, item 1). lineLimit /
                                // minimumScaleFactor go OUTSIDE
                                // the parens: they are View-level
                                // modifiers, and the `+` needs
                                // both sides to be Text.
                                (Text("WorkTweaks")
                                    .font(.title3.weight(.semibold))
                                + Text(" v\(appVersion)")
                                    .font(.caption)
                                    .foregroundStyle(lang.theme.accent))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                Text(lang.language.versionLabel)
                                    // Wraps to two lines at large
                                    // Dynamic Type sizes instead
                                    // of truncating.
                                    .fixedSize(horizontal: false, vertical: true)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                // Update notice (fix round 10,
                                // Task H): shown only when a newer
                                // release exists on GitHub.
                                // Tapping opens the release page
                                // in Safari; nothing is
                                // downloaded or installed.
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
                                        .foregroundStyle(.green)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)

                        Divider()
                            .padding(.leading, 14)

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
                                // Supported via hotd0g reads in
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
                WTSectionCard(header: lang.tr("Tweaks"), headerIcon: SupportInfo.tweaksMenuUnlocked ? "slider.horizontal.3" : "lock.fill") {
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

                        Divider()
                            .padding(.vertical, 4)

                        // Liquid Glass — off replaces the glass
                        // card surface with a plain solid
                        // background everywhere, live.
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(lang.tr("Liquid Glass"), isOn: $liquidGlassEnabled)
                                .font(.subheadline.weight(.semibold))
                                .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                            Text(lang.tr("Turn off to use plain solid cards instead of Liquid Glass."))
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
                    // No animation on liquidGlassEnabled: toggling
                    // swaps every card surface app-wide; animating
                    // that swap re-rasters all glass at once.
                }

                // Utility menus — each opens its own page.
                // v7.0: grouped into labeled sections instead
                // of one long list; every row is still here.
                WTSectionCard(header: lang.tr("System"), headerIcon: "gearshape") {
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

                WTSectionCard(header: lang.tr("Media"), headerIcon: "photo") {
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

                WTSectionCard(header: lang.tr("v8.0 Feature"), headerIcon: "arrow.triangle.2.circlepath") {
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
                        // Disable OTA (2026-12-14): tvOS
                        // profile bundled in the app, no
                        // partial restore, no HIGH RISK.
                        utilityRow(lang.tr("Disable OTA"), systemImage: "arrow.down.circle") {
                            DisableOTAView()
                        }
                        Divider().padding(.leading, 14)
                        // iOS 18 Icon is FREE for everyone
                        // (2026-12-13) and hotd0g-delivered —
                        // no lock, no HIGH RISK badge.
                        utilityRow(lang.tr("iOS 18 Icon Pack"), systemImage: "square.grid.2x2") {
                            IconPackView()
                        }
                    }
                }

                WTSectionCard(header: lang.tr("v9.0 Feature"), headerIcon: "arrow.triangle.2.circlepath") {
                    VStack(alignment: .leading, spacing: 0) {
                        // No HIGH RISK badge on this row (same
                        // treatment as the Disable OTA menu
                        // itself): utilityRow, not
                        // highRiskUtilityRow.
                        utilityRow(lang.tr("Daemons"), systemImage: "cpu.fill") {
                            DaemonsView()
                        }
                        Divider().padding(.leading, 14)
                        // Status Bar customization is its own
                        // menu here in Sandbox, separate from
                        // Tweaks. Fully free (2026-12-14):
                        // no quota, no lock.
                        utilityRow(lang.tr("Status Bar"), systemImage: "antenna.radiowaves.left.and.right") {
                            WTStatusBarView()
                        }
                        Divider().padding(.leading, 14)
                        // SpringBoard Tweaks from Facet,
                        // hotd0g-delivered like Status Bar.
                        // Same quota; all-off reset stays free.
                        quotaRow(lang.tr("SpringBoard Tweaks"), systemImage: "switch.2",
                                 applyCount: springBoardTweaksApplyCount) {
                            WTSpringBoardView()
                        }
                        Divider().padding(.leading, 14)
                        // SpringBoard Appearance (passcode
                        // theme, hide icons, custom emoji
                        // info), hotd0g + BlobSwap. Same
                        // quota; Restore IconState stays free.
                        quotaRow(lang.tr("SpringBoard Appearance"), systemImage: "circle.lefthalf.filled",
                                 applyCount: springBoardAppearanceApplyCount) {
                            WTAppearanceTweaksView()
                        }
                        Divider().padding(.leading, 14)
                        // Camera Features (v10) from Facet,
                        // hotd0g-delivered like SpringBoard
                        // Tweaks. 5 switches Plus-locked,
                        // rest free, no quota.
                        utilityRow(lang.tr("Camera Features"), systemImage: "camera.fill") {
                            WTCameraFeaturesView()
                        }
                        Divider().padding(.leading, 14)
                        // Animation Speed (2026-12-14):
                        // UIAnimationDragCoefficient +
                        // ReduceMotionEnabled via hotd0g.
                        // Fully free (final user order
                        // 2026-12-14): no quota.
                        utilityRow(lang.tr("Animation Speed"), systemImage: "speedometer") {
                            WTAnimationSpeedView()
                        }
                        Divider().padding(.leading, 14)
                        // Change Screen Resolution
                        // (canvas_width/height): free 1x,
                        // Plus +3, Pro unlimited (user
                        // order 2026-12-13), hotd0g +
                        // BlobSwap.
                        proUtilityRow(lang.tr("Change Screen Resolution"), systemImage: "display") {
                            WTResolutionView()
                        }
                        Divider().padding(.leading, 14)
                        // Buy A Certificate: certificate
                        // needed by the hotd0g
                        // features above; order via web +
                        // Telegram / WhatsApp.
                        utilityRow(lang.tr("Buy A Certificate"), systemImage: "person.badge.key") {
                            WTBuyCertificateView()
                        }
                    }
                }

                WTSectionCard(header: lang.tr("Diagnostics"), headerIcon: "stethoscope") {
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

                WTSectionCard(header: lang.tr("Files & Sharing"), headerIcon: "folder") {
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


                WTSectionCard(header: lang.tr("Pairing & Airlift"), headerIcon: "airplane") {
                    VStack(alignment: .leading, spacing: 0) {
                        // Fix round 10, item 1: the built-in VPN
                        // menu is deleted — it needed an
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

                WTSectionCard(header: "Log", headerIcon: "terminal") {
                    VStack(alignment: .leading, spacing: 0) {
                        SandboxLogCard(console: console)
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
    /// row, the iOS 18 Icon Pack row, and the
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
    /// Disable OTA (fix round 4,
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

    /// Status Bar / SpringBoard Tweaks / SpringBoard
    /// Appearance row (quota 2026-12-14): free 3x apply,
    /// Plus 6 total, Pro unlimited — gold badge FREE 3x /
    /// PLUS / PRO like the Resolution row, plus a lock
    /// icon once the quota is exhausted. Unlike
    /// Resolution the row ALWAYS opens the page: restore
    /// / reset inside (Remove Status Bar, all-off apply,
    /// Restore IconState, show icons) is always free, so
    /// it must stay reachable; Apply itself locks to the
    /// paywall card inside the page.
    private func quotaRow<Destination: View>(_ title: String, systemImage: String, applyCount: Int, @ViewBuilder destination: () -> Destination) -> some View {
        let tier = SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none
        let total = tier == .plus
            ? SubscriptionStore.plusStatusBarSpringBoardTotalUses
            : SubscriptionStore.freeStatusBarSpringBoardUses
        let locked = tier != .pro && applyCount >= total
        let badge = tier == .pro ? "PRO" : (tier == .plus ? "PLUS" : "FREE 3x")
        return NavigationLink {
            destination()
        } label: {
            proRowLabel(title, systemImage: systemImage, badge: badge, locked: locked)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
    }

    /// Same look as utilityRow, with a gold badge after
    /// the label. Custom Resolution quota (user order
    /// 2026-12-13): free 1x apply for everyone, Plus
    /// +3, Pro unlimited. The row ALWAYS opens
    /// (2026-12-14): Restore Default is the safety exit
    /// and must stay reachable for free after the quota
    /// is exhausted — the lock badge only signals that
    /// Apply inside is quota-gated (WTResolutionView
    /// shows the paywall card there).
    /// Used for Change Screen Resolution.
    private func proUtilityRow<Destination: View>(_ title: String, systemImage: String, @ViewBuilder destination: () -> Destination) -> some View {
        let tier = SubscriptionTier(rawValue: subscriptionTierRaw) ?? .none
        let total = SubscriptionStore.freeResolutionUses
            + (tier == .plus ? SubscriptionStore.plusResolutionUses : 0)
        let quotaExhausted = tier != .pro && resolutionApplyCount >= total
        let badge = tier == .pro ? "PRO" : (tier == .plus ? "PLUS" : "FREE 3x")
        return NavigationLink {
            destination()
        } label: {
            proRowLabel(title, systemImage: systemImage, badge: badge, locked: quotaExhausted)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
    }

    private func proRowLabel(_ title: String, systemImage: String, badge: String, locked: Bool) -> some View {
        HStack(spacing: 10) {
            RowIcon(systemImage: systemImage)
            Text(title)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Text(badge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.yellow, in: Capsule())
            Spacer(minLength: 0)
            if locked {
                Image(systemName: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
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
            WTSectionCard(header: lang.tr("Target Path")) {
                TextField(lang.tr("Target"), text: $path)
                    .disabled(isConsumed)
                    .disableAutocorrection(true)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
            }
            .wtMenuTopDropIn()

            WTSectionCard(header: lang.tr("Escape")) {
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

            WTSectionCard(header: lang.tr("Utilities")) {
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
            WTSectionCard(header: lang.tr("Enumeration")) {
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
            WTSectionCard(header: "App Group", footer: lang.tr("Error -1 means the signed app cannot access its App Group container. Diagnostics reads the groups from your signed provisioning profile and probes them all. If it reports no signed groups, the IPA was signed without an App Group and must be re-signed with one — no name typed here can fix that.")) {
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


// MARK: - Sandbox log card (isolated console observation)

/// The ONLY Sandbox subview observing Console, so log
/// flushes re-render this card alone — not the whole page
/// of glass cards. Shows
/// a tail of the transcript; full log lives in the Log tab.
/// Follow-scroll is unanimated (animated scrollTo per flush
/// stole frames during operations).
private struct SandboxLogCard: View {
    @ObservedObject var console: Console

    private var tail: String {
        let out = console.output
        guard out.count > 8000 else { return out }
        return String(out.suffix(8000))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(tail)
                    .font(.system(.footnote, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("bottom")
            }
            .frame(height: 240)
            .onChange(of: console.output) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}
