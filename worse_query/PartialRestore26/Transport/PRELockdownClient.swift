// PRELockdownClient.swift — PartialRestoreEngine
//
// lockdownd client, written from the public protocol shape
// (libimobiledevice's lockdownd: QueryType / GetValue / StartSession /
// StartService, plist messages over a length-prefixed socket).
//
// Flow:
//   1. Connect (plaintext) to the tunnel endpoint.
//   2. QueryType — expect Type "com.apple.mobile.lockdown".
//   3. GetValue — read ProductType, ProductVersion, SerialNumber,
//      UniqueDeviceID (UDID / Target Identifier), DeviceName.
//   4. StartSession with HostID + SystemBUID from the pairing record.
//      If the reply sets EnableSessionSSL, open a NEW TLS connection
//      (mutual TLS with the pairing identity) and repeat the handshake
//      over it. Whether lockdownd accepts a fresh TLS connection with a
//      repeated StartSession — instead of an in-place upgrade — is an
//      OPEN UNKNOWN to be proven on device (see docs/TRANSPORT.md).
//   5. StartService("com.apple.mobilebackup2") — returns a port and
//      EnableServiceSSL; the caller then opens the service connection.
//
// The endpoint (host + port) is supplied by the caller: on-device the
// phone's own lockdown service is reachable only through a tunnel
// interface (see docs/TRANSPORT.md). This file never assumes an address.

import Foundation
import Network
import Security

final class PRELockdownClient {
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private let label: String
    private var socket: PREPlistSocket?
    private var sessionID: String?

    init(host: String, port: UInt16, label: String = "PartialRestoreEngine") {
        self.host = NWEndpoint.Host(host)
        self.port = NWEndpoint.Port(rawValue: port)!
        self.label = label
    }

    // MARK: - Session

    /// Full handshake. Returns the device identity read from lockdownd.
    func connect(pairing: PREPairingRecord) async throws -> PREDeviceIdentity {
        // Plaintext first: QueryType + GetValue + StartSession.
        let plain = PREPlistSocket(connection: NWConnection(host: host, port: port, using: .tcp))
        try await plain.start()
        socket = plain

        let typeReply = try await request(["Request": "QueryType"])
        guard (typeReply["Type"] as? String) == "com.apple.mobile.lockdown" else {
            throw PREError.lockdownRejected("QueryType returned unexpected Type: \(typeReply["Type"] ?? "nil")")
        }

        let identity = try await readIdentity()

        // WorkTweaks port adaptation: SystemBUID is sent only when the
        // pairing record actually has one (classic records do; a record
        // without it must not send an empty string).
        var sessionMessage: [String: Any] = [
            "Request": "StartSession",
            "HostID": pairing.hostID,
        ]
        if !pairing.systemBUID.isEmpty { sessionMessage["SystemBUID"] = pairing.systemBUID }
        let sessionReply = try await request(sessionMessage)
        guard let sessionID = sessionReply["SessionID"] as? String else {
            throw PREError.sessionFailed("StartSession reply has no SessionID: \(sessionReply["Error"] ?? "unknown")")
        }
        self.sessionID = sessionID

        if (sessionReply["EnableSessionSSL"] as? Bool) == true {
            // Reconnect with mutual TLS and repeat the handshake.
            // OPEN UNKNOWN: fresh-TLS reconnect vs in-place upgrade.
            try await startSecureSession(pairing: pairing)
        }
        return identity
    }

    /// Open a TLS connection (pairing identity + root-cert trust) and
    /// repeat QueryType + StartSession over it.
    private func startSecureSession(pairing: PREPairingRecord) async throws {
        let parameters = try PRETLSSession.parameters(pairing: pairing)
        let secure = PREPlistSocket(connection: NWConnection(host: host, port: port, using: parameters))
        try await secure.start()
        socket?.cancel()
        socket = secure

        let typeReply = try await request(["Request": "QueryType"])
        guard (typeReply["Type"] as? String) == "com.apple.mobile.lockdown" else {
            throw PREError.lockdownRejected("secure QueryType returned unexpected Type")
        }
        // WorkTweaks port adaptation: see connect() — SystemBUID only
        // when the pairing record has one.
        var secureSessionMessage: [String: Any] = [
            "Request": "StartSession",
            "HostID": pairing.hostID,
        ]
        if !pairing.systemBUID.isEmpty { secureSessionMessage["SystemBUID"] = pairing.systemBUID }
        let sessionReply = try await request(secureSessionMessage)
        guard let sessionID = sessionReply["SessionID"] as? String else {
            throw PREError.sessionFailed("secure StartSession reply has no SessionID")
        }
        self.sessionID = sessionID
    }

    /// Ask lockdownd to start a service. Returns (port, wantsSSL).
    func startService(_ service: String) async throws -> (port: UInt16, wantsSSL: Bool) {
        let reply = try await request(["Request": "StartService", "Service": service])
        guard let port = reply["Port"] as? Int else {
            throw PREError.serviceStartFailed("StartService(\(service)) failed: \(reply["Error"] ?? "unknown")")
        }
        let wantsSSL = (reply["EnableServiceSSL"] as? Bool) ?? false
        return (UInt16(port), wantsSSL)
    }

    func disconnect() {
        socket?.cancel()
        socket = nil
        sessionID = nil
    }

    // MARK: - Values

    private func readIdentity() async throws -> PREDeviceIdentity {
        func value(_ key: String) async throws -> String {
            let reply = try await request(["Request": "GetValue", "Key": key])
            guard let value = reply["Value"] as? String else {
                throw PREError.lockdownRejected("GetValue(\(key)) returned no string: \(reply["Error"] ?? "unknown")")
            }
            return value
        }
        return PREDeviceIdentity(
            productType: try await value("ProductType"),
            productVersion: try await value("ProductVersion"),
            buildVersion: try await value("BuildVersion"),
            serialNumber: try await value("SerialNumber"),
            targetIdentifier: try await value("UniqueDeviceID"),
            deviceName: (try? await value("DeviceName")) ?? "iPhone"
        )
    }

    // MARK: - Request / reply

    private func request(_ message: [String: Any]) async throws -> [String: Any] {
        guard let socket else { throw PREError.notConnected("no lockdown socket") }
        var full = message
        full["Label"] = label
        try await socket.sendPlist(full)
        guard let reply = try await socket.receivePlist() else {
            throw PREError.socketClosed("lockdownd closed the connection")
        }
        return reply
    }
}
