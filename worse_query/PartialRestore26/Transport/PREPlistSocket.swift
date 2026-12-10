// PREPlistSocket.swift — PartialRestoreEngine
//
// Length-prefixed binary-plist socket transport.
//
// Both lockdownd and mobilebackup2 speak the same framing on the wire:
// every message is a binary plist preceded by a 4-byte big-endian length.
// This file knows NOTHING about lockdown or backup semantics — it only
// moves framed plists across a TCP connection.
//
// The connection itself is supplied by the caller (see PRETunnelConnector
// in docs/TRANSPORT.md): on-device the phone's own lockdown service is
// only reachable through a tunnel interface, never from the app sandbox
// directly.

import Foundation
import Network

/// A single framed-plist connection.
final class PREPlistSocket {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dev.partialrestore.plistsocket")
    private var receiveBuffer = Data()
    private var closed = false

    init(connection: NWConnection) {
        self.connection = connection
    }

    /// Start the underlying connection and wait until it is ready (or fails).
    func start(timeout: TimeInterval = 10) async throws {
        // Claim-once guard: the state handler and the timeout race, and
        // the continuation must be resumed exactly once.
        final class Claim: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            func claim() -> Bool {
                lock.lock(); defer { lock.unlock() }
                guard !done else { return false }
                done = true
                return true
            }
        }
        let claim = Claim()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if claim.claim() { continuation.resume() }
                case .failed(let error):
                    if claim.claim() { continuation.resume(throwing: PREError.notConnected("connection failed: \(error)")) }
                case .cancelled:
                    if claim.claim() { continuation.resume(throwing: PREError.socketClosed("connection cancelled")) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                if claim.claim() {
                    continuation.resume(throwing: PREError.timeout("connection not ready after \(timeout)s"))
                }
            }
        }
    }

    func cancel() {
        closed = true
        connection.cancel()
    }

    /// Send one plist message (binary plist, 4-byte big-endian length prefix).
    func sendPlist(_ plist: [String: Any]) async throws {
        let payload: Data
        do {
            payload = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .binary, options: 0)
        } catch {
            throw PREError.invalidMessage("cannot encode plist: \(error)")
        }
        var frame = Data()
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { frame.append(contentsOf: $0) }
        frame.append(payload)
        try await send(frame)
    }

    /// Receive one plist message. Returns nil only if the peer closed cleanly.
    func receivePlist() async throws -> [String: Any]? {
        let lengthData = try await receiveExact(count: 4)
        guard !lengthData.isEmpty else { return nil }
        let length = lengthData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        guard length > 0, length <= 16 * 1024 * 1024 else {
            throw PREError.invalidMessage("implausible message length \(length)")
        }
        let payload = try await receiveExact(count: Int(length))
        guard !payload.isEmpty else { return nil }
        let object = try PropertyListSerialization.propertyList(
            from: payload, options: [], format: nil)
        guard let dict = object as? [String: Any] else {
            throw PREError.invalidMessage("message is not a dictionary")
        }
        return dict
    }

    // MARK: - Raw byte transport

    private func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: PREError.socketClosed("send failed: \(error)"))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    /// Read exactly `count` bytes, accumulating across receive callbacks.
    /// Returns empty Data only on clean EOF before any byte arrived.
    private func receiveExact(count: Int) async throws -> Data {
        while receiveBuffer.count < count {
            if closed { throw PREError.socketClosed("connection closed while reading") }
            let chunk: Data? = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                    if let error {
                        continuation.resume(throwing: PREError.socketClosed("receive failed: \(error)"))
                    } else if isComplete && (data == nil || data!.isEmpty) {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(returning: data ?? Data())
                    }
                }
            }
            guard let chunk, !chunk.isEmpty else {
                // Clean EOF.
                if receiveBuffer.isEmpty { return Data() }
                throw PREError.socketClosed("connection closed mid-message")
            }
            receiveBuffer.append(chunk)
        }
        let out = receiveBuffer.prefix(count)
        receiveBuffer.removeFirst(count)
        return Data(out)
    }
}
