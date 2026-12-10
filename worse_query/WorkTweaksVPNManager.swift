// WorkTweaksVPNManager.swift — the built-in local VPN (fix round 8, item 6)
//
// WorkTweaks IS the local VPN now. The partial-restore transport
// used to depend on the external Local Dev VPN app, which Apple
// removed from the App Store on 10 December 2026. This manager
// drives the packet-tunnel extension in WorkTweaksVPN/ (a port
// of LocalDevVPN's loopback reflector — see PacketTunnelProvider.
// swift for the mechanism and the StosVPN license), so Apply no
// longer needs any external VPN app at all.
//
// How it is turned on: Sandbox → Utilities → Get Pairing File +
// VPN Status → WorkTweaks VPN → Connect. The first connect shows
// iOS's system VPN consent dialog. The tunnel is MANUAL only —
// it never auto-starts on launch.
//
// What it provides: a utun interface at 10.7.1.1/24 with a single
// included route, the peer 10.7.0.1/32 (gateway 10.7.0.1). The
// transport dials 10.7.0.1 (lockdown 62078, mobilebackup2) and
// the reflector loops the device's own traffic back to its own
// lockdown service. VPNTunnelStatus (utun 10.7.x.x) is the ground
// truth for TransportGate, so the gate, the pairing/VPN status
// and the transport all see the built-in tunnel exactly as they
// saw Local Dev VPN's — no gate change was needed.
//
// Honest constraint: starting the tunnel needs the VPN
// entitlement (com.apple.developer.networking.networkextension,
// packet-tunnel-provider) in this build's provisioning profile
// — a paid Apple Developer account. The CI build is unsigned
// (CODE_SIGNING_ALLOWED=NO), so it cannot validate the
// entitlement; the tunnel only runs when the user signs with a
// profile carrying it, exactly as LocalDevVPN itself required.
// When the entitlement (or VPN permission) is missing, start()
// fails and lastError says so plainly — the UI never shows the
// tunnel as connected when it is not.

import Combine
import Foundation
import NetworkExtension

@MainActor
final class WorkTweaksVPNManager: ObservableObject {
    static let shared = WorkTweaksVPNManager()

    /// The utun interface address (what VPNTunnelStatus detects
    /// and the PairingView status card shows when connected).
    static let tunnelInterfaceIP = "10.7.1.1"
    /// The gateway the restore transport dials.
    static let gatewayIP = "10.7.0.1"
    /// The extension target's bundle ID (see project.pbxproj).
    static let providerBundleID = "cc.forcequit.worse-query.vpn"

    /// The tunnel's control-plane status. The data-plane truth
    /// is VPNTunnelStatus.isTunnelUp (utun 10.7.x.x present).
    @Published private(set) var status: NEVPNStatus = .invalid
    /// The last start/save failure, in plain language, for the UI.
    /// Nil when the last operation succeeded.
    @Published private(set) var lastError: String?

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    private init() {
        // The singleton lives for the app lifetime, so the
        // observer is never removed — no deinit needed.
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshStatus() }
        }
        loadManager()
    }

    /// True when the tunnel is up (control-plane view). The
    /// transport gate uses VPNTunnelStatus (data plane) instead.
    var isConnected: Bool { status == .connected }

    /// Re-read the manager status. Called on status-change
    /// notifications and from the PairingView refresh.
    func refreshStatus() {
        if let manager {
            status = manager.connection.status
        }
    }

    /// Connect the built-in tunnel. Shows iOS's system VPN
    /// consent dialog the first time. On failure lastError
    /// carries the reason and the UI shows it.
    func start() {
        lastError = nil
        loadManager { [weak self] manager in
            guard let self, let manager else { return }
            self.manager = manager
            self.refreshStatus()
            guard manager.connection.status != .connected,
                  manager.connection.status != .connecting else { return }
            let options: [String: NSObject] = [
                "TunnelDeviceIP": Self.tunnelInterfaceIP as NSObject,
                "TunnelFakeIP": Self.gatewayIP as NSObject,
            ]
            do {
                try manager.connection.startVPNTunnel(options: options)
            } catch {
                self.lastError = Self.describeStartError(error)
            }
        }
    }

    /// Disconnect the built-in tunnel.
    func stop() {
        lastError = nil
        manager?.connection.stopVPNTunnel()
        refreshStatus()
    }

    /// The entitlement-missing case, in plain language.
    /// startVPNTunnel throws when the build was signed without
    /// the packet-tunnel entitlement (or VPN permission was
    /// denied); anything else is reported verbatim.
    private static func describeStartError(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NEVPNErrorDomain
            && (nsError.code == NEVPNError.configurationInvalid.rawValue
                || nsError.code == NEVPNError.configurationDisabled.rawValue) {
            return "Could not start WorkTweaks VPN — this build was signed without the VPN entitlement (com.apple.developer.networking.networkextension, packet-tunnel-provider). Sign with a paid Apple Developer account profile that carries it."
        }
        return "Could not start WorkTweaks VPN: \(error.localizedDescription)"
    }

    // MARK: - Manager persistence

    /// Loads the saved tunnel configuration, or creates and
    /// saves one. The completion runs on the main actor.
    private func loadManager(completion: ((NETunnelProviderManager?) -> Void)? = nil) {
        if let manager {
            completion?(manager)
            return
        }
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.lastError = "Could not load the VPN configuration: \(error.localizedDescription)"
                    completion?(nil)
                    return
                }
                if let existing = managers?.first(where: {
                    ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Self.providerBundleID
                }) {
                    self.manager = existing
                    self.refreshStatus()
                    completion?(existing)
                    return
                }
                let created = Self.makeManager()
                created.saveToPreferences { [weak self] saveError in
                    Task { @MainActor in
                        guard let self else { return }
                        if let saveError {
                            self.lastError = "Could not save the VPN configuration: \(saveError.localizedDescription)"
                            completion?(nil)
                            return
                        }
                        self.manager = created
                        self.refreshStatus()
                        completion?(created)
                    }
                }
            }
        }
    }

    /// A fresh tunnel configuration: the WorkTweaksVPN
    /// extension, gateway 10.7.0.1, interface 10.7.1.1.
    /// Manual only — no on-demand rules, so the tunnel never
    /// starts itself.
    private static func makeManager() -> NETunnelProviderManager {
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = providerBundleID
        proto.serverAddress = gatewayIP
        proto.providerConfiguration = [
            "TunnelDeviceIP": tunnelInterfaceIP,
            "TunnelFakeIP": gatewayIP,
        ]
        let manager = NETunnelProviderManager()
        manager.protocolConfiguration = proto
        manager.localizedDescription = "WorkTweaks VPN"
        manager.isEnabled = true
        manager.isOnDemandEnabled = false
        return manager
    }
}
