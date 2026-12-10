// PREMobileBackup2Client.swift — PartialRestoreEngine
//
// mobilebackup2 (com.apple.mobilebackup2) restore client, written from
// the public protocol shape (libimobiledevice's mobilebackup2:
// DLMessage* plist messages).
//
// Restore flow (best-known shape — see docs/TRANSPORT.md for what is
// certain vs. what the first device test must prove):
//   1. Connect to the port StartService returned (TLS if EnableServiceSSL).
//   2. Send DLMessageProcessMessage { MessageName: "Restore",
//      TargetIdentifier, SourceIdentifier, RestoreOptions }.
//   3. The device DRIVES the restore: it sends DLMessageDownloadFiles
//      for the files it wants; this client answers each one with the
//      blob from the sparse backup (DLMessageUploadFiles).
//      It may also send DLMessageCreateDirectory / DLMessageRemove /
//      DLMessageMoveFiles / DLMessageCopyItem / DLMessagePing /
//      DLMessageGetFreeDiskSpace — all are acknowledged and logged.
//   4. DLMessageStatus reports progress; DLMessageDisconnect (or a
//      "Complete" status) ends the session. The phone then reboots —
//      on iOS 26 that reboot is the restore completing, not a failure.
//
// CONFIDENCE: the message NAMES are public knowledge; the exact
// nesting of RestoreOptions and the exact DownloadFiles request shape
// (domain+path vs fileID) are NOT certain from public sources. Every
// incoming message is logged with its name and keys so the first
// device test reveals the true shapes. Do not "fix" the shapes from
// guesses — fix them from the device log.

import Foundation
import Network

/// What the device asked for, resolved against the sparse backup.
struct PRERestoreFileRequest {
    var domain: String?
    var relativePath: String?
    var fileID: String?
}

/// Progress reported by the device during a restore.
struct PRERestoreProgress {
    /// 0...100 when the device reports a percentage, else nil.
    var percent: Int?
    /// The device's status string, e.g. "Restoring", "Complete".
    var status: String
    var message: String?
}

final class PREMobileBackup2Client {
    private let host: NWEndpoint.Host
    private var socket: PREPlistSocket?
    /// Called for every incoming message (name + keys) — the device log.
    var onMessage: ((String, [String: Any]) -> Void)?
    /// Called on progress updates.
    var onProgress: ((PRERestoreProgress) -> Void)?
    /// Called with the cumulative number of files served to the device.
    /// WorkTweaks port adaptation: the bridge maps this onto the
    /// runners' filesDone progress value.
    var onFilesServed: ((Int) -> Void)?
    /// Files served so far in this restore (counted in serveDownloadFiles).
    private var servedFileCount = 0

    init(host: String) {
        self.host = NWEndpoint.Host(host)
    }

    func connect(port: UInt16, wantsSSL: Bool, pairing: PREPairingRecord?) async throws {
        let parameters: NWParameters
        if wantsSSL {
            guard let pairing else {
                throw PREError.pairingMissing("service requires SSL but no pairing record was given")
            }
            parameters = try PRETLSSession.parameters(pairing: pairing)
        } else {
            parameters = .tcp
        }
        let socket = PREPlistSocket(connection: NWConnection(
            host: host, port: NWEndpoint.Port(rawValue: port)!, using: parameters))
        try await socket.start()
        self.socket = socket
    }

    func disconnect() {
        socket?.cancel()
        socket = nil
    }

    // MARK: - Restore

    /// Run a restore of `backup` and drive the file-serving loop until
    /// the device finishes or disconnects. Returns when the device
    /// reports completion.
    func restore(
        backup: PRESparseBackup,
        targetIdentifier: String,
        sourceIdentifier: String,
        options: PRERestoreOptions
    ) async throws {
        guard let socket else { throw PREError.notConnected("no mobilebackup2 socket") }

        // OPEN UNKNOWN #1: the exact nesting of the Restore request.
        // Shape A (sent here): top-level MessageName "Restore" with
        // TargetIdentifier / SourceIdentifier / RestoreOptions.
        // Shape B (alternative, if the device rejects A): a
        // DLMessageProcessMessage wrapping the same fields.
        // The device's reply (logged via onMessage) decides. Do not
        // guess — change this only from the device log.
        let request: [String: Any] = [
            "MessageName": "Restore",
            "TargetIdentifier": targetIdentifier,
            "SourceIdentifier": sourceIdentifier,
            "RestoreOptions": options.asDictionary,
        ]
        try await send(request)

        // The device drives from here: serve files until it is done.
        while true {
            guard let message = try await socket.receivePlist() else {
                throw PREError.socketClosed("mobilebackup2 closed the connection mid-restore")
            }
            let name = (message["MessageName"] as? String) ?? "(no MessageName)"
            onMessage?(name, message)
            switch name {
            case "DLMessageDownloadFiles":
                try await serveDownloadFiles(message, backup: backup)
            case "DLMessageCreateDirectory", "DLMessageRemove",
                 "DLMessageMoveFiles", "DLMessageCopyItem":
                // The device tells us what it created/removed/moved.
                // A sparse restore needs no host action for these; the
                // acknowledgement is the empty reply below.
                try await send(["MessageName": name, "Result": "OK"])
            case "DLMessageGetFreeDiskSpace":
                // Asked during backup, not restore; answer generously
                // and let the device decide.
                try await send(["MessageName": name, "FreeSpace": 8_589_934_592])
            case "DLMessagePing":
                try await send(["MessageName": "DLMessagePing"])
            case "DLMessageStatus":
                let status = (message["Status"] as? String) ?? ""
                let percent = message["PercentComplete"] as? Int
                onProgress?(PRERestoreProgress(
                    percent: percent, status: status,
                    message: message["Message"] as? String))
                if status == "Complete" { return }
                if (message["Error"] as? String) != nil {
                    throw PREError.restoreRejected("device status error: \(message)")
                }
            case "DLMessageDisconnect":
                return
            case "DLMessageProcessMessage":
                // The device may answer our Restore request with a
                // process message of its own; a "Complete" status ends it.
                if (message["Status"] as? String) == "Complete" { return }
            default:
                // Unknown message: log (via onMessage) and continue.
                // Do not guess a reply shape.
                break
            }
        }
    }

    // MARK: - Backup (read current files)

    /// Ask the device for a backup and pick out one file's contents.
    /// Returns the file data, or nil when the exchange completes without
    /// it (the file does not exist on the device). Throws on timeout or
    /// protocol failure — the caller treats that as "cannot read", never
    /// as "absent".
    ///
    /// OPEN UNKNOWN: the exact Backup request shape and whether the
    /// device streams its whole backup set. Time-boxed; every message
    /// is reported through onMessage for the device log.
    func fetchBackupFile(
        domain: String,
        relativePath: String,
        targetIdentifier: String,
        sourceIdentifier: String,
        timeout: TimeInterval
    ) async throws -> Data? {
        guard let socket else { throw PREError.notConnected("no mobilebackup2 socket") }
        try await send([
            "MessageName": "Backup",
            "TargetIdentifier": targetIdentifier,
            "SourceIdentifier": sourceIdentifier,
        ])
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let remaining = deadline.timeIntervalSinceNow
            let message = try await receiveWithTimeout(socket: socket, timeout: remaining)
            guard let message else {
                throw PREError.timeout("backup fetch timed out after \(timeout)s")
            }
            let name = (message["MessageName"] as? String) ?? "(no MessageName)"
            onMessage?(name, message)
            switch name {
            case "DLMessageUploadFiles":
                let files = message["Files"] as? [[String: Any]] ?? []
                for file in files {
                    let fileDomain = file["Domain"] as? String
                    let filePath = file["Path"] as? String ?? file["RelativePath"] as? String
                    if fileDomain == domain && filePath == relativePath {
                        return file["Data"] as? Data
                    }
                }
            case "DLMessageDownloadFiles":
                // During backup the device asks the host for the previous
                // Manifest.db to diff against. v1 has none: answer empty
                // so the device uploads what it has.
                try await send(["MessageName": "DLMessageUploadFiles", "Files": []])
            case "DLMessageStatus":
                if (message["Status"] as? String) == "Complete" { return nil }
                if (message["Error"] as? String) != nil {
                    throw PREError.restoreRejected("device status error: \(message)")
                }
            case "DLMessageDisconnect":
                return nil
            default:
                break
            }
        }
        throw PREError.timeout("backup fetch timed out after \(timeout)s")
    }

    /// One receive with a timeout. nil = timed out (not EOF).
    private func receiveWithTimeout(socket: PREPlistSocket, timeout: TimeInterval) async throws -> [String: Any]? {
        try await withThrowingTaskGroup(of: [String: Any]?.self) { group in
            group.addTask { try await socket.receivePlist() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
                return nil
            }
            let first = try await group.next()
            group.cancelAll()
            return first ?? nil
        }
    }

    // MARK: - File serving

    /// Answer a DLMessageDownloadFiles request with the requested blobs.
    /// The request lists files by domain+path and/or by fileID; both
    /// shapes are handled, because the exact shape is unproven.
    private func serveDownloadFiles(_ message: [String: Any], backup: PRESparseBackup) async throws {
        var uploads: [[String: Any]] = []
        let files = message["Files"] as? [[String: Any]] ?? []
        for file in files {
            let domain = file["Domain"] as? String
            let path = file["Path"] as? String ?? file["RelativePath"] as? String
            let fileID = file["FileID"] as? String
            let resolvedID: String?
            if let fileID {
                resolvedID = fileID
            } else if let domain, let path {
                resolvedID = PRESparseBackup.fileID(domain: domain, relativePath: path)
            } else {
                resolvedID = nil
            }
            guard let resolvedID, let data = backup.blob(fileID: resolvedID) else {
                // Unknown file: report it rather than failing the whole
                // restore silently. The device log will show the miss.
                uploads.append([
                    "FileID": fileID ?? PRESparseBackup.fileID(domain: domain ?? "", relativePath: path ?? ""),
                    "Error": "file not in sparse backup",
                ])
                continue
            }
            servedFileCount += 1
            uploads.append(["FileID": resolvedID, "Data": data])
        }
        onFilesServed?(servedFileCount)
        try await send(["MessageName": "DLMessageUploadFiles", "Files": uploads])
    }

    private func send(_ message: [String: Any]) async throws {
        guard let socket else { throw PREError.notConnected("no mobilebackup2 socket") }
        try await socket.sendPlist(message)
    }
}

/// Restore options sent with the Restore request.
/// Defaults are the conservative sparse-restore set: restore only the
/// files in the backup, do not wipe anything the backup does not contain.
struct PRERestoreOptions {
    /// Restore system-domain files (the plist locations used here).
    var systemFiles = true
    /// Ask the device to reboot after the restore (normal on iOS 26).
    var shouldReboot = true
    /// Do not copy files the device does not ask for.
    var dontCopy = true
    /// Keep the device's settings that the backup does not touch.
    var preserveSettings = true
    /// MUST stay false: a sparse backup must never wipe files it does
    /// not contain.
    var removeItemsNotRestored = false

    var asDictionary: [String: Any] {
        [
            "SystemFiles": systemFiles,
            "ShouldReboot": shouldReboot,
            "DontCopy": dontCopy,
            "PreserveSettings": preserveSettings,
            "RemoveItemsNotRestored": removeItemsNotRestored,
        ]
    }
}
