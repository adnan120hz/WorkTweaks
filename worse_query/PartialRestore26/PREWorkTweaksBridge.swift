// PREWorkTweaksBridge.swift — WorkTweaks
//
// The WorkTweaks side of the fresh engine (PartialRestore26, PRE*).
// Adapts the engine's transport needs to what WorkTweaks already has:
//   - the tunnel endpoint (the user's VPN app puts the phone at
//     10.7.0.1; loopback is the fallback — same hosts the legacy
//     transport dials, WTTransportSync.dialHosts),
//   - the pairing record (WorkTweaks' imported pairing file,
//     WTPairingIdentity.load()),
//   - the working directory (Documents/PartialRestores, the same
//     folder the legacy minimal-backup builder uses).
//
// The bridge does NOT reimplement the protocol: PREEngine.apply does
// the whole flow (lockdown handshake → mobilebackup2 → current-file
// fetch → sparse backup → restore). This file only finds a live host,
// converts the pairing record into the PEM strings the engine needs,
// and runs the engine's async Apply from the runners' synchronous
// call sites.
//
// One pairing-record note: the engine's PREPairingRecord wants PEM
// strings (its parser strips the armor and base64-decodes the body),
// while a pairing plist stores its values as Data in any of three
// shapes — PEM text, bare base64, or raw DER (the same three shapes
// WTPEM.der(from:) accepts in the legacy transport; that helper is
// private to the legacy file, so the PEM twin lives here).
// Client identity: the Host certificate/key when the record has them,
// else the Root certificate/key — the legacy transport presents the
// Root identity for TLS (WTPartialRestoreTransport makeTLSIdentity),
// so a record with only Root material still works.

import Foundation

/// Lock-guarded int, for the files-served count the runners report
/// in their progress callback.
final class PREIntBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
    nonisolated init() {}
}

/// Non-generic result box for the semaphore bridge. Deliberately
/// non-generic: the generic-box form made swift-frontend 6.3.3
/// segfault (see the same note in WTPartialRestoreTransport.swift),
/// so the result travels as Any and is cast back at the single use
/// site below.
private final class PREBridgeResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _result: Any?
    var result: Any? {
        get { lock.withLock { _result } }
        set { lock.withLock { _result = newValue } }
    }
    nonisolated init() {}
}

/// Box for the semaphore: DispatchSemaphore is not Sendable, so the
/// detached Task must not capture one directly. Same shape as the
/// legacy transport's WTSemaphoreBox.
private final class PREBridgeSemaphoreBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    nonisolated init() {}
}

enum PREWorkTweaksBridge {

    /// Tunnel endpoint first, loopback fallback — same order as the
    /// legacy transport (WTTransportSync.dialHosts).
    static let dialHosts = ["10.7.0.1", "127.0.0.1"]

    /// Sparse backups land here (Documents/PartialRestores — the same
    /// folder the legacy minimal-backup builder uses). Kept after a
    /// run so a device-test log can point at the exact backup.
    static let workDirectory = MinimalBackupBuilder.rootURL

    // MARK: - Apply (synchronous entry point for the runners)

    /// Apply one feature on the fresh engine. Blocks the calling
    /// thread until the engine finishes or the backstop fires — call
    /// off the main thread (the runners do: DispatchQueue.global).
    /// Returns the engine's result, or the first fatal error.
    nonisolated static func apply(
        feature: PREFeature,
        log: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (PRERestoreProgress) -> Void,
        onFilesServed: @escaping @Sendable (Int) -> Void,
        timeoutSeconds: TimeInterval = 600
    ) -> Result<PREApplyResult, Error> {
        runSync(timeoutSeconds: timeoutSeconds) {
            do {
                let result = try await applyAsync(
                    feature: feature, log: log,
                    onProgress: onProgress, onFilesServed: onFilesServed)
                return .success(result)
            } catch {
                return .failure(error)
            }
        }
    }

    /// Probe each host, then run the engine on the first one that
    /// answers lockdownd. The probe is a full lockdown handshake
    /// (QueryType + GetValue + StartSession, TLS upgrade included
    /// when the device asks for it) — the same handshake the engine
    /// repeats for the real Apply.
    private static func applyAsync(
        feature: PREFeature,
        log: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (PRERestoreProgress) -> Void,
        onFilesServed: @escaping @Sendable (Int) -> Void
    ) async throws -> PREApplyResult {
        let pairing = try loadPairingRecord()
        for host in dialHosts {
            guard await probe(host: host, pairing: pairing) else {
                log("lockdown did not answer on \(host) — trying the next host")
                continue
            }
            log("lockdown answered on \(host) — running \(feature.id) on the fresh engine")
            let engine = PREEngine(
                endpoint: PREEndpoint(lockdownHost: host),
                pairing: pairing,
                workDirectory: workDirectory)
            engine.log = log
            engine.onProgress = onProgress
            engine.onFilesServed = onFilesServed
            return try await engine.apply(feature: feature)
        }
        throw PREError.notConnected(
            "lockdown did not answer on any host (\(dialHosts.joined(separator: ", "))) — " +
            "check the pairing file and the VPN tunnel")
    }

    /// One lockdown handshake against `host`. True when lockdownd
    /// answers with a full session. Backstopped at 30s: a host that
    /// accepts TCP but never replies must not stall the dial order
    /// (the socket's own connect timeout is 10s; the handshake
    /// receives have none).
    private static func probe(host: String, pairing: PREPairingRecord, timeout: TimeInterval = 30) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                let client = PRELockdownClient(host: host, port: 62078)
                do {
                    _ = try await client.connect(pairing: pairing)
                    client.disconnect()
                    return true
                } catch {
                    return false
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    // MARK: - Pairing record → engine record

    /// Build the engine's pairing record from WorkTweaks' imported
    /// pairing file. Throws an honest error when there is no file, or
    /// when the record carries no certificate material (an iOS 17+
    /// RemotePairing record: identifier/private_key/public_key).
    private nonisolated static func loadPairingRecord() throws -> PREPairingRecord {
        guard let identity = WTPairingIdentity.load() else {
            throw PREError.pairingMissing(
                "no pairing file — go to Sandbox → Utilities → Get Pairing File and import one first")
        }
        guard !identity.isRemotePairing else {
            throw PREError.pairingMissing(
                "the pairing file is an iOS 17+ RemotePairing record " +
                "(identifier/private_key/public_key), which carries no certificate " +
                "for the TLS session — export a legacy lockdown pairing file instead " +
                "(pair with idevicepair or Jitterbug on a computer, then import the .plist here), " +
                "or mint one on this iPhone: Sandbox → Utilities → Get Pairing File → Strengthen Pairing")
        }
        let record = identity.record
        let hostCertData = record["HostCertificate"] as? Data
        let hostKeyData = record["HostPrivateKey"] as? Data

        // Client identity: Host cert/key when the record has them,
        // else the Root cert/key (what the legacy transport presents).
        let clientCertPEM: String
        let clientKeyPEM: String
        if let hostCertData, let hostKeyData {
            clientCertPEM = pemString(from: hostCertData, label: "CERTIFICATE")
            clientKeyPEM = pemString(from: hostKeyData, label: "RSA PRIVATE KEY")
        } else if let rootCertDER = identity.rootCertDER,
                  let rootKeyDER = identity.rootKeyDER {
            clientCertPEM = pemString(der: rootCertDER, label: "CERTIFICATE")
            clientKeyPEM = pemString(der: rootKeyDER, label: "RSA PRIVATE KEY")
        } else {
            throw PREError.pairingMissing(
                "pairing record has no certificate material — re-export the pairing file")
        }
        // Trust anchor: the Root certificate when present, else the
        // Host certificate.
        let rootCertPEM: String
        if let rootCertDER = identity.rootCertDER {
            rootCertPEM = pemString(der: rootCertDER, label: "CERTIFICATE")
        } else if let hostCertData {
            rootCertPEM = pemString(from: hostCertData, label: "CERTIFICATE")
        } else {
            throw PREError.pairingMissing(
                "pairing record has no root certificate — re-export the pairing file")
        }
        // The engine never uses the root private key or the device
        // certificate; they are carried verbatim when present.
        let rootKeyPEM: String
        if let rootKeyDER = identity.rootKeyDER {
            rootKeyPEM = pemString(der: rootKeyDER, label: "RSA PRIVATE KEY")
        } else if let hostKeyData {
            rootKeyPEM = pemString(from: hostKeyData, label: "RSA PRIVATE KEY")
        } else {
            rootKeyPEM = ""
        }
        let deviceCertPEM: String?
        if let deviceCertData = record["DeviceCertificate"] as? Data {
            deviceCertPEM = pemString(from: deviceCertData, label: "CERTIFICATE")
        } else {
            deviceCertPEM = nil
        }
        return PREPairingRecord(
            hostID: identity.hostID,
            systemBUID: identity.systemBUID ?? "",
            hostCertificatePEM: clientCertPEM,
            hostPrivateKeyPEM: clientKeyPEM,
            rootCertificatePEM: rootCertPEM,
            rootPrivateKeyPEM: rootKeyPEM,
            deviceCertificatePEM: deviceCertPEM)
    }

    /// DER bytes → PEM text. The engine's parser strips the armor and
    /// base64-decodes the body, so the label is cosmetic.
    private nonisolated static func pemString(der: Data, label: String) -> String {
        let base64 = der.base64EncodedString()
        var lines = ["-----BEGIN \(label)-----"]
        var index = base64.startIndex
        while index < base64.endIndex {
            let next = base64.index(index, offsetBy: 64, limitedBy: base64.endIndex) ?? base64.endIndex
            lines.append(String(base64[index..<next]))
            index = next
        }
        lines.append("-----END \(label)-----")
        return lines.joined(separator: "\n")
    }

    /// A pairing-record value in any of its three stored shapes —
    /// PEM text, bare base64, or raw DER — → PEM text.
    private nonisolated static func pemString(from data: Data, label: String) -> String {
        if let text = String(data: data, encoding: .utf8),
           text.contains("-----BEGIN") {
            return text
        }
        let trimmed = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty, let der = Data(base64Encoded: trimmed), !der.isEmpty {
            return pemString(der: der, label: label)
        }
        return pemString(der: data, label: label)
    }

    // MARK: - Async → sync bridge

    /// Run an async operation and block until it finishes. Same shape
    /// as WTTransportSync.runSync (the legacy transport's bridge):
    /// detached Task + semaphore, with a backstop so a hung restore
    /// cannot block the caller forever. Only for calls that already
    /// run off the main thread.
    private nonisolated static func runSync(
        timeoutSeconds: TimeInterval,
        operation: @escaping @Sendable () async -> Result<PREApplyResult, Error>
    ) -> Result<PREApplyResult, Error> {
        let box = PREBridgeResultBox()
        let semaphoreBox = PREBridgeSemaphoreBox()
        Task.detached {
            box.result = await operation()
            semaphoreBox.semaphore.signal()
        }
        if semaphoreBox.semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            return .failure(PREError.timeout(
                "restore did not finish within \(Int(timeoutSeconds))s — " +
                "the device may still be restoring; check the Log"))
        }
        return (box.result as? Result<PREApplyResult, Error>)
            ?? .failure(PREError.timeout("restore finished with no result"))
    }
}
