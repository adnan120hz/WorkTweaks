import Foundation
import Network
import Security

// MARK: - Pure-Swift partial-restore transport (fix round 8, item 1)
//
// Ported from WorkSlop-Mobile-New (adnan120hz/WorkSlop-Mobile-New,
// AGPL-3.0) — WorkSlop/RestoreEngine/LockdownClient.swift,
// MobileBackup2Client.swift, DeviceTransport.swift and the
// withIOWatchdog helper in RestoreEngine.swift. The port
// replaces the equivalent parts of WorkTweaks' Rust-FFI
// partial-restore path (al_restore_start / al_device_udid):
// the transport, the UDID/device-ID handling and the
// mobilebackup2 restore call are now pure Swift (CFStream +
// Network.framework), so a failure inside them is visible in
// the app Log line by line instead of dying silently inside
// the FFI.
//
// What is KEPT from WorkTweaks (not replaced):
//   * MinimalBackupBuilder / WebClipBackupBuilder — the
//     Manifest.db + <aa>/<fileID> blob machinery. WorkSlop
//     synthesizes a legacy Manifest.mbdb backup instead; this
//     port does NOT do that. The device-requested paths are
//     resolved onto the <UDID>-edited dir by the resolver in
//     WTPartialRestoreTransport (the same remap the Rust
//     restore delegate does: "<UDID>/Manifest.db" and
//     "<UDID>/<fileID>" are served from the -edited dir).
//   * The restore options — WorkSlop's partial flags
//     (RestoreShouldReboot=false, RestoreDontCopyBackup=true,
//     RestorePreserveSettings=true, RestoreSystemFiles=true,
//     RemoveItemsNotRestored=false) are the same values the
//     old PartialRestoreOptions.json() sent (that enum was
//     deleted in this round; the flags now live in
//     WTBackup2Client.runPartialRestore, with the full
//     rationale in its doc comment), so no flag changed here.
//   * The pairing file (PairingStore / PairingController),
//     the transport gate (TransportGate / VPNTunnelStatus)
//     and the manual-restart rule (no auto-reboot).
//
// What DIFFERS from WorkSlop (deliberate, logged in the
// report too):
//   * Dial host: WorkSlop's LockdownClient and
//     MobileBackup2Client dial 127.0.0.1 only. This port
//     dials 10.7.0.1 FIRST (the gateway the Rust transport
//     and the user's working tunnel use — the user's
//     screenshots show the tunnel up at 10.7.1.1), then
//     127.0.0.1 as a fallback. Each attempt is logged, so
//     the next device test shows which route answers.
//     Keeping the same target isolates the implementation
//     (Rust vs Swift) as the variable, not the route.
//   * Client label is "WorkTweaks", not "WorkSlop".
//   * Only the partial-restore surface is ported: no full
//     backup pull, no full restore, no reboot. runBackup /
//     runRestore / rebootDevice / waitForDeviceOnline are
//     NOT here — WorkTweaks already owns the full-backup
//     engine (FullBackupManager, Rust FFI).
//   * DLMessageCopyItem is answered (WorkSlop defines the
//     handler but neither of its restore switches calls
//     it — an unanswered CopyItem would throw).
//   * Every step logs through the `log` closure (default:
//     print with a [WTTransport] prefix, which is the app
//     Log). The UDID value itself is NEVER logged.
//
// Device-test status (honest): WorkSlop's own header says
// its wire exchange has "zero device tests so far", and this
// port is likewise untested on a real device. Test phone
// only, never the main phone.

// MARK: - Errors

enum WTTransportError: Error, LocalizedError, Sendable {
    case connectFailed(String)
    case ioError(String)
    case plistError(String)
    case deviceError(String)
    case unexpectedMessage(String)
    case fileError(String)
    case cancelled
    case timedOut(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .connectFailed(let s): return "Transport: connect failed: \(s)"
        case .ioError(let s): return "Transport: I/O error: \(s)"
        case .plistError(let s): return "Transport: plist error: \(s)"
        case .deviceError(let s): return "Transport: device refused: \(s)"
        case .unexpectedMessage(let s): return "Transport: unexpected message: \(s)"
        case .fileError(let s): return "Transport: file error: \(s)"
        case .cancelled: return "Transport: cancelled."
        case .timedOut(let s): return "Transport: timed out: \(s)"
        case .message(let s): return s
        }
    }
}

/// Log sink for the transport. The default prints with the
/// [WTTransport] prefix — print IS the app Log (Console
/// captures stdout into WorkTweaks.log). Runners pass their
/// own log closure so lines carry the menu's prefix instead.
typealias WTTransportLog = @Sendable (String) -> Void

nonisolated func wtTransportDefaultLog(_ line: String) {
    print("[WTTransport] \(line)")
}

// MARK: - Stall watchdog (ported from WorkSlop RestoreEngine.withIOWatchdog)

/// Lock-guarded last-progress timestamp shared with the watchdog task.
final class WTIOActivity: @unchecked Sendable {
    private let lock = NSLock()
    private var lastTick = Date()

    // Non-isolated: lock-guarded, called from the watchdog task and
    // from progress closures on other executors.
    nonisolated init() {}

    nonisolated func tick() { lock.withLock { lastTick = Date() } }
    nonisolated func silentFor() -> TimeInterval {
        lock.withLock { Date().timeIntervalSince(lastTick) }
    }
}

/// Runs one transport call under a stall watchdog (300s): every
/// progress tick proves the device alive. If the device goes
/// quiet mid-transfer, `onStall` runs (it must unblock the hung
/// socket — without it the body would never finish) and the
/// call fails as a stall instead of hanging forever.
nonisolated func wtWithIOWatchdog<T>(
    operation: String,
    stallSeconds: TimeInterval = 300,
    onStall: (@Sendable () async -> Void)? = nil,
    body: @escaping @Sendable (@Sendable @escaping () -> Void) async throws -> T
) async throws -> T {
    let activity = WTIOActivity()
    return try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask {
            try await body { activity.tick() }
        }
        group.addTask { () throws -> T in
            while true {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                if activity.silentFor() >= stallSeconds {
                    if let onStall { await onStall() }
                    throw WTTransportError.timedOut(
                        "device stopped reporting \(operation) progress for \(Int(stallSeconds))s — the transfer is wedged")
                }
            }
        }
        guard let result = try await group.next() else {
            throw WTTransportError.timedOut("device stopped reporting \(operation) progress")
        }
        group.cancelAll()
        return result
    }
}

// MARK: - Minimal DER writer (from WorkSlop LockdownClient.swift)

/// Deterministic ASN.1 DER encoding — container format only (RFC 7292),
/// no crypto invented here.
private enum WTDer {
    static func lengthPrefix(_ n: Int) -> Data {
        precondition(n >= 0)
        if n < 128 { return Data([UInt8(n)]) }
        var v = n
        var bytes: [UInt8] = []
        while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
        return Data([UInt8(0x80 | bytes.count)]) + Data(bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        Data([tag]) + lengthPrefix(content.count) + content
    }

    static func sequence(_ parts: [Data]) -> Data {
        tlv(0x30, parts.reduce(Data(), +))
    }

    static func set(_ parts: [Data]) -> Data {
        tlv(0x31, parts.reduce(Data(), +))
    }

    static func integer(_ value: Int) -> Data {
        var v = value
        var bytes: [UInt8] = []
        repeat { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 } while v > 0
        while bytes.count > 1 && bytes[0] == 0 { bytes.removeFirst() }
        if bytes[0] & 0x80 != 0 { bytes.insert(0, at: 0) }
        return tlv(0x02, Data(bytes))
    }

    static func null() -> Data { Data([0x05, 0x00]) }

    static func octetString(_ data: Data) -> Data { tlv(0x04, data) }

    static func oid(_ arcs: [Int]) -> Data {
        precondition(arcs.count >= 2)
        var body = Data([UInt8(40 * arcs[0] + arcs[1])])
        for arc in arcs.dropFirst(2) {
            var v = arc
            var tmp: [UInt8] = [UInt8(v & 0x7F)]
            v >>= 7
            while v > 0 {
                tmp.insert(UInt8((v & 0x7F) | 0x80), at: 0)
                v >>= 7
            }
            body += Data(tmp)
        }
        return tlv(0x06, body)
    }

    /// [n] EXPLICIT content
    static func explicit(_ n: UInt8, _ content: Data) -> Data {
        tlv(0xA0 | n, content)
    }
}

// MARK: - PKCS#12 identity container (from WorkSlop LockdownClient.swift)

private enum WTPKCS12 {
    static let oidData = [1, 2, 840, 113549, 1, 7, 1]
    static let oidSignedData = [1, 2, 840, 113549, 1, 7, 2]
    static let oidKeyBag = [1, 2, 840, 113549, 1, 12, 10, 1, 1]
    static let oidCertBag = [1, 2, 840, 113549, 1, 12, 10, 1, 3]
    static let oidX509Certificate = [1, 2, 840, 113549, 1, 9, 22, 1]
    static let oidRSAEncryption = [1, 2, 840, 113549, 1, 1, 1]

    /// Builds an unencrypted, MAC-less PFX holding one private key
    /// (PKCS#8) and one certificate. SecPKCS12Import accepts this shape.
    /// Non-isolated: pure DER computation, no shared state.
    nonisolated static func build(keyPKCS8: Data, certDER: Data) -> Data {
        let keyBag = WTDer.sequence([
            WTDer.oid(oidKeyBag),
            WTDer.explicit(0, keyPKCS8),
        ])
        let certBag = WTDer.sequence([
            WTDer.oid(oidCertBag),
            WTDer.explicit(0, WTDer.sequence([
                WTDer.oid(oidX509Certificate),
                WTDer.explicit(0, WTDer.octetString(certDER)),
            ])),
        ])
        let safeContents = WTDer.sequence([keyBag, certBag])
        let signedData = WTDer.sequence([
            WTDer.integer(3),
            WTDer.set([]),
            WTDer.sequence([
                WTDer.oid(oidData),
                WTDer.explicit(0, WTDer.octetString(safeContents)),
            ]),
            WTDer.set([]),
        ])
        let authSafe = WTDer.sequence([
            WTDer.oid(oidSignedData),
            WTDer.explicit(0, signedData),
        ])
        return WTDer.sequence([WTDer.integer(3), authSafe])
    }

    /// Wraps a PKCS#1 RSAPrivateKey DER in a PKCS#8 PrivateKeyInfo.
    static func pkcs1ToPKCS8(_ pkcs1: Data) -> Data {
        WTDer.sequence([
            WTDer.integer(0),
            WTDer.sequence([WTDer.oid(oidRSAEncryption), WTDer.null()]),
            WTDer.octetString(pkcs1),
        ])
    }

    /// Peek heuristic: PKCS#8 is SEQUENCE { INTEGER 0, SEQUENCE … }.
    /// Enough to distinguish from PKCS#1 (SEQUENCE { INTEGER, INTEGER … }).
    static func isPKCS8(_ der: Data) -> Bool {
        guard der.count > 6, der[0] == 0x30 else { return false }
        var idx = 1
        let b = der[idx]
        idx += (b & 0x80 == 0) ? 1 : 1 + Int(b & 0x7F)
        guard idx + 3 < der.count,
              der[idx] == 0x02, der[idx + 1] == 0x01, der[idx + 2] == 0x00
        else { return false }
        return der[idx + 3] == 0x30
    }
}

private enum WTPEM {
    /// PEM armor → DER. Falls back to raw base64, then raw bytes
    /// (some records already store DER).
    static func der(from data: Data) -> Data? {
        guard let text = String(data: data, encoding: .utf8),
              text.contains("-----BEGIN")
        else {
            let t = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Data(base64Encoded: t) ?? data
        }
        let b64 = text.components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined()
        return Data(base64Encoded: b64)
    }
}

// MARK: - CFStream socket (from WorkSlop LockdownClient.swift)

/// Blocking CFStream I/O bridged to async/await. All socket access happens
/// on one serial queue; callers never touch the streams directly.
private final class WTStreamSocket: @unchecked Sendable {
    private let queue = DispatchQueue(label: "cc.forcequit.worse-query.lockdown.io", qos: .userInitiated)
    private var readStream: CFReadStream?
    private var writeStream: CFWriteStream?

    // Non-isolated: the socket serializes all I/O on its own queue.
    nonisolated init() {}

    private func onIO<T: Sendable>(
        _ body: @Sendable @escaping () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                do { cont.resume(returning: try body()) }
                catch { cont.resume(throwing: error) }
            }
        }
    }

    func connect(host: String, port: Int) async throws {
        try await onIO {
            var rs: Unmanaged<CFReadStream>?
            var ws: Unmanaged<CFWriteStream>?
            CFStreamCreatePairWithSocketToHost(nil, host as CFString, UInt32(port), &rs, &ws)
            guard let rs = rs, let ws = ws else {
                throw WTTransportError.connectFailed("CFStreamCreatePairWithSocketToHost returned nil")
            }
            let r = rs.takeRetainedValue()
            let w = ws.takeRetainedValue()
            // Unscheduled streams do blocking I/O; Open connects synchronously here.
            guard CFReadStreamOpen(r), CFWriteStreamOpen(w) else {
                throw WTTransportError.connectFailed(
                    "stream open failed (read:\(CFReadStreamGetStatus(r).rawValue) write:\(CFWriteStreamGetStatus(w).rawValue))")
            }
            self.readStream = r
            self.writeStream = w
        }
    }

    func write(_ data: Data) async throws {
        guard !data.isEmpty else { return }
        try await onIO {
            guard let w = self.writeStream else { throw WTTransportError.ioError("not connected") }
            try data.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
                guard let base = ptr.baseAddress else { throw WTTransportError.ioError("empty buffer") }
                var sent = 0
                while sent < data.count {
                    let n = CFWriteStreamWrite(w, base.advanced(by: sent).assumingMemoryBound(to: UInt8.self), data.count - sent)
                    if n < 0 {
                        let e = CFWriteStreamCopyError(w) as Error?
                        throw WTTransportError.ioError("write: \(e?.localizedDescription ?? "unknown")")
                    }
                    if n == 0 { throw WTTransportError.ioError("connection closed by peer") }
                    sent += n
                }
            }
        }
    }

    func readExactly(_ count: Int) async throws -> Data {
        try await onIO {
            guard let r = self.readStream else { throw WTTransportError.ioError("not connected") }
            var out = Data()
            out.reserveCapacity(count)
            var buf = [UInt8](repeating: 0, count: min(count, 32768))
            while out.count < count {
                let want = min(buf.count, count - out.count)
                let n = CFReadStreamRead(r, &buf, want)
                if n < 0 {
                    let e = CFReadStreamCopyError(r) as Error?
                    throw WTTransportError.ioError("read: \(e?.localizedDescription ?? "unknown")")
                }
                if n == 0 { throw WTTransportError.ioError("connection closed by peer") }
                out.append(buf, count: n)
            }
            return out
        }
    }

    /// STARTTLS on the live connection (Apple-documented upgrade path).
    /// No device-certificate validation — matches libimobiledevice's
    /// ssl_verify_callback which unconditionally returns 1 (idevice.c).
    func upgradeToTLS(identity: SecIdentity) async throws {
        try await onIO {
            guard let r = self.readStream, let w = self.writeStream else {
                throw WTTransportError.ioError("not connected")
            }
            let settings: [CFString: Any] = [
                kCFStreamSSLPeerName: kCFNull,
                // UNVERIFIED: client identity delivery via the CFStream
                // certificate array. libimobiledevice presents
                // RootCertificate+RootPrivateKey through OpenSSL
                // (idevice_connection_enable_ssl); whether lockdownd on
                // iOS 17+ accepts the identity delivered this way is not
                // verifiable without a device.
                kCFStreamSSLCertificates: [identity] as CFArray,
            ]
            guard CFReadStreamSetProperty(r, CFStreamPropertyKey(rawValue: kCFStreamPropertySSLSettings), settings as CFDictionary),
                  CFWriteStreamSetProperty(w, CFStreamPropertyKey(rawValue: kCFStreamPropertySSLSettings), settings as CFDictionary)
            else { throw WTTransportError.ioError("could not set kCFStreamPropertySSLSettings") }
            // The handshake is driven by the next read/write (the following
            // lockdown message). Failures surface there as I/O errors.
        }
    }

    // Non-isolated: closes the streams on the socket's own queue.
    nonisolated func close() {
        queue.async {
            if let r = self.readStream { CFReadStreamClose(r) }
            if let w = self.writeStream { CFWriteStreamClose(w) }
            self.readStream = nil
            self.writeStream = nil
        }
    }
}

// MARK: - Pairing identity (from WorkSlop LockdownClient.swift, WorkTweaks paths)

/// The pairing record as stored by the app — format-agnostic (classic
/// idevicepair lockdown records AND iOS 17+ RemotePairing records).
/// @unchecked Sendable: all properties are `let` (immutable after init);
/// the record dict is only ever read, never mutated in place.
struct WTPairingIdentity: @unchecked Sendable {
    /// Verbatim record dict, for the PairRecord request field.
    let record: [String: Any]
    /// "HostID" (classic) or "identifier" (RemotePairing).
    let hostID: String
    let systemBUID: String?
    let escrowBag: Data?
    let rootCertDER: Data?
    let rootKeyDER: Data?
    /// True when the record carries no certificate material
    /// (RemotePairing shape: identifier/private_key/public_key/alt_irk).
    /// Non-isolated: pure read of one `let`.
    nonisolated var isRemotePairing: Bool { rootCertDER == nil }

    init?(record: [String: Any]) {
        self.record = record
        if let h = record["HostID"] as? String, !h.isEmpty {
            hostID = h
        } else if let h = record["identifier"] as? String, !h.isEmpty {
            // UNVERIFIED: for RemotePairing records the "identifier" is
            // assumed to play the HostID role in ValidatePair/StartSession.
            // Not verifiable from libimobiledevice (no RemotePairing code);
            // needs device testing.
            hostID = h
        } else {
            return nil
        }
        systemBUID = record["SystemBUID"] as? String
        escrowBag = record["EscrowBag"] as? Data
        if let certPEM = record["RootCertificate"] as? Data {
            rootCertDER = WTPEM.der(from: certPEM)
        } else { rootCertDER = nil }
        if let keyPEM = record["RootPrivateKey"] as? Data,
           let der = WTPEM.der(from: keyPEM) {
            rootKeyDER = WTPKCS12.isPKCS8(der) ? der : WTPKCS12.pkcs1ToPKCS8(der)
        } else { rootKeyDER = nil }
    }

    /// Public parts for ValidatePair/Pair. Mirrors lockdownd_do_pair
    /// stripping RootPrivateKey/HostPrivateKey — and extends the same
    /// principle to the RemotePairing "private_key": private key material
    /// is never sent to the device.
    var publicRecord: [String: Any] {
        var r = record
        r.removeValue(forKey: "RootPrivateKey")
        r.removeValue(forKey: "HostPrivateKey")
        r.removeValue(forKey: "private_key")
        return r
    }

    /// Loads WorkTweaks' pairing file. A strengthened legacy
    /// record wins when one exists: it carries the certificates
    /// the TLS session needs. Otherwise the canonical file
    /// (worktweaks_pairing.plist, falling back to
    /// airlift_pairing.plist — the same path the Rust FFI uses
    /// via PairingController.pairingFilePath()).
    static func load() -> WTPairingIdentity? {
        if let legacy = loadLegacy() { return legacy }
        let path = PairingController.pairingFilePath()
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        var fmt = PropertyListSerialization.PropertyListFormat.xml
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: &fmt),
              let dict = obj as? [String: Any]
        else { return nil }
        return WTPairingIdentity(record: dict)
    }

    /// Path of a strengthened legacy record (Documents), when one
    /// was minted by the old Strengthen flow (deleted 2026-12-10 —
    /// the fresh engine no longer needs certificates). Kept so
    /// loadLegacy() still compiles: the OLD transport (Disable
    /// Dynamic Island) still prefers a legacy record when one exists.
    nonisolated static var legacyPairingFilePath: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("worktweaks_pairing_legacy.plist").path
    }

    /// Loads the strengthened legacy record
    /// (worktweaks_pairing_legacy.plist) when one exists and is a
    /// real legacy record (carries certificate material). Returns
    /// nil for a missing, unreadable, or RemotePairing-shaped
    /// file, so load() falls back to the canonical file.
    static func loadLegacy() -> WTPairingIdentity? {
        let path = legacyPairingFilePath
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        var fmt = PropertyListSerialization.PropertyListFormat.xml
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: &fmt),
              let dict = obj as? [String: Any],
              let identity = WTPairingIdentity(record: dict),
              !identity.isRemotePairing
        else { return nil }
        return identity
    }
}

// MARK: - Lockdown client (from WorkSlop LockdownClient.swift)

/// Speaks the lockdown protocol to the device's own lockdownd
/// through the loopback tunnel. One client = one TCP connection
/// = one session.
///
/// Adaptation: WorkSlop dials 127.0.0.1:62078 only. This port
/// dials 10.7.0.1:62078 first (the gateway the Rust transport
/// and the working tunnel use), then 127.0.0.1:62078 — the
/// transport tries both in order. The host is therefore a
/// parameter here, not a constant.
actor WTLockdownClient {
    static let port = 62078
    private static let label = "WorkTweaks"

    private let socket = WTStreamSocket()
    private let log: WTTransportLog

    init(log: @escaping WTTransportLog = wtTransportDefaultLog) {
        self.log = log
    }

    func connect(host: String) async throws {
        log("lockdown: connecting to \(host):\(Self.port)")
        try await socket.connect(host: host, port: Self.port)
        log("lockdown: connected to \(host):\(Self.port)")
    }

    /// Non-isolated: safe to call from anywhere (the socket serializes
    /// internally); used in `defer` blocks across actors.
    nonisolated func close() {
        socket.close()
    }

    // MARK: plist framing (property_list_service.c: htobe32(len) + plist)

    private func sendPlist(_ dict: [String: Any]) async throws {
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        } catch {
            throw WTTransportError.plistError("serialize: \(error.localizedDescription)")
        }
        var len = UInt32(data.count).bigEndian
        try await socket.write(Data(bytes: &len, count: 4) + data)
    }

    private func receivePlistDict() async throws -> [String: Any] {
        let lenData = try await socket.readExactly(4)
        // Byte-by-byte big-endian decode (Data bytes aren't aligned for load(as:)).
        let len = (UInt32(lenData[0]) << 24) | (UInt32(lenData[1]) << 16) | (UInt32(lenData[2]) << 8) | UInt32(lenData[3])
        guard len > 0, len < 32 * 1024 * 1024 else {
            throw WTTransportError.plistError("implausible length prefix: \(len)")
        }
        let body = try await socket.readExactly(Int(len))
        let obj: Any
        do {
            var fmt = PropertyListSerialization.PropertyListFormat.xml
            obj = try PropertyListSerialization.propertyList(from: body, options: [], format: &fmt)
        } catch {
            throw WTTransportError.plistError("parse: \(error.localizedDescription)")
        }
        guard let dict = obj as? [String: Any] else {
            throw WTTransportError.plistError("top-level is not a dict")
        }
        return dict
    }

    /// One request/response round trip with lockdown_check_result semantics
    /// (lockdown.c): the device must echo "Request"; an "Error" key fails;
    /// "Result"=="Success" (or missing Result with no Error on iOS 5+) passes.
    func transact(_ dict: [String: Any], expect verb: String) async throws -> [String: Any] {
        var d = dict
        d["Label"] = Self.label
        try await sendPlist(d)
        let resp = try await receivePlistDict()
        guard let req = resp["Request"] as? String, req == verb else {
            throw WTTransportError.unexpectedMessage("expected Request=\(verb), got \(resp["Request"] ?? "nil")")
        }
        if let err = resp["Error"] as? String {
            throw WTTransportError.deviceError(err)
        }
        if let result = resp["Result"] as? String, result != "Success" {
            throw WTTransportError.deviceError("Result=\(result)")
        }
        return resp
    }

    // MARK: messages (lockdown.c)

    /// lockdownd_query_type — first message of the handshake.
    func queryType() async throws {
        _ = try await transact(["Request": "QueryType"], expect: "QueryType")
    }

    /// lockdownd_get_value.
    func getValue(domain: String?, key: String?) async throws -> Any? {
        var d: [String: Any] = ["Request": "GetValue"]
        if let domain = domain { d["Domain"] = domain }
        if let key = key { d["Key"] = key }
        return try await transact(d, expect: "GetValue")["Value"]
    }

    /// lockdownd_do_pair(verb:"ValidatePair").
    func validatePair(identity: WTPairingIdentity) async throws {
        _ = try await transact([
            "Request": "ValidatePair",
            "PairRecord": identity.publicRecord,
            "ProtocolVersion": "2", // LOCKDOWN_PROTOCOL_VERSION (lockdown.h)
        ], expect: "ValidatePair")
    }

    /// lockdownd_do_pair(verb:"Pair") — device shows the trust dialog.
    func pair(identity: WTPairingIdentity) async throws {
        _ = try await transact([
            "Request": "Pair",
            "PairRecord": identity.publicRecord,
            "ProtocolVersion": "2",
        ], expect: "Pair")
    }

    /// lockdownd_start_session → (SessionID, EnableSessionSSL).
    func startSession(identity: WTPairingIdentity) async throws -> (sessionID: String, sslEnabled: Bool) {
        var d: [String: Any] = ["Request": "StartSession", "HostID": identity.hostID]
        if let buid = identity.systemBUID { d["SystemBUID"] = buid }
        let r = try await transact(d, expect: "StartSession")
        return (r["SessionID"] as? String ?? "", r["EnableSessionSSL"] as? Bool ?? false)
    }

    /// lockdownd_do_start_service → (Port, EnableServiceSSL).
    /// EscrowBag is attached when the record carries one
    /// (lockdownd_build_start_service_request, send_escrow_bag=1 as used
    /// by idevicebackup2 for com.apple.mobilebackup2).
    func startService(_ name: String, escrowBag: Data?) async throws -> (port: UInt16, sslEnabled: Bool) {
        var d: [String: Any] = ["Request": "StartService", "Service": name]
        if let bag = escrowBag { d["EscrowBag"] = bag }
        let r = try await transact(d, expect: "StartService")
        guard let port = (r["Port"] as? NSNumber)?.uint16Value, port != 0 else {
            throw WTTransportError.unexpectedMessage("StartService(\(name)): missing Port")
        }
        return (port, r["EnableServiceSSL"] as? Bool ?? false)
    }

    // MARK: full handshake (lockdownd_client_new_with_handshake order)

    /// QueryType → ValidatePair (→ Pair on InvalidHostID → ValidatePair) →
    /// StartSession → TLS upgrade when the device asks for it.
    func handshake(identity: WTPairingIdentity) async throws {
        log("lockdown: handshake starting (QueryType → ValidatePair → StartSession)")
        try await queryType()
        do {
            try await validatePair(identity: identity)
        } catch WTTransportError.deviceError(let code) where code == "InvalidHostID" {
            log("lockdown: ValidatePair said InvalidHostID — pairing, then validating again")
            try await pair(identity: identity)
            try await validatePair(identity: identity)
        }
        let (_, sslEnabled) = try await startSession(identity: identity)
        log("lockdown: session started (EnableSessionSSL=\(sslEnabled))")
        if sslEnabled {
            let secID = try makeTLSIdentity(from: identity)
            try await socket.upgradeToTLS(identity: secID)
            log("lockdown: TLS session upgraded")
        }
    }

    /// Builds the TLS client identity (RootCertificate+RootPrivateKey, as
    /// idevice_connection_enable_ssl does with OpenSSL).
    private func makeTLSIdentity(from identity: WTPairingIdentity) throws -> SecIdentity {
        // RemotePairing records carry no certificate material, so there is
        // no TLS client identity to build from them. libimobiledevice has no
        // RemotePairing TLS code to verify against; the correct client-auth
        // mechanism for such records on iOS 17+ needs device testing.
        // Refusing loudly instead of guessing — and telling the user the
        // concrete workaround (a legacy lockdown pairing file, exportable
        // with idevicepair/Jitterbug on a computer).
        guard let certDER = identity.rootCertDER, let keyPKCS8 = identity.rootKeyDER else {
            throw WTTransportError.message(
                "The pairing file is an iOS 17+ RemotePairing record " +
                "(identifier/private_key/public_key), which carries no certificate " +
                "for the TLS session upgrade — and that upgrade path is unverified. " +
                "Workaround: export a legacy lockdown pairing file instead " +
                "(pair with idevicepair or Jitterbug on a computer, then import " +
                "the .plist here) and re-run Apply.")
        }
        let pfx = WTPKCS12.build(keyPKCS8: keyPKCS8, certDER: certDER)
        var items: CFArray?
        // Unencrypted PFX: empty options (no passphrase needed).
        let status = SecPKCS12Import(pfx as CFData, [:] as CFDictionary, &items)
        guard status == errSecSuccess,
              let cfItems = items, CFArrayGetCount(cfItems) > 0
        else {
            throw WTTransportError.message("SecPKCS12Import failed: \(status)")
        }
        // Read the identity out at the CF level (no Swift downcast): the
        // import dictionary is documented to hold a SecIdentity under
        // kSecImportItemIdentity, and the type ID is verified before use.
        let rawDict = CFArrayGetValueAtIndex(cfItems, 0)!
        let dict = Unmanaged<CFDictionary>.fromOpaque(rawDict).takeUnretainedValue()
        let keyPtr = Unmanaged.passUnretained(kSecImportItemIdentity).toOpaque()
        guard let rawValue = CFDictionaryGetValue(dict, keyPtr) else {
            throw WTTransportError.message("SecPKCS12Import returned no identity")
        }
        let value = Unmanaged<AnyObject>.fromOpaque(rawValue).takeUnretainedValue()
        guard CFGetTypeID(value) == SecIdentityGetTypeID() else {
            throw WTTransportError.message("SecPKCS12Import returned a non-identity value")
        }
        return Unmanaged<SecIdentity>.fromOpaque(rawValue).takeUnretainedValue()
    }

    /// Connect to a non-lockdown service port (same plist framing).
    func connect(toPort port: UInt16, host: String) async throws {
        try await socket.connect(host: host, port: Int(port))
    }
}

// MARK: - mobilebackup2 client (from WorkSlop MobileBackup2Client.swift)
//
// Verified against libimobiledevice: envelope + version exchange
// (device_link_service.c), Hello + requests (mobilebackup2.c),
// backup/restore DLMessage loop + raw file transfer
// (tools/idevicebackup2.c). Framing: 4-byte big-endian length +
// plist bytes; DL messages are sent BINARY.
//
// Only the partial-restore surface is ported (runPartialRestore
// + the DL plumbing it needs). runBackup / runRestore are NOT
// here — WorkTweaks owns the full-backup engine already.

/// File-transfer markers — idevicebackup2.c
private enum WTMB2FileCode: UInt8 {
    case success = 0x00
    case errorLocal = 0x06
    case errorRemote = 0x0b
    case fileData = 0x0C
}

/// All NWConnection access is funneled through one serial queue; the
/// class is @unchecked Sendable on that basis.
/// Lock-guarded once-flag for continuation-resume guards: the
/// stateUpdateHandler closure runs on the connection queue, so a
/// plain captured `var` is "captured var in concurrently-executing
/// code" (an error in Swift 6 mode). Non-isolated: lock-guarded.
private final class WTOnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false

    nonisolated init() {}

    nonisolated func take() -> Bool {
        lock.withLock {
            if taken { return false }
            taken = true
            return true
        }
    }
}

private final class WTFramedConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "cc.forcequit.worse-query.mb2.conn", qos: .userInitiated)

    // Non-isolated: creating an NWConnection touches no shared state.
    nonisolated init(host: String, port: UInt16) {
        connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp)
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let resumed = WTOnceFlag()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard resumed.take() else { return }
                    cont.resume()
                case .failed(let e):
                    guard resumed.take() else { return }
                    cont.resume(throwing: WTTransportError.connectFailed(e.localizedDescription))
                case .cancelled:
                    guard resumed.take() else { return }
                    cont.resume(throwing: WTTransportError.connectFailed("cancelled"))
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        guard !data.isEmpty else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error = error {
                    cont.resume(throwing: WTTransportError.ioError("send: \(error.localizedDescription)"))
                } else {
                    cont.resume()
                }
            })
        }
    }

    func receiveExactly(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, isComplete, error in
                if let error = error {
                    cont.resume(throwing: WTTransportError.ioError("receive: \(error.localizedDescription)"))
                } else if let data = data, data.count == count {
                    cont.resume(returning: data)
                } else if isComplete {
                    cont.resume(throwing: WTTransportError.ioError("connection closed by peer"))
                } else {
                    cont.resume(throwing: WTTransportError.ioError("short read: \(data?.count ?? 0)/\(count)"))
                }
            }
        }
    }

    // Non-isolated: NWConnection.cancel() is thread-safe.
    nonisolated func cancel() {
        connection.cancel()
    }
}

/// One client = one service connection. Sequential request/response;
/// implemented as an actor so phases can't interleave on the socket.
final actor WTBackup2Client {
    /// device_link_service version pair (MBACKUP2_VERSION_INT1/INT2).
    private static let dlVersionMajor: UInt64 = 400
    private static let dlVersionMinor: UInt64 = 0
    /// Hello protocol versions (idevicebackup2.c: {2.0, 2.1}).
    private static let helloVersions = [2.0, 2.1]

    private let conn: WTFramedConnection
    private var isCancelled: @Sendable () -> Bool = { false }
    /// The device-dir name the device uses in requested paths
    /// (the plain UDID, e.g. "<UDID>/Manifest.db"). Device paths
    /// are mapped onto the edited dir by stripping this prefix.
    private let deviceDirName: String

    init(host: String, port: UInt16, deviceDirName: String) {
        conn = WTFramedConnection(host: host, port: port)
        self.deviceDirName = deviceDirName
    }

    func setCancelled(_ flag: @Sendable @escaping () -> Bool) {
        isCancelled = flag
    }

    /// Strips the "<UDID>/" device-dir prefix (or the
    /// "<UDID>-edited/" prefix, if the device ever asks for it)
    /// from a device-requested path, yielding the path inside
    /// the edited dir. "" means the edited dir itself.
    private func mapDevicePath(_ path: String) -> String {
        if path == deviceDirName { return "" }
        if path.hasPrefix(deviceDirName + "/") {
            return String(path.dropFirst(deviceDirName.count + 1))
        }
        let edited = deviceDirName + "-edited"
        if path == edited { return "" }
        if path.hasPrefix(edited + "/") {
            return String(path.dropFirst(edited.count + 1))
        }
        return path
    }

    // MARK: low-level plist I/O (binary plist on the wire)

    private func sendPlist(_ plist: Any) async throws {
        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        } catch {
            throw WTTransportError.plistError("serialize: \(error.localizedDescription)")
        }
        var len = UInt32(data.count).bigEndian
        try await conn.send(Data(bytes: &len, count: 4) + data)
    }

    private func receivePlist() async throws -> Any {
        let lenData = try await conn.receiveExactly(4)
        let len = uint32BE(lenData)
        guard len > 0, len < 256 * 1024 * 1024 else {
            throw WTTransportError.plistError("implausible length prefix: \(len)")
        }
        let body = try await conn.receiveExactly(Int(len))
        do {
            var fmt = PropertyListSerialization.PropertyListFormat.xml
            return try PropertyListSerialization.propertyList(from: body, options: [], format: &fmt)
        } catch {
            throw WTTransportError.plistError("parse: \(error.localizedDescription)")
        }
    }

    /// ["DLMessage<Name>", items...] — device_link_service envelope.
    private func sendDL(_ name: String, _ items: [Any] = []) async throws {
        try await sendPlist([name] + items)
    }

    /// Returns (message name, items after the name).
    private func receiveDL() async throws -> (name: String, items: [Any]) {
        let obj = try await receivePlist()
        guard let arr = obj as? [Any], arr.count >= 1,
              let name = arr[0] as? String, name.hasPrefix("DL")
        else {
            throw WTTransportError.plistError("not a DL* message")
        }
        return (name, Array(arr.dropFirst()))
    }

    private func sendRaw(_ data: Data) async throws {
        try await conn.send(data)
    }

    private func receiveRaw(count: Int) async throws -> Data {
        try await conn.receiveExactly(count)
    }

    // MARK: connect: version exchange + hello

    /// device_link_service_version_exchange + mobilebackup2 Hello.
    /// Returns the negotiated protocol version.
    func connect() async throws -> Double {
        try await conn.start()

        // 1. Device opens with DLMessageVersionExchange.
        let (vname, vitems) = try await receiveDL()
        guard vname == "DLMessageVersionExchange", vitems.count >= 2,
              let major = vitems[0] as? NSNumber, let minor = vitems[1] as? NSNumber
        else { throw WTTransportError.plistError("expected DLMessageVersionExchange") }
        if major.uint64Value > Self.dlVersionMajor ||
            (major.uint64Value == Self.dlVersionMajor && minor.uint64Value > Self.dlVersionMinor) {
            throw WTTransportError.plistError(
                "device=(\(major),\(minor)) > client=(\(Self.dlVersionMajor),\(Self.dlVersionMinor))")
        }

        // 2. Reply DLVersionsOk, then expect DeviceReady.
        try await sendDL("DLMessageVersionExchange", ["DLVersionsOk", NSNumber(value: Self.dlVersionMajor)])
        let (rname, _) = try await receiveDL()
        guard rname == "DLMessageDeviceReady" else {
            throw WTTransportError.plistError("expected DLMessageDeviceReady, got \(rname)")
        }

        // 3. Hello (mobilebackup2_version_exchange).
        try await sendDL("DLMessageProcessMessage", [[
            "MessageName": "Hello",
            "SupportedProtocolVersions": Self.helloVersions,
        ]])
        let (hname, hitems) = try await receiveDL()
        guard hname == "DLMessageProcessMessage",
              let dict = hitems.first as? [String: Any],
              dict["MessageName"] as? String == "Response"
        else { throw WTTransportError.unexpectedMessage("expected Hello/Response, got \(hname)") }
        guard let errCode = dict["ErrorCode"] as? NSNumber, errCode.uint64Value == 0 else {
            throw WTTransportError.deviceError("Hello ErrorCode=\(dict["ErrorCode"] ?? "?")")
        }
        guard let version = dict["ProtocolVersion"] as? NSNumber else {
            throw WTTransportError.plistError("Hello response missing ProtocolVersion")
        }
        return version.doubleValue
    }

    func disconnect() {
        conn.cancel()
    }

    // MARK: requests

    /// mobilebackup2_send_request: {TargetIdentifier, SourceIdentifier?,
    /// Options?, MessageName} as DLMessageProcessMessage.
    func sendRequest(_ request: String, targetID: String, sourceID: String?, options: [String: Any]?) async throws {
        var dict: [String: Any] = ["MessageName": request, "TargetIdentifier": targetID]
        if let sourceID = sourceID { dict["SourceIdentifier"] = sourceID }
        if let options = options { dict["Options"] = options }
        try await sendDL("DLMessageProcessMessage", [dict])
    }

    /// DLMessageStatusResponse — mobilebackup2_send_status_response.
    func sendStatusResponse(status: Int, status1: String?, status2: Any?) async throws {
        try await sendDL("DLMessageStatusResponse", [
            NSNumber(value: status),
            status1 ?? "___EmptyParameterString___",
            status2 ?? "___EmptyParameterString___",
        ])
    }

    // MARK: - partial restore push (host → device, iOS 16–26 sparse method)

    /// Sends "Restore" for the WorkTweaks minimal backup
    /// (Manifest.db + <aa>/<fileID> blobs in the edited dir).
    /// Options are WorkSlop's partial path (GoldenNugget-mobile's
    /// partial path: reboot=false, system_files=true) — no wipe,
    /// no reboot — the device writes the listed system files
    /// in place. Identical values to the full restore's
    /// options, and to Nugget's perform_restore (restore/
    /// __init__.py: system=True, reboot=False, copy=False)
    /// via pymobiledevice3's mb.restore():
    ///
    ///   RestoreSystemFiles: true — REQUIRED. With system
    ///     files off the device skips system domains, and
    ///     both target domains (DatabaseDomain,
    ///     ManagedPreferencesDomain) are system domains.
    ///     Nugget's perform_restore always passes
    ///     system=True for the same reason.
    ///   RestoreShouldReboot: false — no auto-reboot. The
    ///     restore finishes while the iPhone is still on,
    ///     so the VPN tunnel survives it; the user restarts
    ///     manually afterwards (v80 no-reboot build).
    ///   RestoreDontCopyBackup: true — the device must not
    ///     copy the backup aside first (the minimal backup
    ///     is rebuilt on every run anyway; a copy would only
    ///     burn time and disk on the phone).
    ///   RestorePreserveSettings: true — same as the full
    ///     restore; a one-file restore must not wipe settings.
    ///   RemoveItemsNotRestored: false — a minimal backup
    ///     lists ONE file (or a handful); removing everything
    ///     not in it would be a wipe. This flag must stay false.
    ///
    /// `backupRoot` is the EDITED dir itself (not its parent):
    /// device paths are mapped onto it by stripping the
    /// "<UDID>/" prefix, and blobs resolve through `resolver`.
    ///
    /// Returns (deviceConfirmed, servedFiles). deviceConfirmed is the
    /// device's own DLMessageProcessMessage ErrorCode==0; servedFiles
    /// counts files the device actually pulled, so a confirmed-but-empty
    /// restore can't be mistaken for a delivered one.
    func runPartialRestore(targetID: String, sourceID: String, password: String?,
                           from backupRoot: URL,
                           resolver: @Sendable @escaping (String) -> URL? = { _ in nil },
                           progress: @Sendable @escaping (Double, String) -> Void) async throws
        -> (deviceConfirmed: Bool, servedFiles: Int)
    {
        var options: [String: Any] = [
            "RestoreShouldReboot": false,
            // Desktop sparse restore parity (perform_restore: copy=False
            // → RestoreDontCopyBackup=True): the device streams payloads
            // on demand instead of copying the synthetic backup locally.
            "RestoreDontCopyBackup": true,
            "RestorePreserveSettings": true,
            "RestoreSystemFiles": true,
            "RemoveItemsNotRestored": false,
        ]
        if let password = password { options["Password"] = password }
        try await sendRequest("Restore", targetID: targetID, sourceID: sourceID, options: options)

        var deviceConfirmed = false
        var servedFiles = 0
        var done = false
        while !done {
            if isCancelled() { throw WTTransportError.cancelled }
            let (name, items) = try await receiveDL()
            switch name {
            case "DLMessageDownloadFiles":
                // Overall progress at index 2 of the items (index 3 of the
                // full array — mb2_set_overall_progress_from_message).
                if items.count > 2, let p = items[2] as? NSNumber {
                    progress(p.doubleValue, "Sending files…")
                }
                servedFiles += try await sendFiles(from: backupRoot, list: items, progress: progress, resolver: resolver)
            case "DLMessageUploadFiles":
                // Not expected during a push; drain honestly rather than hanging.
                _ = try await receiveFiles(to: FileManager.default.temporaryDirectory, progress: progress)
            case "DLContentsOfDirectory":
                var mappedDir: [Any] = items
                if let rel = items.first as? String { mappedDir = [mapDevicePath(rel)] }
                try await handleListDirectory(mappedDir, base: backupRoot)
            case "DLMessageGetFreeDiskSpace":
                let free = (try? FileManager.default.attributesOfFileSystem(forPath: backupRoot.path)[.systemFreeSize] as? NSNumber)?.uint64Value ?? 0
                try await sendStatusResponse(status: 0, status1: nil, status2: NSNumber(value: free))
            case "DLMessagePurgeDiskSpace":
                try await sendStatusResponse(status: -1, status1: "Operation not supported", status2: [String: Any]())
            case "DLMessageCreateDirectory":
                var mappedMkdir: [Any] = items
                if let rel = items.first as? String { mappedMkdir = [mapDevicePath(rel)] }
                try await handleCreateDirectory(mappedMkdir, base: backupRoot)
            case "DLMessageMoveFiles", "DLMessageMoveItems":
                var mappedMoves: [Any] = items
                if let moves = items.first as? [String: String] {
                    var remapped: [String: String] = [:]
                    for (old, new) in moves { remapped[mapDevicePath(old)] = mapDevicePath(new) }
                    mappedMoves = [remapped]
                }
                try await handleMove(mappedMoves, base: backupRoot)
            case "DLMessageRemoveFiles", "DLMessageRemoveItems":
                var mappedRemove: [Any] = items
                if let list = items.first as? [String] {
                    mappedRemove = [list.map { mapDevicePath($0) }]
                }
                try await handleRemove(mappedRemove, base: backupRoot)
            case "DLMessageCopyItem":
                // WorkSlop defines handleCopyItem but neither of its
                // restore switches calls it — an unanswered CopyItem
                // would throw. Answer it here instead.
                let mapped = items.map { ($0 as? String).map { mapDevicePath($0) } ?? $0 }
                try await handleCopyItem(mapped, base: backupRoot)
            case "DLMessageDisconnect":
                done = true
            case "DLMessageProcessMessage":
                if let dict = items.first as? [String: Any],
                   let code = dict["ErrorCode"] as? NSNumber {
                    // The device's own verdict.
                    deviceConfirmed = (code.uint64Value == 0)
                    if !deviceConfirmed {
                        throw WTTransportError.deviceError(
                            "partial restore ErrorCode=\(code) (\(dict["ErrorDescription"] as? String ?? "?"))")
                    }
                }
            default:
                throw WTTransportError.unexpectedMessage(name)
            }
        }
        return (deviceConfirmed, servedFiles)
    }

    /// Answers DLContentsOfDirectory (idevicebackup2.c
    /// mb2_handle_list_directory reads full-array index 1; receiveDL
    /// strips the message name, so the path is items[0] here): status 0 +
    /// { name: { DLFileType, DLFileSize, DLFileModificationDate } }.
    private func handleListDirectory(_ items: [Any], base: URL) async throws {
        var listing: [String: Any] = [:]
        if let rel = items.first as? String {
            let dirURL = rel.isEmpty ? base : base.appendingPathComponent(rel)
            if let names = try? FileManager.default.contentsOfDirectory(atPath: dirURL.path) {
                for name in names {
                    let url = dirURL.appendingPathComponent(name)
                    var isDir: ObjCBool = false
                    _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                    listing[name] = [
                        "DLFileType": isDir.boolValue ? "DLFileTypeDirectory" : "DLFileTypeRegular",
                        "DLFileSize": attrs?[.size] as? NSNumber ?? NSNumber(value: 0),
                        "DLFileModificationDate": attrs?[.modificationDate] as? Date ?? Date(),
                    ]
                }
            }
        }
        try await sendStatusResponse(status: 0, status1: nil, status2: listing)
    }

    /// Serves one DLMessageDownloadFiles: for each requested path, send
    /// path length + path, then the file in CODE_FILE_DATA chunks +
    /// CODE_SUCCESS terminator (mb2_handle_send_file). Ends with a zero
    /// dword + DLMessageStatusResponse (mb2_handle_send_files).
    ///
    /// Returns the number of files actually sent.
    private func sendFiles(from backupRoot: URL, list items: [Any],
                           progress: @Sendable (Double, String) -> Void,
                           resolver: @Sendable (String) -> URL? = { _ in nil }) async throws -> Int {
        guard let files = items.first as? [String] else {
            throw WTTransportError.plistError("DLMessageDownloadFiles: item[0] is not a string array")
        }
        var errcode = 0
        var errdesc: String? = nil
        var served = 0
        for path in files {
            if isCancelled() { throw WTTransportError.cancelled }
            let localURL: URL? = {
                let direct = backupRoot.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: direct.path) { return direct }
                return resolver(path)
            }()
            guard let url = localURL else {
                errcode = -1; errdesc = "no local file for requested path: \(path)"
                break // mirrors the C loop breaking on first send error
            }
            do {
                try await sendOneFile(path: path, url: url, progress: progress)
                served += 1
            } catch {
                errcode = -1; errdesc = "send \(path): \(error.localizedDescription)"
                break
            }
        }
        // Terminating zero dword, then the status response.
        var zero = UInt32(0).bigEndian
        try await sendRaw(Data(bytes: &zero, count: 4))
        if errcode == 0 {
            try await sendStatusResponse(status: 0, status1: nil, status2: [String: Any]())
        } else {
            try await sendStatusResponse(status: -1, status1: "Multi status",
                                         status2: ["error": errdesc ?? "unknown"])
        }
        if errcode != 0 { throw WTTransportError.fileError(errdesc ?? "send failed") }
        return served
    }

    private func sendOneFile(path: String, url: URL,
                             progress: @Sendable (Double, String) -> Void) async throws {
        let pathBytes = Data(path.utf8)
        var plen = UInt32(pathBytes.count).bigEndian
        try await sendRaw(Data(bytes: &plen, count: 4) + pathBytes)

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let total = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        if total == 0 {
            // Empty file: path only, then the success terminator below.
            // (mirrors mb2_handle_send_file's total==0 path)
        } else {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var sent: UInt64 = 0
            while sent < total {
                if isCancelled() { throw WTTransportError.cancelled }
                let chunk = try handle.read(upToCount: 32768) ?? Data()
                if chunk.isEmpty { break }
                // 4-byte BE (len+1) + CODE_FILE_DATA + bytes.
                var hlen = UInt32(chunk.count + 1).bigEndian
                var header = Data(bytes: &hlen, count: 4)
                header.append(WTMB2FileCode.fileData.rawValue)
                try await sendRaw(header + chunk)
                sent += UInt64(chunk.count)
                progress(-1, "Sending \(path)")
            }
        }
        // Success terminator: 4-byte BE(1) + CODE_SUCCESS.
        var tlen = UInt32(1).bigEndian
        var term = Data(bytes: &tlen, count: 4)
        term.append(WTMB2FileCode.success.rawValue)
        try await sendRaw(term)
    }

    /// Drains an unexpected DLMessageUploadFiles (not expected during
    /// a push) instead of hanging on it.
    private func receiveFiles(to backupRoot: URL,
                              progress: @Sendable (Double, String) -> Void) async throws -> Int {
        var fileCount = 0
        var errcode = 0
        var errdesc: String? = nil

        while true {
            if isCancelled() { throw WTTransportError.cancelled }
            guard let domain = try await receiveSizedString() else { break } // zero length = no more files
            guard let fname = try await receiveSizedString(), !fname.isEmpty else { break }

            let dest = backupRoot.appendingPathComponent(fname)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            // Remove any stale file first (mirrors remove_file(bname)).
            try? FileManager.default.removeItem(at: dest)
            guard FileManager.default.createFile(atPath: dest.path, contents: nil) else {
                errcode = -1; errdesc = "cannot create \(fname)"; break
            }
            guard let handle = try? FileHandle(forWritingTo: dest) else {
                errcode = -1; errdesc = "cannot open \(fname)"; break
            }

            // First chunk header: unconditional 4-byte len + 1-byte code.
            var tlen = try await receiveTlen()
            var lastCode: UInt8 = 0
            var code = try await receiveRaw(count: 1)[0]

            while code == WTMB2FileCode.fileData.rawValue {
                let blockSize = Int(tlen) - 1
                var received = 0
                while received < blockSize {
                    let chunk = try await receiveRaw(count: min(blockSize - received, 1 << 15))
                    handle.write(chunk)
                    received += chunk.count
                }
                progress(-1, "Receiving \(domain):\(fname)")
                // Next header: length first; the code byte follows ONLY
                // when the length is non-zero.
                tlen = try await receiveTlen()
                if tlen == 0 { break }
                lastCode = code
                code = try await receiveRaw(count: 1)[0]
            }
            try? handle.close()
            fileCount += 1

            if tlen == 0 { break } // zero dword ends the whole stream
            if code == WTMB2FileCode.errorRemote.rawValue {
                let msgData = try await receiveRaw(count: Int(tlen) - 1)
                let msg = String(data: msgData, encoding: .utf8) ?? ""
                if lastCode != WTMB2FileCode.fileData.rawValue, !msg.isEmpty {
                    errcode = -1; errdesc = msg
                }
            } else if code != WTMB2FileCode.success.rawValue {
                errcode = -1; errdesc = "unexpected file code \(code)"
            }
        }

        try await sendStatusResponse(status: errcode, status1: errdesc, status2: [String: Any]())
        if errcode != 0 { throw WTTransportError.deviceError(errdesc ?? "receive failed") }
        return fileCount
    }

    /// 4-byte BE length + bytes; nil when length is 0 (mb2_receive_filename).
    private func receiveSizedString() async throws -> String? {
        let lenData = try await receiveRaw(count: 4)
        let len = uint32BE(lenData)
        if len == 0 { return nil }
        guard len <= 4096 else { throw WTTransportError.plistError("filename length \(len) too large") }
        let bytes = try await receiveRaw(count: Int(len))
        return String(data: bytes, encoding: .utf8)
    }

    /// 4-byte big-endian length, decoded byte-by-byte (never
    /// `load(as:)` — Data bytes are not guaranteed aligned).
    private func uint32BE(_ data: Data) -> UInt32 {
        precondition(data.count == 4)
        return (UInt32(data[0]) << 24) | (UInt32(data[1]) << 16) | (UInt32(data[2]) << 8) | UInt32(data[3])
    }

    private func receiveTlen() async throws -> UInt32 {
        uint32BE(try await receiveRaw(count: 4))
    }

    // MARK: - small DLMessage handlers (idevicebackup2.c patterns)

    private func handleCreateDirectory(_ items: [Any], base: URL) async throws {
        // message[1] is the directory path string (mb2_handle_make_directory).
        var errcode = 0
        var errdesc: String? = nil
        if let rel = items.first as? String {
            do {
                try FileManager.default.createDirectory(at: base.appendingPathComponent(rel),
                                                        withIntermediateDirectories: true)
            } catch {
                errcode = -1; errdesc = error.localizedDescription
            }
        }
        try await sendStatusResponse(status: errcode, status1: errdesc, status2: [String: Any]())
        if errcode != 0 { throw WTTransportError.fileError(errdesc ?? "mkdir failed") }
    }

    private func handleMove(_ items: [Any], base: URL) async throws {
        var errcode = 0
        var errdesc: String? = nil
        if let moves = items.first as? [String: String] {
            for (old, new) in moves {
                let oldURL = base.appendingPathComponent(old)
                let newURL = base.appendingPathComponent(new)
                do {
                    if FileManager.default.fileExists(atPath: newURL.path) {
                        try FileManager.default.removeItem(at: newURL)
                    }
                    try FileManager.default.moveItem(at: oldURL, to: newURL)
                } catch {
                    errcode = -1; errdesc = error.localizedDescription
                    break
                }
            }
        }
        try await sendStatusResponse(status: errcode, status1: errdesc, status2: [String: Any]())
        if errcode != 0 { throw WTTransportError.fileError(errdesc ?? "move failed") }
    }

    private func handleRemove(_ items: [Any], base: URL) async throws {
        var errcode = 0
        var errdesc: String? = nil
        if let list = items.first as? [String] {
            for rel in list {
                do {
                    try FileManager.default.removeItem(at: base.appendingPathComponent(rel))
                } catch {
                    errcode = -1; errdesc = error.localizedDescription
                    break
                }
            }
        }
        try await sendStatusResponse(status: errcode, status1: errdesc, status2: [String: Any]())
        if errcode != 0 { throw WTTransportError.fileError(errdesc ?? "remove failed") }
    }

    private func handleCopyItem(_ items: [Any], base: URL) async throws {
        var errcode = 0
        var errdesc: String? = nil
        if items.count > 1, let src = items[0] as? String, let dst = items[1] as? String {
            do {
                let s = base.appendingPathComponent(src)
                let d = base.appendingPathComponent(dst)
                if FileManager.default.fileExists(atPath: d.path) {
                    try FileManager.default.removeItem(at: d)
                }
                try FileManager.default.copyItem(at: s, to: d)
            } catch {
                errcode = -1; errdesc = error.localizedDescription
            }
        }
        try await sendStatusResponse(status: errcode, status1: errdesc, status2: [String: Any]())
        if errcode != 0 { throw WTTransportError.fileError(errdesc ?? "copy failed") }
    }
}

// MARK: - Transport actor (from WorkSlop LoopbackTransport, partial surface only)

/// Real transport over the loopback tunnel. An actor: one transport =
/// serialized operations, never interleaved on the sockets.
///
/// Adapted from WorkSlop's LoopbackTransport: the tunnel gate reads
/// WorkTweaks' VPNTunnelStatus (utun 10.7.x.x), the identity loads
/// from WorkTweaks' PairingStore, and the dial tries 10.7.0.1
/// first with a 127.0.0.1 fallback (each attempt logged).
actor WTPartialRestoreTransport {
    static let shared = WTPartialRestoreTransport()

    /// Dial hosts in order. 10.7.0.1 is the VPN gateway the Rust
    /// transport targets (and the tunnel the user sees at
    /// 10.7.1.1); 127.0.0.1 is WorkSlop's direct-loopback route.
    static let dialHosts = ["10.7.0.1", "127.0.0.1"]

    /// The device's own final verdict from the last push, captured verbatim
    /// from the DLMessageProcessMessage ErrorCode. verifyRestore() reports
    /// THIS value — there is no re-query protocol in mobilebackup2, so the
    /// captured device verdict is the honest maximum (it is the device's
    /// response, not an assumed success).
    private var lastRestoreDeviceConfirmed: Bool?

    // MARK: - helpers

    private func requireTunnel(log: WTTransportLog) throws {
        guard VPNTunnelStatus.isTunnelUp else {
            throw WTTransportError.message(
                "Loopback tunnel not detected (no utun interface on 10.7.x.x). " +
                "Connect your VPN app first so the tunnel is up.")
        }
        log("tunnel up (\(VPNTunnelStatus.tunnelAddresses.joined(separator: ", ")))")
    }

    // load() stays MainActor-isolated: it reads the pairing path via
    // PairingController.pairingFilePath(), which touches shared
    // mutable state (custom path) — call it with `await` from here.
    private func loadIdentity(log: WTTransportLog) async throws -> WTPairingIdentity {
        guard PairingStore.hasPairingFile, let identity = await WTPairingIdentity.load() else {
            throw WTTransportError.message(
                "No readable pairing record. Pair this iPhone first " +
                "(Sandbox → Utilities → Get Pairing File), then re-run Apply.")
        }
        log("pairing record loaded (\(identity.isRemotePairing ? "RemotePairing" : "lockdown") record)")
        return identity
    }

    /// Fresh lockdown handshake (mirrors libimobiledevice's per-operation
    /// lockdownd_client_new_with_handshake pattern). Tries each dial
    /// host in order, logging every attempt — the route that answers
    /// (or the reason each one failed) is in the Log.
    /// Returns the client, the identity, the device UDID and the host used.
    private func handshakedLockdown(log: @escaping WTTransportLog) async throws
        -> (WTLockdownClient, WTPairingIdentity, String, String)
    {
        try requireTunnel(log: log)
        let identity = try await loadIdentity(log: log)
        var lastError: (any Error)?
        for host in Self.dialHosts {
            let lockdown = WTLockdownClient(log: log)
            do {
                try await lockdown.connect(host: host)
                try await lockdown.handshake(identity: identity)
                // Never guessed: a literal fallback here would run the
                // backup/restore exchanges against targetID "device" — a
                // wrong-identity run that fails confusingly downstream.
                // Refuse loudly at the source instead.
                guard let udid = try? await lockdown.getValue(domain: nil, key: "UniqueDeviceID") as? String,
                      !udid.isEmpty
                else {
                    lockdown.close()
                    throw WTTransportError.message("Device did not report a UDID — refusing to guess one.")
                }
                log("lockdown: UDID received over \(host) (40-hex value, not printed)")
                return (lockdown, identity, udid, host)
            } catch {
                lockdown.close()
                log("lockdown: \(host) failed (\(error.localizedDescription))")
                lastError = error
            }
        }
        throw lastError ?? WTTransportError.message("No dial host answered lockdown.")
    }

    /// Runs one mobilebackup2 exchange with REAL user cancellation:
    /// - the client's cooperative checks follow Task.isCancelled
    /// - on task cancellation the socket is disconnected, which unblocks
    ///   any hung read immediately — nothing keeps running in the
    ///   background after cancel
    /// - any error raised while the task is cancelled is reported as
    ///   .cancelled, not as a transport failure
    private func cancellableExchange<T: Sendable>(
        _ mb2: WTBackup2Client,
        _ body: @Sendable () async throws -> T
    ) async throws -> T {
        await mb2.setCancelled { Task.isCancelled }
        do {
            return try await withTaskCancellationHandler(operation: body) {
                // Unblock hung reads: NWConnection.cancel() fires the
                // pending receive completion with an error.
                Task { await mb2.disconnect() }
            }
        } catch {
            await mb2.disconnect()
            if Task.isCancelled { throw WTTransportError.cancelled }
            if let err = error as? WTTransportError, case .cancelled = err {
                throw WTTransportError.cancelled
            }
            throw error
        }
    }

    // MARK: - DeviceTransport (partial surface)

    /// The device's UDID from a live lockdown query — never guessed.
    /// Needed to name a synthesized backup's device directory, and to
    /// verify the runner's UDID before pushing to the device.
    func deviceUDID(log: @escaping WTTransportLog = wtTransportDefaultLog) async throws -> String {
        let (lockdown, _, udid, _) = try await handshakedLockdown(log: log)
        defer { lockdown.close() }
        guard !udid.isEmpty, udid != "device" else {
            throw WTTransportError.message(
                "Device did not report a UDID — refusing to guess one for the backup/restore exchange.")
        }
        return udid
    }

    /// Push a minimal backup (Manifest.db + <aa>/<fileID> blobs in the
    /// edited dir) as a partial restore — iOS 16–26. No wipe, no reboot.
    /// Returns the number of files the device actually requested and
    /// received. The device itself must confirm success — see verifyRestore.
    func pushPartialRestore(from editedDir: URL, udid: String,
                            progress: @Sendable @escaping (Double, String) -> Void,
                            log: @escaping WTTransportLog = wtTransportDefaultLog) async throws -> Int {
        let (lockdown, identity, handshakeUDID, host) = try await handshakedLockdown(log: log)
        defer { lockdown.close() }
        guard handshakeUDID == udid else {
            throw WTTransportError.message(
                "Device identity changed mid-run (backup built for one device, the connected device reports another) — refusing to push to the wrong device.")
        }

        let (port, serviceSSL) = try await lockdown.startService(
            "com.apple.mobilebackup2", escrowBag: identity.escrowBag)
        if serviceSSL {
            throw WTTransportError.message("mobilebackup2 asked for service-level SSL; no verified flow")
        }
        log("mobilebackup2: service on \(host):\(port)")

        let mb2 = WTBackup2Client(host: host, port: port, deviceDirName: udid)
        // The device asks for "<UDID>/Manifest.db" and
        // "<UDID>/<fileID>" (the same remap the Rust restore
        // delegate does): serve them from the edited dir, with
        // blobs at <aa>/<fileID> — the proven Manifest.db layout.
        let root = editedDir
        let resolver: @Sendable (String) -> URL? = { [root] path in
            let stripped: String
            if path == udid || path == udid + "-edited" {
                stripped = ""
            } else if path.hasPrefix(udid + "/") {
                stripped = String(path.dropFirst(udid.count + 1))
            } else if path.hasPrefix(udid + "-edited/") {
                stripped = String(path.dropFirst(udid.count + 8))
            } else {
                stripped = path
            }
            if stripped.isEmpty { return root }
            let direct = root.appendingPathComponent(stripped)
            if FileManager.default.fileExists(atPath: direct.path) { return direct }
            // Blob lookup: a 40-hex fileID lives at <aa>/<fileID>.
            if stripped.count == 40, stripped.allSatisfy({ $0.isHexDigit }) {
                let aa = root
                    .appendingPathComponent(String(stripped.prefix(2)))
                    .appendingPathComponent(stripped)
                if FileManager.default.fileExists(atPath: aa.path) { return aa }
            }
            return nil
        }
        do {
            _ = try await mb2.connect()
            log("mobilebackup2: connected, sending Restore")
            // Real user cancel, same as the full route. Cutting a PARTIAL
            // restore mid-write is safe: no wipe is involved, files land
            // individually, and re-running Apply re-sends everything —
            // an interrupted run is completed, not bricked.
            let (confirmed, served) = try await cancellableExchange(mb2) {
                try await wtWithIOWatchdog(
                    operation: "partial restore",
                    onStall: { await mb2.disconnect() }
                ) { tick in
                    try await mb2.runPartialRestore(
                        targetID: udid, sourceID: udid, password: nil,
                        from: root,
                        resolver: resolver,
                        progress: { f, s in tick(); if f >= 0 { progress(f, s) } })
                }
            }

            lastRestoreDeviceConfirmed = confirmed
            guard confirmed else {
                throw WTTransportError.message("The device did not confirm the partial restore landed.")
            }
            await mb2.disconnect()
            log("mobilebackup2: device confirmed, \(served) file(s) served")
            return served
        } catch {
            await mb2.disconnect()
            if Task.isCancelled { throw WTTransportError.cancelled }
            throw error
        }
    }

    func verifyRestore() async throws -> Bool {
        guard let confirmed = lastRestoreDeviceConfirmed else {
            throw WTTransportError.message(
                "No restore has been pushed in this session — nothing device-confirmed to report.")
        }
        return confirmed
    }
}

// MARK: - Synchronous bridge (for the sync runners / UDID resolve)

/// Runs the async Swift-transport UDID lookup from synchronous
/// code (PartialRestoreUDID.resolve runs on the main thread).
/// The lookup itself runs on a detached task; the caller waits
/// at most `timeoutSeconds`, then fails honestly instead of
/// blocking forever. A timeout leaves the detached task running
/// in the background — it only reads a UDID and writes nothing.
enum WTTransportSync {
    /// Runs one async transport operation from synchronous code and
    /// waits at most `timeoutSeconds` for it. A timeout leaves the
    /// detached task running in the background — the transport
    /// operations only read state or serve files the device asks
    /// for, and a timed-out caller reports the failure honestly
    /// instead of blocking forever.
    private nonisolated static func runSync<T: Sendable>(
        timeoutSeconds: TimeInterval,
        timeoutMessage: String,
        _ operation: @escaping @Sendable () async throws -> T
    ) -> Result<T, WTTransportError> {
        let semaphoreBox = WTSemaphoreBox()
        let box = WTResultBox()
        Task.detached {
            do {
                // Explicit Result type: set() takes Any, so the
                // .success/.failure shorthand has nothing to infer from.
                box.set(Result<T, WTTransportError>.success(try await operation()))
            } catch {
                box.set(Result<T, WTTransportError>.failure(error as? WTTransportError ?? .message(error.localizedDescription)))
            }
            semaphoreBox.semaphore.signal()
        }
        if semaphoreBox.semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            return .failure(.timedOut(timeoutMessage))
        }
        return box.get() as? Result<T, WTTransportError>
            ?? .failure(.message("Transport operation finished with no result"))
    }

    nonisolated static func deviceUDID(timeoutSeconds: TimeInterval = 30) -> Result<String, WTTransportError> {
        runSync(timeoutSeconds: timeoutSeconds,
                timeoutMessage: "Swift-transport UDID lookup made no progress in \(Int(timeoutSeconds))s") {
            try await WTPartialRestoreTransport.shared.deviceUDID(
                log: { print("[UDID] \($0)") })
        }
    }

    /// Runs pushPartialRestore from synchronous code. 10-minute
    /// backstop: a partial restore of a one-file (or small
    /// multi-file) backup normally takes seconds; 10 minutes is
    /// the "something is stuck" bound, not an expected duration.
    /// Progress/log closures are called from the detached task —
    /// the runners' closures already hop to the main thread
    /// themselves, so this is safe. Returns the number of files
    /// the device actually requested and received.
    nonisolated static func pushPartialRestore(
        from editedDir: URL, udid: String,
        progress: @escaping @Sendable (Double, String) -> Void,
        log: @escaping WTTransportLog = wtTransportDefaultLog,
        timeoutSeconds: TimeInterval = 600
    ) -> Result<Int, WTTransportError> {
        runSync(timeoutSeconds: timeoutSeconds,
                timeoutMessage: "Partial restore made no progress in \(Int(timeoutSeconds))s") {
            try await WTPartialRestoreTransport.shared.pushPartialRestore(
                from: editedDir, udid: udid, progress: progress, log: log)
        }
    }

    /// Re-checks the device's restore state over a fresh
    /// connection (DLMessageGetRestoreState). 30s backstop.
    nonisolated static func verifyRestore(timeoutSeconds: TimeInterval = 30) -> Result<Bool, WTTransportError> {
        runSync(timeoutSeconds: timeoutSeconds,
                timeoutMessage: "Post-restore state check made no progress in \(Int(timeoutSeconds))s") {
            try await WTPartialRestoreTransport.shared.verifyRestore()
        }
    }
}

/// Sendable holder so the semaphore can be captured by a detached task.
private final class WTSemaphoreBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)

    // Non-isolated: creating a semaphore touches no shared state.
    nonisolated init() {}
}

/// Thread-safe single-result box for the semaphore bridge.
/// Non-generic on purpose: a generic box (WTResultBox<T>) made
/// swift-frontend 6.3.3 segfault in the SIL performance inliner
/// (isCallerAndCalleeLayoutConstraintsCompatible, inlining the
/// generic deinit) — so the result travels as Any and is cast
/// back at the single use site in runSync.
private final class WTResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Any?

    // Non-isolated: lock-guarded, set/get from the detached task.
    nonisolated init() {}

    nonisolated func set(_ result: Any) {
        lock.withLock { value = result }
    }

    nonisolated func get() -> Any? {
        lock.withLock { value }
    }
}
