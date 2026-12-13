//
//  WTAppearanceTweaksView.swift
//  WorkTweaks
//
//  SpringBoard appearance tweaks delivered through the
//  hotd0g grant ladder (fid first) with BlobSwap rungs,
//  same system as SpringBoard Tweaks:
//  - Transparent Notifications + Transparent Dock +
//    Passcode Theme write keys into
//    /private/var/mobile/Library/Preferences/com.apple.springboard.plist
//    (merge, backup once, byte-exact verify, Log).
//    NOTE: an earlier feature wrote this same
//    file and failed on device (error 1 / EPERM) even
//    with a read-write fid grant to Library, so these
//    writes may honestly fail the same way — the Log
//    says so, nothing is faked.
//  - Hide Icons edits
//    /private/var/mobile/Library/SpringBoard/IconState.plist
//    (original backed up once; hidden icons can be
//    restored from this menu or by restoring the
//    original backup).
//  - Custom Emoji is info-only: the system emoji font
//    lives in the read-only system volume and cannot
//    be replaced from the app sandbox on iOS 26/27.
//  cfprefsd cannot be killed from inside the sandbox,
//  so Apply asks for an immediate reboot without
//  respringing (same honest guidance as SpringBoard
//  Tweaks) so the system re-reads the files.
//

import SwiftUI
import Foundation

struct WTAppearanceTweaksView: View {
    @EnvironmentObject private var lang: WTLangStore

    @State private var transparentNotifications = false
    @State private var transparentDock = false
    @State private var passcodeText = ""
    @State private var passcodeTextColor = ""
    @State private var passcodeBackgroundColor = ""

    @State private var icons: [String] = []
    @State private var hiddenIcons: [String] = []
    @State private var iconsLoaded = false

    @State private var busy = false
    @State private var alert: String?

    private static let springboardPlist =
        "/private/var/mobile/Library/Preferences/com.apple.springboard.plist"
    private static let iconStatePlist =
        "/private/var/mobile/Library/SpringBoard/IconState.plist"
    private static let notificationKeys = [
        "SBNotificationBannerOpacity",
        "SBNotificationCenterBackgroundOpacity",
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                requirementsCard
                notificationsCard
                dockCard
                passcodeCard
                hideIconsCard
                emojiCard
                Button {
                    applyPlist()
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
        .navigationTitle(lang.tr("SpringBoard Appearance"))
        .onAppear { load() }
        .alert(lang.tr("SpringBoard Appearance"), isPresented: Binding(
            get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) { alert = nil }
        } message: { Text(alert ?? "") }
    }

    // MARK: - Cards

    private var requirementsCard: some View {
        WTSectionCard(header: lang.tr("Requirements"), headerIcon: "checklist") {
            Text(lang.tr("SpringBoard Appearance needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement."))
                .font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toggleRow(_ title: String, _ subtitle: String,
                           isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lang.tr(title))
                Text(lang.tr(subtitle))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
    }

    private var notificationsCard: some View {
        WTSectionCard(header: lang.tr("Notifications"), headerIcon: "bell") {
            toggleRow("Transparent Notifications",
                      "Makes notification banners and the Notification Center background fully transparent.",
                      isOn: $transparentNotifications)
        }
    }

    private var dockCard: some View {
        WTSectionCard(header: lang.tr("Dock"), headerIcon: "dock.rectangle") {
            toggleRow("Transparent Dock",
                      "Removes the Dock background blur and opacity.",
                      isOn: $transparentDock)
        }
    }

    private var passcodeCard: some View {
        WTSectionCard(header: lang.tr("Passcode Theme"), headerIcon: "lock") {
            VStack(alignment: .leading, spacing: 10) {
                Text(lang.tr("Custom passcode text and colors. Leave a field empty to remove that key and restore the system default. The Airlift route stays available as before."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(lang.tr("Passcode text"), text: $passcodeText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                hexField(lang.tr("Button text color (#RRGGBB)"),
                         text: $passcodeTextColor)
                hexField(lang.tr("Background color (#RRGGBB)"),
                         text: $passcodeBackgroundColor)
            }
            .padding(14)
        }
    }

    private func hexField(_ title: String, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Self.color(fromHex: text.wrappedValue) ?? Color.clear)
                .frame(width: 28, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.4)))
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
        }
    }

    private var hideIconsCard: some View {
        WTSectionCard(header: lang.tr("Hide Icons"), headerIcon: "eye.slash") {
            VStack(alignment: .leading, spacing: 0) {
                Text(lang.tr("Tap an app to hide its Home Screen icon. Hidden icons can be brought back here. The original IconState.plist is backed up before the first change."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                if !iconsLoaded {
                    Text(lang.tr("Loading icons…"))
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.bottom, 14)
                } else if icons.isEmpty && hiddenIcons.isEmpty {
                    Text(lang.tr("No icons could be read from IconState.plist. Check the Log."))
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.bottom, 14)
                }
                ForEach(hiddenIcons, id: \.self) { bundleID in
                    Divider().padding(.leading, 14)
                    Button {
                        unhide(bundleID)
                    } label: {
                        HStack {
                            Image(systemName: "eye.slash")
                            Text(bundleID).font(.caption).lineLimit(1)
                            Spacer()
                            Text(lang.tr("Show")).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                ForEach(icons, id: \.self) { bundleID in
                    Divider().padding(.leading, 14)
                    Button {
                        hide(bundleID)
                    } label: {
                        HStack {
                            Image(systemName: "app")
                            Text(bundleID).font(.caption).lineLimit(1)
                            Spacer()
                            Text(lang.tr("Hide")).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                Divider().padding(.leading, 14)
                Button(role: .destructive) {
                    restoreIconStateBackup()
                } label: {
                    Text(lang.tr("Restore original IconState backup"))
                        .font(.caption.weight(.semibold))
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
    }

    private var emojiCard: some View {
        WTSectionCard(header: lang.tr("Custom Emoji"), headerIcon: "face.smiling") {
            Text(lang.tr("Custom emoji needs a custom AppleColorEmoji.ttc font file, not a PNG image. That font lives in the read-only system volume (/System/Library/Fonts/CoreAddition/), so it cannot be replaced from this app on iOS 26/27 without a jailbreak. This menu is information only — nothing is written."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Grant + plist helpers

    private func log(_ line: String) {
        Console.logLineSync("[appearance] " + line)
    }

    /// hotd0g fid/path ladder, then BlobSwap rungs.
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

    private func backupOnce(_ original: Data?, name: String) {
        guard let original,
              let docs = FileManager.default.urls(
                  for: .documentDirectory, in: .userDomainMask).first
        else { return }
        let dest = docs.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dest.path) {
            try? original.write(to: dest)
            log("original backed up as \(name) (\(original.count) bytes)")
        }
    }

    /// In-place write (never replace the inode), fsync,
    /// byte-exact verify. Throws with the real errno so
    /// failures stay honest in UI + Log.
    private func writePlist(_ dict: [String: Any], to path: String) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0)
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw NSError(domain: "appearance", code: Int(errno),
                          userInfo: [NSLocalizedDescriptionKey:
                              "open \(path) failed, errno \(errno)"])
        }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
        fsync(fd)
        close(fd)
        guard written == data.count else {
            throw NSError(domain: "appearance", code: -1,
                          userInfo: [NSLocalizedDescriptionKey:
                              "short write \(written)/\(data.count) to \(path)"])
        }
        let back = try Data(contentsOf: URL(fileURLWithPath: path))
        guard back == data else {
            throw NSError(domain: "appearance", code: -2,
                          userInfo: [NSLocalizedDescriptionKey:
                              "verify mismatch writing \(path)"])
        }
        log("written + verified \(data.count) bytes -> \(path)")
    }

    private static func color(fromHex hex: String) -> Color? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xff) / 255,
                     green: Double((v >> 8) & 0xff) / 255,
                     blue: Double(v & 0xff) / 255)
    }

    private static func validHex(_ hex: String) -> Bool {
        hex.trimmingCharacters(in: .whitespaces).isEmpty
            || color(fromHex: hex) != nil
    }

    // MARK: - Load

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = grant(paths: ["/private/var/mobile/Library",
                              "/private/var/mobile/Library/Preferences",
                              Self.springboardPlist])
            let (dict, _) = readPlist(Self.springboardPlist)
            let notif = Self.notificationKeys.allSatisfy {
                (dict[$0] as? NSNumber)?.doubleValue == 0
            }
            let dock = (dict["SBDockBackgroundOpacity"] as? NSNumber)?.doubleValue == 0
                || (dict["SBDockBlur"] as? NSNumber)?.boolValue == false
            let text = dict["SBCustomPasscodeText"] as? String ?? ""
            let textColor = dict["SBPasscodeButtonTextColor"] as? String ?? ""
            let bgColor = dict["SBPasscodeBackgroundColor"] as? String ?? ""
            log("loaded notifications=\(notif) dock=\(dock) passcodeText=\(text.isEmpty ? "nil" : "set")")
            DispatchQueue.main.async {
                transparentNotifications = notif
                transparentDock = dock
                passcodeText = text
                passcodeTextColor = textColor
                passcodeBackgroundColor = bgColor
            }
            loadIcons()
        }
    }

    // MARK: - Apply springboard.plist keys

    private func applyPlist() {
        guard Self.validHex(passcodeTextColor),
              Self.validHex(passcodeBackgroundColor) else {
            alert = lang.tr("Colors must be hex like #FF8800, or empty.")
            return
        }
        busy = true
        let notif = transparentNotifications
        let dock = transparentDock
        let text = passcodeText.trimmingCharacters(in: .whitespaces)
        let textColor = passcodeTextColor.trimmingCharacters(in: .whitespaces)
        let bgColor = passcodeBackgroundColor.trimmingCharacters(in: .whitespaces)
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String
            if !grant(paths: ["/private/var/mobile/Library",
                              "/private/var/mobile/Library/Preferences",
                              Self.springboardPlist]) {
                message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
            } else {
                var (dict, original) = readPlist(Self.springboardPlist)
                backupOnce(original, name: "com.apple.springboard.plist.backup")
                for key in Self.notificationKeys {
                    if notif { dict[key] = 0.0 } else { dict.removeValue(forKey: key) }
                }
                if dock {
                    dict["SBDockBlur"] = false
                    dict["SBDockBackgroundOpacity"] = 0.0
                } else {
                    dict.removeValue(forKey: "SBDockBlur")
                    dict.removeValue(forKey: "SBDockBackgroundOpacity")
                }
                if text.isEmpty { dict.removeValue(forKey: "SBCustomPasscodeText") }
                else { dict["SBCustomPasscodeText"] = text }
                if textColor.isEmpty { dict.removeValue(forKey: "SBPasscodeButtonTextColor") }
                else { dict["SBPasscodeButtonTextColor"] = textColor }
                if bgColor.isEmpty { dict.removeValue(forKey: "SBPasscodeBackgroundColor") }
                else { dict["SBPasscodeBackgroundColor"] = bgColor }
                do {
                    try writePlist(dict, to: Self.springboardPlist)
                    log("applied notifications=\(notif) dock=\(dock)")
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

    // MARK: - Hide Icons (IconState.plist)

    /// Bundle IDs found in iconLists (string entries and
    /// dict entries, folders recursed), order preserved.
    private static func collectIcons(_ value: Any, into: inout [String]) {
        if let s = value as? String {
            if s.contains("."), !into.contains(s) { into.append(s) }
        } else if let arr = value as? [Any] {
            for item in arr { collectIcons(item, into: &into) }
        } else if let dict = value as? [String: Any] {
            for key in ["displayIdentifier", "bundleIdentifier", "identifier"] {
                if let s = dict[key] as? String, s.contains("."),
                   !into.contains(s) { into.append(s) }
            }
            if let nested = dict["iconLists"] { collectIcons(nested, into: &into) }
        }
    }

    /// Remove every entry for bundleID from an iconLists
    /// structure (strings and dicts, folders recursed).
    private static func removing(_ bundleID: String, from value: Any) -> Any {
        if let arr = value as? [Any] {
            return arr.compactMap { item -> Any? in
                if let s = item as? String, s == bundleID { return nil }
                if let d = item as? [String: Any] {
                    for key in ["displayIdentifier", "bundleIdentifier", "identifier"]
                    where (d[key] as? String) == bundleID { return nil }
                    var copy = d
                    if let nested = d["iconLists"] {
                        copy["iconLists"] = removing(bundleID, from: nested)
                    }
                    return copy
                }
                return item
            }
        }
        return value
    }

    private func hiddenStoreURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("wt-hidden-icons.json")
    }

    private func storedHidden() -> [String] {
        guard let url = hiddenStoreURL(),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return list
    }

    private func storeHidden(_ list: [String]) {
        guard let url = hiddenStoreURL(),
              let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url)
    }

    private func loadIcons() {
        _ = grant(paths: ["/private/var/mobile/Library",
                          "/private/var/mobile/Library/SpringBoard",
                          Self.iconStatePlist])
        let (dict, _) = readPlist(Self.iconStatePlist)
        var found: [String] = []
        if let lists = dict["iconLists"] {
            Self.collectIcons(lists, into: &found)
        }
        let hidden = storedHidden().filter { !found.contains($0) }
        log("IconState: \(found.count) icons in iconLists, \(hidden.count) hidden by WorkTweaks, keys=\(dict.keys.sorted())")
        DispatchQueue.main.async {
            icons = found
            hiddenIcons = hidden
            iconsLoaded = true
        }
    }

    private func editIconState(_ action: String,
                               _ mutate: @escaping (inout [String: Any]) -> Void,
                               after: @escaping () -> Void) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String
            if !grant(paths: ["/private/var/mobile/Library",
                              "/private/var/mobile/Library/SpringBoard",
                              Self.iconStatePlist]) {
                message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
            } else {
                var (dict, original) = readPlist(Self.iconStatePlist)
                backupOnce(original, name: "IconState.plist.backup")
                mutate(&dict)
                do {
                    try writePlist(dict, to: Self.iconStatePlist)
                    log("IconState \(action) written + verified")
                    after()
                    message = lang.tr("Changes written. Reboot your device immediately without respringing so the system loads them.")
                } catch {
                    log("IconState \(action) write failed: \(error.localizedDescription)")
                    message = lang.tr("Failed: ") + error.localizedDescription
                }
            }
            loadIcons()
            DispatchQueue.main.async {
                busy = false
                alert = message
            }
        }
    }

    private func hide(_ bundleID: String) {
        editIconState("hide \(bundleID)", { dict in
            if let lists = dict["iconLists"] {
                dict["iconLists"] = Self.removing(bundleID, from: lists)
            }
            // iOS 18+ records hidden icons under "ignored".
            // Preserve whatever shape is already there;
            // create an array only when absent.
            if var arr = dict["ignored"] as? [Any] {
                if !arr.contains(where: { ($0 as? String) == bundleID }) {
                    arr.append(bundleID)
                }
                dict["ignored"] = arr
            } else if var d = dict["ignored"] as? [String: Any] {
                d[bundleID] = true
                dict["ignored"] = d
            } else if dict["ignored"] == nil {
                dict["ignored"] = [bundleID]
            }
        }, after: {
            var hidden = storedHidden()
            if !hidden.contains(bundleID) { hidden.append(bundleID) }
            storeHidden(hidden)
        })
    }

    private func unhide(_ bundleID: String) {
        editIconState("show \(bundleID)", { dict in
            // Append back to the first page of iconLists.
            var lists = (dict["iconLists"] as? [Any]) ?? []
            if var first = lists.first as? [Any] {
                first.append(bundleID)
                lists[0] = first
            } else {
                lists = [[bundleID]]
            }
            dict["iconLists"] = lists
            if var arr = dict["ignored"] as? [Any] {
                arr.removeAll { ($0 as? String) == bundleID }
                dict["ignored"] = arr
            } else if var d = dict["ignored"] as? [String: Any] {
                d.removeValue(forKey: bundleID)
                dict["ignored"] = d
            }
        }, after: {
            storeHidden(storedHidden().filter { $0 != bundleID })
        })
    }

    private func restoreIconStateBackup() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String
            let backupURL = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("IconState.plist.backup")
            if let backupURL,
               let data = try? Data(contentsOf: backupURL),
               let obj = try? PropertyListSerialization.propertyList(
                   from: data, options: [], format: nil),
               let dict = obj as? [String: Any] {
                if grant(paths: ["/private/var/mobile/Library",
                                 "/private/var/mobile/Library/SpringBoard",
                                 Self.iconStatePlist]) {
                    do {
                        try writePlist(dict, to: Self.iconStatePlist)
                        storeHidden([])
                        log("IconState restored from original backup")
                        message = lang.tr("Changes written. Reboot your device immediately without respringing so the system loads them.")
                    } catch {
                        log("IconState restore failed: \(error.localizedDescription)")
                        message = lang.tr("Failed: ") + error.localizedDescription
                    }
                } else {
                    message = lang.tr("Grant failed. Check iCloud Drive sync is ON, the bundle ID matches your certificate App ID, and the Siri entitlement is present, then try again.")
                }
            } else {
                log("IconState restore: no backup found")
                message = lang.tr("No IconState backup found yet. Hide an icon first so the original is backed up.")
            }
            loadIcons()
            DispatchQueue.main.async {
                busy = false
                alert = message
            }
        }
    }
}
