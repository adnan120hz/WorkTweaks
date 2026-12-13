import Foundation
import Darwin

// MARK: - Status Bar customization via hotd0g (iOS 17 - 27.3 RC)
//
// Backend: Facet system (huamidev / huami1314/Facet,
// GPL-3.0-only; archive encoder in WTStatusBarFacet.swift +
// WTBinaryPlist.swift, ported from Facet StatusBarArchive /
// BinaryPlist). Facet 0.1.7 is device-proven on the user's
// iPhone (iOS 27.0.1, carrier + signal render) when ALL of
// these hold: iCloud Drive sync ON, app bundle ID == signing
// certificate App ID, com.apple.developer.siri entitlement
// present, paid developer certificate. The menu shows those
// requirements and the checkable signing state (entitlements
// via TaskEntitlements / csops, iCloud account token); the
// paid/free tier and the iCloud Drive sync toggle themselves
// cannot be read by the app and are never claimed as checked.
//
// Route split, exactly like Facet:
//  * iOS >= 27: archive ONLY
//    (/private/var/mobile/Library/SpringBoard/
//    StatusBarOverrides.archive, hand-built binary plist,
//    full $classes chains, Facet defaults). The classic
//    struct is never written on iOS 27 (the old WorkTweaks
//    dual-write is gone: it is a prime suspect for why the
//    old archive never rendered on device).
//  * iOS < 27: classic struct ONLY (the pre-existing
//    WorkTweaks classic writer below, merged into existing
//    bytes): carrier/badge/bars/network/clock + classic item
//    hides for WiFi/Cellular/all-items. Facet-only slots
//    (rotation lock, silent bell, Focus, Bluetooth, Wi-Fi
//    bars, shown battery percentage, Hide Battery/Clock)
//    have no proven classic offsets here and are reported
//    as not applied on iOS < 27 instead of being faked.
//  * Apply: write in place (open O_CREAT|O_WRONLY|O_TRUNC,
//    0644, fsync - Facet write mechanics) after a read-write
//    hotd0g grant (WTHotd0g ladder), back up originals first,
//    verify by re-reading exact bytes + decoding the carrier,
//    roll back on mismatch. UI auto-resprings after Apply.
//  * Remove: DELETE both override files (archive + classic,
//    Facet restore), verify absent, then the user must reboot
//    immediately WITHOUT respringing on iOS >= 27 -
//    respringing lets SpringBoard/systemstatusd write the old
//    override back (Facet). No auto-respring after Remove on
//    iOS >= 27; on iOS < 27 Remove resprings (Facet).
//  * Battery-percentage show/hide (SBShowBatteryPercentage
//    in com.apple.springboard.plist) stays the decoupled
//    pre-existing route: Preferences grant is EPERM on the
//    user's device, so its failure is a note, never a
//    whole-Apply failure. The shown percentage VALUE is the
//    archive mainBatteryEntry (Facet), iOS >= 27.
//
// Hide WiFi / Cellular / Battery / Clock are user-ordered
// additions Facet does not have: disabled entries with the
// exact subclass for the slot (see WTStatusBarFacet.swift),
// not yet device-proven.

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
    /// Facet hide-icons set (disabled archive entries).
    var hideRotationLock = false
    var hideSilentBell = false
    var hideFocus = false
    var hideBluetooth = false
    /// User-ordered hides Facet does not have (disabled
    /// entries, exact subclass; not yet device-proven).
    /// On iOS < 27 WiFi/Cellular fall back to classic item
    /// hides; Battery/Clock have no classic path.
    var hideWiFi = false
    var hideCellular = false
    var hideBattery = false
    var hideClock = false
    /// Disables every slot the encoder knows (iOS >= 27) /
    /// hides every known classic item (iOS < 27). No proven
    /// whole-bar flag exists, labeled honestly in the UI.
    var hideStatusBar = false
    var battery: WTStatusBarBattery = .unchanged
    /// Shown battery percentage value (archive
    /// mainBatteryEntry, Facet; iOS >= 27).
    var batteryPercent = WTStatusBarField(set: false, text: "", value: 100)
    /// Wi-Fi bars 0-3 (archive wifiEntry, Facet; iOS >= 27).
    var wifiBars = WTStatusBarField(set: false, text: "", value: 3)
    /// Custom clock text: archive timeEntry on iOS >= 27,
    /// classic struct on iOS < 27.
    var clockText = WTStatusBarField()

    /// True when any Facet hide-icon toggle is on.
    var hasHiddenIcons: Bool {
        hideVPN || hideLocation || hideRotationLock || hideAlarm
            || hideSilentBell || hideFocus || hideBluetooth
    }

    /// True when the iOS >= 27 archive would carry anything.
    /// (Facet hasAnyArchiveOverride, extended with badge /
    /// network-only entries and the extra hides.)
    var hasArchiveOverrides: Bool {
        carrierName.set || secondaryCarrierName.set
            || serviceBadge.set || secondaryServiceBadge.set
            || signalBars.set || secondarySignalBars.set
            || dataNetworkType.set || secondaryDataNetworkType.set
            || (clockText.set && !clockText.text.isEmpty)
            || batteryPercent.set || wifiBars.set
            || hasHiddenIcons
            || hideWiFi || hideCellular || hideBattery || hideClock
            || hideStatusBar
    }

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

    /// Selections with no proven classic-struct path; on
    /// iOS < 27 these are reported as not applied.
    var classicUnsupportedSelections: [String] {
        var names: [String] = []
        if hideRotationLock { names.append("Hide Rotation Lock") }
        if hideSilentBell { names.append("Hide Silent Bell") }
        if hideFocus { names.append("Hide Focus") }
        if hideBluetooth { names.append("Hide Bluetooth") }
        if hideVPN { names.append("Hide VPN") }
        if hideLocation { names.append("Hide Location") }
        if hideAlarm { names.append("Hide Alarm") }
        if hideBattery { names.append("Hide Battery") }
        if hideClock { names.append("Hide Clock") }
        if batteryPercent.set { names.append("Shown battery percentage") }
        if wifiBars.set { names.append("Wi-Fi bars") }
        return names
    }

    var hasAny: Bool {
        hasArchiveOverrides || battery != .unchanged
    }

    /// Facet creates a cellular entry for bars alone (carrier
    /// $null, default bars 4, network type 5G), so badge /
    /// bars / network no longer need a carrier name. Only an
    /// empty clock text is refused (Facet gates timeOn on
    /// non-empty text too); Hide Clock wins over clock text.
    var validationError: String? {
        if hasClock, !hideClock, !hideStatusBar,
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

    // Writing is done by the Facet hand-built encoder
    // (WTStatusBarFacet); this class only decodes read-backs.
    func encode(with coder: NSCoder) {
        coder.encode(string, forKey: "string")
        coder.encode(crossfadeString, forKey: "crossfadeString")
        coder.encode(badgeString, forKey: "badgeString")
        if let displayValue { coder.encode(displayValue, forKey: "displayValue") }
        coder.encode(networkType, forKey: "type")
    }
}

/// One `STStatusBarDataStringEntry` (clock timeEntry).
/// Decode-only, like the cellular entry above.
final class WTStatusBarStringEntry: NSObject, NSCoding {
    var enabled: Bool = true
    var stringValue: String?

    override init() { super.init() }

    convenience init(coder: NSCoder) {
        self.init()
        if coder.containsValue(forKey: "enabled") {
            enabled = coder.decodeBool(forKey: "enabled")
        }
        if coder.containsValue(forKey: "stringValue") {
            stringValue = coder.decodeObject(forKey: "stringValue") as? String
        }
    }

    func encode(with coder: NSCoder) {
        coder.encode(enabled, forKey: "enabled")
        coder.encode(stringValue, forKey: "stringValue")
    }
}

/// `STStatusBarData` — carrier entries + clock, all optional.
/// Other Facet entries (battery/Wi-Fi/disabled hides) are not
/// decoded here; the unarchiver only materialises requested
/// keys, so they never block the carrier read-back.
final class WTStatusBarData: NSObject, NSCoding {
    var cellularEntry: WTStatusBarCellularEntry?
    var secondaryCellularEntry: WTStatusBarCellularEntry?
    var timeEntry: WTStatusBarStringEntry?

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
        if coder.containsValue(forKey: "timeEntry") {
            timeEntry = coder.decodeObject(of: WTStatusBarStringEntry.self, forKey: "timeEntry")
        }
    }

    func encode(with coder: NSCoder) {
        if let cellularEntry { coder.encode(cellularEntry, forKey: "cellularEntry") }
        if let secondaryCellularEntry { coder.encode(secondaryCellularEntry, forKey: "secondaryCellularEntry") }
        if let timeEntry { coder.encode(timeEntry, forKey: "timeEntry") }
    }
}

/// The root record. Facet always writes an EMPTY suppressed
/// set (hides are disabled entries); decode keeps the field
/// so pre-Facet archives still read back honestly.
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

// MARK: - Archive builder (Facet encoder)

/// Thin wrapper over WTStatusBarFacet (the Facet port) so
/// call sites keep one builder name. Empty Data = encoder
/// failure; callers must refuse to write it.
enum WTStatusBarArchiveBuilder {
    static let recordClassName = "_SBSystemStatusStatusBarOverridesArchiveRecord"
    static let dataClassName = "STStatusBarData"
    static let cellularClassName = "STStatusBarDataCellularEntry"
    static let stringClassName = "STStatusBarDataStringEntry"

    static func build(_ options: WTStatusBarOptions) -> Data {
        WTStatusBarFacet.data(from: options) ?? Data()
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
    /// Classic binary overrides (iOS < 27 only, Facet route
    /// split), lowercase s. Same SpringBoard dir as the
    /// archive, so the same proven fid grant covers it.
    /// Remove deletes it on every iOS (Facet restore).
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

    /// iOS 27+ reads StatusBarOverrides.archive; below that
    /// the classic struct. Never both (Facet usesArchive).
    static var usesArchive: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    struct Result {
        let ok: Bool
        let message: String
        /// Remove on iOS >= 27: user must reboot immediately
        /// WITHOUT respringing (Facet). The UI must not
        /// auto-respring when this is true.
        var requiresReboot: Bool = false
    }

    /// Checkable signing state (Facet conditions). nil =
    /// could not be read, never guessed. The paid/free
    /// certificate tier and the iCloud Drive sync toggle
    /// cannot be read by the app; only the iCloud account
    /// token presence is checkable.
    struct SigningStatus {
        let bundleID: String
        /// application-identifier entitlement (TEAMID.bundle).
        let applicationIdentifier: String?
        /// Bundle ID == certificate App ID (suffix match).
        let bundleMatchesCertificate: Bool?
        let siriEntitlement: Bool?
        let iCloudAccountPresent: Bool

        var logSummary: String {
            "bundleID=\(bundleID) applicationIdentifier=\(applicationIdentifier ?? "unknown") "
                + "bundleMatchesCertificate=\(bundleMatchesCertificate.map { String($0) } ?? "unknown") "
                + "siriEntitlement=\(siriEntitlement.map { String($0) } ?? "unknown") "
                + "iCloudAccountPresent=\(iCloudAccountPresent) "
                + "(paid cert tier + iCloud Drive sync toggle: not readable by the app)"
        }
    }

    /// Read this process's real signed entitlements via
    /// TaskEntitlements (csops) - whatever signer put there.
    static func signingStatus() -> SigningStatus {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        var appID: String?
        var siri: Bool?
        if let data = wtTaskEntitlements(),
           let dict = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any] {
            appID = dict["application-identifier"] as? String
            siri = dict["com.apple.developer.siri"] as? Bool
            if siri == nil, dict["com.apple.developer.siri"] != nil {
                // Present but not a Bool: count as present.
                siri = true
            }
        } else {
            print("[hotd0g-statusbar] signing: entitlements unreadable errno=\(wtTaskEntitlementsErrno())")
        }
        let matches: Bool?
        if let appID, !bundleID.isEmpty {
            matches = appID == bundleID || appID.hasSuffix("." + bundleID)
        } else {
            matches = nil
        }
        let status = SigningStatus(
            bundleID: bundleID,
            applicationIdentifier: appID,
            bundleMatchesCertificate: matches,
            siriEntitlement: siri,
            iCloudAccountPresent: FileManager.default.ubiquityIdentityToken != nil)
        print("[hotd0g-statusbar] signing: \(status.logSummary)")
        return status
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
        /// Clock text on disk: archive timeEntry on iOS >= 27,
        /// classic struct below that; nil when not overridden.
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
        let signing: SigningStatus
        let usesArchive: Bool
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
    /// the file did not exist; rollback deletes it).
    /// Facet write mechanics: grant scope is already consumed
    /// process-wide by the ladder, so open in place with
    /// O_CREAT|O_WRONLY|O_TRUNC, mode 0644, write all bytes,
    /// fsync. (Foundation atomic rename is not covered by
    /// the sandbox extension - Facet Hotd0g.swift.)
    private static func writeInPlace(data: Data, to path: String) -> Bool {
        let fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        guard fd >= 0 else {
            print("[hotd0g-statusbar] write open failed \(path) errno=\(errno) \(String(cString: strerror(errno)))")
            return false
        }
        defer { close(fd) }
        var ok = true
        data.withUnsafeBytes { raw in
            var remaining = raw.count
            var base = raw.baseAddress
            while remaining > 0 {
                let n = Darwin.write(fd, base, remaining)
                if n <= 0 { ok = false; break }
                remaining -= n
                base = base?.advanced(by: n)
            }
        }
        fsync(fd)
        if !ok {
            print("[hotd0g-statusbar] write failed \(path) errno=\(errno) \(String(cString: strerror(errno)))")
        }
        return ok
    }

    /// Facet remove mechanics: unlink after the grant;
    /// already-absent counts as removed.
    private static func deleteFile(_ path: String) -> Bool {
        if unlink(path) == 0 { return true }
        if errno == ENOENT { return true }
        print("[hotd0g-statusbar] unlink failed \(path) errno=\(errno) \(String(cString: strerror(errno)))")
        return false
    }

    private static func writeVerified(data: Data, to path: String,
                                      original: Data?, isArchive: Bool) -> String? {
        print("[hotd0g-statusbar] stage: write \(path) (\(data.count) bytes)")
        guard writeInPlace(data: data, to: path) else {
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
        // Facet semantics: no original = no file. Never write
        // a reset record in place of a delete.
        _ = isArchive
        if let original {
            _ = writeInPlace(data: original, to: path)
        } else {
            _ = deleteFile(path)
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
        var clockText: String?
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
            unarchiver.setClass(WTStatusBarStringEntry.self,
                                forClassName: WTStatusBarArchiveBuilder.stringClassName)
            let record = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? WTStatusBarRecord
            unarchiver.finishDecoding()
            let primary = record?.data.cellularEntry?.string
            let secondary = record?.data.secondaryCellularEntry?.string
            let clock = record?.data.timeEntry.flatMap {
                $0.enabled ? $0.stringValue : nil
            }
            print("[hotd0g-statusbar] \(stage) archive decode: primaryCarrier=\(String(describing: primary)) secondaryCarrier=\(String(describing: secondary)) badge=\(String(describing: record?.data.cellularEntry?.badgeString)) bars=\(String(describing: record?.data.cellularEntry?.displayValue)) networkType=\(String(describing: record?.data.cellularEntry?.networkType)) clock=\(String(describing: clock)) suppressed=\(record?.suppressed.sorted() ?? []) bytes=\(data.count)")
            return ArchiveDisk(primary: primary, secondary: secondary,
                               badge: record?.data.cellularEntry?.badgeString,
                               secondaryBadge: record?.data.secondaryCellularEntry?.badgeString,
                               bars: record?.data.cellularEntry?.displayValue,
                               secondaryBars: record?.data.secondaryCellularEntry?.displayValue,
                               networkType: record?.data.cellularEntry?.networkType ?? 0,
                               secondaryNetworkType: record?.data.secondaryCellularEntry?.networkType ?? 0,
                               suppressed: record?.suppressed ?? [],
                               clockText: clock)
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

    // MARK: Classic struct (iOS < 27 only; Facet route split)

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
    /// grant. iOS < 27 only: on iOS >= 27 the clock lives in
    /// the archive timeEntry and the classic file is not read
    /// for status (Facet archive-only).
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
        // Classic carrier fields (mirror selection: set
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
        let signing = signingStatus()
        // Archive/classic and battery are independent: a
        // Preferences failure must not hide the carrier status
        // (device 2026-12-13: SpringBoard grant read-write,
        // Preferences grant EPERM on every rung).
        var overridesPresent: Bool?
        var detail = ""
        var archiveCarrier: String?
        var clockText: String?
        var classicHiddenItems = Set<Int>()
        var disk = ArchiveDisk()
        var classicCarrier: (primary: String?, secondary: String?) = (nil, nil)
        let activePath = usesArchive ? archivePath : classicPath
        if let error = grant(dir: archiveDir, file: activePath, requireWritable: false) {
            detail = error
        } else {
            overridesPresent = FileManager.default.fileExists(atPath: activePath)
            if usesArchive {
                // Archive-only: the classic file is not read
                // for status on iOS >= 27 (Facet).
                disk = logArchiveOnDisk(stage: "status")
                archiveCarrier = disk.primary
                clockText = disk.clockText
            } else {
                clockText = readClockText()
                classicHiddenItems = readClassicHiddenItems()
                classicCarrier = readClassicCarrier()
                print("[hotd0g-statusbar] status classic carrier primary=\(String(describing: classicCarrier.primary)) secondary=\(String(describing: classicCarrier.secondary))")
            }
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
        print("[hotd0g-statusbar] status route=\(usesArchive ? "archive (iOS 27+)" : "classic (<27)") overridesPresent=\(String(describing: overridesPresent)) archiveCarrier=\(String(describing: archiveCarrier)) battery=\(String(describing: battery)) clock=\(String(describing: clockText)) classicHidden=\(classicHiddenItems.sorted())")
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
                      diskSuppressed: disk.suppressed,
                      signing: signing,
                      usesArchive: usesArchive)
    }

    /// Apply the selected customization. iOS >= 27 writes the
    /// Facet archive only; iOS < 27 writes the classic struct
    /// only. The battery-percentage plist is decoupled either
    /// way (its failure is a note, never a rollback trigger).
    static func apply(_ options: WTStatusBarOptions,
                      completion: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = applySync(options)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func applySync(_ options: WTStatusBarOptions) -> Result {
        print("[hotd0g-statusbar] apply started route=\(usesArchive ? "archive (iOS 27+)" : "classic (<27)") hasAny=\(options.hasAny)")
        _ = signingStatus()
        guard options.hasAny else {
            return Result(ok: false, message: "Nothing to apply — turn on at least one option first.")
        }
        if let error = options.validationError {
            return Result(ok: false, message: error)
        }
        var notes: [String] = []
        var mainApplied = false

        if usesArchive {
            // Archive-only (Facet). The classic file is never
            // written on iOS >= 27.
            if options.hasArchiveOverrides {
                if let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
                    return Result(ok: false, message: error)
                }
                if let error = ensureBackup() {
                    return Result(ok: false, message: error)
                }
                if let error = ensureClassicBackup() {
                    return Result(ok: false, message: error)
                }
                _ = logArchiveOnDisk(stage: "before-apply")
                let archiveOriginal = currentBytes(archivePath)
                let data = WTStatusBarArchiveBuilder.build(options)
                guard !data.isEmpty else {
                    return Result(ok: false, message: "Could not build StatusBarOverrides.archive — nothing was written.")
                }
                print("[hotd0g-statusbar] stage: built Facet archive bytes=\(data.count) hideWiFi=\(options.hideWiFi) hideCellular=\(options.hideCellular) hideBattery=\(options.hideBattery) hideClock=\(options.hideClock) hideStatusBar=\(options.hideStatusBar)")
                _ = decodeArchive(data, stage: "built")
                if let error = writeVerified(data: data, to: archivePath,
                                             original: archiveOriginal, isArchive: true) {
                    return Result(ok: false, message: error)
                }
                // Prove the file on disk decodes to the carrier
                // the user asked for (not a stale archive).
                let onDisk = logArchiveOnDisk(stage: "after-apply").primary
                if options.carrierName.set, !options.hideCellular, !options.hideStatusBar,
                   onDisk != options.carrierName.text {
                    print("[hotd0g-statusbar] WARNING after-apply carrier mismatch: onDisk=\(String(describing: onDisk)) want=\(options.carrierName.text)")
                    notes.append("Archive written but read-back carrier differs — see Log.")
                }
                mainApplied = true
            }
        } else {
            // Classic-only (iOS < 27). Facet-only selections
            // are named as not applied, never faked.
            // Hide Status Bar covers the icon hides on the
            // classic route, but not the shown battery value
            // or Wi-Fi bars - those stay named as not applied.
            let unsupported = options.classicUnsupportedSelections.filter {
                !options.hideStatusBar
                    || $0 == "Shown battery percentage" || $0 == "Wi-Fi bars"
            }
            if !unsupported.isEmpty {
                notes.append("Not applied on iOS below 27 (archive-only): "
                             + unsupported.joined(separator: ", ") + ".")
                print("[hotd0g-statusbar] classic route: unsupported selections \(unsupported)")
            }
            let classicWanted = options.carrierName.set
                || options.secondaryCarrierName.set
                || options.serviceBadge.set || options.secondaryServiceBadge.set
                || options.signalBars.set || options.secondarySignalBars.set
                || options.dataNetworkType.set || options.secondaryDataNetworkType.set
                || options.clockText.set || options.hasClassicHides
            if classicWanted {
                let text = options.clockText.set && !options.hideClock
                    ? options.clockText.text
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    : nil
                if let classicError = applyClassic(
                    clockText: text,
                    hiddenItems: options.hiddenClassicItems,
                    options: options) {
                    if options.battery == .unchanged {
                        return Result(ok: false, message: "Status Bar could not be applied — \(classicError)")
                    }
                    notes.append("Classic write failed — \(classicError)")
                } else {
                    mainApplied = true
                }
            }
        }

        var batteryApplied = false
        if options.battery != .unchanged {
            if !mainApplied {
                // Battery-only apply still backs up originals first.
                _ = grant(dir: archiveDir, file: archivePath, requireWritable: false)
                if let error = ensureBackup() {
                    return Result(ok: false, message: error)
                }
            }
            if let batteryError = applyBattery(show: options.battery == .show) {
                if mainApplied {
                    notes.append(batteryError)
                } else {
                    return Result(ok: false, message: "Battery percentage could not be applied — \(batteryError)")
                }
            } else {
                batteryApplied = true
            }
        }

        guard mainApplied || batteryApplied else {
            var message = "Nothing was applied."
            if !notes.isEmpty { message += " " + notes.joined(separator: " ") }
            return Result(ok: false, message: message)
        }
        print("[hotd0g-statusbar] apply done main=\(mainApplied) battery=\(batteryApplied) notes=\(notes)")
        var message = usesArchive
            ? "Status Bar overrides written. Respringing to apply. When removing later, reboot immediately without respringing."
            : "Status Bar overrides written. Respringing to apply."
        if !notes.isEmpty {
            message += " Note: " + notes.joined(separator: " ")
        }
        return Result(ok: true, message: message)
    }

    /// Remove = delete both override files (Facet restore),
    /// verify absent. On iOS >= 27 the user must then reboot
    /// immediately WITHOUT respringing; the result carries
    /// requiresReboot so the UI never auto-resprings.
    static func removeAll(completion: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = removeSync()
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func removeSync() -> Result {
        print("[hotd0g-statusbar] remove started route=\(usesArchive ? "archive (iOS 27+)" : "classic (<27)")")
        _ = signingStatus()
        if let error = grant(dir: archiveDir, file: archivePath, requireWritable: true) {
            return Result(ok: false, message: error)
        }
        let manifest = loadManifest()
        var notes: [String] = []

        // Stock iOS has neither file; deleting both directly
        // avoids writing back a stale backup (Facet restore).
        _ = logArchiveOnDisk(stage: "before-remove")
        let archiveDeleted = deleteFile(archivePath)
        let classicDeleted = deleteFile(classicPath)
        print("[hotd0g-statusbar] remove delete archive=\(archiveDeleted) classic=\(classicDeleted)")
        guard archiveDeleted, classicDeleted,
              !FileManager.default.fileExists(atPath: archivePath),
              !FileManager.default.fileExists(atPath: classicPath) else {
            return Result(ok: false,
                          message: "Remove failed — an override file could not be deleted. See Log.")
        }
        print("[hotd0g-statusbar] remove verified: both override files absent (reboot required on iOS 27+; do not respring)")

        // Battery-percentage plist restore stays best-effort
        // and decoupled; the override files are already gone.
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
            CFPreferencesSetAppValue(batteryKey as CFString, nil,
                                     "com.apple.springboard" as CFString)
            let synced = CFPreferencesAppSynchronize("com.apple.springboard" as CFString)
            print("[hotd0g-statusbar] remove battery cfpreferences clear synchronized=\(synced) readback=\(String(describing: readBattery()))")
            notes.append("Battery percentage restore skipped — Preferences grant failed. See Log.")
        }

        clearBackup()
        print("[hotd0g-statusbar] remove done notes=\(notes)")
        if usesArchive {
            var message = "Status Bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd."
            if !notes.isEmpty {
                message += " Note: " + notes.joined(separator: " ")
            }
            return Result(ok: true, message: message, requiresReboot: true)
        }
        var message = "Status Bar restored. Respringing to apply."
        if !notes.isEmpty {
            message += " Note: " + notes.joined(separator: " ")
        }
        return Result(ok: true, message: message)
    }
}
