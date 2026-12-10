import SwiftUI
import NetworkExtension

// MARK: - WorkTweaks VPN (fix round 9, item 3)
//
// The VPN menu and the VPN status are SEPARATE things now —
// the user ordered them split apart ("harus nya bedain menu
// vpn sama status vpn"). The old combined page (Sandbox →
// Utilities → Get Pairing File + VPN Status) mixed the
// controls and the readout in one card stack, so this page
// holds two clearly separate sections and nothing else:
//
//   1. "VPN Menu" — the controls: Connect / Disconnect, the
//      failure text when an action fails, and the notes
//      about what the tunnel is and what it needs.
//   2. "VPN Status" — the readout only: a green/gray dot,
//      Connected (with the tunnel address) or Not
//      connected, and Refresh Status. No buttons that act
//      on the tunnel live here — it only shows the state.
//
// The pairing file lives on its own page (PairingView) —
// this page never mentions it. The tunnel itself is still
// the built-in WorkTweaks VPN (WorkTweaksVPNManager + the
// WorkTweaksVPN packet-tunnel extension, fix round 8,
// item 6): manual only, utun 10.7.1.1/24, gateway 10.7.0.1,
// no separate VPN app needed.
//
// The status display reads two sources, like the old page:
// the data plane (VPNTunnelStatus — a utun interface on
// 10.7.x.x actually present) and the control plane
// (WorkTweaksVPNManager.status). The dot is green only when
// the tunnel is really up (data plane), never on the
// control plane alone.

struct VPNView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var vpn = WorkTweaksVPNManager.shared
    @State private var tunnelUp = VPNTunnelStatus.isTunnelUp
    @State private var tunnelAddresses: [String] = VPNTunnelStatus.tunnelAddresses

    var body: some View {
        WTGlassPage {
            introCard
                // Fix round 9, item 7: the top part drops in
                // with the menu-switch gravity motion (see
                // WTMotion.swift) — the top only, never the
                // whole page, never the scroll.
                .wtMenuTopDropIn()
            vpnMenuCard
            vpnStatusCard
            Color.clear.frame(height: 60)
        }
        // The status card animates instead of snapping
        // (v8.0 menu motion).
        .animation(.wtMenu, value: tunnelUp)
        .navigationTitle(wtLang.tr("WorkTweaks VPN"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
    }

    private func refresh() {
        tunnelUp = VPNTunnelStatus.isTunnelUp
        tunnelAddresses = VPNTunnelStatus.tunnelAddresses
        vpn.refreshStatus()
    }

    // MARK: Intro

    private var introCard: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(wtLang.tr("WorkTweaks VPN"))
                    .font(.headline)
                Text(wtLang.tr("The built-in VPN tunnel is the transport Airlift uses to reach the device. The menu below controls it; the status below that only shows whether it is up. Green = connected, gray = not connected."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: VPN Menu — the controls (Connect / Disconnect)

    private var vpnMenuCard: some View {
        WTSectionCard(header: wtLang.tr("VPN Menu")) {
            VStack(alignment: .leading, spacing: 12) {
                if tunnelUp {
                    Button(wtLang.tr("Disconnect")) {
                        SoundEffects.playTap()
                        vpn.stop()
                        refresh()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button(wtLang.tr("Connect")) {
                        SoundEffects.playTap()
                        vpn.start()
                        // The tunnel connects asynchronously;
                        // refresh now for the spinner state and
                        // again once the status notification lands.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { refresh() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let vpnError = vpn.lastError {
                    Text(vpnError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(wtLang.tr("Built into WorkTweaks — no separate VPN app needed. The tunnel shows as a utun interface on 10.7.x.x (gateway 10.7.0.1)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Fix round 9, item 1: if Connect fails with
                // "permission denied", the build was signed
                // without the VPN entitlement — the precise
                // fix is in the error text itself (enable the
                // Personal VPN capability on both App IDs and
                // re-sign); this note is only the short form.
                Text(wtLang.tr("The built-in VPN needs the VPN entitlement in this build's provisioning (paid Apple Developer account). If Connect fails, the build was signed without it — enable Personal VPN on the App IDs cc.forcequit.worse-query and cc.forcequit.worse-query.vpn and re-sign."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: VPN Status — the readout only (no controls)

    private var vpnStatusCard: some View {
        WTSectionCard(header: wtLang.tr("VPN Status")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    PairingView.statusDot(isReady: tunnelUp)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wtLang.tr("WorkTweaks VPN"))
                            .font(.subheadline.weight(.semibold))
                        Text(tunnelUp
                             ? wtLang.tr("Connected%@", tunnelAddresses.isEmpty ? "" : ": \(tunnelAddresses.joined(separator: ", "))")
                             : wtLang.tr("Not connected."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(wtLang.tr("Control-plane status: %@", vpn.status == .connected ? wtLang.tr("Connected") : vpn.status == .connecting ? wtLang.tr("Connecting") : vpn.status == .disconnecting ? wtLang.tr("Disconnecting") : wtLang.tr("Not connected")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(wtLang.tr("Refresh Status")) {
                    SoundEffects.playTap()
                    refresh()
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
