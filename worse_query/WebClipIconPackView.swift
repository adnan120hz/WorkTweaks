// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WebClipIconPackView: View {
    @State private var hideDisplayNames = false
    @State private var asAppClips = false
    @State private var selected: Set<String> = []
    private let sampleApps = ["Messages", "Safari", "Photos", "Camera", "Settings", "Clock", "Maps", "Music"]

    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section("iOS 18 Icon Pack") {
                Text("Theme your Home Screen icons with the iOS 18 icon pack.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Hide Display Names", isOn: $hideDisplayNames)
                Toggle("As App Clips", isOn: $asAppClips)
                Text("As App Clips marks the bookmarks as App Clips instead of WebClips.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Requirements for iOS 18 Icon") {
                Text("iCloud Drive sync must be turned on.")
                Text("The app bundle ID must match the App ID, with the Siri entitlement.")
                Text("If any requirement is missing, Apply fails honestly and says so — nothing is written.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Text("Select the apps to theme.")
                    Spacer()
                    Text("\(selected.count) selected").foregroundStyle(.secondary)
                }
                HStack {
                    Button("Select all") { selected = Set(sampleApps) }
                    Spacer()
                    Button("Deselect all") { selected = [] }
                }
                ForEach(sampleApps, id: \.self) { app in
                    Button {
                        if selected.contains(app) { selected.remove(app) } else { selected.insert(app) }
                    } label: {
                        HStack {
                            Text(app).foregroundStyle(.primary)
                            Spacer()
                            if selected.contains(app) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
            Section {
                Button("Apply") { showUIOnlyAlert = true }
                Text("Removing the themed icons is not available yet — it needs a device test first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("iOS 18 Icon Pack")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
