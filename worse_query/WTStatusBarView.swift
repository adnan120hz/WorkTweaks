import SwiftUI
import Combine

/// Status Bar menu — its own Sandbox menu, separate from Tweaks.
/// Status-bar CUSTOMIZATION via hotd0g (user order 2026-12-13:
/// support iOS 17 through 27.3 RC; correction the same morning:
/// "status bar nya bukan silent icon, beda ini" — the manual
/// silent-icon guide in Tweaks is a different thing and is not
/// part of this menu).
///
/// Live, no feature flag: carrier name / service badge / signal
/// bars / network label / hide icons / battery percentage,
/// applied by WTStatusBarHotd0g with the Facet backend
/// (huamidev; archive-only on iOS >= 27, classic below,
/// backup first, verify, rollback, Log per stage). Apply
/// auto-resprings; Remove deletes the override files and on
/// iOS >= 27 must be followed by an immediate reboot WITHOUT
/// respringing. The requirements card (iCloud Drive sync ON +
/// paid developer certificate + bundle ID == certificate App
/// ID + Siri entitlement) is always shown in this menu and
/// never blocks opening it. New copy is in
/// WTLangStatusBarID.swift (EN + ID).
struct WTStatusBarView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @State private var options = WTStatusBarOptions()
    @State private var busy = false
    @State private var status: String?
    @State private var batteryNote: String?
    @State private var message: String?
    @State private var loadedSavedOptions = false
    @State private var didPrefillFromDisk = false
    @State private var signingNote: String?
    @State private var showRebootAlert = false

    /// hotd0g range gate (iOS 17 – 27.3 RC). The launch gate
    /// already keeps the app off builds outside 17.0 beta 1 –
    /// 27.3 RC; this keeps the menu itself honest if that changes.
    private var inRange: Bool { SupportInfo.hotd0gStatusBarSupported }

    var body: some View {
        WTGlassPage {
            introCard
            requirementsCard
            if inRange {
                carrierCard
                networkCard
                signalCard
                hideIconsCard
                batteryCard
                clockCard
                applyCard
            }
        }
        .navigationTitle(wtLang.tr("Status Bar"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadSavedOptions()
            if inRange { refreshStatus() }
        }
        .onChange(of: options) { _, newValue in
            if loadedSavedOptions { saveOptions(newValue) }
        }
        .alert(wtLang.tr("Reboot now — do not respring"), isPresented: $showRebootAlert) {
            Button(wtLang.tr("OK"), role: .cancel) { }
        } message: {
            Text(wtLang.tr("Status Bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd."))
        }
    }

    // MARK: Saved fields (survive status refresh + relaunch)

    private func loadSavedOptions() {
        guard !loadedSavedOptions else { return }
        loadedSavedOptions = true
        let d = UserDefaults.standard
        func field(_ prefix: String) -> WTStatusBarField {
            WTStatusBarField(set: d.bool(forKey: "wt.statusbar.\(prefix).set"),
                             text: d.string(forKey: "wt.statusbar.\(prefix).text") ?? "",
                             value: d.integer(forKey: "wt.statusbar.\(prefix).value"))
        }
        var saved = WTStatusBarOptions()
        saved.carrierName = field("carrier")
        saved.secondaryCarrierName = field("carrier2")
        saved.serviceBadge = field("badge")
        saved.secondaryServiceBadge = field("badge2")
        saved.signalBars = field("bars")
        saved.secondarySignalBars = field("bars2")
        saved.dataNetworkType = field("network")
        saved.secondaryDataNetworkType = field("network2")
        saved.hideVPN = d.bool(forKey: "wt.statusbar.hideVPN")
        saved.hideLocation = d.bool(forKey: "wt.statusbar.hideLocation")
        saved.hideAlarm = d.bool(forKey: "wt.statusbar.hideAlarm")
        saved.hideRotationLock = d.bool(forKey: "wt.statusbar.hideRotationLock")
        saved.hideSilentBell = d.bool(forKey: "wt.statusbar.hideSilentBell")
        saved.hideFocus = d.bool(forKey: "wt.statusbar.hideFocus")
        saved.hideBluetooth = d.bool(forKey: "wt.statusbar.hideBluetooth")
        saved.hideWiFi = d.bool(forKey: "wt.statusbar.hideWiFi")
        saved.hideCellular = d.bool(forKey: "wt.statusbar.hideCellular")
        saved.hideBattery = d.bool(forKey: "wt.statusbar.hideBattery")
        saved.hideClock = d.bool(forKey: "wt.statusbar.hideClock")
        saved.hideStatusBar = d.bool(forKey: "wt.statusbar.hideStatusBar")
        saved.battery = WTStatusBarBattery(
            rawValue: d.string(forKey: "wt.statusbar.battery") ?? "") ?? .unchanged
        saved.batteryPercent = field("batteryPercent")
        saved.wifiBars = field("wifiBars")
        saved.clockText = field("clock")
        // Facet defaults for fields never saved (a saved-off
        // field reads value 0): bars 4, Wi-Fi bars 3, shown
        // battery 100, network type 10 (5G).
        if !saved.signalBars.set { saved.signalBars.value = 4 }
        if !saved.secondarySignalBars.set { saved.secondarySignalBars.value = 4 }
        if !saved.wifiBars.set { saved.wifiBars.value = 3 }
        if !saved.batteryPercent.set { saved.batteryPercent.value = 100 }
        if !saved.dataNetworkType.set { saved.dataNetworkType.value = 10 }
        if !saved.secondaryDataNetworkType.set { saved.secondaryDataNetworkType.value = 10 }
        options = saved
    }

    private func saveOptions(_ value: WTStatusBarOptions) {
        let d = UserDefaults.standard
        func save(_ prefix: String, _ field: WTStatusBarField) {
            d.set(field.set, forKey: "wt.statusbar.\(prefix).set")
            d.set(field.text, forKey: "wt.statusbar.\(prefix).text")
            d.set(field.value, forKey: "wt.statusbar.\(prefix).value")
        }
        save("carrier", value.carrierName)
        save("carrier2", value.secondaryCarrierName)
        save("badge", value.serviceBadge)
        save("badge2", value.secondaryServiceBadge)
        save("bars", value.signalBars)
        save("bars2", value.secondarySignalBars)
        save("network", value.dataNetworkType)
        save("network2", value.secondaryDataNetworkType)
        d.set(value.hideVPN, forKey: "wt.statusbar.hideVPN")
        d.set(value.hideLocation, forKey: "wt.statusbar.hideLocation")
        d.set(value.hideAlarm, forKey: "wt.statusbar.hideAlarm")
        d.set(value.hideRotationLock, forKey: "wt.statusbar.hideRotationLock")
        d.set(value.hideSilentBell, forKey: "wt.statusbar.hideSilentBell")
        d.set(value.hideFocus, forKey: "wt.statusbar.hideFocus")
        d.set(value.hideBluetooth, forKey: "wt.statusbar.hideBluetooth")
        d.set(value.hideWiFi, forKey: "wt.statusbar.hideWiFi")
        d.set(value.hideCellular, forKey: "wt.statusbar.hideCellular")
        d.set(value.hideBattery, forKey: "wt.statusbar.hideBattery")
        d.set(value.hideClock, forKey: "wt.statusbar.hideClock")
        d.set(value.hideStatusBar, forKey: "wt.statusbar.hideStatusBar")
        d.set(value.battery.rawValue, forKey: "wt.statusbar.battery")
        save("batteryPercent", value.batteryPercent)
        save("wifiBars", value.wifiBars)
        save("clock", value.clockText)
    }

    // MARK: Intro + status

    private var introCard: some View {
        WTSectionCard(header: wtLang.tr("Status Bar"), headerIcon: "antenna.radiowaves.left.and.right") {
            VStack(alignment: .leading, spacing: 10) {
                Text(wtLang.tr("Customize the Status Bar: carrier name, service badge, signal bars, network label, hidden icons, battery percentage and clock text."))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Supports iOS 17 to 27.3 RC via hotd0g. This is separate from the Tweaks menu. A backup of the originals is made first, and every write is verified. Apply resprings automatically to show the change."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !inRange {
                    Text(wtLang.tr("This iOS version is outside the hotd0g range (iOS 17 to 27.3 RC), so Status Bar customization is not available here."))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let status {
                    Divider()
                    Text(status)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let batteryNote {
                    Text(batteryNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Requirements (always shown, never blocks the menu)

    /// Facet conditions, shown in this menu itself (user
    /// order): iCloud Drive sync ON + paid developer
    /// certificate + bundle ID == certificate App ID + Siri
    /// entitlement. Honest split: bundle match, Siri
    /// entitlement and iCloud account presence are checked
    /// and shown below; the paid/free tier and the iCloud
    /// Drive sync toggle cannot be read by the app.
    private var requirementsCard: some View {
        WTSectionCard(header: wtLang.tr("Requirements"), headerIcon: "checklist") {
            VStack(alignment: .leading, spacing: 8) {
                Text(wtLang.tr("Status Bar needs: iCloud Drive sync turned ON (Settings > your name > iCloud > Drive), a paid developer certificate, the app bundle ID matching the certificate App ID, and the Siri entitlement. Without these, Apply may write the file but the status bar will not change."))
                    .font(.caption.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("This menu always opens. The check below shows what the app can verify; a paid certificate and the iCloud Drive sync switch cannot be read by the app, so check those yourself."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let signingNote {
                    Divider()
                    Text(signingNote)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Carrier name + service badge

    private var carrierCard: some View {
        WTSectionCard(header: wtLang.tr("Custom Carrier Name"), headerIcon: "textformat") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(wtLang.tr("Carrier name (Primary)"), isOn: $options.carrierName.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.carrierName.set {
                    TextField(wtLang.tr("Carrier name (max 64)"), text: $options.carrierName.text)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Toggle(wtLang.tr("Service badge (Primary)"), isOn: $options.serviceBadge.set)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                    if options.serviceBadge.set {
                        TextField(wtLang.tr("Service badge (max 8)"), text: $options.serviceBadge.text)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                    }
                }
                Toggle(wtLang.tr("Carrier name (Secondary)"), isOn: $options.secondaryCarrierName.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.secondaryCarrierName.set {
                    TextField(wtLang.tr("Secondary carrier name (max 64)"), text: $options.secondaryCarrierName.text)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Toggle(wtLang.tr("Service badge (Secondary)"), isOn: $options.secondaryServiceBadge.set)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                    if options.secondaryServiceBadge.set {
                        TextField(wtLang.tr("Secondary service badge (max 8)"), text: $options.secondaryServiceBadge.text)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                    }
                }
                Text(wtLang.tr("Dual SIM: primary is the line used for data, secondary is the other line."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Badge, signal bars and network label can also apply without a carrier name. A line with no bars or network choice uses the defaults: 4 bars and 5G."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Network type label

    private var networkCard: some View {
        WTSectionCard(header: wtLang.tr("Network Type Label"), headerIcon: "network") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(wtLang.tr("Network label (Primary)"), isOn: $options.dataNetworkType.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.dataNetworkType.set {
                    Picker(wtLang.tr("Network type"), selection: $options.dataNetworkType.value) {
                        ForEach(WTStatusBarNetworkType.options, id: \.value) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Toggle(wtLang.tr("Network label (Secondary)"), isOn: $options.secondaryDataNetworkType.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.secondaryDataNetworkType.set {
                    Picker(wtLang.tr("Secondary network type"), selection: $options.secondaryDataNetworkType.value) {
                        ForEach(WTStatusBarNetworkType.options, id: \.value) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Text(wtLang.tr("Forces the label shown (5G, 5G+, 5G UC, LTE, …). Limited — the label is display-only."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Signal bars

    private var signalCard: some View {
        WTSectionCard(header: wtLang.tr("Signal Bars"), headerIcon: "cellularbars") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(wtLang.tr("Signal bars (Primary)"), isOn: $options.signalBars.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.signalBars.set {
                    Stepper(wtLang.tr("Bars: %d", options.signalBars.value),
                            value: $options.signalBars.value, in: 0...4)
                }
                Toggle(wtLang.tr("Signal bars (Secondary)"), isOn: $options.secondarySignalBars.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.secondarySignalBars.set {
                    Stepper(wtLang.tr("Secondary bars: %d", options.secondarySignalBars.value),
                            value: $options.secondarySignalBars.value, in: 0...4)
                }
                Toggle(wtLang.tr("Wi-Fi bars"), isOn: $options.wifiBars.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.wifiBars.set {
                    Stepper(wtLang.tr("Wi-Fi bars: %d", options.wifiBars.value),
                            value: $options.wifiBars.value, in: 0...3)
                }
                Text(wtLang.tr("Sets how many bars are drawn. Static — it does not follow the real signal. Wi-Fi bars apply on iOS 27 and above."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Hide icons

    private var hideIconsCard: some View {
        WTSectionCard(header: wtLang.tr("Hide Status Bar Icons"), headerIcon: "eye.slash") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(wtLang.tr("Hide VPN icon"), isOn: $options.hideVPN)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Location icon"), isOn: $options.hideLocation)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Rotation Lock icon"), isOn: $options.hideRotationLock)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Alarm icon"), isOn: $options.hideAlarm)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Silent Bell icon"), isOn: $options.hideSilentBell)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Focus icon"), isOn: $options.hideFocus)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Bluetooth icon"), isOn: $options.hideBluetooth)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide WiFi icon"), isOn: $options.hideWiFi)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Cellular (signal + carrier)"), isOn: $options.hideCellular)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Battery icon"), isOn: $options.hideBattery)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Clock"), isOn: $options.hideClock)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Toggle(wtLang.tr("Hide Status Bar (all items)"), isOn: $options.hideStatusBar)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                Text(wtLang.tr("On iOS 27 and above, icons hide through disabled archive entries. Hide WiFi, Cellular, Battery and Clock use the same method but are not proven on a device yet. There is no whole-bar switch, so Hide Status Bar disables every known item. A hide wins over the same item's override."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(wtLang.tr("Below iOS 27 only WiFi, Cellular and Hide Status Bar apply, through the classic item overrides. Partial — some icons may still show."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Battery percentage

    private var batteryCard: some View {
        WTSectionCard(header: wtLang.tr("Battery"), headerIcon: "battery.100") {
            VStack(alignment: .leading, spacing: 12) {
                Picker(wtLang.tr("Battery Percentage"), selection: $options.battery) {
                    Text(wtLang.tr("Don't change")).tag(WTStatusBarBattery.unchanged)
                    Text(wtLang.tr("Show")).tag(WTStatusBarBattery.show)
                    Text(wtLang.tr("Hide")).tag(WTStatusBarBattery.hide)
                }
                .pickerStyle(.segmented)
                Toggle(wtLang.tr("Shown battery percentage"), isOn: $options.batteryPercent.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.batteryPercent.set {
                    Stepper(wtLang.tr("Battery value: %d", options.batteryPercent.value),
                            value: $options.batteryPercent.value, in: 0...100)
                }
                Text(wtLang.tr("Show/Hide sets SBShowBatteryPercentage in com.apple.springboard.plist. The shown value replaces the battery percentage on iOS 27 and above. Static — it does not follow the real battery."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Clock text (archive iOS >= 27, classic below)

    private var clockCard: some View {
        WTSectionCard(header: wtLang.tr("Clock Text"), headerIcon: "clock") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(wtLang.tr("Custom clock text"), isOn: $options.clockText.set)
                    .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                if options.clockText.set {
                    TextField(wtLang.tr("Clock text (max 64)"), text: $options.clockText.text)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                }
                Text(wtLang.tr("Replaces the status bar clock with your text or emoji. On iOS 27 and above it is written to the archive; below iOS 27 to the classic file. Hide Clock wins over this text."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Apply / Remove

    private var applyCard: some View {
        WTSectionCard(header: wtLang.tr("Apply"), headerIcon: "checkmark.circle") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        SoundEffects.playTap()
                        runApply()
                    } label: {
                        Label(busy ? wtLang.tr("Applying…") : wtLang.tr("Apply Status Bar"),
                              systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || !options.hasAny)
                    Button {
                        SoundEffects.playTap()
                        runRemove()
                    } label: {
                        Label(wtLang.tr("Remove Status Bar"), systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    Button {
                        SoundEffects.playTap()
                        RespringCenter.shared.trigger()
                    } label: {
                        Label(wtLang.tr("Respring"), systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    if busy {
                        ProgressView()
                    }
                }
                Text(wtLang.tr("Apply resprings automatically. Remove deletes the override files — on iOS 27 and above, reboot immediately after Remove and do not respring, or the old override comes back. If the hotd0g token is not read-write, Apply refuses and says so in the Log instead of claiming success."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Localized signing check lines for the requirements
    /// card. nil states are shown as unknown, never guessed.
    private func signingSummaryText(_ signing: WTStatusBarHotd0g.SigningStatus) -> String {
        func state(_ value: Bool?) -> String {
            switch value {
            case .some(true): return wtLang.tr("yes")
            case .some(false): return wtLang.tr("no")
            case .none: return wtLang.tr("unknown")
            }
        }
        var lines = [
            wtLang.tr("Bundle ID matches certificate: %@", state(signing.bundleMatchesCertificate)),
            wtLang.tr("Siri entitlement: %@", state(signing.siriEntitlement)),
            wtLang.tr("iCloud account signed in: %@", state(signing.iCloudAccountPresent)),
        ]
        if !signing.bundleID.isEmpty {
            lines.append(wtLang.tr("Bundle ID: %@", signing.bundleID))
        }
        if let appID = signing.applicationIdentifier {
            lines.append(wtLang.tr("Certificate App ID: %@", appID))
        }
        return lines.joined(separator: "\n")
    }

    private func refreshStatus() {
        Console.logLineSync("[hotd0g-statusbar] status check started")
        status = wtLang.tr("Checking status…")
        WTStatusBarHotd0g.currentStatus { result in
            signingNote = signingSummaryText(result.signing)
            guard let present = result.overridesPresent else {
                status = wtLang.tr("Status Bar: unknown")
                message = result.detail
                batteryNote = result.batteryDetail.isEmpty ? nil : result.batteryDetail
                return
            }
            var parts = [present
                ? wtLang.tr("Overrides: present")
                : wtLang.tr("Overrides: none")]
            if let carrier = result.archiveCarrier, !carrier.isEmpty {
                parts.append(wtLang.tr("Carrier in archive: %@", carrier))
            }
            if let battery = result.batteryPercentage {
                parts.append(battery
                    ? wtLang.tr("Battery percentage: on")
                    : wtLang.tr("Battery percentage: off"))
            }
            if let clock = result.clockText, !clock.isEmpty {
                parts.append(wtLang.tr("Clock: %@", clock))
            }
            if !result.classicHiddenItems.isEmpty {
                parts.append(wtLang.tr("Hidden items: %d", result.classicHiddenItems.count))
            }
            status = parts.joined(separator: " • ")
            batteryNote = result.batteryDetail.isEmpty ? nil : result.batteryDetail
            prefillFromDisk(result)
        }
    }

    /// Reflect disk state into the fields once per menu open:
    /// a fresh signed install has no saved fields, so an
    /// archive carrier on disk ("Asnad") showed with every
    /// toggle off and looked broken. Only fields present on
    /// disk are filled; saved selections stay otherwise.
    /// Runs once so Apply-refresh never overwrites edits.
    private func prefillFromDisk(_ result: WTStatusBarHotd0g.Status) {
        guard !didPrefillFromDisk else { return }
        didPrefillFromDisk = true
        var filled = options
        if let carrier = result.diskCarrier {
            filled.carrierName = WTStatusBarField(set: true, text: carrier, value: 0)
        }
        if let carrier = result.diskSecondaryCarrier {
            filled.secondaryCarrierName = WTStatusBarField(set: true, text: carrier, value: 0)
        }
        if let badge = result.diskBadge {
            filled.serviceBadge = WTStatusBarField(set: true, text: badge, value: 0)
        }
        if let badge = result.diskSecondaryBadge {
            filled.secondaryServiceBadge = WTStatusBarField(set: true, text: badge, value: 0)
        }
        if let bars = result.diskBars {
            filled.signalBars = WTStatusBarField(set: true, text: "", value: bars)
        }
        if let bars = result.diskSecondaryBars {
            filled.secondarySignalBars = WTStatusBarField(set: true, text: "", value: bars)
        }
        if result.diskNetworkType != 0 {
            filled.dataNetworkType = WTStatusBarField(set: true, text: "", value: result.diskNetworkType)
        }
        if result.diskSecondaryNetworkType != 0 {
            filled.secondaryDataNetworkType = WTStatusBarField(set: true, text: "", value: result.diskSecondaryNetworkType)
        }
        // Facet archives carry an empty suppressed set and
        // disabled entries are not decoded for prefill; saved
        // toggle selections are the hide state on iOS >= 27.
        if let clock = result.clockText, !clock.isEmpty {
            filled.clockText = WTStatusBarField(set: true, text: clock, value: 0)
        }
        if !result.usesArchive {
            if WTStatusBarHotd0g.wifiItems.isSubset(of: result.classicHiddenItems) {
                filled.hideWiFi = true
            }
            if WTStatusBarHotd0g.cellularItems.isSubset(of: result.classicHiddenItems) {
                filled.hideCellular = true
            }
            if WTStatusBarHotd0g.allKnownItems.isSubset(of: result.classicHiddenItems) {
                filled.hideStatusBar = true
            }
        }
        if filled != options {
            print("[hotd0g-statusbar] UI prefilled from disk carrier=\(String(describing: result.diskCarrier)) clock=\(String(describing: result.clockText)) hidden=\(result.classicHiddenItems.sorted())")
            options = filled
        }
    }

    /// Auto-respring after a successful Apply (user order
    /// 2026-12-13 "pas apply langsung respring" — no choice
    /// dialog). Remove on iOS >= 27 never reaches here: it
    /// requires an immediate reboot without respringing
    /// (Facet). result.ok is true when the archive/classic write
    /// succeeded, including partial notes (e.g. battery skipped);
    /// hard failures return ok=false and never reach here. Short
    /// delay so the success message shows and the Log flushes.
    private func autoRespring(after result: WTStatusBarHotd0g.Result) {
        guard result.ok else { return }
        message = result.message + " " + wtLang.tr("Respringing…")
        Console.logLineSync("[hotd0g-statusbar] auto-respring after success: \(result.message)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            // Synchronous flush + fsync before the process
            // dies, so the Apply stages survive in the log
            // file and reappear after relaunch.
            Console.flushLogFileSync()
            RespringCenter.shared.trigger()
        }
    }

    private func runApply() {
        // First line on disk immediately on tap, before any
        // background work, so a Log copied at any point proves
        // Apply was actually pressed in this session.
        Console.logLineSync("[hotd0g-statusbar] apply tapped carrier=\(String(describing: options.carrierName.set ? options.carrierName.text : nil)) clock=\(String(describing: options.clockText.set ? options.clockText.text : nil)) hideWiFi=\(options.hideWiFi) hideCellular=\(options.hideCellular) hideStatusBar=\(options.hideStatusBar)")
        busy = true
        message = nil
        WTStatusBarHotd0g.apply(options) { result in
            busy = false
            message = result.message
            Console.logLineSync("[hotd0g-statusbar] apply finished ok=\(result.ok): \(result.message)")
            if result.ok {
                autoRespring(after: result)
            }
        }
    }

    private func runRemove() {
        Console.logLineSync("[hotd0g-statusbar] remove tapped")
        busy = true
        message = nil
        WTStatusBarHotd0g.removeAll { result in
            busy = false
            message = result.message
            Console.logLineSync("[hotd0g-statusbar] remove finished ok=\(result.ok) requiresReboot=\(result.requiresReboot): \(result.message)")
            if result.ok && result.requiresReboot {
                // iOS >= 27 (Facet): reboot immediately, do
                // NOT respring - respringing writes the old
                // override back from systemstatusd.
                showRebootAlert = true
            } else if result.ok {
                autoRespring(after: result)
            }
        }
    }
}
