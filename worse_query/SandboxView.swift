// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct SandboxView: View {
    @State private var startTweaks = false
    @State private var soundEffects = true
    @State private var mascots = false
    @State private var liquidGlass = true
    @State private var language = "English (US)"
    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WorkTweaks").font(.title3.weight(.bold))
                    Text("Sandbox").font(.caption).foregroundStyle(.secondary)
                }
                Picker("Language", selection: $language) {
                    ForEach(["English (US)", "Bahasa Indonesia"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section("Tweaks") {
                Toggle("Start Tweaks Feature", isOn: $startTweaks)
                Text("Unlocks the Tweaks tab. Turn this on to start using tweaks.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Sound Effects", isOn: $soundEffects)
                Toggle("Mascots", isOn: $mascots)
                Toggle("Liquid Glass", isOn: $liquidGlass)
            }
            Section("Free Features") {
                Button { showUIOnlyAlert = true } label: { Label("Status Bar", systemImage: "antenna.radiowaves.left.and.right") }
                Button { showUIOnlyAlert = true } label: { Label("Camera Features", systemImage: "camera") }
                Button { showUIOnlyAlert = true } label: { Label("Animation Speed", systemImage: "gauge.with.dots.needle.50percent") }
                Button { showUIOnlyAlert = true } label: { Label("Change Screen Resolution", systemImage: "rectangle.inset.filled") }
                Button { showUIOnlyAlert = true } label: { Label("iOS 18 Icon Pack", systemImage: "square.grid.2x2") }
                Button { showUIOnlyAlert = true } label: { Label("Disable OTA", systemImage: "arrow.down.circle") }
                Button { showUIOnlyAlert = true } label: { Label("Cache Data Cleaner", systemImage: "trash") }
                Button { showUIOnlyAlert = true } label: { Label("Battery and Thermal", systemImage: "battery.100") }
                Button { showUIOnlyAlert = true } label: { Label("Jetsam and Crash", systemImage: "doc.text.magnifyingglass") }
                Button { showUIOnlyAlert = true } label: { Label("Get Pairing File", systemImage: "key.fill") }
            }
            Section {
                NavigationLink("License and Credits") { LicenseView() }
            }
        }
        .navigationTitle("Sandbox")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
