import Foundation
import WorkTweaksBackupFFI

// MARK: - Strengthen Pairing (iOS 27 fix)
//
// On iOS 27 the app's own "Pair This iPhone" flow (RPPairing host)
// produces a RemotePairing record — identifier / private_key /
// public_key only, no certificates. The fresh partial-restore
// engine (PartialRestore26) opens its TLS session to lockdownd
// with a client certificate, so an Apply fails at the first step
// with "pairing record missing" when the only record is
// RemotePairing. The workaround so far was a legacy pairing file
// exported from a computer (idevicepair / Jitterbug).
//
// This strengthens the pairing on the phone itself: it asks the
// WorkTweaks-owned Rust FFI (al_pairing_legacy_start) to mint a
// legacy lockdown pairing record — HostCertificate,
// HostPrivateKey, RootCertificate, RootPrivateKey,
// DeviceCertificate, EscrowBag — over the existing tunnel and
// write it to a SEPARATE file (worktweaks_pairing_legacy.plist).
// The RemotePairing file stays untouched: the tunnel still needs
// it. WTPairingIdentity.load() prefers the legacy record when
// one exists, so both the fresh engine and the legacy transport
// use it for TLS.
//
// The device shows a trust dialog for the legacy Pair ("Trust
// This Computer?"). The user must tap Trust on the iPhone; the
// Rust call polls while the dialog is pending and gives up after
// 180s. The FFI call BLOCKS — always call off the main thread.

enum PairingStrengthener {

    static let legacyFileName = "worktweaks_pairing_legacy.plist"

    /// Path of the strengthened legacy record (Documents).
    nonisolated static var legacyPairingFilePath: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent(legacyFileName).path
    }

    /// Path of the current pairing file (the tunnel credential).
    /// Mirrors PairingController.pairingFilePath() — worktweaks
    /// file first, airlift file as fallback — but computed here
    /// so this nonisolated enum never has to call the
    /// @MainActor-isolated PairingController from a synchronous
    /// context (the FFI call below blocks and must stay sync).
    nonisolated static var canonicalPairingFilePath: String {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let worktweaks = dir.appendingPathComponent("worktweaks_pairing.plist")
        let airlift = dir.appendingPathComponent("airlift_pairing.plist")
        if FileManager.default.fileExists(atPath: worktweaks.path) { return worktweaks.path }
        return airlift.path
    }

    /// True when a non-empty legacy record is saved.
    nonisolated static var hasLegacyPairingFile: Bool {
        let path = legacyPairingFilePath
        guard FileManager.default.fileExists(atPath: path) else { return false }
        return ((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0) > 0
    }

    struct StrengthenResult {
        var hostID: String
        var hasEscrowBag: Bool
        var sessionValidated: Bool
    }

    enum StrengthenError: Error {
        case message(String)
    }

    /// HostID for the new legacy record: the RemotePairing
    /// record's identifier when the current pairing file has
    /// one (keeps one host identity across both records), else
    /// a fresh UUID. Never empty.
    nonisolated static func hostIDForLegacyRecord() -> String {
        let path = canonicalPairingFilePath
        var fmt = PropertyListSerialization.PropertyListFormat.xml
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: &fmt),
           let dict = obj as? [String: Any],
           let id = dict["identifier"] as? String, !id.isEmpty {
            return id
        }
        return UUID().uuidString.uppercased()
    }

    /// Mint the legacy record. Blocks (FFI call, up to ~180s while
    /// the user answers the trust dialog) — call off the main
    /// thread. Every step is printed with a "[Pairing]" prefix so
    /// it reaches the app Log; the Rust lines arrive the same way
    /// through the global subscriber installed at launch.
    nonisolated static func strengthen(
        log: @escaping (String) -> Void = { line in print("[Pairing] \(line)") }
    ) -> Result<StrengthenResult, StrengthenError> {
        let pairingPath = canonicalPairingFilePath
        let outPath = legacyPairingFilePath
        let hostID = hostIDForLegacyRecord()
        let systemBUID = UUID().uuidString.uppercased()
        log("strengthening pairing — minting a legacy record with certificates (tap Trust on your iPhone if it asks)")
        var outJSON: UnsafeMutablePointer<CChar>? = nil
        var outError: UnsafeMutablePointer<CChar>? = nil
        let rc = pairingPath.withCString { pairC in
            outPath.withCString { outC in
                hostID.withCString { hostC in
                    systemBUID.withCString { buidC in
                        al_pairing_legacy_start(pairC, outC, hostC, buidC, nil, nil, &outJSON, &outError)
                    }
                }
            }
        }
        let jsonStr = outJSON.flatMap { String(validatingUTF8: $0) }
        let errStr = outError.flatMap { String(validatingUTF8: $0) }
        if let p = outJSON { wtb_string_free(p) }
        if let p = outError { wtb_string_free(p) }
        guard rc == 0, let jsonStr,
              let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let returnedHostID = obj["host_id"] as? String, !returnedHostID.isEmpty
        else {
            let reason = errStr?.isEmpty == false ? errStr! : "al_pairing_legacy_start returned rc=\(rc) with no error string"
            log("strengthening failed: \(reason)")
            return .failure(.message(reason))
        }
        let result = StrengthenResult(
            hostID: returnedHostID,
            hasEscrowBag: obj["has_escrow_bag"] as? Bool ?? false,
            sessionValidated: obj["session_validated"] as? Bool ?? false
        )
        log("legacy pairing saved (\(legacyFileName), escrow bag: \(result.hasEscrowBag ? "yes" : "no"), session validated: \(result.sessionValidated ? "yes" : "no")")
        return .success(result)
    }
}
