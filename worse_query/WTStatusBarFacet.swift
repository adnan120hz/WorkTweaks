// SPDX-License-Identifier: GPL-3.0-only
//
//  WTStatusBarFacet.swift
//  WorkTweaks
//
//  Status Bar archive encoder ported from Facet by huamidev
//  (huami1314/Facet, Sources/Core/StatusBarArchive.swift +
//  StatusBarStore.swift config defaults, GPL-3.0-only per the
//  SPDX headers in those files; no LICENSE file was present
//  in the fetched Facet tree). Facet 0.1.7 is device-proven
//  on the user's iPhone (iOS 27.0.1: carrier + signal render)
//  under these conditions: iCloud Drive sync ON, app bundle
//  ID == signing certificate App ID, and the
//  com.apple.developer.siri entitlement present.
//
//  Adaptations from Facet (everything else verbatim: class
//  chains, entry field sets/order, defaults displayValue /
//  rawValue = bars (default 4), network type default 10 (5G)
//  clamped 0-15, empty suppressed-identifiers NSSet,
//  hand-built binary plist via WTBinaryPlist):
//   * Input is WorkTweaks' WTStatusBarOptions instead of
//     Facet's StatusBarConfig.
//   * badgeString: Facet always writes $null (it has no
//     badge); WorkTweaks writes the badge string in the same
//     slot when the badge toggle is on, $null otherwise.
//   * Network type is per-line in WorkTweaks: an explicitly
//     set line uses its value; an unset primary defaults to
//     Facet's 10, an unset secondary to 0 when a primary
//     entry exists, else 10 (Facet's secondary rule).
//   * A cellular entry is also created for badge-only /
//     network-only selections (Facet: carrier or bars), with
//     carrier $null — same entry shape.
//   * Extra user-ordered hides Facet does not have — Hide
//     WiFi / Cellular / Battery / Clock — use the same
//     pattern as Facet's disabled entries: the exact entry
//     subclass for that slot, full Facet field set, with
//     enabled=false (clock: stringValue $null). NOT device-
//     proven; Facet only proves VPN / Location / Rotation
//     Lock / Alarm / Silent Bell / Focus / Bluetooth.
//   * Hide wins over an override for the same slot
//     (hideCellular beats carrier/bars/badge/network on both
//     lines, hideWiFi beats Wi-Fi bars, hideBattery beats
//     the shown percentage, hideClock beats clock text).
//     hideStatusBar disables every slot this encoder knows.
//
//  The archive must be a *binary* plist: the same graph as
//  XML unarchives the strings fine but SpringBoard
//  normalises its numeric fields to 0. (Facet.)
//

import Foundation

enum WTStatusBarFacet {
    static let path = "/private/var/mobile/Library/SpringBoard/StatusBarOverrides.archive"

    private static let cellularChain = [
        "STStatusBarDataCellularEntry",
        "STStatusBarDataNetworkEntry",
        "STStatusBarDataIntegerEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let wifiChain = [
        "STStatusBarDataWifiEntry",
        "STStatusBarDataNetworkEntry",
        "STStatusBarDataIntegerEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let batteryChain = [
        "STStatusBarDataBatteryEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let stringChain = [
        "STStatusBarDataStringEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let entryChain = [
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let boolEntryChain = [
        "STStatusBarDataBoolEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let locationChain = [
        "STStatusBarDataLocationEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let quietModeChain = [
        "STStatusBarDataQuietModeEntry",
        "STStatusBarDataBoolImageEntry",
        "STStatusBarDataImageEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static let bluetoothChain = [
        "STStatusBarDataBluetoothEntry",
        "STStatusBarDataEntry",
        "NSObject",
    ]

    private static func classDef(_ name: String, _ chain: [String]) -> WTBPValue {
        .dict([
            ("$classname", .string(name)),
            ("$classes", .array(chain.map { .string($0) })),
        ])
    }

    /// Builds the binary archive from the WorkTweaks options.
    /// Returns nil only if the binary-plist encoder produced
    /// no bytes (Facet's failure shape).
    static func data(from options: WTStatusBarOptions) -> Data? {
        var objects: [WTBPValue] = [.string("$null")]
        func add(_ value: WTBPValue) -> Int {
            objects.append(value)
            return objects.count - 1
        }

        var dataPairs: [(String, WTBPValue)] = []
        var rootPairs: [(String, WTBPValue)] = []
        let rootIndex = add(.dict([]))
        let dataIndex = add(.dict([]))
        rootPairs.append(("statusBarData", .uid(dataIndex)))

        var classCache: [String: Int] = [:]
        func classUID(_ name: String, _ chain: [String]) -> WTBPValue {
            if let existing = classCache[name] { return .uid(existing) }
            let idx = add(classDef(name, chain))
            classCache[name] = idx
            return .uid(idx)
        }

        // Facet addCellular, plus the badge slot (see header).
        // `enabled: false` is the unproven Hide Cellular path:
        // identical field set, carrier/badge $null.
        func addCellular(_ carrier: String?, badge: String?,
                         bars: Int?, type: Int = 0,
                         enabled: Bool = true) -> Int {
            let clamped = max(0, min(5, bars ?? 4))
            let clampedType = max(0, min(15, type))
            let textRef: WTBPValue
            if enabled, let carrier, !carrier.isEmpty {
                textRef = .uid(add(.string(String(carrier.prefix(64)))))
            } else {
                textRef = .uid(0)
            }
            let badgeRef: WTBPValue
            if enabled, let badge, !badge.isEmpty {
                badgeRef = .uid(add(.string(String(badge.prefix(8)))))
            } else {
                badgeRef = .uid(0)
            }
            let pairs: [(String, WTBPValue)] = [
                ("badgeString", badgeRef),
                ("callForwardingEnabled", .bool(false)),
                ("crossfadeString", textRef),
                ("displayRawValue", .int(0)),
                ("displayValue", .int(clamped)),
                ("enabled", .bool(enabled)),
                ("isBootstrapCellular", .bool(false)),
                ("lowDataModeActive", .bool(false)),
                ("numberSharingState", .int(0)),
                ("rawValue", .int(clamped)),
                ("showsSOSWhenDisabled", .bool(false)),
                ("sosAvailable", .bool(false)),
                ("status", .int(5)),
                ("string", textRef),
                ("suffixString", .uid(0)),
                ("type", .int(clampedType)),
                ("wifiCallingEnabled", .bool(false)),
                ("$class", classUID("STStatusBarDataCellularEntry", cellularChain)),
            ]
            return add(.dict(pairs))
        }

        func addStringEntry(_ text: String) -> Int {
            let textIndex = add(.string(String(text.prefix(64))))
            let pairs: [(String, WTBPValue)] = [
                ("enabled", .bool(true)),
                ("stringValue", .uid(textIndex)),
                ("$class", classUID("STStatusBarDataStringEntry", stringChain)),
            ]
            return add(.dict(pairs))
        }

        // Unproven Hide Clock path: Facet string-entry shape,
        // enabled=false, stringValue $null.
        func addDisabledStringEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("enabled", .bool(false)),
                ("stringValue", .uid(0)),
                ("$class", classUID("STStatusBarDataStringEntry", stringChain)),
            ]
            return add(.dict(pairs))
        }

        // Facet addBattery; `enabled: false` is the unproven
        // Hide Battery path (capacity written as given).
        func addBattery(_ percent: Int, enabled: Bool = true) -> Int {
            let clamped = max(0, min(100, percent))
            let pairs: [(String, WTBPValue)] = [
                ("capacity", .int(clamped)),
                ("detailString", .uid(0)),
                ("enabled", .bool(enabled)),
                ("prominentlyShowsDetailString", .int(0)),
                ("saverModeActive", .int(0)),
                ("state", .int(0)),
                ("$class", classUID("STStatusBarDataBatteryEntry", batteryChain)),
            ]
            return add(.dict(pairs))
        }

        // Facet addWifi; `enabled: false` is the unproven
        // Hide WiFi path.
        func addWifi(_ bars: Int, enabled: Bool = true) -> Int {
            let clamped = max(0, min(3, bars))
            let pairs: [(String, WTBPValue)] = [
                ("displayRawValue", .int(0)),
                ("displayValue", .int(clamped)),
                ("enabled", .bool(enabled)),
                ("lowDataModeActive", .bool(false)),
                ("rawValue", .int(clamped)),
                ("status", .int(5)),
                ("string", .uid(0)),
                ("type", .int(0)),
                ("$class", classUID("STStatusBarDataWifiEntry", wifiChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("enabled", .bool(false)),
                ("$class", classUID("STStatusBarDataEntry", entryChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledBoolEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("boolValue", .bool(false)),
                ("enabled", .bool(false)),
                ("$class", classUID("STStatusBarDataBoolEntry", boolEntryChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledLocationEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("enabled", .bool(false)),
                ("type", .int(0)),
                ("$class", classUID("STStatusBarDataLocationEntry", locationChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledQuietModeEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("boolValue", .bool(false)),
                ("enabled", .bool(false)),
                ("focusName", .uid(0)),
                ("imageName", .uid(0)),
                ("$class", classUID("STStatusBarDataQuietModeEntry", quietModeChain)),
            ]
            return add(.dict(pairs))
        }

        func addDisabledBluetoothEntry() -> Int {
            let pairs: [(String, WTBPValue)] = [
                ("batteryEntry", .uid(0)),
                ("enabled", .bool(false)),
                ("state", .int(0)),
                ("$class", classUID("STStatusBarDataBluetoothEntry", bluetoothChain)),
            ]
            return add(.dict(pairs))
        }

        let hideAll = options.hideStatusBar
        let hideCellular = hideAll || options.hideCellular
        let hideWiFi = hideAll || options.hideWiFi
        let hideBattery = hideAll || options.hideBattery
        let hideClock = hideAll || options.hideClock

        // Cellular: Facet creates the entry for carrier or
        // bars; WorkTweaks also for badge / network alone.
        let hasPrimaryCellular = !hideCellular
            && ((options.carrierName.set && !options.carrierName.text.isEmpty)
                || options.signalBars.set
                || options.serviceBadge.set
                || options.dataNetworkType.set)
        if hideCellular {
            dataPairs.append(("cellularEntry",
                              .uid(addCellular(nil, badge: nil, bars: nil,
                                               type: 0, enabled: false))))
            dataPairs.append(("secondaryCellularEntry",
                              .uid(addCellular(nil, badge: nil, bars: nil,
                                               type: 0, enabled: false))))
        } else {
            if hasPrimaryCellular {
                let name = options.carrierName.set ? options.carrierName.text : nil
                let badge = options.serviceBadge.set ? options.serviceBadge.text : nil
                let bars = options.signalBars.set ? options.signalBars.value : nil
                let type = options.dataNetworkType.set
                    ? options.dataNetworkType.value : 10
                dataPairs.append(("cellularEntry",
                                  .uid(addCellular(name, badge: badge,
                                                   bars: bars, type: type))))
            }
            let hasSecondaryCellular =
                (options.secondaryCarrierName.set
                    && !options.secondaryCarrierName.text.isEmpty)
                || options.secondarySignalBars.set
                || options.secondaryServiceBadge.set
                || options.secondaryDataNetworkType.set
            if hasSecondaryCellular {
                let name = options.secondaryCarrierName.set
                    ? options.secondaryCarrierName.text : nil
                let badge = options.secondaryServiceBadge.set
                    ? options.secondaryServiceBadge.text : nil
                let bars = options.secondarySignalBars.set
                    ? options.secondarySignalBars.value : nil
                let type: Int
                if options.secondaryDataNetworkType.set {
                    type = options.secondaryDataNetworkType.value
                } else {
                    // Facet: secondary carries the network type
                    // only when there is no primary entry.
                    type = hasPrimaryCellular ? 0 : 10
                }
                dataPairs.append(("secondaryCellularEntry",
                                  .uid(addCellular(name, badge: badge,
                                                   bars: bars, type: type))))
            }
        }
        if hideClock {
            let entryIdx = addDisabledStringEntry()
            dataPairs.append(("timeEntry", .uid(entryIdx)))
            dataPairs.append(("shortTimeEntry", .uid(entryIdx)))
        } else if options.clockText.set && !options.clockText.text.isEmpty {
            let entryIdx = addStringEntry(options.clockText.text)
            dataPairs.append(("timeEntry", .uid(entryIdx)))
            dataPairs.append(("shortTimeEntry", .uid(entryIdx)))
        }
        if hideBattery {
            dataPairs.append(("mainBatteryEntry",
                              .uid(addBattery(0, enabled: false))))
        } else if options.batteryPercent.set {
            dataPairs.append(("mainBatteryEntry",
                              .uid(addBattery(options.batteryPercent.value))))
        }
        if hideWiFi {
            dataPairs.append(("wifiEntry",
                              .uid(addWifi(0, enabled: false))))
        } else if options.wifiBars.set {
            dataPairs.append(("wifiEntry",
                              .uid(addWifi(options.wifiBars.value))))
        }
        if hideAll || options.hideVPN {
            dataPairs.append(("vpnEntry", .uid(addDisabledEntry())))
        }
        if hideAll || options.hideLocation {
            dataPairs.append(("locationEntry", .uid(addDisabledLocationEntry())))
        }
        if hideAll || options.hideRotationLock {
            dataPairs.append(("rotationLockEntry", .uid(addDisabledEntry())))
        }
        if hideAll || options.hideAlarm {
            dataPairs.append(("alarmEntry", .uid(addDisabledEntry())))
        }
        if hideAll || options.hideSilentBell {
            dataPairs.append(("ringerSilenceEntry", .uid(addDisabledBoolEntry())))
        }
        if hideAll || options.hideFocus {
            dataPairs.append(("quietModeEntry", .uid(addDisabledQuietModeEntry())))
        }
        if hideAll || options.hideBluetooth {
            dataPairs.append(("bluetoothEntry", .uid(addDisabledBluetoothEntry())))
        }

        dataPairs.append(("$class", classUID("STStatusBarData", ["STStatusBarData", "NSObject"])))
        objects[dataIndex] = .dict(dataPairs)

        let setClass = classUID("NSSet", ["NSSet", "NSObject"])
        rootPairs.append(("suppressedBackgroundActivityIdentifiers",
                          .uid(add(.dict([
                            ("$class", setClass),
                            ("NS.objects", .array([])),
                          ])))))
        rootPairs.append(("$class", classUID(
            "_SBSystemStatusStatusBarOverridesArchiveRecord",
            ["_SBSystemStatusStatusBarOverridesArchiveRecord", "NSObject"])))
        objects[rootIndex] = .dict(rootPairs)

        let archive = WTBPValue.dict([
            ("$archiver", .string("NSKeyedArchiver")),
            ("$version", .int(100000)),
            ("$top", .dict([("root", .uid(rootIndex))])),
            ("$objects", .array(objects)),
        ])
        let encoded = WTBinaryPlist.encode(archive)
        return encoded.isEmpty ? nil : encoded
    }
}
