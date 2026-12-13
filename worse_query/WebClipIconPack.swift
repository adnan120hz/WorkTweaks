import Foundation
import UIKit

// MARK: - iOS 18 icon pack — WebClip payload + hotd0g delivery
//
// Delivery CHANGED 2026-12-13 (user order): iOS 18 Icon is no
// longer a partial restore and is NOT high risk. The payload
// and destination are exactly what WorkTweaks already used;
// only the delivery engine changed — the .webclip folders are
// now written directly through a hotd0g / Facet grant
// (WTHotd0g, same grant ladder + Log pattern as
// WTStatusBarHotd0g), with no pairing file, no VPN tunnel, no
// backup build and no restore. The old WebClipBackupBuilder /
// WebClipRestoreRunner partial-restore path is deleted, not
// kept as a fallback.
//
// Payload (unchanged, verified from Cowabunga Lite source,
// leminlimez, GPL-3.0):
//   Domain: HomeDomain = /private/var/mobile
//     (same mapping WTStatusBarHotd0g uses for
//     Library/SpringBoard).
//   Path: Library/WebClips/<folder>.webclip, i.e. absolute
//     /private/var/mobile/Library/WebClips/<folder>.webclip
//   Folder name: "Cowabunga_<bundleID>,<displayName>.webclip"
//     — the comma is load-bearing (Cowabunga's homeScreenApps.c
//     splits on it to recover bundle ID + name; the Cowabunga_
//     prefix is how already-themed apps are detected).
//   Each .webclip folder holds EXACTLY 2 files:
//     Info.plist — 15 keys verbatim (see infoPlistData below;
//       NO URL key; targeting is via ApplicationBundleIdentifier)
//     icon.png — PNG written verbatim, no resize.
//   Title is the label under the icon; "" hides it.
//   IsAppClip is a per-call parameter ("As App Clips" toggle).
//   Display-name sanitising ("," and "/" -> space) and dedupe
//   by bundle ID (later wins) are kept from the previous build.
//
// Requirements (Facet/hotd0g, device-proven on iOS 27.0.1 for
// the grant itself; shown honestly in the menu, never a gate
// on opening it): iCloud Drive sync must be ON, the app must
// be signed with a paid developer certificate whose bundle ID
// matches the certificate, and the Siri entitlement must be
// present. If any of these is missing the grant fails and
// Apply says so in the UI and Log — it never claims success.
//
// Honesty rules (same as WTStatusBarHotd0g): a grant whose
// token is not read-write refuses to write; every payload is
// built before the first write (a missing icon fails the
// whole apply naming the asset); originals of any existing
// .webclip are kept in memory; every file is verified by
// re-reading the exact bytes; any failure rolls back every
// folder this run touched; every stage logs.
//
// NOT YET DEVICE-PROVEN for this feature: that a read-write
// grant is issued for Library/WebClips specifically (the
// SpringBoard dir grant is proven, WebClips is not), that
// SpringBoard picks up directly-written .webclip folders
// without a restore (and whether a respring/restart is
// needed for them to appear), and the ownership/mode of
// directly-created folders vs restore-created ones (files
// are set 0644, folders 0755, matching the old backup rows).
// Removal is still NOT built and NOT offered.

// MARK: - WebClip payload

/// The WebClip payload shape, verified from Cowabunga Lite.
/// Folder name, the 15-key Info.plist, and the icon bytes —
/// plus the absolute destination the hotd0g runner writes to.
enum WebClipIconPack {

    /// Backup domain the payload used to travel in. Kept for
    /// reference/logging only — nothing is backed up or
    /// restored anymore.
    static let domain = "HomeDomain"

    /// Parent folder of every .webclip folder, relative to
    /// the home domain.
    static let webClipsPath = "Library/WebClips"

    /// Absolute destination of every .webclip folder:
    /// HomeDomain (/private/var/mobile) + Library/WebClips.
    static let webClipsAbsolutePath = "/private/var/mobile/Library/WebClips"

    /// Absolute parent (Library) — grant target when the
    /// WebClips folder does not exist yet and must be created.
    static let libraryAbsolutePath = "/private/var/mobile/Library"

    /// "Cowabunga_<bundleID>,<displayName>.webclip".
    /// displayName is the English label from IconPackAssets
    /// (the bundle ID is what targets the app). Sanitised:
    /// "," and "/" become a space — a comma would break the
    /// bundleID,name split, a slash would break the path.
    static func folderName(for app: IconPackApp) -> String {
        let safeName = app.displayName
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "/", with: " ")
        return "Cowabunga_\(app.bundleID),\(safeName).webclip"
    }

    /// Relative path of the .webclip folder inside the domain.
    static func folderRelativePath(for app: IconPackApp) -> String {
        "\(webClipsPath)/\(folderName(for: app))"
    }

    /// Relative path of Info.plist inside the domain.
    static func infoPlistRelativePath(for app: IconPackApp) -> String {
        "\(folderRelativePath(for: app))/Info.plist"
    }

    /// Relative path of icon.png inside the domain.
    static func iconRelativePath(for app: IconPackApp) -> String {
        "\(folderRelativePath(for: app))/icon.png"
    }

    /// Absolute path of the .webclip folder on device.
    static func folderAbsolutePath(for app: IconPackApp) -> String {
        "\(webClipsAbsolutePath)/\(folderName(for: app))"
    }

    /// Absolute path of Info.plist on device.
    static func infoPlistAbsolutePath(for app: IconPackApp) -> String {
        "\(folderAbsolutePath(for: app))/Info.plist"
    }

    /// Absolute path of icon.png on device.
    static func iconAbsolutePath(for app: IconPackApp) -> String {
        "\(folderAbsolutePath(for: app))/icon.png"
    }

    /// The 15-key Info.plist, VERBATIM from Cowabunga Lite
    /// makeInfoPlist. Serialised as XML.
    ///   - NO URL key: targeting is entirely by
    ///     ApplicationBundleIdentifier.
    ///   - Title is the label under the icon: the app's
    ///     display name, or "" when hideDisplayNames is on.
    ///   - IsAppClip is the "As App Clips" toggle.
    ///   - Every other key is a hard-coded constant.
    static func infoPlistData(for app: IconPackApp, hideDisplayNames: Bool, asAppClips: Bool) -> Data? {
        let dict: [String: Any] = [
            "ApplicationBundleIdentifier": app.bundleID,
            "ApplicationBundleVersion": 1,
            "ClassicMode": false,
            "ConfigurationIsManaged": false,
            "ContentMode": "UIWebClipContentModeRecommended",
            "FullScreen": true,
            "IconIsPrecomposed": false,
            "IconIsScreenShotBased": false,
            "IgnoreManifestScope": false,
            "IsAppClip": asAppClips,
            "Orientations": 0,
            "ScenelessBackgroundLaunch": false,
            "Title": hideDisplayNames ? "" : app.displayName,
            "WebClipStatusBarStyle": "UIWebClipStatusBarStyleDefault",
            "RemovalDisallowed": false,
        ]
        return try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    /// icon.png bytes for the app, from its bundled imageset.
    /// Re-encoded, not byte-identical: an asset catalog does
    /// not expose raw file bytes at runtime, so the icon is
    /// decoded (UIImage) and re-encoded as PNG (pngData()).
    /// Pixels and dimensions are preserved (1024x1024, no
    /// resize). Returns nil when the imageset is missing —
    /// the runner then fails honestly, naming it.
    static func iconPNGData(for app: IconPackApp) -> Data? {
        guard let image = UIImage(named: app.imagesetName) else { return nil }
        return image.pngData()
    }
}

// MARK: - WebClip hotd0g runner

/// Runs one iOS 18 Icon apply off the main thread: build every
/// payload first, take a read-write hotd0g grant on
/// /private/var/mobile/Library/WebClips (or its Library parent
/// when WebClips does not exist yet), write each
/// <folder>.webclip/Info.plist + icon.png directly, verify by
/// re-reading, roll everything back on any failure.
/// Blocks; call off the main thread. No pairing file, no VPN,
/// no partial restore, no reboot is triggered here.
enum WebClipHotd0gRunner {

    enum RunError: Error {
        case message(String)
    }

    /// One app's fully-built payload, ready to write.
    private struct Payload {
        let app: IconPackApp
        let folderPath: String
        let infoPlistPath: String
        let iconPath: String
        let infoPlist: Data
        let icon: Data
    }

    /// What a folder looked like before this run touched it,
    /// so a failure can put it back exactly.
    private struct Original {
        let folderPath: String
        let folderExisted: Bool
        let infoPlistPath: String
        let infoPlist: Data?
        let iconPath: String
        let icon: Data?
    }

    /// Progress callback: apps done, apps total, stage string.
    nonisolated static func run(
        apps: [IconPackApp],
        hideDisplayNames: Bool,
        asAppClips: Bool,
        progress: @escaping (Int, Int, String) -> Void,
        log: @escaping (String) -> Void
    ) -> Result<String, RunError> {
        guard !apps.isEmpty else {
            return .failure(.message("Select at least one app to theme."))
        }

        // Build EVERY payload before touching the device:
        // a missing icon or unencodable plist fails the whole
        // apply here, with nothing written. Deduped by bundle
        // ID, later selection wins.
        var deduped: [IconPackApp] = []
        for app in apps {
            if let index = deduped.firstIndex(where: { $0.bundleID == app.bundleID }) {
                deduped[index] = app
            } else {
                deduped.append(app)
            }
        }
        var payloads: [Payload] = []
        for app in deduped {
            guard let plist = WebClipIconPack.infoPlistData(for: app, hideDisplayNames: hideDisplayNames, asAppClips: asAppClips) else {
                return .failure(.message("Could not build the WebClip Info.plist for \(app.displayName). Nothing was written."))
            }
            guard let icon = WebClipIconPack.iconPNGData(for: app) else {
                return .failure(.message("The iOS 18 icon for \(app.displayName) is missing from the app bundle (imageset \(app.imagesetName)). Nothing was written."))
            }
            payloads.append(Payload(
                app: app,
                folderPath: WebClipIconPack.folderAbsolutePath(for: app),
                infoPlistPath: WebClipIconPack.infoPlistAbsolutePath(for: app),
                iconPath: WebClipIconPack.iconAbsolutePath(for: app),
                infoPlist: plist,
                icon: icon))
        }
        log("payloads built: \(payloads.count) webclip(s) -> \(WebClipIconPack.webClipsAbsolutePath)")

        // Identity + requirements, logged honestly on every
        // run: the grant needs iCloud Drive sync ON, a paid
        // developer certificate whose bundle ID matches this
        // app, and the Siri entitlement. The Log shows what
        // the shim sees so a failed grant can be diagnosed.
        print("[hotd0g-iconpack] identity: \(WTHotd0g.identity())")
        print("[hotd0g-iconpack] requirements: iCloud Drive sync ON, paid developer certificate with matching bundle ID, Siri entitlement")

        if let error = grantWebClips(log: log) {
            return .failure(.message(error))
        }

        // Create the WebClips folder itself if this device
        // has none yet (grant was taken on the Library parent
        // in that case). 0755, matching the old backup rows.
        let fm = FileManager.default
        let webClipsDir = WebClipIconPack.webClipsAbsolutePath
        if !fm.fileExists(atPath: webClipsDir) {
            print("[hotd0g-iconpack] stage: create \(webClipsDir)")
            do {
                try fm.createDirectory(atPath: webClipsDir, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o755])
            } catch {
                return .failure(.message("Could not create \(webClipsDir) (\(error.localizedDescription)). Nothing was written. See Log."))
            }
        }
        guard WTHotd0g.writable(path: webClipsDir) else {
            print("[hotd0g-iconpack] \(webClipsDir) exists but is not writable after grant — refusing to write")
            return .failure(.message("\(webClipsDir) is not writable after the hotd0g grant — nothing was written. Check iCloud Drive sync is on and the app is signed with a paid developer certificate (matching bundle ID, Siri entitlement). See Log."))
        }

        var originals: [Original] = []
        for (index, payload) in payloads.enumerated() {
            progress(index, payloads.count, payload.app.displayName)
            let folderExisted = fm.fileExists(atPath: payload.folderPath)
            let original = Original(
                folderPath: payload.folderPath,
                folderExisted: folderExisted,
                infoPlistPath: payload.infoPlistPath,
                infoPlist: try? Data(contentsOf: URL(fileURLWithPath: payload.infoPlistPath)),
                iconPath: payload.iconPath,
                icon: try? Data(contentsOf: URL(fileURLWithPath: payload.iconPath)))
            originals.append(original)

            if let error = writePayload(payload, folderExisted: folderExisted) {
                print("[hotd0g-iconpack] FAILED at \(payload.app.displayName): \(error) — rolling back \(originals.count) folder(s)")
                rollback(originals)
                return .failure(.message("\(error) Everything this run wrote was rolled back. See Log."))
            }
            print("[hotd0g-iconpack] wrote+verified \(payload.folderPath) (Info.plist \(payload.infoPlist.count) bytes, icon.png \(payload.icon.count) bytes)")
            log("wrote \(payload.app.displayName) (\(index + 1)/\(payloads.count))")
        }
        progress(payloads.count, payloads.count, "")
        print("[hotd0g-iconpack] done: \(payloads.count) webclip(s) written+verified in \(webClipsDir)")
        return .success("Wrote \(payloads.count) iOS 18 icon(s) to \(webClipsDir).")
    }

    /// Write one .webclip folder and verify both files by
    /// re-reading the exact bytes. Returns an error string,
    /// or nil on success. Rollback is the caller's job.
    private static func writePayload(_ payload: Payload, folderExisted: Bool) -> String? {
        let fm = FileManager.default
        if !folderExisted {
            do {
                try fm.createDirectory(atPath: payload.folderPath, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o755])
            } catch {
                return "Could not create \(payload.folderPath) (\(error.localizedDescription))."
            }
        }
        for (path, data) in [(payload.infoPlistPath, payload.infoPlist), (payload.iconPath, payload.icon)] {
            print("[hotd0g-iconpack] stage: write \(path) (\(data.count) bytes)")
            guard WTHotd0g.write(data: data, to: path) else {
                return "hotd0g write failed for \(path)."
            }
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
            let reread = try? Data(contentsOf: URL(fileURLWithPath: path))
            guard reread == data else {
                print("[hotd0g-iconpack] verify FAILED for \(path)")
                return "Write to \(path) did not verify."
            }
        }
        return nil
    }

    /// Put every touched folder back the way it was: restore
    /// original file bytes, remove files/folders this run
    /// created. Best-effort, each step logged — a rollback
    /// failure is said out loud, never hidden.
    private static func rollback(_ originals: [Original]) {
        let fm = FileManager.default
        for original in originals.reversed() {
            for (path, data) in [(original.infoPlistPath, original.infoPlist), (original.iconPath, original.icon)] {
                if let data {
                    if WTHotd0g.write(data: data, to: path) {
                        print("[hotd0g-iconpack] rollback restored \(path)")
                    } else {
                        print("[hotd0g-iconpack] rollback FAILED to restore \(path)")
                    }
                } else if fm.fileExists(atPath: path) {
                    do {
                        try fm.removeItem(atPath: path)
                        print("[hotd0g-iconpack] rollback removed \(path)")
                    } catch {
                        print("[hotd0g-iconpack] rollback FAILED to remove \(path): \(error.localizedDescription)")
                    }
                }
            }
            if !original.folderExisted && fm.fileExists(atPath: original.folderPath) {
                do {
                    try fm.removeItem(atPath: original.folderPath)
                    print("[hotd0g-iconpack] rollback removed folder \(original.folderPath)")
                } catch {
                    print("[hotd0g-iconpack] rollback FAILED to remove folder \(original.folderPath): \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: Grant ladder (same pattern as WTStatusBarHotd0g)

    /// Connect + grant read-write access to the WebClips
    /// folder through the ladder: fid grant on the folder
    /// (or on the Library parent first when WebClips does not
    /// exist yet, so it can be created), fid grant on the
    /// parent, path grant on the parent, path grant on the
    /// folder. The photos route only reaches Media/Containers
    /// so it is logged as not applicable, exactly like the
    /// Status Bar ladder. Every attempt logs token class +
    /// writable; first read-write win stops the ladder. A
    /// non-read-write token is a refusal, not a write attempt.
    /// Returns nil on success, an honest error otherwise.
    private static func grantWebClips(log: @escaping (String) -> Void) -> String? {
        let dir = WebClipIconPack.webClipsAbsolutePath
        let parent = WebClipIconPack.libraryAbsolutePath
        print("[hotd0g-iconpack] stage: connect")
        guard WTHotd0g.connect() else {
            return "hotd0g could not connect to VoiceShortcuts.xpc. Nothing was written. Check iCloud Drive sync is on and the app is signed with a paid developer certificate (matching bundle ID, Siri entitlement). See Log."
        }
        var attempts: [String] = []

        func accept(_ name: String, _ grant: WTHotd0g.GrantResult) -> Bool {
            let dirWritable = WTHotd0g.writable(path: dir)
            let parentWritable = WTHotd0g.writable(path: parent)
            print("[hotd0g-iconpack] attempt \(name): ok=\(grant.ok) class=\(grant.tokenClass) grantWritable=\(grant.writable) dirWritable=\(dirWritable) parentWritable=\(parentWritable) stage=\(grant.stage) \(grant.detail)")
            attempts.append("\(name): ok=\(grant.ok) class=\(grant.tokenClass) stage=\(grant.stage) \(grant.detail)")
            guard grant.ok, grant.tokenClass == "read-write" else { return false }
            return grant.writable || dirWritable || parentWritable
        }

        let dirExists = WTHotd0g.exists(path: dir)
        print("[hotd0g-iconpack] \(dir) exists=\(dirExists)")
        var ladder: [(String, () -> WTHotd0g.GrantResult)] = []
        if dirExists {
            ladder.append(("fid \(dir)", { WTHotd0g.grantViaFid(path: dir) }))
            ladder.append(("fid parent \(parent)", { WTHotd0g.grantViaFid(path: parent) }))
            ladder.append(("path parent \(parent)", { WTHotd0g.grant(path: parent) }))
            ladder.append(("path dir \(dir)", { WTHotd0g.grant(path: dir) }))
        } else {
            // No WebClips folder yet: the grant must cover the
            // Library parent so the folder can be created.
            ladder.append(("fid parent \(parent)", { WTHotd0g.grantViaFid(path: parent) }))
            ladder.append(("path parent \(parent)", { WTHotd0g.grant(path: parent) }))
            ladder.append(("fid \(dir)", { WTHotd0g.grantViaFid(path: dir) }))
            ladder.append(("path dir \(dir)", { WTHotd0g.grant(path: dir) }))
        }
        for (name, runGrant) in ladder {
            print("[hotd0g-iconpack] stage: grant \(name)")
            if accept(name, runGrant()) {
                print("[hotd0g-iconpack] grant won via \(name)")
                log("hotd0g grant read-write via \(name)")
                return nil
            }
        }

        print("[hotd0g-iconpack] attempt photos: not applicable, shim route only reaches Media/Containers, not \(dir)")
        attempts.append("photos: not applicable (Media/Containers only)")
        let summary = attempts.joined(separator: "; ")
        print("[hotd0g-iconpack] grant ladder FAILED for \(dir): \(summary)")
        return "hotd0g grant failed for \(dir) — nothing was written. Make sure iCloud Drive sync is on and the app is signed with a paid developer certificate whose bundle ID matches, with the Siri entitlement. See Log for every attempt."
    }
}
