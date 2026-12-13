//
//  WTSpringBoardView.swift
//  WorkTweaks
//
//  SpringBoard Tweaks menu, ported from Facet by huamidev
//  (GPL-3.0-only; WorkTweaks is AGPL-3.0). Key names and the
//  target domain are Facet's SpringBoard.swift catalog values
//  (themselves from leminlimez/Nugget's tweak_loader, GPL-3.0):
//  all four switches live in the global preferences domain,
//  written here to
//  /private/var/mobile/Library/Preferences/.GlobalPreferences.plist
//  through the existing hotd0g grant ladder. On = key present
//  and true; off = key removed (Facet semantics). Disk writes
//  to this file are ignored/overwritten by cfprefsd on
//  respring, so Apply asks for an immediate reboot without
//  respringing (Facet's own guidance).
//

import SwiftUI
import Foundation

struct WTSpringBoardView: View {
    @EnvironmentObject private var lang: WTLangStore
    @State private var buildNumber = false
    @State private var freezeClock = false
    @State private var metalHUD = false
    @State private var accessoryDev = false
    @State private var busy = false
    @State private var alert: String?

    private static let plistPath =
        "/private/var/mobile/Library/Preferences/.GlobalPreferences.plist"

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                requirementsCard
                WTSectionCard(header: lang.tr("Status Bar"), headerIcon: "antenna.radiowaves.left.and.right") {
                    VStack(alignment: .leading, spacing: 12) {
                        toggleRow(lang.tr("Show build number in the status bar"),
                                  lang.tr("Replaces the status-bar clock area with the system build number."),
                                  $buildNumber)
                        Divider()
                        toggleRow(lang.tr("Freeze the Clock icon second hand"),
                                  lang.tr("Stops the live second hand on the Clock app icon."),
                                  $freezeClock)
                    }.padding(14)
                }
                WTSectionCard(header: lang.tr("Developer"), headerIcon: "hammer") {
                    VStack(alignment: .leading, spacing: 12) {
                        toggleRow(lang.tr("Metal performance HUD"),
                                  lang.tr("Forces the Metal performance overlay on apps that render with Metal."),
                                  $metalHUD)
                        Divider()
                        toggleRow(lang.tr("Accessory developer mode"),
                                  lang.tr("Enables the accessory developer options."),
                                  $accessoryDev)
                    }.padding(14)
                }
                Button {
                    apply()
                } label: {
                    Text(busy ? lang.tr("Applying…") : lang.tr("Apply"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            }
            .padding(16)
        }
        .navigationTitle(lang.tr("SpringBoard Tweaks"))
        .onAppear { load() }
        .alert(lang.tr("SpringBoard Tweaks"), isPresented: Binding(
            get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) { alert = nil }
        } message: { Text(alert ?? "") }
    }

    private var requirementsCard: some View {
        WTSectionCard(header: lang.tr("Requirements"), headerIcon: "checklist") {
            Text(lang.tr("SpringBoard Tweaks needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement."))
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toggleRow(_ title: String, _ detail: String,
                           _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func log(_ line: String) {
        Console.logLineSync("[springboard] " + line)
    }

    private func grant() -> Bool {
        _ = WTHotd0g.connect()
        for path in ["/private/var/mobile/Library",
                     "/private/var/mobile/Library/Preferences",
                     Self.plistPath] {
            let g = WTHotd0g.grant(path: path)
            log("grant \(path): ok=\(g.ok) class=\(g.tokenClass) writable=\(g.writable)")
            if g.ok && g.writable { return true }
            let f = WTHotd0g.grantViaFid(path: path)
            log("fid grant \(path): ok=\(f.ok) class=\(f.tokenClass) writable=\(f.writable)")
            if f.ok && f.writable { return true }
        }
        return false
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = grant()
            var dict: [String: Any] = [:]
            if let data = try? Data(contentsOf: URL(fileURLWithPath: Self.plistPath)),
               let obj = try? PropertyListSerialization.propertyList(
                   from: data, options: [], format: nil),
               let d = obj as? [String: Any] {
                dict = d
            }
            log("loaded keys: build=\(dict["UIStatusBarShowBuildVersion"] != nil) clock=\(dict["SBDisableClockIconSecondsHand"] != nil) metal=\(dict["MetalForceHudEnabled"] != nil) accessory=\(dict["AccessoryDeveloperEnabled"] != nil)")
            DispatchQueue.main.async {
                buildNumber = (dict["UIStatusBarShowBuildVersion"] as? Bool) ?? false
                freezeClock = (dict["SBDisableClockIconSecondsHand"] as? Bool) ?? false
                metalHUD = (dict["MetalForceHudEnabled"] as? Bool) ?? false
                accessoryDev = (dict["AccessoryDeveloperEnabled"] as? Bool) ?? false
            }
        }
    }

    private func apply() {
        busy = true
        let desired: [String: Bool] = [
            "UIStatusBarShowBuildVersion": buildNumber,
            "SBDisableClockIconSecondsHand": freezeClock,
            "MetalForceHudEnabled": metalHUD,
            "AccessoryDeveloperEnabled": accessoryDev,
        ]
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String
            if !grant() {
                message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
            } else {
                var dict: [String: Any] = [:]
                let original = try? Data(contentsOf: URL(fileURLWithPath: Self.plistPath))
                if let original,
                   let obj = try? PropertyListSerialization.propertyList(
                       from: original, options: [], format: nil),
                   let d = obj as? [String: Any] {
                    dict = d
                }
                for (key, on) in desired {
                    if on { dict[key] = true } else { dict.removeValue(forKey: key) }
                }
                do {
                    let data = try PropertyListSerialization.data(
                        fromPropertyList: dict, format: .binary, options: 0)
                    // In-place write, never replace the inode.
                    let fd = open(Self.plistPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                    guard fd >= 0 else { throw NSError(domain: "springboard", code: Int(errno)) }
                    let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
                    fsync(fd)
                    close(fd)
                    guard written == data.count else {
                        throw NSError(domain: "springboard", code: -1)
                    }
                    let back = try Data(contentsOf: URL(fileURLWithPath: Self.plistPath))
                    guard back == data else { throw NSError(domain: "springboard", code: -2) }
                    log("written + verified \(data.count) bytes, keys=\(desired)")
                    message = lang.tr("Changes written. Reboot your device immediately without respringing so the system loads them.")
                } catch {
                    log("write failed: \(error.localizedDescription)")
                    message = lang.tr("Failed: ") + error.localizedDescription
                }
            }
            DispatchQueue.main.async {
                busy = false
                alert = message
            }
        }
    }
}
