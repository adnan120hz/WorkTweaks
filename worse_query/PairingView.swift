// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct PairingView: View {
    @State private var hasPairing = false
    @State private var tunnelConnected = false

    @State private var showUIOnlyAlert = false

    private func statusDot(isReady: Bool) -> some View {
        Circle()
            .fill(isReady ? Color.green : Color.gray.opacity(0.5))
            .frame(width: 12, height: 12)
    }

    var body: some View {
        List {
            Section("Get Pairing File") {
                Text("Green = ready, gray = not ready. The VPN tunnel comes from the WorkTweaks Loopback file imported into WireGuard, or from Local Dev VPN.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Pairing File") {
                HStack(spacing: 10) {
                    statusDot(isReady: hasPairing)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pairing file").font(.subheadline.weight(.semibold))
                        Text(hasPairing ? "Saved" : "No pairing file saved yet.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Pair This iPhone") { showUIOnlyAlert = true }
                Button("Import Pairing File") { showUIOnlyAlert = true }
                if hasPairing {
                    Button("Remove Pairing File", role: .destructive) { showUIOnlyAlert = true }
                }
                Text("Two ways to get a pairing file: Pair This iPhone (iOS 27 only) shows a 6-digit PIN — approve it in Settings › Privacy & Security › Developer Mode › Pair with WorkTweaks. Or import a pairing file from your computer manually. The pairing file is saved in the app.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("VPN Tunnel") {
                HStack(spacing: 10) {
                    statusDot(isReady: tunnelConnected)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VPN tunnel").font(.subheadline.weight(.semibold))
                        Text(tunnelConnected ? "Connected" : "Not connected.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Refresh") { }
                        .buttonStyle(.bordered)
                }
                Text("The tunnel can come from either app — use whichever works on your iPhone:")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Option 1 — WorkTweaks Loopback file in WireGuard: 1) tap Create Loopback file below and save the file, 2) open the WireGuard app and tap +, 3) tap Create from file or archive, 4) pick the file, 5) turn the Loopback tunnel ON.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Create Loopback file") { showUIOnlyAlert = true }
                Text("Option 2 — Local Dev VPN: open the Local Dev VPN app and tap Connect.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Make sure the VPN icon shows in the status bar, then Apply right away — an idle loopback tunnel drops on its own.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Get Pairing File")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
