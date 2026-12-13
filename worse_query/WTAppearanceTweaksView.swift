//
//  WTAppearanceTweaksView.swift
//  WorkTweaks
//
//  SpringBoard appearance tweaks delivered through the
//  hotd0g grant ladder (fid first) with BlobSwap rungs,
//  same system as SpringBoard Tweaks:
//  - Passcode Theme is the SAME .passthm mechanism as
//    Airlift (AirliftPasscode.swift): keypad PNGs staged
//    with the exact TelephonyUI filenames and written
//    into /var/mobile/Library/Caches/TelephonyUI-*.
//    Only the transport differs: hotd0g fid/path +
//    BlobSwap grants here, no VPN tunnel and no
//    pairing file. It does NOT write
//    com.apple.springboard.plist (that file is EPERM
//    on device and was never how passthm worked).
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
import UIKit
import UniformTypeIdentifiers
import PhotosUI

struct WTAppearanceTweaksView: View {
    @EnvironmentObject private var lang: WTLangStore

    // Shared with the Airlift page: same loaded theme,
    // creator keys and target options. Only the flash
    // transport differs (hotd0g + BlobSwap, no VPN /
    // pairing file).
    @StateObject private var engine = AirliftPasscodeEngine.shared
    @State private var showThemeImporter = false
    @State private var keyPickerDigit: String? = nil
    @State private var showKeyPhotosPicker = false
    @State private var keyPickerItems: [PhotosPickerItem] = []

    @State private var icons: [String] = []
    @State private var hiddenIcons: [String] = []
    @State private var iconsLoaded = false
    // Checkbox selection only — nothing is written and
    // no restart alert shows until "Apply icon changes"
    // is tapped once.
    @State private var selectedToHide: Set<String> = []
    @State private var selectedToShow: Set<String> = []

    @State private var busy = false
    @State private var alert: String?

    private static let iconStatePlist =
        "/private/var/mobile/Library/SpringBoard/IconState.plist"

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                requirementsCard
                passcodeCard
                hideIconsCard
                emojiCard
            }
            .padding(16)
        }
        // Sticky Apply bar: the Hide Icons list can be
        // 100+ rows, so an Apply button only at the end
        // of the card is effectively invisible (user
        // report: "hide icon masa ga ada tombol apply").
        // This bar is ALWAYS on screen, disabled (but
        // still shown) when nothing is selected.
        .safeAreaInset(edge: .bottom) {
            applyIconsButton
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
        }
        .navigationTitle(lang.tr("SpringBoard Appearance"))
        .onAppear { load() }
        .alert(lang.tr("SpringBoard Appearance"), isPresented: Binding(
            get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) { alert = nil }
        } message: { Text(alert ?? "") }
        .fileImporter(
            isPresented: $showThemeImporter,
            // .data included on purpose: .passthm has no
            // declared UTI in this app (no document types
            // in the generated Info.plist), so
            // UTType(filenameExtension:) alone resolves to
            // nil/dynamic and Files greys the theme out —
            // worse after KSign/ESign re-signing. Any file
            // can be picked; loadPassthm validates it.
            allowedContentTypes: [
                UTType(filenameExtension: "passthm", conformingTo: .data) ?? .data,
                UTType.zip,
                UTType.archive,
                UTType.data
            ],
            allowsMultipleSelection: false
        ) { result in
            importPassthm(result: result)
        }
        .photosPicker(
            isPresented: $showKeyPhotosPicker,
            selection: $keyPickerItems,
            maxSelectionCount: 1,
            matching: .images
        )
        .onChange(of: keyPickerItems) { _, items in
            guard let item = items.first,
                  let digit = keyPickerDigit else {
                if items.isEmpty { keyPickerDigit = nil }
                return
            }
            Task {
                if let image = await item.loadUIImage(maxDimension: 1024) {
                    await MainActor.run {
                        engine.setIndividualKey(digit: digit, image: image)
                    }
                }
                await MainActor.run {
                    keyPickerItems = []
                    keyPickerDigit = nil
                }
            }
        }
    }

    private func importPassthm(result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alert = lang.tr("Failed: ") + error.localizedDescription
            return
        case .success(let urls):
            guard let url = urls.first else { return }
            // Copy into tmp while holding the security
            // scope. If the scope cannot be started (some
            // providers / re-signed installs), still try
            // reading — and never fail silently.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("import_\(UUID().uuidString).passthm")
            do {
                let data = try Data(contentsOf: url)
                try data.write(to: tmpURL)
            } catch {
                Console.logLineSync("[appearance] passthm import copy failed: \(error.localizedDescription)")
                alert = lang.tr("Failed: ") + error.localizedDescription
                return
            }
            engine.loadPassthm(url: tmpURL)
        }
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

    private var passcodeCard: some View {
        WTSectionCard(header: lang.tr("Passcode Theme"), headerIcon: "lock") {
            VStack(alignment: .leading, spacing: 12) {
                Text(lang.tr("Same .passthm keypad theme as Airlift, written through hotd0g + BlobSwap. No VPN tunnel and no pairing file needed."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker(lang.tr("Mode"), selection: $engine.passcodeMode) {
                    ForEach(CreatorMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if engine.passcodeMode == .applyTheme {
                    Button {
                        showThemeImporter = true
                    } label: {
                        Label(engine.loadedTheme == nil
                              ? lang.tr("Choose .passthm from Files…")
                              : lang.tr("Change .passthm…"),
                              systemImage: "folder")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    if let theme = engine.loadedTheme {
                        Text("\(theme.name) · \(theme.keysPreview.count) keys · \(theme.fileCount) files")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(lang.tr("Tap a key to set its image."))
                        .font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3),
                              spacing: 10) {
                        ForEach(Array(["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", ""].enumerated()),
                                id: \.offset) { _, digit in
                            if digit.isEmpty {
                                Color.clear.frame(height: 56)
                            } else {
                                Button {
                                    keyPickerDigit = digit
                                    showKeyPhotosPicker = true
                                } label: {
                                    ZStack {
                                        Circle().fill(Color.secondary.opacity(0.15))
                                        if let img = engine.customKeys[digit] {
                                            Image(uiImage: img)
                                                .resizable().scaledToFill()
                                                .clipShape(Circle())
                                        } else {
                                            Text(digit).font(.headline)
                                        }
                                    }
                                    .frame(width: 56, height: 56)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Picker(lang.tr("System Caches"), selection: $engine.targetTelephonyVersion) {
                    Text("TelephonyUI-10 (iOS 18+)").tag("TelephonyUI-10")
                    Text("TelephonyUI-9 (iOS 16–17)").tag("TelephonyUI-9")
                    Text("TelephonyUI-8 (iOS 14–15)").tag("TelephonyUI-8")
                    Text("Universal (All)").tag("all")
                }
                .pickerStyle(.menu)
                Picker(lang.tr("System Language"), selection: $engine.passcodeLanguageTarget) {
                    ForEach(PasscodeLanguageTarget.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.menu)
                Picker(lang.tr("Font Weight / Style"), selection: $engine.passcodeBoldTarget) {
                    ForEach(PasscodeBoldTarget.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.menu)

                Button {
                    applyPassthm()
                } label: {
                    Text(busy ? lang.tr("Applying…") : lang.tr("Flash Theme to iPhone"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || engine.effectiveKeys.isEmpty)
                if let error = engine.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(14)
        }
    }

    private var hideIconsCard: some View {
        WTSectionCard(header: lang.tr("Hide Icons"), headerIcon: "eye.slash") {
            VStack(alignment: .leading, spacing: 0) {
                Text(lang.tr("Tick the apps to hide, then tap Apply icon changes once. Nothing is written until then. WebClip icons are not listed. The original IconState.plist is backed up before the first change."))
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
                // Apply ABOVE the list too, prominent and
                // always rendered (disabled at 0 selected,
                // never hidden). The old button sat after
                // every icon row as a plain caption, so
                // nobody could find it.
                applyIconsButton
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                ForEach(hiddenIcons, id: \.self) { bundleID in
                    Divider().padding(.leading, 14)
                    iconRow(bundleID, icon: "eye.slash",
                            trailing: lang.tr("Show"),
                            selected: selectedToShow.contains(bundleID)) {
                        toggleShowSelection(bundleID)
                    }
                }
                ForEach(icons, id: \.self) { bundleID in
                    Divider().padding(.leading, 14)
                    iconRow(bundleID, icon: "app",
                            trailing: lang.tr("Hide"),
                            selected: selectedToHide.contains(bundleID)) {
                        toggleHideSelection(bundleID)
                    }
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

    /// The one Apply button, used above the icon list
    /// AND in the sticky bottom bar. Prominent style
    /// (declared here so it beats the section card's
    /// inherited .plain), full width, always rendered;
    /// disabled — not hidden — at 0 selected.
    private var applyIconsButton: some View {
        let count = selectedToHide.count + selectedToShow.count
        return Button {
            applyIconChanges()
        } label: {
            Text(busy ? lang.tr("Applying…")
                      : lang.tr("Apply icon changes") + " (\(count))")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .disabled(busy || count == 0)
    }

    private func iconRow(_ bundleID: String, icon: String,
                         trailing: String, selected: Bool,
                         action: @escaping () -> Void) -> some View {
        // ONE tap handler for the whole row. The checkbox
        // and the trailing Hide/Show label are pure
        // decoration with hit testing OFF — previously
        // the row was a full-width Button whose label
        // contained a checkbox-looking control and a
        // Hide/Show label, and taps registered as a
        // double toggle (select then instantly
        // deselect). Now a single onTapGesture on the
        // row is the only handler that can fire.
        HStack {
            Image(systemName: selected ? "checkmark.square.fill" : "square")
                .allowsHitTesting(false)
            Image(systemName: icon)
                .allowsHitTesting(false)
            Text(bundleID).font(.caption).lineLimit(1)
                .allowsHitTesting(false)
            Spacer()
            Text(trailing).font(.caption.weight(.semibold))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !busy else { return }
            action()
        }
    }

    // Per-item selection: each row toggles ONLY its own
    // bundle ID in the set. No shared Bool anywhere, so
    // one tap can never select every row. A bundle ID
    // also leaves the opposite set when toggled, so it
    // can never be counted twice in the Apply total.
    private func toggleHideSelection(_ bundleID: String) {
        selectedToShow.remove(bundleID)
        if selectedToHide.contains(bundleID) {
            selectedToHide.remove(bundleID)
        } else {
            selectedToHide.insert(bundleID)
        }
    }

    private func toggleShowSelection(_ bundleID: String) {
        selectedToHide.remove(bundleID)
        if selectedToShow.contains(bundleID) {
            selectedToShow.remove(bundleID)
        } else {
            selectedToShow.insert(bundleID)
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

    // MARK: - Load

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            loadIcons()
        }
    }

    // MARK: - Passcode Theme (.passthm via hotd0g + BlobSwap)

    /// Identical staging to AirliftPasscodeEngine.flashPassthm
    /// (same filenames, languages, bold suffixes, `_big`
    /// marker, TelephonyUI cache dirs). Only the write
    /// transport differs: hotd0g fid/path grant ladder,
    /// then BlobSwap, straight into the cache dir — no
    /// VPN tunnel, no pairing file, no al_exploit_write_dir.
    private func applyPassthm() {
        let isCreator = (engine.passcodeMode == .themeCreator)
        let keys = engine.effectiveKeys
        let rawKeys: [String: Data] = isCreator
            ? [:] : (engine.loadedTheme?.rawKeyData ?? [:])
        guard !keys.isEmpty else { return }
        let targetVer = engine.targetTelephonyVersion
        let targetLang = engine.passcodeLanguageTarget
        let targetBold = engine.passcodeBoldTarget
        let detected = AirliftPasscodeEngine.detectedDeviceLanguage.code
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            // Stage filename -> data exactly like Airlift.
            var staged: [String: Data] = [:]
            let langs: [String]
            if targetLang == .all {
                langs = KeypadLocales.all
            } else {
                var l = [targetLang.code]
                if targetLang.code != "other" { l.append("other") }
                if targetLang.code != detected && detected != "other"
                    && !l.contains(detected) { l.append(detected) }
                langs = l
            }
            let boldSuffixes: [String]
            switch targetBold {
            case .both: boldSuffixes = ["", "-bold"]
            case .boldOnly: boldSuffixes = ["-bold"]
            case .regularOnly: boldSuffixes = [""]
            }
            for (digit, image) in keys {
                let imgData: Data
                if let raw = rawKeys[digit] {
                    imgData = raw
                } else if let png = image.pngData() {
                    imgData = png
                } else { continue }
                let stdSubtext = KeypadLayout.subtexts[digit] ?? ""
                for langCode in langs {
                    for bld in boldSuffixes {
                        if digit == "0" {
                            staged["\(langCode)-0---white\(bld).png"] = imgData
                            staged["\(langCode)-0-+--white\(bld).png"] = imgData
                        } else if digit == "1" {
                            staged["\(langCode)-1---white\(bld).png"] = imgData
                        } else {
                            staged["\(langCode)-\(digit)---white\(bld).png"] = imgData
                            if !stdSubtext.isEmpty {
                                staged["\(langCode)-\(digit)-\(stdSubtext)--white\(bld).png"] = imgData
                                let noSpace = stdSubtext.replacingOccurrences(of: " ", with: "")
                                if noSpace != stdSubtext {
                                    staged["\(langCode)-\(digit)-\(noSpace)--white\(bld).png"] = imgData
                                }
                            }
                            if (langCode == "ru" || targetLang == .all),
                               let ruSub = KeypadLocales.cyrillicRU[digit] {
                                staged["\(langCode)-\(digit)-\(ruSub)--white\(bld).png"] = imgData
                            }
                            if (langCode == "uk" || targetLang == .all),
                               let ukSub = KeypadLocales.cyrillicUK[digit] {
                                staged["\(langCode)-\(digit)-\(ukSub)--white\(bld).png"] = imgData
                            }
                        }
                    }
                }
            }
            staged["_big"] = Data()
            log("passthm staged \(staged.count) files (\(targetVer), langs=\(langs.joined(separator: ",")), bold=\(targetBold.code))")

            let targetDirs = targetVer == "all"
                ? ["/private/var/mobile/Library/Caches/TelephonyUI-10",
                   "/private/var/mobile/Library/Caches/TelephonyUI-9",
                   "/private/var/mobile/Library/Caches/TelephonyUI-8"]
                : ["/private/var/mobile/Library/Caches/\(targetVer)"]

            var failures: [String] = []
            for targetDir in targetDirs {
                // Grant ladder ends at the cache dir itself:
                // hotd0g fid/path Library -> Caches -> target,
                // then BlobSwap Caches -> target.
                guard grant(paths: ["/private/var/mobile/Library",
                                    "/private/var/mobile/Library/Caches",
                                    targetDir]) else {
                    failures.append("\(targetDir): grant failed")
                    continue
                }
                try? FileManager.default.createDirectory(
                    atPath: targetDir, withIntermediateDirectories: true)
                var written = 0
                var firstError: String?
                for (name, data) in staged {
                    let path = targetDir + "/" + name
                    let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                    guard fd >= 0 else {
                        if firstError == nil {
                            firstError = "open \(name) errno \(errno)"
                        }
                        continue
                    }
                    let n = data.withUnsafeBytes {
                        data.isEmpty ? 0 : write(fd, $0.baseAddress, data.count)
                    }
                    fsync(fd)
                    close(fd)
                    if n == data.count,
                       (try? Data(contentsOf: URL(fileURLWithPath: path))) == data {
                        written += 1
                    } else if firstError == nil {
                        firstError = "write/verify \(name) failed"
                    }
                }
                log("passthm -> \(targetDir): \(written)/\(staged.count) written+verified"
                    + (firstError.map { ", first error: \($0)" } ?? ""))
                if written != staged.count {
                    failures.append("\(targetDir): \(written)/\(staged.count)"
                                    + (firstError.map { " (\($0))" } ?? ""))
                }
            }

            let message: String
            if failures.isEmpty {
                log("passthm applied via hotd0g/BlobSwap, no VPN/pairing")
                message = lang.tr("Passcode theme applied! Lock your iPhone to see it. If it does not show, restart your iPhone manually.")
            } else {
                log("passthm FAILED: \(failures.joined(separator: "; "))")
                message = lang.tr("Failed: ") + failures.joined(separator: "; ")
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

    /// WebClip entries (iOS 18 Icon pack) are not real
    /// apps: "Cowabunga_<bundleID>,<name>" / "WorkSlop_…".
    /// They are kept out of the Hide list entirely.
    private static func isWebClipEntry(_ entry: String) -> Bool {
        entry.hasPrefix("Cowabunga_") || entry.hasPrefix("WorkSlop_")
            || entry.contains(",")
    }

    /// Remove every entry for bundleID from an iconLists
    /// structure. iconLists is an array of PAGES (arrays
    /// of entries, folders are dicts with nested
    /// iconLists), so nested arrays MUST be recursed —
    /// the old version returned page arrays untouched,
    /// removed nothing, and only appended to "ignored";
    /// SpringBoard then reconciled ignored-vs-iconLists
    /// itself on the next respring/reboot and rebuilt
    /// the layout (webclips surfaced, icons shuffled).
    /// Page arrays are never dropped, even when emptied,
    /// so listMetadata / listUniqueIdentifiers (parallel
    /// per-page arrays) stay in sync; they are not
    /// touched at all. Returns the new value and how
    /// many entries were actually removed.
    private static func removing(_ bundleID: String,
                                 from value: Any) -> (Any, Int) {
        if let arr = value as? [Any] {
            var removed = 0
            let out: [Any] = arr.compactMap { item -> Any? in
                if let s = item as? String {
                    if s == bundleID { removed += 1; return nil }
                    return s
                }
                if let page = item as? [Any] {
                    let (newPage, n) = removing(bundleID, from: page)
                    removed += n
                    return newPage
                }
                if let d = item as? [String: Any] {
                    for key in ["displayIdentifier", "bundleIdentifier", "identifier"]
                    where (d[key] as? String) == bundleID {
                        removed += 1
                        return nil
                    }
                    var copy = d
                    if let nested = d["iconLists"] {
                        let (newNested, n) = removing(bundleID, from: nested)
                        removed += n
                        copy["iconLists"] = newNested
                    }
                    return copy
                }
                return item
            }
            return (out, removed)
        }
        return (value, 0)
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
        let webclips = found.filter { Self.isWebClipEntry($0) }
        let apps = found.filter { !Self.isWebClipEntry($0) }
        let hidden = storedHidden().filter { !found.contains($0) }
        log("IconState: \(found.count) icons in iconLists (\(apps.count) apps listed, \(webclips.count) webclips not listed), \(hidden.count) hidden by WorkTweaks, keys=\(dict.keys.sorted())")
        // Unique, order-preserved: duplicate ForEach IDs
        // make SwiftUI mirror selection across rows.
        var seen = Set<String>()
        let uniqueApps = apps.filter { seen.insert($0).inserted }
        let uniqueHidden = hidden.filter { seen.insert($0).inserted }
        DispatchQueue.main.async {
            icons = uniqueApps
            hiddenIcons = uniqueHidden
            selectedToHide = []
            selectedToShow = []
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

    /// ONE write for the whole checkbox selection, ONE
    /// alert at the end. An icon is only recorded in
    /// "ignored" when its entry was verifiably removed
    /// from iconLists in the same write; if nothing was
    /// removed for an icon, it is left completely alone
    /// (ignored-only entries are what made SpringBoard
    /// rebuild the layout on respring).
    private func applyIconChanges() {
        let toHide = Array(selectedToHide).sorted()
        let toShow = Array(selectedToShow).sorted()
        guard !toHide.isEmpty || !toShow.isEmpty else { return }
        var actuallyHidden: [String] = []
        editIconState("apply hide=\(toHide) show=\(toShow)", { dict in
            for bundleID in toHide {
                guard let lists = dict["iconLists"] else { continue }
                let (newLists, removed) = Self.removing(bundleID, from: lists)
                self.log("hide \(bundleID): removed \(removed) iconLists entr\(removed == 1 ? "y" : "ies")")
                guard removed > 0 else {
                    self.log("hide \(bundleID): NOT in iconLists, left untouched (no ignored entry)")
                    continue
                }
                dict["iconLists"] = newLists
                actuallyHidden.append(bundleID)
                // iOS 18+ records hidden icons under
                // "ignored". Preserve whatever shape is
                // already there; create an array only
                // when absent.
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
            }
            for bundleID in toShow {
                var lists = (dict["iconLists"] as? [Any]) ?? []
                var found: [String] = []
                Self.collectIcons(lists, into: &found)
                if !found.contains(bundleID) {
                    if var first = lists.first as? [Any] {
                        first.append(bundleID)
                        lists[0] = first
                    } else {
                        lists = [[bundleID]]
                    }
                    dict["iconLists"] = lists
                }
                if var arr = dict["ignored"] as? [Any] {
                    arr.removeAll { ($0 as? String) == bundleID }
                    dict["ignored"] = arr
                } else if var d = dict["ignored"] as? [String: Any] {
                    d.removeValue(forKey: bundleID)
                    dict["ignored"] = d
                }
                self.log("show \(bundleID): back in iconLists, removed from ignored")
            }
            // listMetadata / listUniqueIdentifiers /
            // buttonBar / today are deliberately untouched:
            // page count never changes, so the parallel
            // per-page arrays stay consistent.
        }, after: {
            var hidden = storedHidden()
            for bundleID in actuallyHidden where !hidden.contains(bundleID) {
                hidden.append(bundleID)
            }
            hidden.removeAll { toShow.contains($0) }
            storeHidden(hidden)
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
