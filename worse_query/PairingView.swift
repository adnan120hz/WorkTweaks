import SwiftUI
import UniformTypeIdentifiers
import Darwin

// MARK: - Get Pairing File (v6.1)
//
// Lives in Sandbox → Utilities, below Cache Data Cleaner.
// The pairing file is the transport Airlift needs to reach
// the device.
//
// Status is a dot: green = ready, gray = not ready.
//   Get Pairing File — green when a pairing file is saved in
//     the app. Two ways to get one: on-device (iOS 27) via
//     Pair This iPhone, which shows a 6-digit PIN approved in
//     Settings › Privacy & Security › Developer Mode › Pair
//     with WorkTweaks; or Import Pairing File, a manual .plist
//     import from the computer. Gray when none.
//
// Fix round 10, item 1: the built-in VPN menu is deleted —
// it needed a paid Apple Developer account. This page is
// pairing ONLY. The VPN tunnel comes from the user's own VPN
// app (e.g. Local Dev VPN). The photo backup/restore does
// NOT need either of these — it is local only.

/// Where the pairing file lives (Documents, both canonical copies).
/// The canonical name is worktweaks_pairing.plist; the old
/// aircard_pairing.plist is still recognised once and migrated to the
/// new name so an existing pairing is never lost by the rename.
/// Non-isolated members: pure FileManager reads/writes, no MainActor
/// state. The transport calls these from its actor. The legacy
/// migration is idempotent (atomic writes, same content) if two
/// callers run it at once.
enum PairingStore {
    nonisolated static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    nonisolated static var primaryURL: URL {
        documentsURL.appendingPathComponent("worktweaks_pairing.plist")
    }

    nonisolated static var secondaryURL: URL {
        documentsURL.appendingPathComponent("airlift_pairing.plist")
    }

    nonisolated static var legacyURL: URL {
        documentsURL.appendingPathComponent("aircard_pairing.plist")
    }

    /// Moves a legacy aircard_pairing.plist to the WorkTweaks name once.
    nonisolated static func migrateLegacyPairingFile() {
        guard !FileManager.default.fileExists(atPath: primaryURL.path),
              FileManager.default.fileExists(atPath: legacyURL.path) else { return }
        if let data = try? Data(contentsOf: legacyURL), !data.isEmpty {
            try? data.write(to: primaryURL, options: .atomic)
            try? data.write(to: secondaryURL, options: .atomic)
            try? FileManager.default.removeItem(at: legacyURL)
        }
    }

    /// True when a pairing file is saved in the app.
    nonisolated static var hasPairingFile: Bool {
        migrateLegacyPairingFile()
        return FileManager.default.fileExists(atPath: primaryURL.path)
            || FileManager.default.fileExists(atPath: secondaryURL.path)
    }

    /// The saved pairing file's name, if any.
    nonisolated static var savedFileName: String? {
        migrateLegacyPairingFile()
        if FileManager.default.fileExists(atPath: primaryURL.path) {
            return primaryURL.lastPathComponent
        }
        if FileManager.default.fileExists(atPath: secondaryURL.path) {
            return secondaryURL.lastPathComponent
        }
        return nil
    }

    /// Saves an imported pairing file as both canonical copies.
    /// Returns true on success.
    nonisolated static func savePairingFile(from url: URL) -> Bool {
        guard url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            let data = try Data(contentsOf: url)
            try data.write(to: primaryURL, options: .atomic)
            try data.write(to: secondaryURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Removes the saved pairing file(s).
    nonisolated static func removePairingFile() {
        try? FileManager.default.removeItem(at: primaryURL)
        try? FileManager.default.removeItem(at: secondaryURL)
        try? FileManager.default.removeItem(at: legacyURL)
        // The strengthened legacy record goes with the rest: a
        // stale legacy record must never outlive the pairing it
        // was minted from.
        try? FileManager.default.removeItem(atPath: PairingStrengthener.legacyPairingFilePath)
    }
}

/// The VPN tunnel detection via the network interfaces
/// (external VPN app, e.g. Local Dev VPN). The tunnel is a
/// utun interface on 10.7.x.x (gateway 10.7.0.1).
enum VPNTunnelStatus {
    /// The utun interface addresses (e.g. 10.7.0.x), if any.
    /// Non-isolated: pure getifaddrs read, called from the transport.
    nonisolated static var tunnelAddresses: [String] {
        var addresses: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & Int32(IFF_UP)) != 0
            let name = String(cString: current.pointee.ifa_name)
            if isUp, name.hasPrefix("utun"), let addr = current.pointee.ifa_addr {
                if addr.pointee.sa_family == UInt8(AF_INET) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                                   &hostname, socklen_t(hostname.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostname)
                        if ip.hasPrefix("10.7.") { addresses.append(ip) }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return addresses
    }

    /// True when the VPN tunnel (external VPN app) is up.
    nonisolated static var isTunnelUp: Bool { !tunnelAddresses.isEmpty }
}

// MARK: - The page

struct PairingView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @StateObject private var pairing = PairingController.shared
    @State private var statusMessage: String?
    @State private var showPairingImporter = false
    @State private var hasPairing = PairingStore.hasPairingFile
    @State private var recordKind: RecordKind = .none
    @State private var isStrengthening = false
    @State private var tunnelUp = VPNTunnelStatus.isTunnelUp

    /// What the effective pairing record is: a legacy record
    /// carries the certificates a restore's TLS session needs;
    /// a RemotePairing record carries keys only.
    private enum RecordKind {
        case none, remotePairing, legacy
    }

    var body: some View {
        WTGlassPage {
            introCard
                // Fix round 9, item 7: the top part drops in
                // with the menu-switch gravity motion (see
                // WTMotion.swift) — the top only, never the
                // whole page, never the scroll.
                .wtMenuTopDropIn()
            pairingCard
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
            }
            Color.clear.frame(height: 60)
        }
        // Pairing status card animates instead of
        // snapping (v8.0 menu motion).
        .animation(.wtMenu, value: hasPairing)
        .animation(.wtMenu, value: statusMessage != nil)
        .navigationTitle(wtLang.tr("Get Pairing File"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .fileImporter(
            isPresented: $showPairingImporter,
            allowedContentTypes: [.propertyList],
            allowsMultipleSelection: false
        ) { result in
            importPairingFile(result: result)
        }
    }

    /// Starts the on-device pairing (iOS 27): shows a 6-digit PIN
    /// to approve in Settings › Developer Mode › Pair with WorkTweaks.
    private func startPairing() {
        SoundEffects.playTap()
        statusMessage = nil
        Task {
            do {
                _ = try await pairing.startAndWait()
                statusMessage = wtLang.tr("Pairing file saved to the app.")
            } catch is CancellationError {
                statusMessage = wtLang.tr("Pairing cancelled.")
            } catch {
                statusMessage = error.localizedDescription
            }
            refresh()
        }
    }

    private func refresh() {
        hasPairing = PairingStore.hasPairingFile
        tunnelUp = VPNTunnelStatus.isTunnelUp
        if PairingStrengthener.hasLegacyPairingFile, WTPairingIdentity.loadLegacy() != nil {
            recordKind = .legacy
        } else if hasPairing, let identity = WTPairingIdentity.load(), identity.isRemotePairing {
            recordKind = .remotePairing
        } else if hasPairing {
            recordKind = .legacy
        } else {
            recordKind = .none
        }
    }

    /// Mint a legacy pairing record (with certificates) from the
    /// current RemotePairing record. Blocks in Rust for up to ~180s
    /// while the user answers the trust dialog — runs off the main
    /// thread, like the restore runners.
    private func strengthenPairing() {
        SoundEffects.playTap()
        guard !isStrengthening else { return }
        isStrengthening = true
        statusMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = PairingStrengthener.strengthen()
            Task { @MainActor in
                isStrengthening = false
                switch result {
                case .success(let strengthened):
                    statusMessage = wtLang.tr(
                        "Legacy pairing saved — certificates ready for restore. (Escrow bag: %@, session validated: %@)",
                        strengthened.hasEscrowBag ? "yes" : "no",
                        strengthened.sessionValidated ? "yes" : "no")
                case .failure(let error):
                    switch error {
                    case .message(let message): statusMessage = message
                    }
                }
                refresh()
            }
        }
    }

    /// Imports a pairing file (.plist) picked by the user:
    /// validates that it parses as a plist dictionary, then
    /// saves it via PairingStore (both canonical copies).
    private func importPairingFile(result: Result<[URL], Error>) {
        SoundEffects.playTap()
        statusMessage = nil
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result {
                statusMessage = error.localizedDescription
            }
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            statusMessage = wtLang.tr("Could not access that file.")
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = try? Data(contentsOf: url) else {
            statusMessage = wtLang.tr("Could not read that file.")
            return
        }
        var format = PropertyListSerialization.PropertyListFormat.xml
        let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)
        guard plist is [String: Any] else {
            statusMessage = wtLang.tr("That file is not a pairing file.")
            return
        }
        if PairingStore.savePairingFile(from: url) {
            statusMessage = wtLang.tr("Pairing file imported.")
        } else {
            statusMessage = wtLang.tr("Could not save that pairing file.")
        }
        refresh()
    }

    // MARK: Intro

    private var introCard: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(wtLang.tr("Get Pairing File"))
                    .font(.headline)
                Text(wtLang.tr("The pairing file is the transport Airlift uses to reach the device. Green = ready, gray = not ready. The VPN tunnel comes from your VPN app (e.g. Local Dev VPN)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: Get Pairing File (on-device, iOS 27)

    private var pairingCard: some View {
        WTSectionCard(header: wtLang.tr("Get Pairing File")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    statusDot(isReady: hasPairing)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wtLang.tr("Pairing file"))
                            .font(.subheadline.weight(.semibold))
                        Text(hasPairing
                             ? wtLang.tr("Saved: %@", PairingStore.savedFileName ?? "pairing file")
                             : wtLang.tr("No pairing file saved yet."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                // Record type: the user can see what he has — a
                // legacy record carries the certificates a
                // restore's TLS session needs; RemotePairing
                // (keys only) does not, and needs strengthening.
                HStack(spacing: 10) {
                    statusDot(isReady: recordKind == .legacy)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wtLang.tr("Pairing type"))
                            .font(.subheadline.weight(.semibold))
                        Text(recordKindText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if pairing.running {
                    Text(pairing.pairingStatus)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let pin = pairing.pairingPIN {
                        Text(pin)
                            .font(.system(.largeTitle, design: .monospaced).bold())
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 4)
                        Text(wtLang.tr("Enter this PIN in Settings › Privacy & Security › Developer Mode › Pair with WorkTweaks."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(wtLang.tr("Cancel Pairing")) {
                        SoundEffects.playTap()
                        pairing.softCancel()
                        refresh()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button(wtLang.tr("Pair This iPhone")) {
                        startPairing()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pairing.running)
                    Button(wtLang.tr("Import Pairing File")) {
                        SoundEffects.playTap()
                        showPairingImporter = true
                    }
                    .buttonStyle(.bordered)
                    // iOS 27 fix: the in-app pair produces a
                    // RemotePairing record (keys only, no
                    // certificates), so a restore's TLS session
                    // cannot start. Strengthening mints a legacy
                    // record with certificates on this iPhone.
                    if recordKind == .remotePairing {
                        if isStrengthening {
                            Text(wtLang.tr("Minting legacy pairing… If your iPhone asks, tap Trust."))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Button(wtLang.tr("Strengthen Pairing")) {
                                strengthenPairing()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!tunnelUp)
                            if tunnelUp {
                                Text(wtLang.tr("Mints a legacy pairing record with certificates on this iPhone, so restores can open their TLS session. Your iPhone may ask you to tap Trust."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(wtLang.tr("Connect your VPN app first — strengthening needs the tunnel."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if hasPairing {
                        Button(wtLang.tr("Remove Pairing File"), role: .destructive) {
                            SoundEffects.playTap()
                            PairingStore.removePairingFile()
                            PairingController.deleteStoredPairingCredentials()
                            statusMessage = wtLang.tr("Pairing file removed.")
                            refresh()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                Text(wtLang.tr("Two ways to get a pairing file: Pair This iPhone (iOS 27 only) shows a 6-digit PIN — approve it in Settings › Privacy & Security › Developer Mode › Pair with WorkTweaks. Or import a pairing file (.plist) from your computer manually. The pairing file is saved in the app."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private var recordKindText: String {
        switch recordKind {
        case .legacy:
            return wtLang.tr("Legacy — has certificates for restore.")
        case .remotePairing:
            return wtLang.tr("RemotePairing — keys only, no certificates for restore.")
        case .none:
            return wtLang.tr("No pairing file saved yet.")
        }
    }

    /// Green dot = ready, gray dot = not ready.
    /// (Fix round 10, item 1: the second page that shared
    /// this dot was the deleted VPN page.)
    static func statusDot(isReady: Bool) -> some View {
        Circle()
            .fill(isReady ? Color.green : Color.gray.opacity(0.5))
            .frame(width: 12, height: 12)
    }

    /// Green dot = ready, gray dot = not ready.
    private func statusDot(isReady: Bool) -> some View {
        Self.statusDot(isReady: isReady)
    }
}
