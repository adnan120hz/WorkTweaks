// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct LicenseView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WorkTweaks").font(.title3.weight(.bold))
                    Text("A tweak app for iOS 26 and 27, built on the open-source work credited below. Use at your own risk. Tweaks modify system files.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Credits") {
                VStack(alignment: .leading, spacing: 2) {
                    Link("Adnan.120hz on TikTok", destination: URL(string: "https://www.tiktok.com/@adnan.120hz")!)
                    Text("Follow for updates, demos and new tweaks.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("adnan120hz on GitHub", destination: URL(string: "https://github.com/adnan120hz")!)
                    Text("The developer GitHub page.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("WorkTweaks source code", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("This app repository. Issues and contributions welcome.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("ForceQuit OS — worse_query", destination: URL(string: "https://github.com/forcequitOS/worse_query")!)
                    Text("The core system this app is built on.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("hotd0g — by Simon Münch (lostfnm)", destination: URL(string: "https://github.com/adnan120hz/hotd0g")!)
                    Text("Credit for the Status Bar work.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("Facet — by huamidev", destination: URL(string: "https://github.com/huami1314/Facet")!)
                    Text("Credit for the Status Bar system, iOS 18 Icon delivery and Camera Features switch catalog.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("LSNguyen", destination: URL(string: "https://github.com/lsnguyen")!)
                    Text("Told us iCloud Drive sync must be ON for Status Bar features to work.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("mond — by rooootdev", destination: URL(string: "https://github.com/rooootdev/mond")!)
                    Text("Credit for tweak research.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("Nugget — by leminlimez", destination: URL(string: "https://github.com/leminlimez/Nugget")!)
                    Text("Credit for documented file locations and methods.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("3105 — YangJiii", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credited upstream work.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("iOS 18 icon pack — by catwithabaloon", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credit for the iOS 18 icon artwork pack.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("Erosion-CN — Kianuni", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credited upstream work.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("CAPlayground", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credited upstream work.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("neonmodder123", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credited for the respring technique.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Link("skadz108", destination: URL(string: "https://github.com/adnan120hz/WorkTweaks")!)
                    Text("Credited for the respring technique.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("License") {
                LabeledContent("WorkTweaks", value: "AGPL-3.0")
                LabeledContent("worse_query — ForceQuit OS", value: "GPL-3.0")
                LabeledContent("hotd0g — Simon Münch (lostfnm)", value: "GPL-3.0")
                LabeledContent("Facet — huamidev", value: "GPL-3.0")
                LabeledContent("mond — rooootdev", value: "AGPL-3.0")
                LabeledContent("Nugget — leminlimez", value: "AGPL-3.0")
                Text("WorkTweaks is free software under the GNU Affero General Public License v3.0. Upstream credits and license names stay with their authors.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("License and Credits")
    }
}
