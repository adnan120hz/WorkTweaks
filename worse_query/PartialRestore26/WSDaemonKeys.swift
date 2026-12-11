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

    /// The whole `disabled.plist` dict the reference engine writes:
    /// every allowed key `false`, then the enabled groups `true`.
    /// "Write explicit false values too: omitting the last
    /// switched-off group would leave the previous disabled
    /// override on the device."
    static func disabledPlist(thermal: Bool, ota: Bool) -> [String: Any] {
        var dict: [String: Any] = Dictionary(
            uniqueKeysWithValues: WSDaemonKeys.allowedKeys.map { ($0, false) })
        if thermal { dict[WSDaemonKeys.thermal] = true }
        if ota {
            for label in WSDaemonKeys.ota { dict[label] = true }
        }
        return dict
    }
}
