//
//  WTTransparentCCView.swift
//  WorkTweaks
//
//  Transparent Control Center: writes the cover-sheet /
//  Control Center background opacity keys to
//  /private/var/mobile/Library/Preferences/com.apple.springboard.plist
//  through the hotd0g grant ladder (fid to Library is proven
//  read-write on device; the Preferences path grant has been
//  refused with EPERM before, so fid rungs come first).
//  On = the three keys present at 0; off = keys removed,
//  restoring the system default. Existing plist keys are
//  merged and preserved; the original file is backed up in
//  the app container before the first write, and the result
//  is verified byte-exact. cfprefsd cannot be killed from
//  inside the app sandbox, so Apply asks for an immediate
//  reboot without respringing (same honest guidance as
//  SpringBoard Tweaks) so the system re-reads the file.
//

import SwiftUI
import Foundation

struct WTTransparentCCView: View {
    @EnvironmentObject private var lang: WTLangStore
    @State private var transparent = false
    @State private var busy = false
    @State private var alert: String?

    private static let plistPath =
        "/private/var/mobile/Library/Preferences/com.apple.springboard.plist"
    private static let keys = [
        "SBCoverSheetBackgroundOpacity",
        "SBCoverSheetBlurOpacity",
        "CCBackgroundOpacity",
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                requirementsCard
                WTSectionCard(header: lang.tr("Control Center"), headerIcon: "switch.2") {
                    Toggle(isOn: $transparent) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.tr("Transparent Control Center"))
                            Text(lang.tr("Makes the Control Center background fully transparent."))
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(14)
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
        .navigationTitle(lang.tr("Transparent Control Center"))
        .onAppear { load() }
        .alert(lang.tr("Transparent Control Center"), isPresented: Binding(
            get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) { alert = nil }
        } message: { Text(alert ?? "") }
    }

    private var requirementsCard: some View {
        WTSectionCard(header: lang.tr("Requirements"), headerIcon: "checklist") {
            Text(lang.tr("Transparent Control Center needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement."))
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func log(_ line: String) {
        Console.logLineSync("[transparent-cc] " + line)
    }

    private func grant() -> Bool {
        _ = WTHotd0g.connect()
        for path in ["/private/var/mobile/Library",
                     "/private/var/mobile/Library/Preferences",
                     Self.plistPath] {
            let f = WTHotd0g.grantViaFid(path: path)
            log("fid grant \(path): ok=\(f.ok) class=\(f.tokenClass) writable=\(f.writable)")
            if f.ok && f.writable { log("grant won via hotd0g fid \(path)"); return true }
            let g = WTHotd0g.grant(path: path)
            log("grant \(path): ok=\(g.ok) class=\(g.tokenClass) writable=\(g.writable)")
            if g.ok && g.writable { log("grant won via hotd0g \(path)"); return true }
        }
        // BlobSwap rungs (hotd0g + BlobSwap system, user
        // order 2026-12-13): folder first, then the file
        // itself, before giving up.
        for path in ["/private/var/mobile/Library/Preferences",
                     Self.plistPath] {
            let granted = WFBlobSwap.grantBlocking(path: path)
            log("BlobSwap grant \(path): \(granted)")
            if granted { log("grant won via BlobSwap \(path)"); return true }
        }
        log("grant ladder FAILED (hotd0g fid/path + BlobSwap)")
        return false
    }

    private func readPlist() -> ([String: Any], Data?) {
        let original = try? Data(contentsOf: URL(fileURLWithPath: Self.plistPath))
        var dict: [String: Any] = [:]
        if let original,
           let obj = try? PropertyListSerialization.propertyList(
               from: original, options: [], format: nil),
           let d = obj as? [String: Any] {
            dict = d
        }
        return (dict, original)
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = grant()
            let (dict, _) = readPlist()
            let on = Self.keys.allSatisfy {
                (dict[$0] as? NSNumber)?.doubleValue == 0
            }
            log("loaded transparent=\(on) keys=\(Self.keys.map { "\($0)=\(String(describing: dict[$0]))" })")
            DispatchQueue.main.async { transparent = on }
        }
    }

    private func backup(_ original: Data?) {
        guard let original,
              let docs = FileManager.default.urls(
                  for: .documentDirectory, in: .userDomainMask).first
        else { return }
        let dest = docs.appendingPathComponent(
            "com.apple.springboard.plist.backup")
        if !FileManager.default.fileExists(atPath: dest.path) {
            try? original.write(to: dest)
            log("original backed up (\(original.count) bytes)")
        }
    }

    private func apply() {
        busy = true
        let on = transparent
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String
            if !grant() {
                message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
            } else {
                var (dict, original) = readPlist()
                backup(original)
                for key in Self.keys {
                    if on { dict[key] = 0.0 } else { dict.removeValue(forKey: key) }
                }
                do {
                    let data = try PropertyListSerialization.data(
                        fromPropertyList: dict, format: .binary, options: 0)
                    // In-place write, never replace the inode.
                    let fd = open(Self.plistPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                    guard fd >= 0 else { throw NSError(domain: "transparent-cc", code: Int(errno)) }
                    let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
                    fsync(fd)
                    close(fd)
                    guard written == data.count else {
                        throw NSError(domain: "transparent-cc", code: -1)
                    }
                    let back = try Data(contentsOf: URL(fileURLWithPath: Self.plistPath))
                    guard back == data else { throw NSError(domain: "transparent-cc", code: -2) }
                    log("written + verified \(data.count) bytes, transparent=\(on)")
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
