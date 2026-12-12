// WSDaemonKeys.swift — WorkTweaks
//
// The daemon file (`com.apple.xpc.launchd/disabled.plist`) the
// reference engine writes, verbatim from its
// `DaemonGroups.allowedKeys` — 104 keys, same set, verified
// byte-for-byte against the reference source (GoldenNugget-mobile,
// `Nugget/Core/TweakCatalogDaemons.swift:536`). The six stock
// daemon keys (`magicswitchd.companion`, `otpaird`, `dhcp6d`,
// `bootpd`, `ftp-proxy-embedded`, `relevanced`) are NOT in this
// list — the reference's compile dict does not contain them
// either, so this port does not add them.

import Foundation

/// The daemon groups the reference engine writes into
/// `disabled.plist`, and the whole-file dict it writes them as.
enum WSDaemonKeys {
    static let allowedKeys: [String] = [
        "com.apple.DuetHeuristic-BM", "com.apple.DuetHeuristic-BM.Baseband", "com.apple.DumpBasebandCrash", "com.apple.DumpPanic",
        "com.apple.MobileInternetSharing", "com.apple.OTACrashCopier", "com.apple.OTATaskingAgent", "com.apple.ProxiedCrashCopier",
        "com.apple.ProxiedCrashCopier.ProxyingDevice", "com.apple.ReportCrash", "com.apple.ReportCrash.Jetsam", "com.apple.ReportMemoryException",
        "com.apple.ReportSystemMemory", "com.apple.StatisticalDiagnosticService", "com.apple.UsageTrackingAgent", "com.apple.adprivacyd",
        "com.apple.adservicesd", "com.apple.airplay", "com.apple.analyticsd", "com.apple.analyticsd.admin",
        "com.apple.analyticsd.events", "com.apple.aslmanager", "com.apple.assistant_service", "com.apple.assistantd",
        "com.apple.assistivetouchd", "com.apple.atc.atwakeup", "com.apple.audioanalyticsd", "com.apple.coreduetd",
        "com.apple.corespotlightservice", "com.apple.coresymbolicationd", "com.apple.crash_mover", "com.apple.crashreportcopymobile",
        "com.apple.diagnosticd", "com.apple.diagnosticextensionsd", "com.apple.diagnosticservicesd", "com.apple.diagnosticspushd",
        "com.apple.duetexpertd", "com.apple.ecosystemanalyticsd", "com.apple.familycircled", "com.apple.familynotificationd",
        "com.apple.feedbackd", "com.apple.followupd", "com.apple.gamed", "com.apple.gamekitservice",
        "com.apple.geod", "com.apple.hangreporter", "com.apple.hangtracerd", "com.apple.healthd",
        "com.apple.insightd", "com.apple.itunescloudd", "com.apple.locationd", "com.apple.logd",
        "com.apple.logd.admin", "com.apple.logd.events", "com.apple.logd.watchdog", "com.apple.logd_helper",
        "com.apple.logd_reporter", "com.apple.logd_reporter.report_statistics", "com.apple.mediaremoted", "com.apple.metricsd",
        "com.apple.mobile.NRDUpdated", "com.apple.mobile.softwareupdated", "com.apple.mocksynclocationd", "com.apple.newsd",
        "com.apple.parsecd", "com.apple.passd", "com.apple.pluginkit.pkreporter", "com.apple.printd",
        "com.apple.promotedcontentd", "com.apple.racoon", "com.apple.reminderd", "com.apple.rtcreportingd",
        "com.apple.searchd", "com.apple.settings-statsd", "com.apple.shazamd", "com.apple.sidecarcore",
        "com.apple.signpost.signpost_reporter", "com.apple.sociald", "com.apple.softwareupdateservicesd", "com.apple.speechrecognition",
        "com.apple.spindump", "com.apple.spotlight.IndexAgent", "com.apple.spotlightknowledged", "com.apple.spotlightknowledged.updater",
        "com.apple.symptomsd", "com.apple.symptomsd-app", "com.apple.symptomsd-diag", "com.apple.sysdiagnose",
        "com.apple.sysdiagnose.darwinos", "com.apple.sysdiagnose_helper", "com.apple.syslogd", "com.apple.system.logger",
        "com.apple.tailspind", "com.apple.thermalmonitord", "com.apple.tipsd", "com.apple.triald",
        "com.apple.videosubscriptionsd", "com.apple.voiced", "com.apple.wapic", "com.apple.webbookmarksd",
        "com.apple.wifi.wapic", "com.apple.wifianalyticsd", "com.apple.wifilogd", "com.apple.wirelessdiagnostics",
    ]

    /// The thermal daemon group: one label.
    static let thermal = "com.apple.thermalmonitord"

    /// The OTA daemon group ("Disable OTA Update Services"): four
    /// labels, verbatim from the reference engine.
    static let ota = [
        "com.apple.mobile.softwareupdated",
        "com.apple.OTATaskingAgent",
        "com.apple.softwareupdateservicesd",
        "com.apple.mobile.NRDUpdated",
    ]

    // MARK: Daemons feature (v9.0, battery saving)
    //
    // Two per-daemon toggle lists. Only 14 of the 34 labels are
    // inside `allowedKeys` above (A: duetexpertd,
    // spotlightknowledged, spotlightknowledged.updater, newsd,
    // gamed; B: analyticsd, diagnosticd, feedbackd, tipsd,
    // triald, audioanalyticsd, wifianalyticsd,
    // UsageTrackingAgent, hangreporter). The other 20 are new
    // keys (`extraLabels` below) merged into the written dict,
    // which therefore grows from 104 to 124 keys. `allowedKeys`
    // itself stays verbatim.

    /// Category A — biggest battery saving (6 only, user order
    /// 2026-12-12: paid daemons reduced to the six with the
    /// largest saving potential — photo/media ML analysis,
    /// Apple Intelligence tasks, knowledge construction, Duet
    /// prediction, Spotlight knowledge indexing).
    /// Subscriber-only in the menu (Plus/Pro); no free use.
    static let biggerSaving = [
        "com.apple.photoanalysisd",
        "com.apple.mediaanalysisd",
        "com.apple.intelligencetasksd",
        "com.apple.knowledgeconstructiond",
        "com.apple.duetexpertd",
        "com.apple.spotlightknowledged",
    ]

    /// Category B — safe, small saving (28: the original 15
    /// plus the 13 moved out of the paid category 2026-12-12).
    /// Free 1 apply, then Plus +3 (4 total), Pro unlimited —
    /// the Disable Thermal quota shape
    /// (ThermalDIFreeUse.Action.daemons).
    static let safeSmallSaving = [
        "com.apple.photosface",
        "com.apple.suggestd",
        "com.apple.proactiveeventtrackerd",
        "com.apple.spotlightknowledged.updater",
        "com.apple.siriknowledged",
        "com.apple.ospredictiond",
        "com.apple.weatherd",
        "com.apple.newsd",
        "com.apple.backgroundassets.user",
        "com.apple.languageassetd",
        "com.apple.peopled",
        "com.apple.watchlistd",
        "com.apple.gamed",
        "com.apple.analyticsd",
        "com.apple.analyticsagent",
        "com.apple.diagnosticd",
        "com.apple.feedbackd",
        "com.apple.tipsd",
        "com.apple.triald",
        "com.apple.metrickitd",
        "com.apple.audioanalyticsd",
        "com.apple.geoanalyticsd",
        "com.apple.wifianalyticsd",
        "com.apple.inputanalyticsd",
        "com.apple.UsageTrackingAgent",
        "com.apple.PerformanceTrace.ptpassivecollectiond",
        "com.apple.enhancedloggingd",
        "com.apple.hangreporter",
    ]

    /// The 20 Daemons labels that are NOT in `allowedKeys`.
    /// Written into the dict alongside the 104, `false` unless
    /// their toggle is on — the same explicit-false rule as the
    /// allowed keys, so switching a daemon off and applying
    /// anything clears its previous override.
    static let extraLabels = [
        "com.apple.photoanalysisd",
        "com.apple.mediaanalysisd",
        "com.apple.photosface",
        "com.apple.intelligencetasksd",
        "com.apple.knowledgeconstructiond",
        "com.apple.suggestd",
        "com.apple.proactiveeventtrackerd",
        "com.apple.siriknowledged",
        "com.apple.ospredictiond",
        "com.apple.weatherd",
        "com.apple.backgroundassets.user",
        "com.apple.languageassetd",
        "com.apple.peopled",
        "com.apple.watchlistd",
        "com.apple.analyticsagent",
        "com.apple.metrickitd",
        "com.apple.geoanalyticsd",
        "com.apple.inputanalyticsd",
        "com.apple.PerformanceTrace.ptpassivecollectiond",
        "com.apple.enhancedloggingd",
    ]
}

/// The daemon selections this app has applied, remembered locally.
///
/// The reference engine compiles ALL selected tweaks into one
/// `disabled.plist` in a single run; this app applies one feature
/// per run, so the last-applied daemon selections are remembered
/// here (UserDefaults — never read from the device) and merged
/// into every daemon-file write. Without this, applying Disable
/// OTA would silently re-enable thermal, and vice versa: every
/// write replaces the whole file. Updated only after a successful
/// Apply — the engine owns that call, in `apply()`.
///
/// The keys are written as literals at each call site, not via a
/// shared constant: the audit (2026-12-11) found the shared
/// `otaKey` constant's literal missing from the shipped binary
/// while the thermal key's literal was present, so the literal
/// must be visible at every use.
enum WSDaemonState {
    static var thermalOn: Bool {
        get { UserDefaults.standard.bool(forKey: "wt.daemonThermalOn") }
        set { UserDefaults.standard.set(newValue, forKey: "wt.daemonThermalOn") }
    }

    static var otaOn: Bool {
        get { UserDefaults.standard.bool(forKey: "wt.daemonOTAOn") }
        set { UserDefaults.standard.set(newValue, forKey: "wt.daemonOTAOn") }
    }

    /// The Daemons feature's remembered selection: the labels
    /// currently switched on (disabled on the device). Only
    /// labels the user was entitled to apply are ever stored
    /// here — the bigger-saving toggles are locked whenever
    /// their quota cannot be used, so a free user's selection
    /// can never gain a subscriber-only label, and this merge
    /// can never write one for them.
    static var daemonsDisabled: Set<String> {
        get {
            Set(UserDefaults.standard.stringArray(forKey: "wt.daemonsDisabled") ?? [])
        }
        set {
            UserDefaults.standard.set(Array(newValue).sorted(), forKey: "wt.daemonsDisabled")
        }
    }

    /// The whole `disabled.plist` dict: every allowed key and
    /// every Daemons extra label `false` (124 keys), then the
    /// enabled groups and the selected daemons `true`.
    /// "Write explicit false values too: omitting the last
    /// switched-off group would leave the previous disabled
    /// override on the device."
    static func disabledPlist(thermal: Bool, ota: Bool, daemons: Set<String>) -> [String: Any] {
        var dict: [String: Any] = Dictionary(
            uniqueKeysWithValues: (WSDaemonKeys.allowedKeys + WSDaemonKeys.extraLabels).map { ($0, false) })
        if thermal { dict[WSDaemonKeys.thermal] = true }
        if ota {
            for label in WSDaemonKeys.ota { dict[label] = true }
        }
        for label in daemons { dict[label] = true }
        return dict
    }
}
