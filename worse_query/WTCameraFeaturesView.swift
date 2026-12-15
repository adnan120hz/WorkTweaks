// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WTCameraFeaturesView: View {
    @State private var enabled: Set<String> = []
    private let switches: [(title: String, detail: String)] = [
        ("Telephoto zoom PIP", "Shows a corner framing preview window when zoomed in."),
        ("Viewfinder indicators", "Enables top-bar capture indicators in the Camera viewfinder."),
        ("Always show shutter speed", "Keeps the live exposure duration visible in the viewfinder."),
        ("Always show white balance", "Keeps the live white balance visible in the viewfinder."),
        ("Always show lens aperture", "Keeps the live physical aperture readout visible in the viewfinder."),
        ("Always show focus distance", "Keeps the live manual focus position indicator visible in the viewfinder."),
        ("Always show Dual Capture PIP indicator", "Keeps the front camera PIP status indicator visible in the viewfinder."),
        ("Preserve all Camera settings", "Remembers all Camera modes, controls, and parameters across launches."),
        ("Night starburst mitigation", "Reduces bright point-light starburst glare in night photos."),
        ("C2PA provenance capture", "Embeds tamper-evident C2PA authenticity metadata into captured photos."),
        ("Orientation guide overlay", "Shows the Camera orientation overlay guide."),
        ("Mute video recording audio", "Disables audio capture when recording video in Camera."),
        ("iOS 26 pill Camera layout", "Switches Camera to the alternate iPhone layout with the pill-style mode selector, like iOS 26."),
        ("Ultra Wide & Telephoto Night mode", "Enables Night mode on Ultra Wide and Telephoto lenses on older models."),
        ("Cinematic audio mixing", "Enables Cinematic audio capture capability on older models."),
        ("TrueVideo", "Enables TrueVideo capture capability on older models."),
        ("Smart Framing", "Enables Center Stage / Smart Framing capability on older models."),
    ]

    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section("Camera Features") {
                Text("Camera switches in their own menu. Turning everything off and applying resets the camera switches.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Requirements") {
                Text("Camera Features needs iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), the app bundle ID matching the App ID, and the Siri entitlement.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ForEach(switches, id: \.title) { item in
                    Toggle(isOn: Binding(
                        get: { enabled.contains(item.title) },
                        set: { on in
                            if on { enabled.insert(item.title) } else { enabled.remove(item.title) }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(item.detail)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                Button("Apply") { showUIOnlyAlert = true }
                Text("Changes written. Force restart your device now so the system loads them, then open Camera.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Camera Features")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
