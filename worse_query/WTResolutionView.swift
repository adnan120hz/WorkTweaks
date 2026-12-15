// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WTResolutionView: View {
    @State private var width = ""
    @State private var height = ""
    @State private var selectedPreset: String? = nil
    private let presets: [(name: String, width: Int, height: Int)] = [
        ("Native", 1170, 2532),
        ("Smaller", 828, 1792),
        ("Larger", 1290, 2796),
    ]

    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section {
                Text("THE FIRST APP THAT CAN CUSTOM RESOLUTION")
                    .font(.headline)
                Text("Change the virtual resolution iOS renders the UI at. A wrong resolution can make the UI broken or the screen black. Reboot after applying.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Requirements") {
                Text("Change Screen Resolution needs iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), the app bundle ID matching the App ID, and the Siri entitlement.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Presets") {
                ForEach(presets, id: \.name) { preset in
                    Button {
                        selectedPreset = preset.name
                        width = String(preset.width)
                        height = String(preset.height)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(preset.name).foregroundStyle(.primary)
                                Text("\(preset.width) × \(preset.height)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedPreset == preset.name {
                                Image(systemName: "checkmark").foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
            Section("Custom") {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Width").font(.caption).foregroundStyle(.secondary)
                        TextField("1170", text: $width).keyboardType(.numberPad)
                    }
                    Text("×").padding(.top, 16)
                    VStack(alignment: .leading) {
                        Text("Height").font(.caption).foregroundStyle(.secondary)
                        TextField("2532", text: $height).keyboardType(.numberPad)
                    }
                }
            }
            Section {
                Button("Apply Resolution") { showUIOnlyAlert = true }
                Button("Restore Default", role: .destructive) { showUIOnlyAlert = true }
            }
        }
        .navigationTitle("Change Screen Resolution")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
