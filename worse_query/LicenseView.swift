import SwiftUI

// MARK: - License & Credits
//
// WorkTweaks is built on open-source work. This page credits every
// upstream project and person whose code or technique ships in the app.
//
// Since v3.8 the page renders as Liquid Glass cards (WTGlassPage),
// like every other page — presentation only; the credits and
// license texts are unchanged, apart from the 3105 reference the
// user asked to add below.

struct LicenseView: View {
    @EnvironmentObject private var wtLang: WTLangStore

    var body: some View {
        WTGlassPage {
            WTSectionCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WorkTweaks")
                        .font(.title3.weight(.bold))
                    Text(wtLang.tr("A MobileGestalt tweak app for iOS 26/27, built on the open-source projects credited below. Use at your own risk — tweaks modify system files."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .wtMenuTopDropIn()

            WTSectionCard(header: wtLang.tr("Compatibility — Supported iOS Versions & Builds"), footer: wtLang.tr("WorkTweaks only opens on the builds listed above: the app checks your device's build at launch, and any other build gets the \"not supported\" screen instead of the app. On iOS 17, iOS 18 and iOS 26 support is partial (App Data, Airlift and Status Bar via hotd0g). On iOS 27.3 beta 2, beta 3 and RC, Status Bar is supported via hotd0g and partial restore runs, but the Tweaks menu stays locked because worse_query is patched there. Developed and tested on iOS 27.0.1 (24A446).")) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(SupportInfo.displayedReleases.enumerated()), id: \.element.id) { index, release in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 14)
                        }
                        SupportedReleaseRow(release: release)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                    }
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Developer")) {
                VStack(alignment: .leading, spacing: 0) {
                    creditRow(
                        title: "Adnan.120hz on TikTok",
                        detail: wtLang.tr("Follow for updates, demos and new tweaks."),
                        url: "https://www.tiktok.com/@adnan.120hz?_r=1&_t=ZS-9BFSZLWsbbw"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "adnan120hz on GitHub",
                        detail: wtLang.tr("The developer's GitHub profile."),
                        url: "https://github.com/adnan120hz"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "WorkTweaks source code",
                        detail: wtLang.tr("This app's own repository — issues and contributions welcome."),
                        url: "https://github.com/adnan120hz/WorkTweaks"
                    )
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Core System & Tweak Engine")) {
                VStack(alignment: .leading, spacing: 0) {
                    creditRow(
                        title: "ForceQuit OS — worse_query",
                        detail: wtLang.tr("The core system: the sandbox escape and MobileGestalt access this whole app is built on."),
                        url: "https://github.com/forcequitOS/worse_query"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "hotd0g — by Simon Münch (lostfnm)",
                        detail: wtLang.tr("The sandbox escape behind Status Bar customization (VoiceShortcuts bookmark scope grant), supporting iOS 17 to 27.3 RC — including versions where worse_query is patched."),
                        url: "https://github.com/adnan120hz/hotd0g"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Facet — by huamidev",
                        detail: wtLang.tr("Facet powers the Status Bar system (StatusBarOverrides archive encoding and the hotd0g grant flow), the iOS 18 Icon delivery, the SpringBoard Tweaks switch catalog, and the Camera Features switch catalog."),
                        url: "https://github.com/huami1314/Facet"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "LSNguyen",
                        detail: wtLang.tr("Told us the missing requirement: iCloud Drive Sync must be ON for the hotd0g Status Bar features to work."),
                        url: "https://github.com/lsnguyen"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "mond — by rooootdev",
                        detail: wtLang.tr("The CacheExtra key knowledge — the tweak-key research the WorkTweaks tweak catalog is built on."),
                        url: "https://github.com/rooootdev/mond"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Nugget — by leminlimez",
                        detail: wtLang.tr("The file-based CacheData pattern method used by Enable iPadOS Mode (MobileGestaltCacheDataTweak), and the partial-restore mechanisms for Disable Thermal and Disable Dynamic Island."),
                        url: "https://github.com/leminlimez/Nugget"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "WorkSlop — by adnan120hz",
                        detail: wtLang.tr("The iOS 18 icon pack (WebClip) method, and the original partial-restore engine the five v8.0 features were first built on."),
                        url: "https://github.com/adnan120hz/WorkSlop-Mobile-New"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Golden Nugget Engine — by GoldensHQ",
                        detail: wtLang.tr("The partial-restore method and engine behind the v8.0 partial-restore features (Disable/Enable Thermal, Disable Dynamic Island): protective backup pull, prune, MBFile rows and MBDB synthesis."),
                        url: "https://github.com/GoldensHQ/GoldenNugget-mobile"
                    )
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Reference")) {
                VStack(alignment: .leading, spacing: 0) {
                    creditRow(
                        title: "3105 — YangJiii",
                        detail: wtLang.tr("Reference & Patch Files"),
                        url: "https://github.com/YangJiiii/3105"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "CHABA Repository — CHABA",
                        detail: wtLang.tr("RoV patch files (Deploy Package File Subscriptions)"),
                        url: "https://github.com/Seedzzzz01/chaba-3105-repo"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "ThreeOneOSSix — ms6719987-spec",
                        detail: wtLang.tr("Free Fire / Free Fire MAX patch files (Deploy Package File Subscriptions)"),
                        url: "https://github.com/ms6719987-spec/3105-ios"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Hakai — ShinnCheatCode",
                        detail: wtLang.tr("Free Fire MAX Aim Lock patch file (Deploy Package File Subscriptions)"),
                        url: "https://github.com/ShinnCheatCode/Hakai"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "3105-repo — nkhanhlnt08",
                        detail: wtLang.tr("Locket patch files (Deploy Package File Subscriptions)"),
                        url: "https://github.com/nkhanhlnt08/3105-repo"
                    )
                    Divider()
                        .padding(.leading, 14)
                    // Xo File is credited without a link: the
                    // user named the app only, no URL was given.
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Xo File")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Reference — cache data cleaner"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Pocket Poster — leminlimez",
                        detail: wtLang.tr("Reference — video-to-wallpaper (CAML) builder used by the PosterBoard wallpaper maker."),
                        url: "https://github.com/leminlimez/Pocket-Poster"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "CAPlayground",
                        detail: wtLang.tr("Reference — PosterBoard wallpaper format the maker was verified against. The 'with CA Playground' layer editor is modelled on CAPlayground's documented layer system (text, shapes, gradients, images, video, emitters, replicators, liquid glass, gyro); no CAPlayground code is used in WorkTweaks."),
                        url: "https://github.com/CAPlayground/CAPlayground"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "Erosion-CN — Kianuni",
                        detail: wtLang.tr("Reference — Splash Ad Cache Lock mechanism (ad SDK cache lock, save vault, diagnostics, Wi-Fi file sharing, Voice Memos export, AI cache probes)."),
                        url: "https://github.com/Kianuni/Erosion-CN"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "WCMigrate — yangokok886",
                        detail: wtLang.tr("Reference — APFS save-vault idea (clonefile staging, atomic swap with rollback)."),
                        url: "https://github.com/yangokok886/WCMigrate"
                    )
                    Divider()
                        .padding(.leading, 14)
                    // Toto is credited without a link: the
                    // user named the person only, no URL was given.
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Siri AI Method — Toto")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Reference — turn on new Siri AI (CacheData line edit + device spoof)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "iOS 18 icon pack — by catwithabaloon",
                        detail: wtLang.tr("35 iOS 18 app icons from the Beta pack of catwithabaloon/iOS-18-icon-pack. The artwork is Apple's, extracted by the author from a jailbroken iPhone 13 with Filza and redistributed under GPL-3.0."),
                        url: "https://github.com/catwithabaloon/iOS-18-icon-pack"
                    )
                    creditRow(
                        title: "Cowabunga Lite — by leminlimez",
                        detail: wtLang.tr("The WebClip icon-theming mechanism used by the iOS 18 icon pack (HomeDomain Library/WebClips/*.webclip, Info.plist + icon.png)."),
                        url: "https://github.com/leminlimez/CowabungaLite"
                    )
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Get Pairing + VPN Tunnel")) {
                VStack(alignment: .leading, spacing: 0) {
                    creditRow(
                        title: "Aircard",
                        detail: wtLang.tr("Get Pairing File + VPN tunnel — the on-device pairing Airlift uses to reach the device."),
                        url: "https://github.com/adnan120hz/aircard-ios"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "LocalDevVPN — by jkcoxson / SideStore Team",
                        detail: wtLang.tr("The loopback packet-tunnel VPN app the transport tunnels through."),
                        url: "https://github.com/jkcoxson/LocalDevVPN"
                    )
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Respring"), footer: wtLang.tr("Credit as written in mond's source: \"Web approach developed by @neonmodder123, implemented in Swift here by @skadz108.\" — jailbreak.party")) {
                VStack(alignment: .leading, spacing: 0) {
                    creditRow(
                        title: "@neonmodder123",
                        detail: wtLang.tr("Developer of the web-based respring approach used by this app (via mond)."),
                        url: "https://jailbreak.party"
                    )
                    Divider()
                        .padding(.leading, 14)
                    creditRow(
                        title: "@skadz108",
                        detail: wtLang.tr("Swift implementation of the respring web view (via mond / jailbreak.party)."),
                        url: "https://jailbreak.party"
                    )
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("Beta Testing")) {
                VStack(alignment: .leading, spacing: 0) {
                    // defrosty is credited without a link: the
                    // user named the team only, no URL was given.
                    VStack(alignment: .leading, spacing: 3) {
                        Text(wtLang.tr("defrosty"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Beta Tester Team"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider()
                        .padding(.leading, 14)
                    // Fix round 7, item 5: beta testers added
                    // 2026-12-10. Names are shown exactly as
                    // given, no links (none were given).
                    VStack(alignment: .leading, spacing: 3) {
                        Text("alfndv1")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Beta Tester"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider()
                        .padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ahmad Wira")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Beta Tester"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    Divider()
                        .padding(.leading, 14)
                    // Dima added 2026-12-10: the defrosty beta
                    // tester (test-phone owner) was missing from
                    // this list — the full team is credited now.
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Dima")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(wtLang.tr("Beta Tester"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .padding(.vertical, 4)
            }

            WTSectionCard(header: wtLang.tr("License"), footer: wtLang.tr("WorkTweaks is free software under the GNU Affero General Public License v3.0. The core (worse_query), hotd0g and Facet are GPL-3.0, but the CacheExtra key knowledge from mond and the CacheData method from Nugget are AGPL-3.0 — GPLv3 code may be combined into an AGPLv3 work, and the AGPL terms then cover the combined work as a whole.")) {
                VStack(alignment: .leading, spacing: 0) {
                    LabeledContent("WorkTweaks", value: "AGPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("worse_query — ForceQuit OS", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("hotd0g — Simon Münch (lostfnm)", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Facet — huamidev", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("mond — rooootdev", value: "AGPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Nugget — leminlimez", value: "AGPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("WorkSlop — adnan120hz", value: "AGPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Golden Nugget Engine — GoldensHQ", value: "AGPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Pocket Poster — leminlimez", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("CAPlayground", value: "CC BY-NC-SA 4.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Erosion-CN — Kianuni", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("WCMigrate — yangokok886", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("3105 — YangJiii", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("ThreeOneOSSix — ms6719987-spec", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("CHABA Repository — CHABA", value: "No license declared")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Hakai — ShinnCheatCode", value: "No license declared")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("3105-repo — nkhanhlnt08", value: "No license declared")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("iOS 18 icon pack — catwithabaloon", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    Divider()
                        .padding(.leading, 14)
                    LabeledContent("Cowabunga Lite — leminlimez", value: "GPL-3.0")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
            }

            WTSectionCard {
                Text(wtLang.tr("All upstream projects remain under their respective licenses. WorkTweaks only repackages and extends them; full credit belongs to the original authors above."))
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
        }
        .navigationTitle(wtLang.tr("License & Credits"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func creditRow(title: String, detail: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption).foregroundStyle(.secondary)
                    Text(url)
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "arrow.up.forward.app")
                    .font(.footnote).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
