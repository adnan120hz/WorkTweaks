// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WTAnimationSpeedView: View {
    @State private var coefficient = "1.0"
    @State private var reduceMotion = false
    @State private var selectedPreset = "Normal"
    private let presets = ["Very Fast", "Fast", "Normal", "Slow", "Very Slow"]

    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section("Animation Speed") {
                Text("Change how fast system animations play. Lower is faster, higher is slower. 1.0 is normal speed.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(presets, id: \.self) { preset in
                    Button {
                        selectedPreset = preset
                    } label: {
                        HStack {
                            Text(preset).foregroundStyle(.primary)
                            Spacer()
                            if selectedPreset == preset {
                                Image(systemName: "checkmark").foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
            Section("Custom") {
                Text("Custom coefficient (lower = faster, higher = slower)")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("1.0", text: $coefficient)
                    .keyboardType(.decimalPad)
                Text("Enter a number between 0.05 and 10.0. 1.0 is normal speed, above 1.0 is slower.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $reduceMotion) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reduce Motion")
                        Text("Turns off parallax and some transition animations.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Requirements") {
                Text("Animation Speed needs iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), the app bundle ID matching the App ID, and the Siri entitlement.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Apply") { showUIOnlyAlert = true }
                Button("Restore Default (always free)", role: .destructive) { showUIOnlyAlert = true }
            }
        }
        .navigationTitle("Animation Speed")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
