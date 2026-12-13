//
//  WTResolutionView.swift
//  WorkTweaks
//
//  Change Screen Resolution via hotd0g (+ BlobSwap
//  rungs), same grant ladder as SpringBoard Appearance.
//
//  Mechanism: canvas_width / canvas_height in
//  com.apple.iokit.IOMobileGraphicsFamily.plist set the
//  virtual framebuffer iOS renders the UI at. The user
//  named /private/var/mobile/Library; the usual location
//  is Library/Preferences, so both paths are probed and
//  the Log records which one exists. If neither exists
//  the Preferences path is created (that is where
//  cfprefsd-domain plists live).
//
//  Honest warning: a wrong resolution can make the UI
//  broken or the screen black. The original file is
//  backed up once before the first write, and Restore
//  Default removes the canvas keys again.
//

import SwiftUI
import Foundation
import UIKit

struct WTResolutionView: View {
    @EnvironmentObject private var lang: WTLangStore

    // Custom Resolution is a Pro feature (user order
    // 2026-12-13): locked for Free and Plus, unlimited
    // for Pro. Restore Default stays available to
    // everyone — removing canvas keys is the safety
    // exit and must never be paywalled.
    @AppStorage("wt.subscriptionTier") private var tierRaw = ""
    @State private var showSubscriptions = false
    private var isPro: Bool {
        (SubscriptionTier(rawValue: tierRaw) ?? .none) == .pro
    }

    @State private var loaded = false
    @State private var activePath: String?
    @State private var currentWidth: Int?
    @State private var currentHeight: Int?
    @State private var widthText = ""
    @State private var heightText = ""
    @State private var busy = false
    @State private var alert: String?
    @State private var showApplyConfirm = false

    private static let candidatePaths = [
        "/private/var/mobile/Library/Preferences/com.apple.iokit.IOMobileGraphicsFamily.plist",
        "/private/var/mobile/Library/com.apple.iokit.IOMobileGraphicsFamily.plist",
    ]
    private static let backupName =
        "com.apple.iokit.IOMobileGraphicsFamily.plist.backup"

    private struct Preset: Identifiable {
        let name: String
        let width: Int
        let height: Int
        var id: String { "\(width)x\(height)" }
    }

    // Native framebuffer resolutions of common iPhones.
    private static let presets: [Preset] = [
        Preset(name: "iPhone SE / 8", width: 750, height: 1334),
        Preset(name: "iPhone 8 Plus", width: 1242, height: 2208),
        Preset(name: "iPhone XR / 11", width: 828, height: 1792),
        Preset(name: "iPhone XS / 11 Pro", width: 1125, height: 2436),
        Preset(name: "iPhone XS Max / 11 Pro Max", width: 1242, height: 2688),
        Preset(name: "iPhone 12 / 13 / 14", width: 1170, height: 2532),
        Preset(name: "iPhone 12 / 13 Pro Max, 14 Plus", width: 1284, height: 2778),
        Preset(name: "iPhone 14 Pro / 15 / 16", width: 1179, height: 2556),
        Preset(name: "iPhone 14 / 15 Pro Max", width: 1290, height: 2796),
        Preset(name: "iPhone 16 Pro", width: 1206, height: 2622),
        Preset(name: "iPhone 16 Pro Max", width: 1320, height: 2868),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                firstAppLabel
                if !isPro { proLockCard }
                requirementsCard
                warningCard
                currentCard
                presetCard
                customCard
            }
            .padding(16)
        }
        .navigationTitle(lang.tr("Change Screen Resolution"))
        .onAppear { load() }
        .sheet(isPresented: $showSubscriptions) {
            GetSubscriptionsView(
                paywall: true,
                paywallMessageKey: "Custom Resolution is a Pro feature — get Pro to unlock it.")
        }
        .alert(lang.tr("Change Screen Resolution"),
               isPresented: Binding(get: { alert != nil },
                                    set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) { alert = nil }
        } message: { Text(alert ?? "") }
        .alert(lang.tr("Apply this resolution?"),
               isPresented: $showApplyConfirm) {
            Button(lang.tr("Cancel"), role: .cancel) { }
            Button(lang.tr("Apply"), role: .destructive) { apply() }
        } message: {
            Text(lang.tr("A wrong resolution can make the UI broken or the screen black. The original file is backed up, and Restore Default removes the canvas keys. Reboot after applying."))
        }
    }

    // MARK: - Cards

    /// The first-app label, shown clearly at the top of
    /// the resolution screen in the app language (all
    /// 20 languages, WTLangResolutionLabel.swift).
    private var firstAppLabel: some View {
        HStack(spacing: 10) {
            Image(systemName: "crown.fill")
                .foregroundStyle(.yellow)
            Text(lang.tr("THE FIRST APP THAT CAN CUSTOM RESOLUTION"))
                .font(.headline.weight(.heavy))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.yellow.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 16))
    }

    private var proLockCard: some View {
        WTSectionCard(header: "Pro", headerIcon: "lock.fill") {
            VStack(alignment: .leading, spacing: 10) {
                Text(lang.tr("Custom Resolution is a Pro feature — get Pro to unlock it."))
                    .font(.caption.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    showSubscriptions = true
                } label: {
                    Label(lang.tr("Get Pro"), systemImage: "crown.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var requirementsCard: some View {
        WTSectionCard(header: lang.tr("Requirements"), headerIcon: "checklist") {
            Text(lang.tr("Change Screen Resolution needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement."))
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var warningCard: some View {
        WTSectionCard(header: lang.tr("Warning"), headerIcon: "exclamationmark.triangle") {
            Text(lang.tr("This changes canvas_width / canvas_height in com.apple.iokit.IOMobileGraphicsFamily.plist, the virtual resolution iOS renders the UI at. A wrong resolution can make the UI broken or the screen black. The original file is backed up before the first change, and Restore Default removes the canvas keys."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var currentCard: some View {
        WTSectionCard(header: lang.tr("Current Resolution"), headerIcon: "display") {
            VStack(alignment: .leading, spacing: 6) {
                if !loaded {
                    Text(lang.tr("Loading…")).font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    let native = UIScreen.main.nativeBounds
                    Text(lang.tr("Device native") + ": \(Int(native.width)) × \(Int(native.height))")
                        .font(.caption)
                    if let w = currentWidth, let h = currentHeight {
                        Text("canvas_width / canvas_height: \(w) × \(h)")
                            .font(.caption.weight(.semibold))
                    } else {
                        Text(lang.tr("No canvas keys set — the system default resolution is used."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let activePath {
                        Text(activePath).font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var presetCard: some View {
        WTSectionCard(header: lang.tr("Presets"), headerIcon: "rectangle.on.rectangle") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.presets) { preset in
                    Button {
                        widthText = "\(preset.width)"
                        heightText = "\(preset.height)"
                    } label: {
                        HStack {
                            Text(preset.name).font(.caption)
                            Spacer()
                            Text("\(preset.width) × \(preset.height)")
                                .font(.caption.weight(.semibold))
                            if widthText == "\(preset.width)",
                               heightText == "\(preset.height)" {
                                Image(systemName: "checkmark")
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || !isPro)
                    Divider().padding(.leading, 14)
                }
            }
        }
    }

    private var customCard: some View {
        WTSectionCard(header: lang.tr("Custom Resolution"), headerIcon: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("canvas_width").font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("1170", text: $widthText)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("×").padding(.top, 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("canvas_height").font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("2532", text: $heightText)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                Button {
                    showApplyConfirm = true
                } label: {
                    Text(busy ? lang.tr("Applying…") : lang.tr("Apply Resolution"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || !isPro || parsedSize == nil)
                Button(role: .destructive) {
                    restoreDefault()
                } label: {
                    Text(lang.tr("Restore Default (remove canvas keys)"))
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
            .padding(14)
        }
    }

    private var parsedSize: (Int, Int)? {
        guard let w = Int(widthText), let h = Int(heightText),
              (320...4000).contains(w), (480...6000).contains(h)
        else { return nil }
        return (w, h)
    }

    // MARK: - Grant + plist helpers (same ladder as Appearance)

    private func log(_ line: String) {
        Console.logLineSync("[resolution] " + line)
    }

    private func grant(paths: [String]) -> Bool {
        _ = WTHotd0g.connect()
        for path in paths {
            let f = WTHotd0g.grantViaFid(path: path)
            log("fid grant \(path): ok=\(f.ok) class=\(f.tokenClass) writable=\(f.writable)")
            if f.ok && f.writable { log("grant won via hotd0g fid \(path)"); return true }
            let g = WTHotd0g.grant(path: path)
            log("grant \(path): ok=\(g.ok) class=\(g.tokenClass) writable=\(g.writable)")
            if g.ok && g.writable { log("grant won via hotd0g \(path)"); return true }
        }
        for path in paths.suffix(2) {
            let granted = WFBlobSwap.grantBlocking(path: path)
            log("BlobSwap grant \(path): \(granted)")
            if granted { log("grant won via BlobSwap \(path)"); return true }
        }
        log("grant ladder FAILED (hotd0g fid/path + BlobSwap)")
        return false
    }

    private func grantLadder(for filePath: String) -> Bool {
        let dir = (filePath as NSString).deletingLastPathComponent
        var paths = ["/private/var/mobile/Library"]
        if dir != paths[0] { paths.append(dir) }
        paths.append(filePath)
        return grant(paths: paths)
    }

    private func readPlist(_ path: String) -> ([String: Any], Data?) {
        let original = try? Data(contentsOf: URL(fileURLWithPath: path))
        var dict: [String: Any] = [:]
        if let original,
           let obj = try? PropertyListSerialization.propertyList(
               from: original, options: [], format: nil),
           let d = obj as? [String: Any] {
            dict = d
        }
        return (dict, original)
    }

    private func backupOnce(_ original: Data?) {
        guard let original,
              let docs = FileManager.default.urls(
                  for: .documentDirectory, in: .userDomainMask).first
        else { return }
        let dest = docs.appendingPathComponent(Self.backupName)
        if !FileManager.default.fileExists(atPath: dest.path) {
            try? original.write(to: dest)
            log("original backed up as \(Self.backupName) (\(original.count) bytes)")
        }
    }

    private func writePlist(_ dict: [String: Any], to path: String) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0)
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw NSError(domain: "resolution", code: Int(errno),
                          userInfo: [NSLocalizedDescriptionKey:
                              "open \(path) failed, errno \(errno)"])
        }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
        fsync(fd)
        close(fd)
        guard written == data.count else {
            throw NSError(domain: "resolution", code: -1,
                          userInfo: [NSLocalizedDescriptionKey:
                              "short write \(written)/\(data.count) to \(path)"])
        }
        let back = try Data(contentsOf: URL(fileURLWithPath: path))
        guard back == data else {
            throw NSError(domain: "resolution", code: -2,
                          userInfo: [NSLocalizedDescriptionKey:
                              "verify mismatch writing \(path)"])
        }
        log("written + verified \(data.count) bytes -> \(path)")
    }

    // MARK: - Load / apply / restore

    /// Probe both candidate paths; the Log records which
    /// one exists. Returns the path to use (existing file
    /// wins, otherwise the Preferences path to create).
    private func probePath() -> String {
        for path in Self.candidatePaths {
            _ = grantLadder(for: path)
            let exists = FileManager.default.fileExists(atPath: path)
            let (dict, original) = readPlist(path)
            log("probe \(path): exists=\(exists) readable=\(original != nil) keys=\(dict.keys.sorted()) canvas_width=\(String(describing: dict["canvas_width"])) canvas_height=\(String(describing: dict["canvas_height"]))")
            if exists { return path }
        }
        log("neither candidate exists; will create \(Self.candidatePaths[0])")
        return Self.candidatePaths[0]
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            let path = probePath()
            let (dict, _) = readPlist(path)
            let w = (dict["canvas_width"] as? NSNumber)?.intValue
            let h = (dict["canvas_height"] as? NSNumber)?.intValue
            log("loaded path=\(path) canvas=\(String(describing: w))x\(String(describing: h))")
            DispatchQueue.main.async {
                activePath = path
                currentWidth = w
                currentHeight = h
                if widthText.isEmpty, let w { widthText = "\(w)" }
                if heightText.isEmpty, let h { heightText = "\(h)" }
                loaded = true
            }
        }
    }

    private func edit(_ action: String,
                      _ mutate: @escaping (inout [String: Any]) -> Void) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let path = probePath()
            var message: String
            if !grantLadder(for: path) {
                message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
            } else {
                var (dict, original) = readPlist(path)
                backupOnce(original)
                mutate(&dict)
                do {
                    try writePlist(dict, to: path)
                    log("\(action) written + verified -> \(path)")
                    message = lang.tr("Resolution written. Reboot your device immediately without respringing so the system loads it.")
                } catch {
                    log("\(action) write failed: \(error.localizedDescription)")
                    message = lang.tr("Failed: ") + error.localizedDescription
                }
            }
            DispatchQueue.main.async {
                busy = false
                alert = message
            }
            load()
        }
    }

    private func apply() {
        guard isPro, let (w, h) = parsedSize else { return }
        edit("apply canvas \(w)x\(h)") { dict in
            dict["canvas_width"] = w
            dict["canvas_height"] = h
        }
    }

    private func restoreDefault() {
        edit("restore default (remove canvas keys)") { dict in
            dict.removeValue(forKey: "canvas_width")
            dict.removeValue(forKey: "canvas_height")
        }
    }
}
