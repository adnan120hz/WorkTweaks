import Foundation

// MARK: - Status Bar customization via hotd0g (iOS 17 – 27.3 RC)
//
// User order 2026-12-13: "harus nya support ios 17 sampai 27.3 rc"
// and the correction the same morning: "status bar nya bukan
// silent icon, beda ini" — this feature is status-bar
// CUSTOMIZATION, not the silent icon. The manual silent-icon
// guide in Tweaks stays a guide only and is not part of this menu.
//
// What is customized, and the repo evidence for each piece (the
// v6.1 Status Bar system, ~/workspace/wt-v61-restore/f82da0e9/
// StatusBarOverrides.swift + StatusBarView.swift +
// SpringBoardView.swift; its strings still ship in WTLang.swift):
//
//  * Carrier name (primary/secondary SIM, max 64), service badge
//    (max 8), signal-bar count (`displayValue`, static) and fixed
//    network-type label — written as the SpringBoard overrides
//    archive HomeDomain `/Library/SpringBoard/
//    StatusBarOverrides.archive`
//    (_SBSystemStatusStatusBarOverridesArchiveRecord ->
//    STStatusBarData -> STStatusBarDataCellularEntry x2).
//  * Hide VPN / Location / Alarm icons — the archive record's
//    `suppressedBackgroundActivityIdentifiers` set ("vpn" /
//    "location" / "alarm" from the v6.1 UI). NOTE: v6.1 never
//    actually encoded the set (applyStatusBar dropped it and the
//    record hardcoded an empty NSSet), so hiding was unwired
//    there; here the set is encoded for real. Still partial —
//    some icons may show.
//  * Battery percentage — `SBShowBatteryPercentage` (Bool) in
//    HomeDomain `/Library/Preferences/com.apple.springboard.plist`
//    (v6.1 SpringBoardOverrides). Written by MERGING into the
//    existing plist so other keys survive (v6.1 replaced the
//    whole file with a one-key plist; this does not).
//
// NOT offered (no repo evidence / v6.1 scope note): time/date,
// battery level, wifi overrides and per-item toggles do not
// survive in this archive format, so they are not faked here.
// Clock checked again 2026-12-13 (user asked for a fillable
// status-bar clock): wt-v61-restore has no time/date entry
// class or key at all and explicitly excludes it, so no clock
// UI is wired until a proven format exists.
//
// Transport: hotd0g (Simon Münch / lostfnm, GPL-3.0, claims
// iOS 15.0–27.3 RC) instead of v6.1's partial restore, so the
// menu works iOS 17 through 27.3 RC — including 27.3 beta 2+
// where worse_query is patched. No feature flag: Apply / Remove /
// status are live. Honesty rules: a grant whose token is not
// read-write refuses to write; originals are backed up before
// the first write; every write is verified by re-reading and
// rolled back on mismatch; every stage logs. The hotd0g write
// path itself is not device-proven yet (the shim proves token
// class + W_OK, never writes) — failures say so in the Log
// instead of claiming success. Respring/restart to see changes.

// MARK: Options model

/// One override field: whether it is set, its text, and its
/// numeric value (for bars / network type). Same shape as v6.1.
struct WTStatusBarField {
    var set: Bool = false
    var text: String = ""
    var value: Int = 0
}

/// Battery-percentage choice. `.unchanged` never touches the
/// springboard plist, so applying carrier changes cannot clobber
/// the user's existing battery setting.
enum WTStatusBarBattery: String, CaseIterable {
    case unchanged, show, hide
}

/// Everything the Status Bar menu can apply in one go.
struct WTStatusBarOptions {
    var carrierName = WTStatusBarField()
    var secondaryCarrierName = WTStatusBarField()
    var serviceBadge = WTStatusBarField()
    var secondaryServiceBadge = WTStatusBarField()
    var signalBars = WTStatusBarField()
    var secondarySignalBars = WTStatusBarField()
    var dataNetworkType = WTStatusBarField()
    var secondaryDataNetworkType = WTStatusBarField()
    var hideVPN = false
    var hideLocation = false
    var hideAlarm = false
    var battery: WTStatusBarBattery = .unchanged

    var suppressedIdentifiers: Set<String> {
        var set = Set<String>()
        if hideVPN { set.insert("vpn") }
        if hideLocation { set.insert("location") }
        if hideAlarm { set.insert("alarm") }
        return set
    }

    /// True when the overrides archive would carry anything.
    var hasArchiveOverrides: Bool {
        carrierName.set || secondaryCarrierName.set
            || serviceBadge.set || secondaryServiceBadge.set
            || signalBars.set || secondarySignalBars.set
            || dataNetworkType.set || secondaryDataNetworkType.set
            || !suppressedIdentifiers.isEmpty
    }

    var hasAny: Bool { hasArchiveOverrides || battery != .unchanged }

    /// The archive only creates a cellular entry when that SIM's
    /// carrier name is set (the proven v6.1 shape); badge / bars /
    /// network ride on that entry. Refuse those without a carrier
    /// name instead of silently dropping them or writing an entry
    /// with no carrier string (which could blank the carrier).
    var validationError: String? {
        if !carrierName.set,
           serviceBadge.set || signalBars.set || dataNetworkType.set {
            return "Badge, signal bars and network label for the primary line need the primary carrier name turned on too — they are stored on the same entry. Set the carrier name (it can be your current one) and Apply again."
        }
        if !secondaryCarrierName.set,
           secondaryServiceBadge.set || secondarySignalBars.set || secondaryDataNetworkType.set {
            return "Badge, signal bars and network label for the secondary line need the secondary carrier name turned on too — they are stored on the same entry. Set the carrier name (it can be your current one) and Apply again."
        }
        return nil
    }
}

/// Fixed network-type labels (the values SpringBoard draws).
/// The numbers are the `type` values in the cellular entry —
/// verbatim from v6.1 StatusBarNetworkType.
enum WTStatusBarNetworkType {
    static let options: [(value: Int, label: String)] = [
        (0, "—"),
        (4, "3G"),
        (5, "4G"),
        (7, "4G+"),
        (8, "LTE"),
        (9, "LTE+"),
        (10, "5G"),
        (11, "5G+"),
        (12, "5G Ultra / UWB"),
        (13, "5G UC"),
    ]
}

// MARK: - Keyed-archiver classes (own types, archived names registered)
//
// Declared at top level on purpose: a keyed archiver resolves
// `$classname` through `NSStringFromClass`, which traps on a
// nested or file-private class. The *archived* names are
// registered explicitly in the builder, so nothing about the
// device-visible names comes from these Swift types. (v6.1.)

/// One `STStatusBarDataCellularEntry`.
final class WTStatusBarCellularEntry: NSObject, NSCoding {
    var string: String?
    var crossfadeString: String?
    var badgeString: String?
    var displayValue: Int?
    var networkType: Int

    init(string: String?, badge: String?, displayValue: Int?, networkType: Int = 0) {
        self.string = string
        self.crossfadeString = string
        self.badgeString = badge
        self.displayValue = displayValue
        self.networkType = networkType
    }

    convenience init(coder: NSCoder) {
        self.init(string: nil, badge: nil, displayValue: nil)
        if coder.containsValue(forKey: "string") {
            string = coder.decodeObject(forKey: "string") as? String
        }
        if coder.containsValue(forKey: "crossfadeString") {
            crossfadeString = coder.decodeObject(forKey: "crossfadeString") as? String
        }
        if coder.containsValue(forKey: "badgeString") {
            badgeString = coder.decodeObject(forKey: "badgeString") as? String
        }
        networkType = coder.decodeInteger(forKey: "type")
        if coder.containsValue(forKey: "displayValue") {
            displayValue = coder.decodeInteger(forKey: "displayValue")
        }
    }

    private static let ownKeys: Set<String> = [
        "string", "crossfadeString", "badgeString", "displayValue", "type",
    ]

    func encode(with coder: NSCoder) {
        for (key, entry) in WTStatusBarArchiveBuilder.entryDefaults where !Self.ownKeys.contains(key) {
            switch entry {
            case .null: coder.encode(nil, forKey: key)
            case .value(let wrapped): coder.encode(wrapped, forKey: key)
            }
        }
        if let string { coder.encode(string, forKey: "string") }
        if let string { coder.encode(string, forKey: "crossfadeString") }
        if let badgeString { coder.encode(badgeString, forKey: "badgeString") }
        if let displayValue { coder.encode(displayValue, forKey: "displayValue") }
        coder.encode(networkType, forKey: "type")
    }
}

/// `STStatusBarData` — the two carrier entries, either optional.
final class WTStatusBarData: NSObject, NSCoding {
    var cellularEntry: WTStatusBarCellularEntry?
    var secondaryCellularEntry: WTStatusBarCellularEntry?

    init(cellularEntry: WTStatusBarCellularEntry?, secondaryCellularEntry: WTStatusBarCellularEntry?) {
        self.cellularEntry = cellularEntry
        self.secondaryCellularEntry = secondaryCellularEntry
    }

    convenience init(coder: NSCoder) {
        self.init(cellularEntry: nil, secondaryCellularEntry: nil)
        if coder.containsValue(forKey: "cellularEntry") {
            cellularEntry = coder.decodeObject(of: WTStatusBarCellularEntry.self, forKey: "cellularEntry")
        }
        if coder.containsValue(forKey: "secondaryCellularEntry") {
            secondaryCellularEntry = coder.decodeObject(of: WTStatusBarCellularEntry.self, forKey: "secondaryCellularEntry")
        }
    }

    func encode(with coder: NSCoder) {
        if let cellularEntry { coder.encode(cellularEntry, forKey: "cellularEntry") }
        if let secondaryCellularEntry { coder.encode(secondaryCellularEntry, forKey: "secondaryCellularEntry") }
    }
}

/// The root record. Unlike v6.1, the suppressed-identifiers set
/// is the user's real selection, not a hardcoded empty set.
final class WTStatusBarRecord: NSObject, NSCoding {
    let data: WTStatusBarData
    let suppressed: Set<String>

    init(data: WTStatusBarData, suppressed: Set<String> = []) {
        self.data = data
        self.suppressed = suppressed
    }

    convenience init(coder: NSCoder) {
        self.init(data: coder.decodeObject(of: WTStatusBarData.self, forKey: "statusBarData")
            ?? WTStatusBarData(cellularEntry: nil, secondaryCellularEntry: nil))
    }

    func encode(with coder: NSCoder) {
        coder.encode(data, forKey: "statusBarData")
        coder.encode(NSSet(set: suppressed), forKey: "suppressedBackgroundActivityIdentifiers")
    }
}

// MARK: - Archive builder

enum WTStatusBarArchiveBuilder {
    static let maxCarrierLength = 64
    static let maxBadgeLength = 8
    static let maxBars = 5

    static let recordClassName = "_SBSystemStatusStatusBarOverridesArchiveRecord"
    static let dataClassName = "STStatusBarData"
    static let cellularClassName = "STStatusBarDataCellularEntry"

    /// One entry field, distinguishing "archiver null" from a real value.
    enum EntryValue {
        case null
        case value(Any)
    }

    /// Fixed cellular-entry values. `status` 5 is "connected" and
    /// `enabled` true is what makes the entry render at all. (v6.1.)
    static let entryDefaults: [String: EntryValue] = [
        "badgeString": .null,
        "callForwardingEnabled": .value(false),
        "displayRawValue": .value(0),
        "enabled": .value(true),
        "isBootstrapCellular": .value(false),
        "lowDataModeActive": .value(false),
        "numberSharingState": .value(0),
        "rawValue": .value(0),
        "showsSOSWhenDisabled": .value(false),
        "sosAvailable": .value(false),
        "status": .value(5),
        "suffixString": .null,
        "type": .value(0),
        "wifiCallingEnabled": .value(false),
    ]

    /// Build the archive payload. With nothing set this returns
    /// the **reset** record: a structurally valid archive whose
    /// status-bar data carries no cellular entries, which
    /// SpringBoard decodes as "no overrides" and then unlinks.
    static func build(_ options: WTStatusBarOptions) -> Data {
        let primary = truncate(options.carrierName, max: maxCarrierLength)
        let secondary = truncate(options.secondaryCarrierName, max: maxCarrierLength)

        var primaryEntry: WTStatusBarCellularEntry?
        if let primary {
            primaryEntry = WTStatusBarCellularEntry(
                string: primary,
                badge: options.serviceBadge.set ? truncateBadge(options.serviceBadge.text) : nil,
                displayValue: clampBars(options.signalBars.set ? options.signalBars.value : nil),
                networkType: options.dataNetworkType.set ? max(0, min(30, options.dataNetworkType.value)) : 0)
        }
        var secondaryEntry: WTStatusBarCellularEntry?
        if let secondary {
            secondaryEntry = WTStatusBarCellularEntry(
                string: secondary,
                badge: options.secondaryServiceBadge.set ? truncateBadge(options.secondaryServiceBadge.text) : nil,
                displayValue: clampBars(options.secondarySignalBars.set ? options.secondarySignalBars.value : nil),
                networkType: options.secondaryDataNetworkType.set ? max(0, min(30, options.secondaryDataNetworkType.value)) : 0)
        }

        let record = WTStatusBarRecord(
            data: WTStatusBarData(cellularEntry: primaryEntry,
                                  secondaryCellularEntry: secondaryEntry),
            suppressed: options.suppressedIdentifiers)

        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName(recordClassName, for: WTStatusBarRecord.self)
        archiver.setClassName(dataClassName, for: WTStatusBarData.self)
        archiver.setClassName(cellularClassName, for: WTStatusBarCellularEntry.self)
        archiver.encode(record, forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private static func truncate(_ field: WTStatusBarField, max: Int) -> String? {
        guard field.set else { return nil }
        let cut = String(field.text.prefix(max))
        return cut.isEmpty ? "" : cut
    }

    private static func truncateBadge(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = String(trimmed.prefix(maxBadgeLength))
        return cut.isEmpty ? nil : cut
    }

    private static func clampBars(_ value: Int?) -> Int? {
        guard let value else { return nil }
        return max(0, min(maxBars, value))
    }
}

// MARK: - Engine (grant -> backup -> write -> verify -> rollback)

enum WTStatusBarHotd0g {
    /// HomeDomain `/Library/SpringBoard/StatusBarOverrides.archive`
    /// as an absolute path for the hotd0g grant.
    static let archivePath = "/private/var/mobile/Library/SpringBoard/StatusBarOverrides.archive"
    static let archiveDir = "/private/var/mobile/Library/SpringBoard"
    /// HomeDomain `/Library/Preferences/com.apple.springboard.plist`.
    static let springboardPlistPath = "/private/var/mobile/Library/Preferences/com.apple.springboard.plist"
    static let preferencesDir = "/private/var/mobile/Library/Preferences"
    static let batteryKey = "SBShowBatteryPercentage"

    private static var archiveBackupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-original.archive")
    }
    private static var plistBackupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-springboard-plist-original.plist")
    }
    private static var backupManifestURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-backup.json")
    }

    struct Result {
        let ok: Bool
        let message: String
    }

    struct Status {
        /// nil = could not read (grant failed); see detail.
        let overridesPresent: Bool?
        /// nil = key absent or plist unreadable.
        let batteryPercentage: Bool?
        let detail: String
    }

    // MARK: Grant ladder

    /// Per-session grant cache. A consumed scope persists
    /// process-wide, so a successful ladder never needs to run
    /// again (no repeated inode sweep / carrier probe when the
    /// menu re-checks status). Failures are cached only for
    /// read-only status checks; a write attempt always retries,
    /// since an earlier grant may have unlocked a route.
    private static var grantCache: [String: String?] = [:]
    private static let grantCacheLock = NSLock()

    /// Connect + grant access to `dir`/`file` through the ladder:
    /// fid grant on the dir, path grant on the parent Library,
    /// path grant on the dir, path grant on the file itself (if
    /// it exists), photos route (only applicable under Media /
    /// Containers — logged and skipped otherwise). Every attempt
    /// logs token class + writable; first read-write win stops
    /// the ladder. All-fail returns an honest error listing
    /// every attempt. `requireWritable` never weakens: a
    /// non-read-write token is a refusal, not a write attempt.
    private static func grant(dir: String, file: String,
                              requireWritable: Bool) -> String? {
        let cacheKey = "\(dir)|\(requireWritable)"
        grantCacheLock.lock()
        if let cached = grantCache[cacheKey] {
            grantCacheLock.unlock()
            print("[hotd0g-statusbar] grant cache hit \(dir) writable=\(requireWritable) ok=\(cached == nil)")
            return cached
        }
        grantCacheLock.unlock()

        let result = grantLadder(dir: dir, file: file,
                                 requireWritable: requireWritable)
        if result == nil || !requireWritable {
            grantCacheLock.lock()
            grantCache[cacheKey] = .some(result)  // .some(nil) = cached success, plain nil would delete the key
            grantCacheLock.unlock()
        }
        return result
    }

    private static func grantLadder(dir: String, file: String,
                                    requireWritable: Bool) -> String? {
        print("[hotd0g-statusbar] stage: connect")
        guard WTHotd0g.connect() else {
            return "hotd0g could not connect to VoiceShortcuts.xpc."
        }
        var attempts: [String] = []

        func accept(_ name: String, _ grant: WTHotd0g.GrantResult) -> Bool {
            let dirWritable = WTHotd0g.writable(path: dir)
            let fileWritable = WTHotd0g.writable(path: file)
            print("[hotd0g-statusbar] attempt \(name): ok=\(grant.ok) class=\(grant.tokenClass) grantWritable=\(grant.writable) dirWritable=\(dirWritable) fileWritable=\(fileWritable) stage=\(grant.stage) \(grant.detail)")
            attempts.append("\(name): ok=\(grant.ok) class=\(grant.tokenClass) stage=\(grant.stage) \(grant.detail)")
            guard grant.ok else { return false }
            if requireWritable {
                return grant.tokenClass == "read-write"
                    && (grant.writable || dirWritable || fileWritable)
            }
            return true
        }

        let parent = (dir as NSString).deletingLastPathComponent
        let ladder: [(String, () -> WTHotd0g.GrantResult)] = [
            ("fid \(dir)", { WTHotd0g.grantViaFid(path: dir) }),
            ("path parent \(parent)", { WTHotd0g.grant(path: parent) }),
            ("path dir \(dir)", { WTHotd0g.grant(path: dir) }),
        ]
        for (name, run) in ladder {
            print("[hotd0g-statusbar] stage: grant \(name)")
            if accept(name, run()) {
                print("[hotd0g-statusbar] grant won via \(name)")
                return nil
            }
        }

        if WTHotd0g.exists(path: file) {
            print("[hotd0g-statusbar] stage: grant path file \(file)")
            if accept("path file \(file)", WTHotd0g.grant(path: file)) {
                print("[hotd0g-statusbar] grant won via path file")
                return nil
            }
        } else {
            print("[hotd0g-statusbar] attempt path file: skipped, \(file) does not exist yet")
            attempts.append("path file: skipped (file does not exist yet)")
        }

        if dir.hasPrefix("/private/var/mobile/Media")
            || dir.hasPrefix("/private/var/mobile/Containers") {
            print("[hotd0g-statusbar] stage: grant photos \(dir)")
            if accept("photos \(dir)", WTHotd0g.grantViaPhotos(path: dir)) {
                print("[hotd0g-statusbar] grant won via photos")
                return nil
            }
        } else {
            print("[hotd0g-statusbar] attempt photos: not applicable, shim route only reaches Media/Containers, not \(dir)")
            attempts.append("photos: not applicable (Media/Containers only)")
        }

        let summary = attempts.joined(separator: "; ")
        print("[hotd0g-statusbar] grant ladder FAILED for \(dir): \(summary)")
        return "hotd0g grant failed for \(dir) — attempts: \(summary). See Log."
    }

    // MARK: Backup of originals (first write only)

    private struct BackupManifest: Codable {
        var archiveExisted: Bool
        var plistExisted: Bool
    }

    private static func loadManifest() -> BackupManifest? {
        guard let data = try? Data(contentsOf: backupManifestURL) else { return nil }
        return try? JSONDecoder().decode(BackupManifest.self, from: data)
    }

    /// Snapshot both target files before the first write. An
    /// existing manifest is never overwritten — it holds the
    /// pristine originals Remove restores.
    private static func ensureBackup() -> String? {
        if loadManifest() != nil { return nil }
        print("[hotd0g-statusbar] stage: backup originals")
        let fm = FileManager.default
        let archiveExisted = fm.fileExists(atPath: archivePath)
        let plistExisted = fm.fileExists(atPath: springboardPlistPath)
        do {
            if archiveExisted {
                let data = try Data(contentsOf: URL(fileURLWithPath: archivePath))
                try data.write(to: archiveBackupURL, options: [.withoutOverwriting])
            }
            if plistExisted {
                let data = try Data(contentsOf: URL(fileURLWithPath: springboardPlistPath))
                try data.write(to: plistBackupURL, options: [.withoutOverwriting])
            }
            let manifest = BackupManifest(archiveExisted: archiveExisted,
                                          plistExisted: plistExisted)
            try JSONEncoder().encode(manifest).write(to: backupManifestURL)
        } catch {
            return "Backup failed: \(error.localizedDescription) — nothing was written."
        }
        print("[hotd0g-statusbar] backup done archiveExisted=\(archiveExisted) plistExisted=\(plistExisted)")
        return nil
    }

    private static func clearBackup() {
        let fm = FileManager.default
        try? fm.removeItem(at: archiveBackupURL)
        try? fm.removeItem(at: plistBackupURL)
        try? fm.removeItem(at: backupManifestURL)
    }

    // MARK: Verified write helpers

    /// Write `data` to `path` and verify by re-reading the exact
    /// bytes. On any failure, roll back to `original` (nil =
    /// the file did not exist; rollback removes it, or for the
    /// archive writes the reset record SpringBoard unlinks).
    private static func writeVerified(data: Data, to path: String,
                                      original: Data?, isArchive: Bool) -> String? {
        print("[hotd0g-statusbar] stage: write \(path) (\(data.count) bytes)")
        guard WTHotd0g.write(data: data, to: path) else {
            return "hotd0g write failed for \(path) — see Log. Nothing was changed."
        }
        print("[hotd0g-statusbar] stage: verify \(path)")
        let reread = try? Data(contentsOf: URL(fileURLWithPath: path))
        guard reread == data else {
            print("[hotd0g-statusbar] verify FAILED for \(path) — rolling back")
            rollback(path: path, original: original, isArchive: isArchive)
            return "Write to \(path) did not verify — original restored. See Log."
        }
        return nil
    }

    private static func rollback(path: String, original: Data?, isArchive: Bool) {
        if let original {
            _ = WTHotd0g.write(data: original, to: path)
        } else if isArchive {
            _ = WTHotd0g.write(data: WTStatusBarArchiveBuilder.build(WTStatusBarOptions()),
                               to: path)
        } else {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private static func currentBytes(_ path: String) -> Data? {
        try? Data(contentsOf: URL(fileURLWithPath: path))
    }

    // MARK: Public API (live, background-safe)

    /// Current state, read through the grant. A read-only token
    /// is enough here; only writes require read-write.
    static func currentStatus(completion: @escaping (Status) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = statusSync()
            DispatchQueue.main.async { completion(status) }
        }
    }

    private static func statusSync() -> Status {
        if let error = grant(dir: archiveDir, file: archivePath, requireWritable: false) {
            return Status(overridesPresent: nil, batteryPercentage: nil, detail: error)
        }
        let present = FileManager.default.fileExists(atPath: archivePath)
        var battery: Bool?
        if grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: false) == nil,
           let data = currentBytes(springboardPlistPath),
           let dict = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any] {
            battery = dict[batteryKey] as? Bool
        }
        print("[hotd0g-statusbar] status overridesPresent=\(present) battery=\(String(describing: battery))")
        return Status(overridesPresent: present, batteryPercentage: battery, detail: "")
    }

    /// Apply the selected customization. Archive and battery
    /// plist are written independently; if the second write
    /// fails, the first is rolled back too.
    static func apply(_ options: WTStatusBarOptions,
                      completion: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = applySync(options)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func applySync(_ options: WTStatusBarOptions) -> Result {
        guard options.hasAny else {
            return Result(ok: false, message: "Nothing to apply — turn on at least one option first.")
        }
        if let error = options.validationError {
            return Result(ok: false, message: error)
        }
        if options.hasArchiveOverrides,
           let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        if options.battery != .unchanged,
           let error = grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        if let error = ensureBackup() {
            return Result(ok: false, message: error)
        }

        var archiveOriginal: Data?
        var archiveWritten = false
        if options.hasArchiveOverrides {
            archiveOriginal = currentBytes(archivePath)
            let data = WTStatusBarArchiveBuilder.build(options)
            if let error = writeVerified(data: data, to: archivePath,
                                         original: archiveOriginal, isArchive: true) {
                return Result(ok: false, message: error)
            }
            archiveWritten = true
        }

        if options.battery != .unchanged {
            let original = currentBytes(springboardPlistPath)
            var dict: [String: Any] = [:]
            if let original {
                guard let parsed = try? PropertyListSerialization.propertyList(
                    from: original, options: [], format: nil) as? [String: Any] else {
                    if archiveWritten {
                        rollback(path: archivePath, original: archiveOriginal, isArchive: true)
                    }
                    return Result(ok: false, message: "com.apple.springboard.plist exists but could not be read as a plist — refusing to overwrite it. Nothing was changed.")
                }
                dict = parsed
            }
            dict[batteryKey] = (options.battery == .show)
            let outData: Data
            do {
                outData = try PropertyListSerialization.data(
                    fromPropertyList: dict, format: .binary, options: 0)
            } catch {
                if archiveWritten {
                    rollback(path: archivePath, original: archiveOriginal, isArchive: true)
                }
                return Result(ok: false, message: "Could not serialize com.apple.springboard.plist: \(error.localizedDescription)")
            }
            if let error = writeVerified(data: outData, to: springboardPlistPath,
                                         original: original, isArchive: false) {
                if archiveWritten {
                    print("[hotd0g-statusbar] battery write failed — rolling back archive too")
                    rollback(path: archivePath, original: archiveOriginal, isArchive: true)
                }
                return Result(ok: false, message: error)
            }
        }

        print("[hotd0g-statusbar] apply done")
        return Result(ok: true, message: "Status Bar applied via hotd0g. Respring or restart your iPhone to see it.")
    }

    /// Remove the customization: restore the backed-up originals
    /// when a backup exists, otherwise write the reset archive
    /// (SpringBoard unlinks it) and remove the battery key.
    static func removeAll(completion: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = removeSync()
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func removeSync() -> Result {
        if let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        if let error = grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        let manifest = loadManifest()

        // Archive: original bytes back, or the reset record.
        let archiveOriginal = currentBytes(archivePath)
        let archiveTarget: Data
        if let manifest, manifest.archiveExisted,
           let backup = try? Data(contentsOf: archiveBackupURL) {
            archiveTarget = backup
        } else {
            archiveTarget = WTStatusBarArchiveBuilder.build(WTStatusBarOptions())
        }
        if let error = writeVerified(data: archiveTarget, to: archivePath,
                                     original: archiveOriginal, isArchive: true) {
            return Result(ok: false, message: error)
        }

        // Springboard plist: original bytes back, or just the
        // battery key removed from whatever is there now.
        let plistOriginal = currentBytes(springboardPlistPath)
        if let manifest, manifest.plistExisted,
           let backup = try? Data(contentsOf: plistBackupURL) {
            if let error = writeVerified(data: backup, to: springboardPlistPath,
                                         original: plistOriginal, isArchive: false) {
                rollback(path: archivePath, original: archiveOriginal, isArchive: true)
                return Result(ok: false, message: error)
            }
        } else if let plistOriginal,
                  var dict = try? PropertyListSerialization.propertyList(
                      from: plistOriginal, options: [], format: nil) as? [String: Any],
                  dict[batteryKey] != nil {
            dict.removeValue(forKey: batteryKey)
            if let outData = try? PropertyListSerialization.data(
                fromPropertyList: dict, format: .binary, options: 0),
               let error = writeVerified(data: outData, to: springboardPlistPath,
                                         original: plistOriginal, isArchive: false) {
                rollback(path: archivePath, original: archiveOriginal, isArchive: true)
                return Result(ok: false, message: error)
            }
        }

        clearBackup()
        print("[hotd0g-statusbar] remove done")
        return Result(ok: true, message: "Status Bar customization removed via hotd0g. Respring or restart your iPhone to see it.")
    }
}
