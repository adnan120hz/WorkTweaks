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
// Clock text (user order 2026-12-13 "tambah ganti teks di
// clock status bar"): NO proven time entry exists in the
// iOS 27+ archive (STStatusBarData carries cellular entries
// only), and a guessed entry risks SpringBoard dropping the
// whole record — carrier included. But user evidence
// 2026-12-13 (screenshots: clock replaced by a watermelon
// emoji + custom carriers, confirmed "itu ios 27") shows the
// classic file still renders on iOS 27. So clock text uses
// the classic mechanism on ALL supported iOS (17–27.3 RC):
// binary
// `Library/SpringBoard/statusBarOverrides` (lowercase s),
// StatusBarOverrideData 3944 bytes, raw struct at offset 64,
// overrideTimeString bitfield offset 44 bit 16 (= byte 46
// bit 0), timeString char[64] raw offset 46 (absolute 110),
// shortTimeString raw offset 110 (absolute 174). Layout from
// GoldenNugget-mobile StatusBarModel.swift serialiseClassic().
// Existing classic bytes are merged, never zeroed, so other
// classic overrides survive, and the carrier archive record
// is left untouched by clock writes. Emoji / free text OK.
// Hide WiFi / Cellular / Status Bar (user orders 2026-12-13
// "sama hide wifi dan status bar" + "dan celuler"): classic
// per-item overrides (overrideItemIsEnabled[46] at offset 0,
// itemIsEnabled[46] at raw offset 0; indices from
// GoldenNugget-mobile StatusBarModel StatusBarItem, a
// transcription of SBStatusBarItem). Hide WiFi = item 9
// cellularDataNetwork (GoldenNugget's row is literally
// "Disable Wi-Fi icon") + secondary 10. Hide Cellular =
// signal 4/5 + service 6/7 (both SIMs). No whole-status-bar
// flag is proven anywhere (v6.1, GoldenNugget, archive), so
// Hide Status Bar hides every known item (28 named indices)
// and is labeled that way in the UI. Archive suppressed
// identifiers stay vpn/location/alarm only — no "wifi" /
// "cellular" identifier is evidenced, none is invented.
// NOT offered: date, battery level — not faked here.
//
// Transport: hotd0g (Simon Münch / lostfnm, GPL-3.0, claims
// iOS 15.0–27.3 RC) instead of v6.1's partial restore, so the
// menu works iOS 17 through 27.3 RC — including 27.3 beta 2+
// where worse_query is patched. No feature flag: Apply / Remove /
// status are live. Honesty rules: a grant whose token is not
// read-write refuses to write; originals are backed up before
// the first write; every write is verified by re-reading and
// rolled back on mismatch; every stage logs.
//
// Device evidence 2026-12-13 (build 000a065d, iOS 27.0.1):
// fid grant on Library/SpringBoard is read-write + writable
// (carrier from app Documents' real fp: record) and
// overridesPresent=true, BUT every grant rung for
// Library/Preferences fails EPERM and the springboard plist
// does not exist yet. So archive and battery are DECOUPLED:
// the carrier archive applies/removes/statuses on its own;
// battery percentage is optional and its failure is a note,
// never a whole-feature failure. User also reported a carrier
// Apply that succeeded with no visible effect — the archive
// format below is byte-for-byte the v6.1 builder (same class
// names, entry defaults, archiver), and SpringBoard only
// reads it when it starts, so Apply/Remove success now offers
// the app's respring popup, and the written archive is
// re-decoded and its carrier entries logged to prove content.
//
// Dual-write (2026-12-13, build 36c07309: archive on disk
// carrier="Asnad" yet status bar unchanged, no Apply in that
// session): GoldenNugget picks ONE mechanism by version —
// classic struct iOS <=26, archive iOS 27+ ("From iOS 27
// SpringBoard no longer reads the classic binary struct",
// StatusBarArchive.swift; StatusBarSelection mechanism) —
// while user screenshots show classic clock/carrier rendering
// on iOS 27. Which file a given 27.0.1 SpringBoard reads is
// therefore not settled by either source alone, so Apply now
// writes BOTH: archive (entry defaults verified identical to
// GoldenNugget _ENTRY_DEFAULTS: status 5, enabled true,
// type 0) and the classic carrier/badge/bars/network fields
// (serviceString raw 448, secondary 548, crossfade 648/748,
// badge raw 3161/3261, bars int raw 440/444, network int
// raw 2096/2100, override bits per StatusBarModel Override
// table), merged into existing classic bytes. Remove clears
// both. Battery stays decoupled.

// MARK: Options model

/// One override field: whether it is set, its text, and its
/// numeric value (for bars / network type). Same shape as v6.1.
struct WTStatusBarField: Equatable {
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
struct WTStatusBarOptions: Equatable {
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
    /// Classic per-item hides (see header evidence).
    var hideWiFi = false
    var hideCellular = false
    /// Hides every known status bar item — no proven
    /// whole-bar flag exists, labeled honestly in the UI.
    var hideStatusBar = false
    var battery: WTStatusBarBattery = .unchanged
    /// Custom clock text — classic file, all supported iOS.
    var clockText = WTStatusBarField()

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

    /// Clock counts on every supported iOS (17–27.3 RC):
    /// user evidence 2026-12-13 shows the classic file
    /// renders on iOS 27 too.
    var hasClock: Bool { clockText.set }

    /// Classic item indices this selection hides.
    var hiddenClassicItems: Set<Int> {
        var items = Set<Int>()
        if hideWiFi { items.formUnion(WTStatusBarHotd0g.wifiItems) }
        if hideCellular { items.formUnion(WTStatusBarHotd0g.cellularItems) }
        if hideStatusBar { items.formUnion(WTStatusBarHotd0g.allKnownItems) }
        return items
    }

    var hasClassicHides: Bool { hideWiFi || hideCellular || hideStatusBar }

    var hasAny: Bool {
        hasArchiveOverrides || battery != .unchanged || hasClock || hasClassicHides
    }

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
        if hasClock,
           clockText.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Clock text is turned on but empty — type the clock text first, or turn it off."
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
    var suppressed: Set<String>

    init(data: WTStatusBarData, suppressed: Set<String> = []) {
        self.data = data
        self.suppressed = suppressed
    }

    convenience init(coder: NSCoder) {
        self.init(data: coder.decodeObject(of: WTStatusBarData.self, forKey: "statusBarData")
            ?? WTStatusBarData(cellularEntry: nil, secondaryCellularEntry: nil))
        if let set = coder.decodeObject(forKey: "suppressedBackgroundActivityIdentifiers") as? NSSet {
            suppressed = Set(set.compactMap { $0 as? String })
        }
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
    /// Classic binary overrides (all supported iOS), lowercase s.
    /// Same SpringBoard dir as the archive, so the same
    /// proven fid grant covers it.
    static let classicPath = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    /// StatusBarOverrideData layout (GoldenNugget reference):
    /// 3944-byte struct, raw values at offset 64.
    static let classicStructSize = 3944
    static let classicRawOffset = 64
    /// overrideTimeString: bitfield offset 44 bit 16, i.e.
    /// absolute bit 368 = byte 46, bit 0.
    static let classicTimeFlagByte = 46
    static let classicTimeFlagMask: UInt8 = 0x01
    /// timeString char[64] raw offset 46; shortTimeString
    /// char[64] raw offset 110. Absolute = raw + 64.
    static let classicTimeStringRawOffset = 46
    static let classicShortTimeStringRawOffset = 110
    static let classicTimeStringLength = 64
    /// Classic carrier fields (StatusBarModel Raw/Override):
    /// serviceString char[100] raw 448, secondary raw 548,
    /// crossfade raw 648/748, badge char[100] raw 3161/3261,
    /// bars int raw 440/444, network int raw 2096/2100.
    /// Override bits: service 44b22=byte46 0x40, secondary
    /// 44b23=byte46 0x80, bars 44b20=byte46 0x10, secondary
    /// bars 44b21=byte46 0x20, network 44b31=byte47 0x80,
    /// secondary network 48b0=byte48 0x01, badge 56b5=byte56
    /// 0x20, secondary badge 56b6=byte56 0x40.
    static let classicCarrierFlags: [(byte: Int, mask: UInt8)] = [
        (46, 0x40), (46, 0x80), (46, 0x10), (46, 0x20),
        (47, 0x80), (48, 0x01), (56, 0x20), (56, 0x40),
    ]
    /// Classic per-item hide indices (SBStatusBarItem via
    /// GoldenNugget StatusBarItem). WiFi has no own item:
    /// item 9 cellularDataNetwork is the Wi-Fi icon row in
    /// the reference UI; 10 is its secondary-SIM twin.
    static let wifiItems: Set<Int> = [9, 10]
    /// Signal strength + carrier service, both SIMs.
    static let cellularItems: Set<Int> = [4, 5, 6, 7]
    /// Every named item (gaps are Apple's unused slots).
    static let allKnownItems: Set<Int> = [
        0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 12, 13, 16, 17, 18,
        21, 22, 23, 24, 25, 26, 27, 28, 29, 31, 40, 41, 44,
    ]

    private static var archiveBackupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-original.archive")
    }
    private static var plistBackupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-springboard-plist-original.plist")
    }
    private static var backupManifestURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-backup.json")
    }
    private static var classicBackupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-classic-original.bin")
    }
    private static var classicBackupManifestURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-statusbar-classic-backup.json")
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
        /// Short archive-side note ("" when fine). Full grant
        /// attempts stay in the Log, not the UI.
        let detail: String
        /// Short battery-side note ("" when read fine).
        let batteryDetail: String
        /// Carrier name decoded from the archive on disk, if any.
        let archiveCarrier: String?
        /// Clock text read from the classic file (all supported iOS,
        /// override flag set); nil otherwise.
        let clockText: String?
        /// Classic item indices currently overridden to hidden.
        let classicHiddenItems: Set<Int>
        /// Full disk state for UI prefill (archive first,
        /// classic carrier as fallback).
        let diskCarrier: String?
        let diskSecondaryCarrier: String?
        let diskBadge: String?
        let diskSecondaryBadge: String?
        let diskBars: Int?
        let diskSecondaryBars: Int?
        let diskNetworkType: Int
        let diskSecondaryNetworkType: Int
        let diskSuppressed: Set<String>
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
        return "hotd0g grant failed for \(dir). See Log for every attempt."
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
                // Battery is decoupled: an unreadable plist must
                // not block the carrier archive. Record that it
                // existed; Remove falls back to key removal.
                if let data = try? Data(contentsOf: URL(fileURLWithPath: springboardPlistPath)) {
                    try data.write(to: plistBackupURL, options: [.withoutOverwriting])
                } else {
                    print("[hotd0g-statusbar] backup: springboard plist exists but unreadable — no plist backup, archive backup continues")
                }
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
        try? fm.removeItem(at: classicBackupURL)
        try? fm.removeItem(at: classicBackupManifestURL)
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


    // MARK: Archive read-back decode (prove what is on disk)

    /// Decode the archive bytes with our own classes mapped to
    /// the archived names, and log the carrier entries found.
    /// This distinguishes "our write is on disk" from a stale
    /// pre-existing archive, and proves the entry content.
    struct ArchiveDisk {
        var primary: String?
        var secondary: String?
        var badge: String?
        var secondaryBadge: String?
        var bars: Int?
        var secondaryBars: Int?
        var networkType: Int = 0
        var secondaryNetworkType: Int = 0
        var suppressed: Set<String> = []
    }

    private static func decodeArchive(_ data: Data, stage: String) -> ArchiveDisk {
        do {
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
            unarchiver.requiresSecureCoding = false
            unarchiver.setClass(WTStatusBarRecord.self,
                                forClassName: WTStatusBarArchiveBuilder.recordClassName)
            unarchiver.setClass(WTStatusBarData.self,
                                forClassName: WTStatusBarArchiveBuilder.dataClassName)
            unarchiver.setClass(WTStatusBarCellularEntry.self,
                                forClassName: WTStatusBarArchiveBuilder.cellularClassName)
            let record = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? WTStatusBarRecord
            unarchiver.finishDecoding()
            let primary = record?.data.cellularEntry?.string
            let secondary = record?.data.secondaryCellularEntry?.string
            print("[hotd0g-statusbar] \(stage) archive decode: primaryCarrier=\(String(describing: primary)) secondaryCarrier=\(String(describing: secondary)) badge=\(String(describing: record?.data.cellularEntry?.badgeString)) bars=\(String(describing: record?.data.cellularEntry?.displayValue)) networkType=\(String(describing: record?.data.cellularEntry?.networkType)) suppressed=\(record?.suppressed.sorted() ?? []) bytes=\(data.count)")
            return ArchiveDisk(primary: primary, secondary: secondary,
                               badge: record?.data.cellularEntry?.badgeString,
                               secondaryBadge: record?.data.secondaryCellularEntry?.badgeString,
                               bars: record?.data.cellularEntry?.displayValue,
                               secondaryBars: record?.data.secondaryCellularEntry?.displayValue,
                               networkType: record?.data.cellularEntry?.networkType ?? 0,
                               secondaryNetworkType: record?.data.secondaryCellularEntry?.networkType ?? 0,
                               suppressed: record?.suppressed ?? [])
        } catch {
            print("[hotd0g-statusbar] \(stage) archive decode FAILED: \(error.localizedDescription) bytes=\(data.count)")
            return ArchiveDisk()
        }
    }

    private static func logArchiveOnDisk(stage: String) -> ArchiveDisk {
        guard let data = currentBytes(archivePath) else {
            print("[hotd0g-statusbar] \(stage) archive: no file at \(archivePath)")
            return ArchiveDisk()
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: archivePath)
        let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue
        print("[hotd0g-statusbar] \(stage) archive: exists bytes=\(data.count) posixPermissions=\(perms.map { String($0, radix: 8) } ?? "?") owner=\(String(describing: attrs?[.ownerAccountName]))")
        return decodeArchive(data, stage: stage)
    }

    // MARK: Battery routes (Preferences grant is EPERM on device)

    /// Try every honest route to write SBShowBatteryPercentage.
    /// Returns nil on verified success, else a short reason.
    /// Routes, each logged: (1) Preferences grant ladder +
    /// merged plist write, (2) fid grant on parent Library,
    /// (3) fid grant on the plist path itself, (4) CFPreferences
    /// domain write via cfprefsd + readback. A route only counts
    /// when the value reads back as requested.
    private static func applyBattery(show: Bool) -> String? {
        print("[hotd0g-statusbar] stage: battery apply show=\(show)")

        func writePlistMerged(route: String) -> Bool {
            let original = currentBytes(springboardPlistPath)
            var dict: [String: Any] = [:]
            if let original {
                guard let parsed = try? PropertyListSerialization.propertyList(
                    from: original, options: [], format: nil) as? [String: Any] else {
                    print("[hotd0g-statusbar] battery route \(route): plist exists but unreadable as plist — refusing overwrite")
                    return false
                }
                dict = parsed
            }
            dict[batteryKey] = show
            guard let outData = try? PropertyListSerialization.data(
                fromPropertyList: dict, format: .binary, options: 0) else {
                print("[hotd0g-statusbar] battery route \(route): serialize failed")
                return false
            }
            if let error = writeVerified(data: outData, to: springboardPlistPath,
                                         original: original, isArchive: false) {
                print("[hotd0g-statusbar] battery route \(route): \(error)")
                return false
            }
            print("[hotd0g-statusbar] battery route \(route): written+verified")
            return true
        }

        // Route 1: Preferences ladder (EPERM on 27.0.1 device).
        if grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: true) == nil {
            if writePlistMerged(route: "preferences-ladder") { return nil }
        } else {
            print("[hotd0g-statusbar] battery route preferences-ladder: grant failed, trying alternatives")
        }

        // Route 2: fid on parent Library, then plist write.
        let libraryDir = "/private/var/mobile/Library"
        let parentGrant = WTHotd0g.grantViaFid(path: libraryDir)
        print("[hotd0g-statusbar] battery route fid-parent: ok=\(parentGrant.ok) class=\(parentGrant.tokenClass) writable=\(parentGrant.writable) dirWritable=\(WTHotd0g.writable(path: preferencesDir)) fileWritable=\(WTHotd0g.writable(path: springboardPlistPath)) stage=\(parentGrant.stage) \(parentGrant.detail)")
        if parentGrant.ok, parentGrant.tokenClass == "read-write",
           writePlistMerged(route: "fid-parent") { return nil }

        // Route 3: fid on the plist path itself (inode may
        // resolve via ancestor even when the file is absent).
        let fileGrant = WTHotd0g.grantViaFid(path: springboardPlistPath)
        print("[hotd0g-statusbar] battery route fid-file: ok=\(fileGrant.ok) class=\(fileGrant.tokenClass) writable=\(fileGrant.writable) stage=\(fileGrant.stage) \(fileGrant.detail)")
        if fileGrant.ok, fileGrant.tokenClass == "read-write",
           writePlistMerged(route: "fid-file") { return nil }

        // Route 4: CFPreferences domain write (cfprefsd). The
        // sandbox may reject or redirect this; only a matching
        // readback counts as success.
        let domain = "com.apple.springboard" as CFString
        CFPreferencesSetAppValue(batteryKey as CFString,
                                 (show ? kCFBooleanTrue : kCFBooleanFalse),
                                 domain)
        let synced = CFPreferencesAppSynchronize(domain)
        let readback = (CFPreferencesCopyAppValue(batteryKey as CFString, domain) as? NSNumber)?.boolValue
        print("[hotd0g-statusbar] battery route cfpreferences: synchronized=\(synced) readback=\(String(describing: readback)) want=\(show)")
        if synced, readback == show { return nil }

        return "battery percentage skipped — every route to com.apple.springboard.plist failed (grant EPERM). See Log."
    }

    /// Read the battery value via plist file, else CFPreferences.
    private static func readBattery() -> Bool? {
        if let data = currentBytes(springboardPlistPath),
           let dict = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any],
           let value = dict[batteryKey] as? Bool {
            return value
        }
        return (CFPreferencesCopyAppValue(batteryKey as CFString,
                                         "com.apple.springboard" as CFString) as? NSNumber)?.boolValue
    }

    // MARK: Classic clock text (all supported iOS)

    private struct ClassicBackupManifest: Codable {
        var classicExisted: Bool
    }

    /// Snapshot the classic file before the first clock write.
    /// Separate manifest from the archive backup: a device may
    /// have applied carrier long before ever touching clock,
    /// and the pristine classic bytes must still be captured
    /// before our first edit. Never overwritten once present.
    private static func ensureClassicBackup() -> String? {
        if FileManager.default.fileExists(atPath: classicBackupManifestURL.path) {
            return nil
        }
        print("[hotd0g-statusbar] stage: backup classic original")
        let existed = FileManager.default.fileExists(atPath: classicPath)
        do {
            if existed {
                let data = try Data(contentsOf: URL(fileURLWithPath: classicPath))
                try data.write(to: classicBackupURL, options: [.withoutOverwriting])
            }
            let manifest = ClassicBackupManifest(classicExisted: existed)
            try JSONEncoder().encode(manifest).write(to: classicBackupManifestURL)
        } catch {
            return "Clock backup failed: \(error.localizedDescription) — clock was not written."
        }
        print("[hotd0g-statusbar] classic backup done existed=\(existed)")
        return nil
    }

    /// Write a NUL-padded char[64] at a raw-struct offset.
    /// Text is cut on a UTF-8 boundary to 63 bytes so the
    /// field always ends with a NUL.
    private static func writeClassicString(_ buffer: inout [UInt8],
                                           rawOffset: Int, text: String,
                                           length: Int = classicTimeStringLength) {
        let start = classicRawOffset + rawOffset
        guard start + length <= buffer.count else { return }
        var bytes = Array(text.utf8.prefix(length - 1))
        while let last = bytes.last, last & 0xC0 == 0x80 {
            bytes.removeLast()
        }
        for index in 0..<length {
            buffer[start + index] = index < bytes.count ? bytes[index] : 0
        }
    }

    private static func readClassicString(_ buffer: [UInt8], rawOffset: Int,
                                          length: Int = classicTimeStringLength) -> String? {
        let start = classicRawOffset + rawOffset
        guard start + length <= buffer.count else { return nil }
        let field = buffer[start..<(start + length)]
        let end = field.firstIndex(of: 0) ?? field.endIndex
        return String(bytes: Array(field[field.startIndex..<end]), encoding: .utf8)
    }

    private static func writeClassicInt(_ buffer: inout [UInt8],
                                        rawOffset: Int, value: Int) {
        let start = classicRawOffset + rawOffset
        guard start + 4 <= buffer.count else { return }
        let wide = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        for index in 0..<4 {
            buffer[start + index] = UInt8((wide >> (8 * UInt32(index))) & 0xFF)
        }
    }

    private static func setClassicFlag(_ buffer: inout [UInt8],
                                       byte: Int, mask: UInt8, on: Bool) {
        guard byte < buffer.count else { return }
        if on { buffer[byte] |= mask } else { buffer[byte] &= ~mask }
    }

    /// Classic carrier name if its override flag is set.
    private static func readClassicCarrier() -> (primary: String?, secondary: String?) {
        guard let data = currentBytes(classicPath), data.count > 46 else {
            return (nil, nil)
        }
        let buffer = [UInt8](data)
        let primary = buffer[46] & 0x40 != 0
            ? readClassicString(buffer, rawOffset: 448, length: 100) : nil
        let secondary = buffer[46] & 0x80 != 0
            ? readClassicString(buffer, rawOffset: 548, length: 100) : nil
        return (primary, secondary)
    }

    /// Current clock override from the classic file, if the
    /// flag is set. Caller must already hold a SpringBoard-dir
    /// grant. Read on iOS 27+ too (classic file renders
    /// there, user evidence 2026-12-13).
    private static func readClockText() -> String? {
        guard let data = currentBytes(classicPath),
              data.count > classicTimeFlagByte,
              data[classicTimeFlagByte] & classicTimeFlagMask != 0 else {
            return nil
        }
        return readClassicString([UInt8](data),
                                 rawOffset: classicTimeStringRawOffset)
    }

    /// Item indices currently overridden to hidden in the
    /// classic file. Caller holds a SpringBoard-dir grant.
    private static func readClassicHiddenItems() -> Set<Int> {
        guard let data = currentBytes(classicPath) else { return [] }
        var hidden = Set<Int>()
        for index in allKnownItems
        where index < data.count
            && classicRawOffset + index < data.count
            && data[index] != 0
            && data[classicRawOffset + index] == 0 {
            hidden.insert(index)
        }
        return hidden
    }

    /// One merged classic-file write for clock text and/or
    /// per-item hides. Existing bytes are kept whole (other
    /// classic overrides survive); a missing file starts from
    /// a zeroed struct. Only the selected items are touched:
    /// override byte 1 + enabled byte 0 = hidden. Turning a
    /// hide toggle off takes effect on Remove (which clears
    /// our item overrides), same as the clock flag.
    /// Returns nil on verified success, else a short reason.
    private static func applyClassic(clockText: String?,
                                     hiddenItems: Set<Int>,
                                     options: WTStatusBarOptions? = nil) -> String? {
        print("[hotd0g-statusbar] stage: classic apply clock=\(String(describing: clockText)) hiddenItems=\(hiddenItems.sorted()) carrier=\(String(describing: options?.carrierName))")
        if let error = grant(dir: archiveDir, file: classicPath, requireWritable: true) {
            return error
        }
        if let error = ensureClassicBackup() {
            return error
        }
        let original = currentBytes(classicPath)
        var buffer: [UInt8]
        if let original {
            buffer = [UInt8](original)
            if buffer.count < classicStructSize {
                print("[hotd0g-statusbar] classic merge: existing classic file \(buffer.count) bytes, padding to \(classicStructSize)")
                buffer += [UInt8](repeating: 0, count: classicStructSize - buffer.count)
            } else {
                print("[hotd0g-statusbar] classic merge: existing classic file \(buffer.count) bytes kept whole")
            }
        } else {
            print("[hotd0g-statusbar] classic merge: no classic file yet, zeroed struct")
            buffer = [UInt8](repeating: 0, count: classicStructSize)
        }
        if let clockText {
            buffer[classicTimeFlagByte] |= classicTimeFlagMask
            writeClassicString(&buffer, rawOffset: classicTimeStringRawOffset, text: clockText)
            writeClassicString(&buffer, rawOffset: classicShortTimeStringRawOffset, text: clockText)
        }
        // Dual-write carrier fields (mirror selection: set
        // flags for selected, clear for unselected so toggle
        // off + Apply removes the classic override too).
        if let options {
            func carrier(_ field: WTStatusBarField, raw: Int, crossfade: Int,
                         mask: UInt8) {
                setClassicFlag(&buffer, byte: 46, mask: mask, on: field.set)
                if field.set {
                    let text = String(field.text.prefix(64))
                    writeClassicString(&buffer, rawOffset: raw, text: text, length: 100)
                    writeClassicString(&buffer, rawOffset: crossfade, text: text, length: 100)
                }
            }
            carrier(options.carrierName, raw: 448, crossfade: 648, mask: 0x40)
            carrier(options.secondaryCarrierName, raw: 548, crossfade: 748, mask: 0x80)
            setClassicFlag(&buffer, byte: 56, mask: 0x20, on: options.serviceBadge.set)
            if options.serviceBadge.set {
                writeClassicString(&buffer, rawOffset: 3161,
                                   text: String(options.serviceBadge.text.prefix(8)), length: 100)
            }
            setClassicFlag(&buffer, byte: 56, mask: 0x40, on: options.secondaryServiceBadge.set)
            if options.secondaryServiceBadge.set {
                writeClassicString(&buffer, rawOffset: 3261,
                                   text: String(options.secondaryServiceBadge.text.prefix(8)), length: 100)
            }
            setClassicFlag(&buffer, byte: 46, mask: 0x10, on: options.signalBars.set)
            if options.signalBars.set {
                writeClassicInt(&buffer, rawOffset: 440, value: max(0, min(5, options.signalBars.value)))
                buffer[4] = 1
                buffer[classicRawOffset + 4] = 1
            }
            setClassicFlag(&buffer, byte: 46, mask: 0x20, on: options.secondarySignalBars.set)
            if options.secondarySignalBars.set {
                writeClassicInt(&buffer, rawOffset: 444, value: max(0, min(5, options.secondarySignalBars.value)))
                buffer[5] = 1
                buffer[classicRawOffset + 5] = 1
            }
            setClassicFlag(&buffer, byte: 47, mask: 0x80, on: options.dataNetworkType.set)
            if options.dataNetworkType.set {
                writeClassicInt(&buffer, rawOffset: 2096, value: options.dataNetworkType.value)
            }
            setClassicFlag(&buffer, byte: 48, mask: 0x01, on: options.secondaryDataNetworkType.set)
            if options.secondaryDataNetworkType.set {
                writeClassicInt(&buffer, rawOffset: 2100, value: options.secondaryDataNetworkType.value)
            }
        }
        for index in hiddenItems {
            buffer[index] = 1
            buffer[classicRawOffset + index] = 0
        }
        if let error = writeVerified(data: Data(buffer), to: classicPath,
                                     original: original, isArchive: false) {
            return error
        }
        // Verify the offsets SpringBoard reads, not just bytes.
        if let clockText {
            let onDisk = readClockText()
            print("[hotd0g-statusbar] clock verify readback=\(String(describing: onDisk)) want=\(clockText)")
            guard onDisk == clockText else {
                rollback(path: classicPath, original: original, isArchive: false)
                return "Clock write did not verify at the timeString offset — original restored. See Log."
            }
        }
        if let options, options.carrierName.set {
            let onDisk = readClassicCarrier().primary
            print("[hotd0g-statusbar] classic carrier verify readback=\(String(describing: onDisk)) want=\(options.carrierName.text)")
            guard onDisk == String(options.carrierName.text.prefix(64)) else {
                rollback(path: classicPath, original: original, isArchive: false)
                return "Classic carrier write did not verify at the serviceString offset — original restored. See Log."
            }
        }
        if !hiddenItems.isEmpty {
            let onDisk = readClassicHiddenItems()
            print("[hotd0g-statusbar] classic hide verify readback=\(onDisk.sorted()) want superset of \(hiddenItems.sorted())")
            guard hiddenItems.isSubset(of: onDisk) else {
                rollback(path: classicPath, original: original, isArchive: false)
                return "Hide write did not verify at the item offsets — original restored. See Log."
            }
        }
        return nil
    }

    /// Remove = clear overrideTimeString + our item overrides
    /// only. Every other classic override stays as it was.
    /// No classic file = nothing to clear (logged, success).
    private static func removeClassic() -> String? {
        print("[hotd0g-statusbar] stage: classic remove (clear clock flag + item overrides)")
        guard FileManager.default.fileExists(atPath: classicPath) else {
            print("[hotd0g-statusbar] classic remove: no classic file, nothing to clear")
            return nil
        }
        if let error = grant(dir: archiveDir, file: classicPath, requireWritable: true) {
            return error
        }
        guard let original = currentBytes(classicPath),
              original.count > classicTimeFlagByte else {
            return "Classic remove failed — classic file unreadable. See Log."
        }
        var buffer = [UInt8](original)
        let clockWasSet = buffer[classicTimeFlagByte] & classicTimeFlagMask != 0
        let hiddenBefore = readClassicHiddenItems()
        let carrierBefore = readClassicCarrier()
        buffer[classicTimeFlagByte] &= ~classicTimeFlagMask
        for flag in classicCarrierFlags {
            setClassicFlag(&buffer, byte: flag.byte, mask: flag.mask, on: false)
        }
        for index in allKnownItems where index < buffer.count {
            buffer[index] = 0
        }
        if !clockWasSet && hiddenBefore.isEmpty
            && carrierBefore.primary == nil && carrierBefore.secondary == nil {
            print("[hotd0g-statusbar] classic remove: clock, carrier and item overrides already clear")
            return nil
        }
        if let error = writeVerified(data: Data(buffer), to: classicPath,
                                     original: original, isArchive: false) {
            return error
        }
        let hiddenAfter = readClassicHiddenItems()
        let clockStillSet = readClockText() != nil
        let carrierAfter = readClassicCarrier()
        print("[hotd0g-statusbar] classic remove verify clockStillSet=\(clockStillSet) carrierAfter=\(String(describing: carrierAfter.primary)) hiddenAfter=\(hiddenAfter.sorted())")
        return (clockStillSet || !hiddenAfter.isEmpty
                || carrierAfter.primary != nil || carrierAfter.secondary != nil)
            ? "Classic overrides did not clear — see Log." : nil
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
        // Archive and battery are independent: a Preferences
        // failure must not hide the carrier status (device
        // 2026-12-13: SpringBoard grant read-write, Preferences
        // grant EPERM on every rung).
        var overridesPresent: Bool?
        var detail = ""
        var archiveCarrier: String?
        var clockText: String?
        var classicHiddenItems = Set<Int>()
        var disk = ArchiveDisk()
        var classicCarrier: (primary: String?, secondary: String?) = (nil, nil)
        if let error = grant(dir: archiveDir, file: archivePath, requireWritable: false) {
            detail = error
        } else {
            overridesPresent = FileManager.default.fileExists(atPath: archivePath)
            disk = logArchiveOnDisk(stage: "status")
            archiveCarrier = disk.primary
            clockText = readClockText()
            classicHiddenItems = readClassicHiddenItems()
            classicCarrier = readClassicCarrier()
            print("[hotd0g-statusbar] status classic carrier primary=\(String(describing: classicCarrier.primary)) secondary=\(String(describing: classicCarrier.secondary))")
        }
        var battery: Bool?
        var batteryDetail = ""
        if grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: false) == nil {
            battery = readBattery()
        } else {
            battery = readBattery()
            if battery == nil {
                batteryDetail = "Battery percentage: unknown (Preferences grant failed — carrier still works). See Log."
            }
        }
        print("[hotd0g-statusbar] status overridesPresent=\(String(describing: overridesPresent)) archiveCarrier=\(String(describing: archiveCarrier)) battery=\(String(describing: battery)) clock=\(String(describing: clockText)) classicHidden=\(classicHiddenItems.sorted())")
        return Status(overridesPresent: overridesPresent,
                      batteryPercentage: battery,
                      detail: detail,
                      batteryDetail: batteryDetail,
                      archiveCarrier: archiveCarrier,
                      clockText: clockText,
                      classicHiddenItems: classicHiddenItems,
                      diskCarrier: disk.primary ?? classicCarrier.primary,
                      diskSecondaryCarrier: disk.secondary ?? classicCarrier.secondary,
                      diskBadge: disk.badge,
                      diskSecondaryBadge: disk.secondaryBadge,
                      diskBars: disk.bars,
                      diskSecondaryBars: disk.secondaryBars,
                      diskNetworkType: disk.networkType,
                      diskSecondaryNetworkType: disk.secondaryNetworkType,
                      diskSuppressed: disk.suppressed)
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
        print("[hotd0g-statusbar] apply started hasAny=\(options.hasAny)")
        guard options.hasAny else {
            return Result(ok: false, message: "Nothing to apply — turn on at least one option first.")
        }
        if let error = options.validationError {
            return Result(ok: false, message: error)
        }
        // Decoupled (device 2026-12-13): the carrier archive
        // (SpringBoard dir, grant proven read-write) applies on
        // its own. Battery (Preferences, grant EPERM) is
        // optional — its failure is a note, not a failure of
        // the whole Apply, and never rolls the archive back.
        var notes: [String] = []
        var archiveApplied = false

        if options.hasArchiveOverrides {
            if let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
                return Result(ok: false, message: error)
            }
            if let error = ensureBackup() {
                return Result(ok: false, message: error)
            }
            _ = logArchiveOnDisk(stage: "before-apply")
            let archiveOriginal = currentBytes(archivePath)
            let data = WTStatusBarArchiveBuilder.build(options)
            print("[hotd0g-statusbar] stage: built archive bytes=\(data.count)")
            _ = decodeArchive(data, stage: "built")
            if let error = writeVerified(data: data, to: archivePath,
                                         original: archiveOriginal, isArchive: true) {
                return Result(ok: false, message: error)
            }
            // Prove the file on disk decodes to the carrier the
            // user asked for (not a stale pre-existing archive).
            let onDisk = logArchiveOnDisk(stage: "after-apply").primary
            if options.carrierName.set, onDisk != options.carrierName.text {
                print("[hotd0g-statusbar] WARNING after-apply carrier mismatch: onDisk=\(String(describing: onDisk)) want=\(options.carrierName.text)")
                notes.append("Archive written but read-back carrier differs — see Log.")
            }
            archiveApplied = true
        }

        var batteryApplied = false
        if options.battery != .unchanged {
            if !options.hasArchiveOverrides {
                // Battery-only apply still backs up originals first.
                _ = grant(dir: archiveDir, file: archivePath, requireWritable: false)
                if let error = ensureBackup() {
                    return Result(ok: false, message: error)
                }
            }
            if let batteryError = applyBattery(show: options.battery == .show) {
                if archiveApplied {
                    notes.append(batteryError)
                } else {
                    return Result(ok: false, message: "Battery percentage could not be applied — \(batteryError)")
                }
            } else {
                batteryApplied = true
            }
        }

        // Dual-write: carrier/badge/bars/network go to BOTH
        // the archive (above) and the classic struct, plus
        // clock + hides in the same merged classic write.
        // Which file iOS 27 SpringBoard reads is unsettled
        // (see header), so both carry the selection. Classic
        // failure after archive success is an honest note.
        var classicApplied = false
        if options.hasArchiveOverrides || options.clockText.set || options.hasClassicHides {
            let text = options.clockText.set
                ? options.clockText.text
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            if let classicError = applyClassic(
                clockText: text,
                hiddenItems: options.hiddenClassicItems,
                options: options) {
                if archiveApplied || batteryApplied {
                    notes.append("Classic dual-write failed — \(classicError)")
                } else {
                    return Result(ok: false, message: "Clock / hide items could not be applied — \(classicError)")
                }
            } else {
                classicApplied = true
            }
        }

        print("[hotd0g-statusbar] apply done archive=\(archiveApplied) battery=\(batteryApplied) classic=\(classicApplied) notes=\(notes)")
        var message = "Status Bar applied via hotd0g. Respring now to see it — SpringBoard reads the archive when it starts."
        if !notes.isEmpty {
            message += " Note: " + notes.joined(separator: " ")
        }
        return Result(ok: true, message: message)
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
        print("[hotd0g-statusbar] remove started")
        // Decoupled like Apply: archive removal never waits on
        // the Preferences grant; battery restore is best-effort
        // with an honest note.
        if let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        let manifest = loadManifest()
        var notes: [String] = []

        // Archive: original bytes back, or the reset record.
        _ = logArchiveOnDisk(stage: "before-remove")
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
        _ = logArchiveOnDisk(stage: "after-remove")

        // Springboard plist: original bytes back, or just the
        // battery key removed. Any failure here is a note —
        // the archive is already removed.
        let plistOriginal = currentBytes(springboardPlistPath)
        let batteryRoutes: () -> Bool = {
            if let manifest, manifest.plistExisted,
               let backup = try? Data(contentsOf: plistBackupURL) {
                return writeVerified(data: backup, to: springboardPlistPath,
                                     original: plistOriginal, isArchive: false) == nil
            }
            if let plistOriginal,
               var dict = try? PropertyListSerialization.propertyList(
                   from: plistOriginal, options: [], format: nil) as? [String: Any],
               dict[batteryKey] != nil {
                dict.removeValue(forKey: batteryKey)
                if let outData = try? PropertyListSerialization.data(
                    fromPropertyList: dict, format: .binary, options: 0) {
                    return writeVerified(data: outData, to: springboardPlistPath,
                                         original: plistOriginal, isArchive: false) == nil
                }
                return false
            }
            // Nothing to restore in the plist; also clear any
            // CFPreferences value we may have set.
            CFPreferencesSetAppValue(batteryKey as CFString, nil,
                                     "com.apple.springboard" as CFString)
            _ = CFPreferencesAppSynchronize("com.apple.springboard" as CFString)
            return true
        }
        if grant(dir: preferencesDir, file: springboardPlistPath, requireWritable: true) == nil {
            if !batteryRoutes() {
                notes.append("Battery percentage setting could not be restored — see Log.")
            }
        } else if readBattery() != nil {
            // Plist unreachable but a value is visible: try the
            // CFPreferences clear, note it either way.
            CFPreferencesSetAppValue(batteryKey as CFString, nil,
                                     "com.apple.springboard" as CFString)
            let synced = CFPreferencesAppSynchronize("com.apple.springboard" as CFString)
            print("[hotd0g-statusbar] remove battery cfpreferences clear synchronized=\(synced) readback=\(String(describing: readBattery()))")
            notes.append("Battery percentage restore skipped — Preferences grant failed. See Log.")
        }

        // Classic: clear clock flag + item overrides only,
        // other classic overrides stay. Failure is a note —
        // archive removal already succeeded.
        if let classicError = removeClassic() {
            notes.append(classicError)
        }

        clearBackup()
        print("[hotd0g-statusbar] remove done notes=\(notes)")
        var message = "Status Bar customization removed via hotd0g. Respring now to see it."
        if !notes.isEmpty {
            message += " Note: " + notes.joined(separator: " ")
        }
        return Result(ok: true, message: message)
    }
}
