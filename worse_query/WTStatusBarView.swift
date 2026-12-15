// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct WTStatusBarView: View {
    @State private var carrierEnabled = false
    @State private var carrierName = ""
    @State private var badgeEnabled = false
    @State private var badge = ""
    @State private var secondaryCarrierEnabled = false
    @State private var secondaryCarrierName = ""
    @State private var networkEnabled = false
    @State private var networkType = "5G"
    @State private var barsEnabled = false
    @State private var bars = 4
    @State private var wifiBarsEnabled = false
    @State private var wifiBars = 3
    @State private var hideVPN = false
    @State private var hideLocation = false
    @State private var hideRotationLock = false
    @State private var hideAlarm = false
    @State private var hideSilentBell = false
    @State private var hideFocus = false
    @State private var hideBluetooth = false
    @State private var hideWiFi = false
    @State private var hideCellular = false
    @State private var hideBattery = false
    @State private var hideClock = false
    @State private var hideStatusBar = false
    @State private var batteryPercentage = "Don't change"

    @State private var showUIOnlyAlert = false

    var body: some View {
        List {
            Section("Status Bar") {
                Text("Customize the Status Bar: carrier name, service badge, signal bars, network label, hidden icons, battery percentage and clock text.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Requirements") {
                Text("Status Bar needs iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), the app bundle ID matching the App ID, and the Siri entitlement.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Custom Carrier Name") {
                Toggle("Carrier name (Primary)", isOn: $carrierEnabled)
                if carrierEnabled {
                    TextField("Carrier name (max 64)", text: $carrierName)
                    Toggle("Service badge (Primary)", isOn: $badgeEnabled)
                    if badgeEnabled {
                        TextField("Service badge (max 8)", text: $badge)
                    }
                }
                Toggle("Carrier name (Secondary)", isOn: $secondaryCarrierEnabled)
                if secondaryCarrierEnabled {
                    TextField("Secondary carrier name (max 64)", text: $secondaryCarrierName)
                }
                Text("Dual SIM: primary is the line used for data, secondary is the other line.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Network Type Label") {
                Toggle("Network label (Primary)", isOn: $networkEnabled)
                if networkEnabled {
                    Picker("Network type", selection: $networkType) {
                        ForEach(["5G", "5G+", "5G UC", "LTE", "4G", "3G"], id: \.self) { Text($0).tag($0) }
                    }
                }
                Text("Forces the label shown (5G, 5G+, 5G UC, LTE, …). The label is display-only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Signal Bars") {
                Toggle("Signal bars (Primary)", isOn: $barsEnabled)
                if barsEnabled {
                    Stepper("Bars: \(bars)", value: $bars, in: 0...4)
                }
                Toggle("Wi-Fi bars", isOn: $wifiBarsEnabled)
                if wifiBarsEnabled {
                    Stepper("Wi-Fi bars: \(wifiBars)", value: $wifiBars, in: 0...3)
                }
                Text("Sets how many bars are drawn. Static — it does not follow the real signal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Hide Status Bar Icons") {
                Toggle("Hide VPN icon", isOn: $hideVPN)
                Toggle("Hide Location icon", isOn: $hideLocation)
                Toggle("Hide Rotation Lock icon", isOn: $hideRotationLock)
                Toggle("Hide Alarm icon", isOn: $hideAlarm)
                Toggle("Hide Silent Bell icon", isOn: $hideSilentBell)
                Toggle("Hide Focus icon", isOn: $hideFocus)
                Toggle("Hide Bluetooth icon", isOn: $hideBluetooth)
                Toggle("Hide WiFi icon", isOn: $hideWiFi)
                Toggle("Hide Cellular (signal + carrier)", isOn: $hideCellular)
                Toggle("Hide Battery icon", isOn: $hideBattery)
                Toggle("Hide Clock", isOn: $hideClock)
                Toggle("Hide Status Bar (all items)", isOn: $hideStatusBar)
            }
            Section("Battery") {
                Picker("Battery Percentage", selection: $batteryPercentage) {
                    ForEach(["Don't change", "Show", "Hide"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section {
                Button("Apply") { showUIOnlyAlert = true }
                Button("Restore Default", role: .destructive) { showUIOnlyAlert = true }
            }
        }
        .navigationTitle("Status Bar")

        .alert("UI only", isPresented: $showUIOnlyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("This public copy contains the interface only. The feature implementation is not included.")
        }
    }
}
