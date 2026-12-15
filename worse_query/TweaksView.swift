// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct TweaksView: View {
    @State private var search = ""
    @State private var section = "All"
    @State private var exampleOne = false
    @State private var exampleTwo = false
    @State private var exampleThree = false
    @State private var customModel = ""
    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section {
                Text("WorkTweaks").font(.title3.weight(.bold))
                Text("Some tweaks only take effect after a full restart, not a respring.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Sections") {
                Picker("Section", selection: $section) {
                    ForEach(["All", "Display", "Device", "System", "Apply and Revert"], id: \.self) {
                        Text($0).tag($0)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section("Featured") {
                Toggle("Example tweak one", isOn: $exampleOne)
                Toggle("Example tweak two", isOn: $exampleTwo)
                Toggle("Example tweak three", isOn: $exampleThree)
                Text("Tweak rows appear here with a title, a short description and a switch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Custom Model") {
                TextField("Model name", text: $customModel)
            }
            Section {
                Button("Apply") { showUIOnlyAlert = true }
                Button("Revert", role: .destructive) { showUIOnlyAlert = true }
                Button("Restore Default", role: .destructive) { showUIOnlyAlert = true }
            }
        }
        .searchable(text: $search, prompt: "Search tweaks")
        .navigationTitle("Tweaks")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
