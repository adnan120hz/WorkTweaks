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
// How it is turned on: Sandbox → Utilities → WorkTweaks VPN →
// Connect. The first connect shows iOS's system VPN consent
// dialog. The tunnel is MANUAL only — it never auto-starts on
// launch.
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
// FIX ROUND 9, item 1 — the "permission denied" diagnosis,
// from the actual evidence (fix8 IPA + the fresh Log exported
// 2026-12-10 18:26 WIB):
//   * The fix8 IPA is UNSIGNED (no embedded.mobileprovision,
//     no _CodeSignature at all) — the CI build is unsigned
//     (CODE_SIGNING_ALLOWED=NO), so the built .app carries NO
//     entitlements of its own. The signed app gets its
//     entitlements from the provisioning profile the user signs
//     with (Signed Apps / Feather / ZSign).
//   * The repo DOES declare the entitlement, both sides:
//     worse_query/worse_query.entitlements and
//     WorkTweaksVPN/WorkTweaksVPN.entitlements both list
//     com.apple.developer.networking.networkextension =
//     [packet-tunnel-provider], and the extension's Info.plist
//     declares the packet-tunnel point identifier — so there
//     is no missing declaration left to add in the repo.
//   * `loadAllFromPreferences` fails with "permission denied"
//     exactly when the SIGNED app lacks that entitlement —
//     i.e. the profile used to sign the build does not carry
//     the Personal VPN capability on the App IDs. No code in
//     the repo can grant it: the precise fix is on the signing
//     side (named in full by the error strings below), and
//     this file now says so instead of a bare "permission
//     denied".
//   * The fresh Log proved the second half of the bug: it has
//     ZERO VPN lines — no VPN step or error ever reached the
//     app Log, so the failure could not be diagnosed from it.
//     Every step below now prints a "[VPN] …" line (Console
//     captures stdout into the in-app Log and WorkTweaks.log),
//     so the next failure can be diagnosed from the Log.

import Combine
import Foundation
import NetworkExtension

@MainActor
final class WorkTweaksVPNManager: ObservableObject {
    static let shared = WorkTweaksVPNManager()

    /// The utun interface address (what VPNTunnelStatus detects
    /// and the VPN Status display shows when connected).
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
    /// Last status written to the Log — refreshStatus only
    /// logs when it changes, so the Log is not spammed by
    /// every status notification.
    private var lastLoggedStatus: NEVPNStatus?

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
    /// notifications and from the VPN Status refresh.
    /// Logs only when the status actually changed.
    func refreshStatus() {
        if let manager {
            status = manager.connection.status
        }
        if status != lastLoggedStatus {
            lastLoggedStatus = status
            Self.log("status: \(Self.describeStatus(status))")
        }
    }

    /// Connect the built-in tunnel. Shows iOS's system VPN
    /// consent dialog the first time. On failure lastError
    /// carries the reason and the UI shows it.
    func start() {
        lastError = nil
        Self.log("start requested (tunnel \(Self.tunnelInterfaceIP), gateway \(Self.gatewayIP))")
        loadManager { [weak self] manager in
            guard let self, let manager else {
                Self.log("start aborted — no VPN manager (load/save failed, see above)")
                return
            }
            self.manager = manager
            self.refreshStatus()
            guard manager.connection.status != .connected,
                  manager.connection.status != .connecting else {
                Self.log("already \(Self.describeStatus(manager.connection.status)) — nothing to do")
                return
            }
            let options: [String: NSObject] = [
                "TunnelDeviceIP": Self.tunnelInterfaceIP as NSObject,
                "TunnelFakeIP": Self.gatewayIP as NSObject,
            ]
            do {
                try manager.connection.startVPNTunnel(options: options)
                Self.log("startVPNTunnel accepted — waiting for the tunnel to come up")
            } catch {
                Self.log("startVPNTunnel failed: \(Self.describeNSError(error))")
                self.lastError = Self.describeStartError(error)
            }
        }
    }

    /// Disconnect the built-in tunnel.
    func stop() {
        lastError = nil
        Self.log("stop requested")
        manager?.connection.stopVPNTunnel()
        refreshStatus()
    }

    // MARK: - Logging (fix round 9, item 1)

    /// One "[VPN] …" line into the app Log (Console captures
    /// stdout, so it lands in the in-app Log and in the
    /// exported WorkTweaks.log). Every load/save/start/stop
    /// step and error goes through here — the fix8 build
    /// logged nothing, so its "permission denied" could not
    /// be diagnosed from the Log at all.
    private static func log(_ line: String) {
        print("[VPN] \(line)")
    }

    private static func describeNSError(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(nsError.domain) code \(nsError.code): \(nsError.localizedDescription)"
    }

    private static func describeStatus(_ status: NEVPNStatus) -> String {
        switch status {
        case .invalid: return "invalid"
        case .disconnected: return "disconnected"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .reasserting: return "reasserting"
        case .disconnecting: return "disconnecting"
        @unknown default: return "unknown (\(status.rawValue))"
        }
    }

    // MARK: - Precise errors (fix round 9, item 1)

    /// True when the failure is the missing-entitlement case.
    /// NEVPNError has NO permission-denied case (its codes are
    /// configurationInvalid / configurationDisabled /
    /// configurationStale / configurationReadWriteFailed /
    /// configurationUnknown / connectionFailed), so the check
    /// is a POSIX EPERM (code 1, the form
    /// `loadAllFromPreferences` actually fails with when the
    /// signed app lacks the packet-tunnel entitlement) or the
    /// "permission denied" wording itself.
    /// `loadAllFromPreferences` / `saveToPreferences` /
    /// `startVPNTunnel` all fail this way when the signed
    /// app lacks the packet-tunnel entitlement.
    private static func isPermissionDenied(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == 1 {
            return true
        }
        return nsError.localizedDescription.lowercased().contains("permission denied")
    }

    /// The exact signing step that fixes a permission-denied
    /// failure. The entitlement IS declared in this repo (both
    /// .entitlements files) — the unsigned CI build just cannot
    /// carry it, so it has to come from the profile the IPA is
    /// signed with. Never a bare "permission denied" again.
    private static let entitlementFix =
        "Fix: in your paid Apple Developer account, enable the Personal VPN capability on the App IDs cc.forcequit.worse-query and cc.forcequit.worse-query.vpn, regenerate the provisioning profile, then re-sign this IPA with that profile. The CI build is unsigned, so the VPN entitlement can only come from the signing profile."

    private static func describeLoadError(_ error: Error) -> String {
        if isPermissionDenied(error) {
            return "Could not load the VPN configuration: permission denied — this build was signed without the VPN entitlement (com.apple.developer.networking.networkextension, packet-tunnel-provider). \(entitlementFix)"
        }
        return "Could not load the VPN configuration: \(describeNSError(error))"
    }

    private static func describeSaveError(_ error: Error) -> String {
        if isPermissionDenied(error) {
            return "Could not save the VPN configuration: permission denied — this build was signed without the VPN entitlement (com.apple.developer.networking.networkextension, packet-tunnel-provider). \(entitlementFix)"
        }
        return "Could not save the VPN configuration: \(describeNSError(error))"
    }

    /// The entitlement-missing case, in plain language.
    /// startVPNTunnel throws when the build was signed without
    /// the packet-tunnel entitlement (or VPN permission was
    /// denied); anything else is reported verbatim.
    private static func describeStartError(_ error: Error) -> String {
        let nsError = error as NSError
        if isPermissionDenied(error)
            || (nsError.domain == NEVPNErrorDomain
                && (nsError.code == NEVPNError.configurationInvalid.rawValue
                    || nsError.code == NEVPNError.configurationDisabled.rawValue)) {
            return "Could not start WorkTweaks VPN — this build was signed without the VPN entitlement (com.apple.developer.networking.networkextension, packet-tunnel-provider). \(entitlementFix)"
        }
        return "Could not start WorkTweaks VPN: \(describeNSError(error))"
    }

    // MARK: - Manager persistence

    /// Loads the saved tunnel configuration, or creates and
    /// saves one. The completion runs on the main actor.
    private func loadManager(completion: ((NETunnelProviderManager?) -> Void)? = nil) {
        if let manager {
            completion?(manager)
            return
        }
        Self.log("loadAllFromPreferences…")
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    Self.log("loadAllFromPreferences failed: \(Self.describeNSError(error))")
                    self.lastError = Self.describeLoadError(error)
                    completion?(nil)
                    return
                }
                let count = managers?.count ?? 0
                Self.log("loaded \(count) saved configuration(s)")
                if let existing = managers?.first(where: {
                    ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Self.providerBundleID
                }) {
                    Self.log("found saved WorkTweaks VPN configuration")
                    self.manager = existing
                    self.refreshStatus()
                    completion?(existing)
                    return
                }
                Self.log("no saved WorkTweaks VPN configuration — creating and saving one")
                let created = Self.makeManager()
                created.saveToPreferences { [weak self] saveError in
                    Task { @MainActor in
                        guard let self else { return }
                        if let saveError {
                            Self.log("saveToPreferences failed: \(Self.describeNSError(saveError))")
                            self.lastError = Self.describeSaveError(saveError)
                            completion?(nil)
                            return
                        }
                        Self.log("saved new WorkTweaks VPN configuration")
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
