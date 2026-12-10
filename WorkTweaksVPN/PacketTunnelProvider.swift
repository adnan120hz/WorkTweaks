// PacketTunnelProvider.swift — WorkTweaks VPN (built-in local VPN)
//
// Fix round 8, item 6: WorkTweaks IS the local VPN now. The
// partial-restore transport used to depend on the external
// Local Dev VPN app, which Apple removed from the App Store
// on 10 December 2026. This packet-tunnel extension provides
// the same transport inside WorkTweaks itself — no external
// VPN app is needed at all anymore.
//
// BASED ON LocalDevVPN by jkcoxson / SideStore Team
// (https://github.com/jkcoxson/LocalDevVPN) — the loopback
// packet-tunnel reflector. The startTunnel settings and the
// setPackets reflector below follow LocalDevVPN's
// TunnelProv/PacketTunnelProvider.swift; the option keys are
// the same (TunnelDeviceIP / TunnelFakeIP). This is a
// derived work under the StosVPN License (full text below);
// it is NOT LocalDevVPN re-uploaded — the extension lives
// inside WorkTweaks, under WorkTweaks' name, and only the
// reflector mechanism is reused.
//
// How it works (same as LocalDevVPN): the extension brings
// up a utun interface at 10.7.1.1/24 with a single included
// route — the peer 10.7.0.1/32 — and excludes the default
// route, so NO real traffic goes through it. For every IPv4
// packet the system hands it, it swaps the source and
// destination addresses (words [3]/[4] of the IPv4 header)
// and writes the packet straight back. The phone's stack
// then receives it as an inbound connection to its own
// lockdown service: an app that connects to 10.7.0.1:62078
// reaches the phone's own lockdown daemon, and the
// mobilebackup2 service port the same way. Swapping the
// two addresses preserves the one's-complement sums, so no
// checksum fixup is needed.
//
// Honest constraint: a packet-tunnel extension needs the
// VPN entitlement (com.apple.developer.networking.
// networkextension, packet-tunnel-provider) in the
// provisioning profile of BOTH this extension and the main
// app, which requires a paid Apple Developer account. The
// CI build is unsigned (CODE_SIGNING_ALLOWED=NO), so it
// cannot validate the entitlement — the tunnel only runs
// when the user signs with a profile carrying it, exactly
// as LocalDevVPN itself required. If the entitlement is
// missing, starting the tunnel fails and WorkTweaksVPNManager
// reports the error honestly instead of pretending the
// tunnel is up.
//
// ─── StosVPN License ─────────────────────────────────────
// Copyright (c) 2025 SideStore Team
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// **Attribution is clearly given** to the original project and author(s) in a
// prominent place (e.g., README, About page, or documentation).
//
// Any derived project **must clearly state** that it is **based on** or **uses
// code from** the original project.
//
// Redistribution, rebranding, or publishing of the **entire project** (or a
// substantially similar copy) under the same or similar name or branding,
// **without explicit written permission**, is **prohibited**.
//
// This clause is intended to prevent unauthorized re-uploads, clones, or
// misrepresentation of the original work.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
// ─────────────────────────────────────────────────────────

import NetworkExtension

#if DEBUG
import os.log
#endif

@inline(__always)
private func tunnelLog(_ message: @autoclosure () -> String) {
#if DEBUG
    os_log("[WorkTweaksVPN] %{public}@", type: .error, message())
#endif
}

/// The provider-configuration / startTunnel option keys,
/// same as LocalDevVPN (TunnelConstants).
///   TunnelDeviceIP — the utun interface address.
///   TunnelFakeIP — the peer (gateway) address.
private enum WTTunnelKeys {
    static let ifaceIP = "TunnelDeviceIP"
    static let peerIP = "TunnelFakeIP"
}

/// WorkTweaks' fixed tunnel addresses: the interface at
/// 10.7.1.1 (what the user's Local Dev VPN setup showed
/// as "Connected 10.7.1.1"), the peer/gateway at 10.7.0.1
/// (the target the restore transport dials).
private enum WTTunnelDefaults {
    static let ifaceIP = "10.7.1.1"
    static let peerIP = "10.7.0.1"
}

/// A CIDR endpoint: an IPv4 address plus its prefix.
/// LocalDevVPN's CIDREndpoint does the same job (its
/// source was not fetched for this port — this is a
/// local re-implementation of the same trivial mapping:
/// "a.b.c.d" or "a.b.c.d/prefix" → ip + prefix + mask).
private struct WTCIDREndpoint {
    let ip: String
    let prefix: Int

    var subnetMask: String {
        guard prefix > 0 else { return "0.0.0.0" }
        guard prefix < 32 else { return "255.255.255.255" }
        let mask = ~UInt32(0) << (32 - prefix)
        return "\(mask >> 24 & 0xFF).\(mask >> 16 & 0xFF).\(mask >> 8 & 0xFF).\(mask & 0xFF)"
    }

    init(_ string: String, defaultPrefix: Int) {
        if let slash = string.firstIndex(of: "/") {
            ip = String(string[..<slash])
            prefix = Int(string[string.index(after: slash)...]) ?? defaultPrefix
        } else {
            ip = string
            prefix = defaultPrefix
        }
    }
}

class PacketTunnelProvider: NEPacketTunnelProvider {

    var tunnelIfaceIP: String = WTTunnelDefaults.ifaceIP
    var tunnelPeerIP: String = WTTunnelDefaults.peerIP

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        if let options = options {
            for (key, val) in options {
                tunnelLog("startTunnel option \(key) = \(String(describing: val))")
            }
        } else {
            tunnelLog("startTunnel: options is nil")
        }

        let providerConfiguration =
            (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration

        if let ifaceIp = options?[WTTunnelKeys.ifaceIP] as? String
            ?? providerConfiguration?[WTTunnelKeys.ifaceIP] as? String {
            tunnelLog("TunnelIfaceIP configured as: \(ifaceIp)")
            tunnelIfaceIP = ifaceIp
        }

        if let peerIp = options?[WTTunnelKeys.peerIP] as? String
            ?? providerConfiguration?[WTTunnelKeys.peerIP] as? String {
            tunnelLog("TunnelPeerIP configured as: \(peerIp)")
            tunnelPeerIP = peerIp
        }

        let ifaceEndpoint = WTCIDREndpoint(tunnelIfaceIP, defaultPrefix: 24)
        let peerEndpoint = WTCIDREndpoint(tunnelPeerIP, defaultPrefix: 32)

        tunnelLog("Configuring P2P settings: peer=\(peerEndpoint.ip)/\(peerEndpoint.prefix) (\(peerEndpoint.subnetMask)), iface=\(ifaceEndpoint.ip)/\(ifaceEndpoint.prefix) (\(ifaceEndpoint.subnetMask))")

        // Tunnel iface configuration: only the peer is routed
        // through the tunnel; the default route is excluded,
        // so no real traffic ever enters it.
        let ifaceIPv4 = NEIPv4Settings(addresses: [ifaceEndpoint.ip], subnetMasks: [ifaceEndpoint.subnetMask])

        let tunnelDestinationIPv4Routes = [
            NEIPv4Route(destinationAddress: peerEndpoint.ip, subnetMask: peerEndpoint.subnetMask)
        ]

        ifaceIPv4.includedRoutes = tunnelDestinationIPv4Routes
        ifaceIPv4.excludedRoutes = [.default()]

        // Tunneling config. NOTE: 'tunnelRemoteAddress' is
        // just for UI concerns and is not involved in routing.
        let settings = NEPacketTunnelNetworkSettings(
            tunnelRemoteAddress: peerEndpoint.ip
        )

        settings.ipv4Settings = ifaceIPv4

        tunnelLog("Calling setTunnelNetworkSettings...")

        setTunnelNetworkSettings(settings) { error in
            if let error = error {
                tunnelLog("Failed to set settings: \(error.localizedDescription)")
                return completionHandler(error)
            }

            tunnelLog("Tunnel network settings set successfully. Starting packet loops.")

            self.setPackets()

            completionHandler(nil)
        }
    }

    /// The loopback reflector: for every IPv4 packet, swap
    /// source and destination addresses and write it back.
    /// Swapping preserves the one's-complement sums, so no
    /// checksum fixup is needed.
    func setPackets() {
        packetFlow.readPackets { [self] packets, protocols in
            var modified = packets

            for i in modified.indices where protocols[i].int32Value == AF_INET && modified[i].count >= 20 {
                modified[i].withUnsafeMutableBytes { bytes in
                    guard let ptr = bytes.baseAddress?.assumingMemoryBound(to: UInt32.self) else { return }
                    let src = ptr[3]
                    let dst = ptr[4]
                    ptr[3] = dst
                    ptr[4] = src
                }
            }

            self.packetFlow.writePackets(modified, withProtocols: protocols)

            setPackets()
        }
    }
}
