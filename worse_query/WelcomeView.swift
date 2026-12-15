// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WelcomeView: View {
    @State private var page = 0
    @State private var showUIOnlyAlert = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Welcome to WorkTweaks")
                            .font(.title2.weight(.bold))
                        Text("A tweak tool for iOS 26 and 27. Unlock hidden features on your device without a jailbreak.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Meet the Developer") {
                    LabeledContent("Adnan", value: "Developer")
                    Text("WorkTweaks is built by Adnan. Follow for updates, demos and new tweaks.")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("adnan120hz on GitHub", destination: URL(string: "https://github.com/adnan120hz")!)
                    Link("Adnan.120hz on TikTok", destination: URL(string: "https://www.tiktok.com/@adnan.120hz")!)
                }
                Section("Free Features") {
                    Label("Status Bar", systemImage: "antenna.radiowaves.left.and.right")
                    Label("Camera Features", systemImage: "camera")
                    Label("Animation Speed", systemImage: "gauge.with.dots.needle.50percent")
                    Label("iOS 18 Icon Pack", systemImage: "square.grid.2x2")
                    Label("Change Screen Resolution", systemImage: "rectangle.inset.filled")
                    Label("Get Pairing File", systemImage: "key.fill")
                }
                Section {
                    Button(page == 0 ? "Next" : "Get Started") {
                        if page == 0 { page = 1 } else { showUIOnlyAlert = true }
                    }
                    NavigationLink("License and Credits") { LicenseView() }
                }
                Section {
                    Text("Use at your own risk. Tweaks modify system files.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("WorkTweaks")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
        }
    }
}
