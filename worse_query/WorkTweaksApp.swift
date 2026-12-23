import SwiftUI
import UIKit
import CryptoKit

// Diagnostic entry point for historical WorkTweaks 301.
// No RootView, pairing, VPN, exploit, backup, restore or respring is started.
@main
struct WorkTweaksApp: App {
    var body: some Scene {
        WindowGroup {
            WorkTweaksDiagnosticsView()
        }
    }
}

private struct WorkTweaksDiagnosticsView: View {
    private let expectedModel = "iPhone15,2"
    private let expectedBuild = "23G82"
    private let expectedPayloadSHA256 = "428b223a015d336801975f99dba502384a917cefdc282f31a6347881a9e86025"

    private var machine: String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 0 else { return "Unknown" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &bytes, &size, nil, 0) == 0 else { return "Unknown" }
        return String(cString: bytes)
    }

    private var payload: Data { FullBackupManifestWriter.generatedGlobalPlistData }

    private var payloadSHA256: String {
        SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    }

    private var payloadFlags: [String: [String: [String: Bool]]]? {
        (try? PropertyListSerialization.propertyList(from: payload, options: [], format: nil)) as? [String: [String: [String: Bool]]]
    }

    private var flagCount: Int {
        payloadFlags?.values.reduce(0) { $0 + $1.count } ?? 0
    }

    private var targetMatches: Bool {
        machine == expectedModel && SupportInfo.deviceBuild == expectedBuild
    }

    private var rangeGate: String {
        switch SupportInfo.normalDeployGate {
        case .available: return "Within range (code only)"
        case .belowMinimum: return "Below minimum"
        case .aboveMaximum: return "Above maximum"
        case .unknownBuild: return "Unknown build"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Device") {
                    LabeledContent("Model", value: machine)
                    LabeledContent("iOS", value: SupportInfo.deviceVersion)
                    LabeledContent("Build", value: SupportInfo.deviceBuild)
                    LabeledContent("Expected target", value: targetMatches ? "Matched" : "Different")
                    Text("iPhone15,2 · iOS 26.6.1 RC · 23G82")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Original WorkTweaks 301") {
                    LabeledContent("Exact build allowlist", value: SupportInfo.isSupported ? "Listed" : "Not listed")
                    LabeledContent("Normal Deploy gate", value: rangeGate)
                    Text("The range check alone cannot establish that MobileBackup2 or the UI flags work on this iOS build.")
                        .font(.footnote)
                    LabeledContent("Global.plist flags", value: "\(flagCount)")
                    LabeledContent("Embedded payload", value: payloadSHA256 == expectedPayloadSHA256 ? "Digest matches" : "Digest differs")
                    Text(payloadSHA256)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                Section("Restore and visual status") {
                    Label("Read-only diagnostics", systemImage: "lock.shield")
                    Text("Device restore, pairing, exploits and system writes are inaccessible in this diagnostic build. No system UI change is attempted.")
                    Text("Classic iOS 18 blur and successful rollback on 23G82 remain unverified.")
                    Text("Source: 6c26ead515ed870714cad43438f2fde87ad825b6")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("WorkTweaks Audit")
        }
    }
}
