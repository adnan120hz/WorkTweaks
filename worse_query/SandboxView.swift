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
    @ObservedObject var console: Console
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

    /// Translated support line under the app name, e.g.
    /// "Supported iOS • iOS 27.0.1 (24A446)".
    private var supportLine: String {
        if SupportInfo.isPartiallySupported {
            return lang.tr("Partially Supported iOS • %@", SupportInfo.deviceSummary)
        }
        if SupportInfo.isSupported {
            return lang.tr("Supported iOS • %@", SupportInfo.deviceSummary)
        }
        return lang.tr("Unsupported iOS • %@", SupportInfo.deviceSummary)
    }

    /// Translated support value for the device-details rows.
    private var supportValue: String {
        if SupportInfo.isPartiallySupported { return lang.tr("Partially Supported") }
        if SupportInfo.isSupported { return lang.tr("Supported") }
        return lang.tr("Unsupported")
    }

    /// 3105-style top banner (2026-12-12): the Sandbox menu
    /// opens with a full-width gradient store banner instead
    /// of the plain text header — app icon, kicker, big
    /// "WorkTweaks", version chip, language version label,
    /// support line, device line (model + iOS version, the
    /// same values the identity card's rows show), update
    /// notice, and the Get Subscriptions / tier pill as a
    /// white capsule in the banner's bottom row. The
    /// iPhone-outline symbol at bottom-trailing is the
    /// mascot (SF Symbol only, fix round 6 rule) and follows
    /// the Mascots toggle. Everything the old header and the
    /// identity card's top block showed lives here now; the
    /// card below keeps device details, Language, and the
    /// mascot row. Sandbox-only — WTPageHeader in
    /// SharedUI.swift is untouched, so no other tab changes.
    private var sandboxBanner: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("WORKTWEAKS • SANDBOX")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("WorkTweaks")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(lang.language.versionLabel)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                // Version chip, from the bundle — the same
                // source the old identity card read.
                Text("v\(appVersion)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.18), in: Capsule())
                    .overlay {
                        Capsule()
                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: SupportInfo.isSupported ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    Text(supportLine)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: "iphone")
                    Text("\(machineName()) • iOS \(SupportInfo.deviceVersion)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.white.opacity(0.92))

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
                    .foregroundStyle(Color(red: 0.55, green: 0.95, blue: 0.65))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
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
                    .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.45))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white, in: Capsule())
                    .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 3)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                if mascotsEnabled {
                    Image(systemName: "iphone")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.13, green: 0.10, blue: 0.42),
                        Color(red: 0.10, green: 0.28, blue: 0.72),
                        Color(red: 0.38, green: 0.18, blue: 0.78),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                // Soft decorative glow, top-trailing.
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 190, height: 190)
                    .blur(radius: 28)
                    .offset(x: 120, y: -95)
                // Smaller violet glow, bottom-leading.
                Circle()
                    .fill(Color(red: 0.62, green: 0.36, blue: 0.98).opacity(0.35))
                    .frame(width: 130, height: 130)
                    .blur(radius: 30)
                    .offset(x: -110, y: 80)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: Color(red: 0.16, green: 0.12, blue: 0.45).opacity(0.35), radius: 16, x: 0, y: 8)
    }

    var body: some View {
        NavigationStack {
            // Fix round 4, item 2: the Sandbox menu's content
            // shrinks subtly while scrolling down and grows
            // back while scrolling up (scroll-driven scale,
            // WTScrollScaleEffect). Motion only — no layout,
            // content, or wording change.
            WTGlassPage(scrollScaleEffect: true) {
                // 3105-style top banner (2026-12-12): gradient
                // store banner carrying the icon, app name,
                // version chip, support/device lines, update
                // notice, and the subscription pill. Reuses
                // existing strings only, so the banner adds no
                // new translation keys. Sandbox-only;
                // WTPageHeader in SharedUI.swift is untouched.
                // Item 19: same top drop-in as WTPageHeader
                // (fix round 9, item 7: the menu-switch
                // gravity motion — top only, never the whole
                // page, never the scroll).
                sandboxBanner.wtMenuTopDropIn()

                // Device card: the identity block (icon, name,
                // version, support line, update notice) moved
                // into the banner above (2026-12-12); this card
                // keeps the device details, the language picker
                // row, and the mascot row, unchanged.
                WTSectionCard {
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
                            deviceInfoRow(lang.tr("Support"), supportValue)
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

                WTSectionCard(header: lang.tr("v9.0 Feature"), headerIcon: "arrow.triangle.2.circlepath") {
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

                WTSectionCard(header: "Log", headerIcon: "terminal") {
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
    private func deviceInfoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                // Long values (build strings) wrap instead of
                // truncating at Large Text.
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.trailing)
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
