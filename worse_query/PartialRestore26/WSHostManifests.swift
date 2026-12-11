// WSHostManifests.swift — WorkTweaks
//
// The three host-side backup metadata files.
//
// Ported from the reference engine's HostManifests.swift. The version
// split is the load-bearing fact the old engine got wrong: the old
// sparse builder wrote Status.plist `Version: "10.0"` (copied from
// the brief file), and the device answered the 2026-12-11 test with
// MBErrorDomain/203 "Unsupported status version: 10.0". The correct
// Status version is **"3.3"** on iOS 27 ("2.4" on iOS 26); "10.0" is
// the MANIFEST version, not the Status version.
//
// pymobiledevice3 pre-creates these BEFORE the backup: the device's
// first DL message is a DownloadFiles request for
// `<udid>/Status.plist`, and the backup aborts instantly if it is
// missing. A restore refuses a backup without them too.

import Foundation
import SQLite3

/// `SQLITE_TRANSIENT` is a C macro, so the module never sees it. It is `-1`:
/// the value tells SQLite to copy the bound value. Module-internal so
/// WSManifestStore can use the same constant.
let WS_SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Backup-root helpers for the six-feature engine.
enum WSPaths {
    /// Documents/WSRestore — the engine's working root. Kept after a
    /// run so a device-test log can point at the exact backup.
    static var workRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WSRestore", isDirectory: true)
    }

    /// `<backupRoot>/<udid>/` — the directory holding Manifest.db and
    /// the shards.
    static func deviceDir(backupRoot: URL, udid: String) -> URL {
        backupRoot.appendingPathComponent(udid, isDirectory: true)
    }
}

/// The three host-side backup metadata files.
enum WSHostManifests {
    /// The `BackupKeyBag` blob for `Manifest.plist`, byte for byte
    /// what the reference hardcodes. It is libimobiledevice's backup
    /// keybag (1336 bytes once decoded). It carries no device identity,
    /// so the same blob serves every device.
    ///
    /// Its job is to wrap the per-file data-protection keys the device
    /// expects a `DataProtection: true` manifest to account for. Omit
    /// it and the device pulls all the payloads, then refuses the
    /// restore with `MBErrorDomain/205 — No keybag in manifest`.
    private static let backupKeyBag = Data(base64Encoded: Self.backupKeyBagBase64)!
    private static let backupKeyBagBase64 =
        """
        VkVSUwAAAAQAAAAFVFlQRQAAAAQAAAABVVVJRAAAABDud41d1b9NBICR1BH9JfVtSE1DSwAAACgAAAAAAAAAAAAAAAAAAAAA\
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAV1JBUAAAAAQAAAAAU0FMVAAAABRY5Ne2bthGQ5rf4O3gikep1e6tZUlURVIAAAAE\
        AAAnEFVVSUQAAAAQB7R8awiGR9aba1UuVahGPENMQVMAAAAEAAAAAVdSQVAAAAAEAAAAAktUWVAAAAAEAAAAAFdQS1kAAAAo\
        N3kQAJloFg+ukEUY+v5P+dhc/Welw/oucsyS40UBh67ZHef5ZMk9UVVVSUQAAAAQgd0cg0hSTgaxR3PVUbcEkUNMQVMAAAAE\
        AAAAAldSQVAAAAAEAAAAAktUWVAAAAAEAAAAAFdQS1kAAAAoMiQTXx0SJlyrGJzdKZQ+SfL124w+2Tf/3d1R2i9yNj9zZCHN\
        JhnorVVVSUQAAAAQf7JFQiBOS12JDD7qwKNTSkNMQVMAAAAEAAAAA1dSQVAAAAAEAAAAAktUWVAAAAAEAAAAAFdQS1kAAAAo\
        SEelorROJA46ZUdwDHhMKiRguQyqHukotrxhjIfqiZ5ESBXX9txi51VVSUQAAAAQfF0G/837QLq01xH9+66vx0NMQVMAAAAE\
        AAAABFdSQVAAAAAEAAAAAktUWVAAAAAEAAAAAFdQS1kAAAAol0BvFhd5bu4Hr75XqzNf4g0fMqZAie6OxI+x/pgm6Y95XW17\
        N+ZIDVVVSUQAAAAQimkT2dp1QeadMu1KhJKNTUNMQVMAAAAEAAAABVdSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAo\
        2N2DZarQ6GPoWRgTiy/tdjKArOqTaH0tPSG9KLbIjGTOcLodhx23xFVVSUQAAAAQQV37JVZHQFiKpoNiGmT6+ENMQVMAAAAE\
        AAAABldSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAofe2QSvDC2cV7Etk4fSBbgqDx5ne/z1VHwmJ6NdVrTyWi80Sy\
        869DM1VVSUQAAAAQFzkdH+VgSOmTj3yEcfWmMUNMQVMAAAAEAAAAB1dSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAo\
        7kLYPQ/DnHBERGpaz37eyntIX/XzovsS0mpHW3SoHvrb9RBgOB+WblVVSUQAAAAQEBpgKOz9Tni8F9kmSXd0sENMQVMAAAAE\
        AAAACFdSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAo5mxVoyNFgPMzphYhm1VG8Fhsin/xX+r6mCd9gByF5SxeolAI\
        T/ICF1VVSUQAAAAQrfKB2uPSQtWh82yx6w4BoUNMQVMAAAAEAAAACVdSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAo\
        5iayZBwcRa1c1MMx7vh6lOYux3oDI/bdxFCW1WHCQR/Ub1MOv+QaYFVVSUQAAAAQiLXvK3qvQza/mea5inss/0NMQVMAAAAE\
        AAAACldSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAoD2wHX7KriEe1E31z7SQ7/+AVymcpARMYnQgegtZD0Mq2U55u\
        xwNr2FVVSUQAAAAQ/Q9feZxLS++qSe/a4emRRENMQVMAAAAEAAAAC1dSQVAAAAAEAAAAA0tUWVAAAAAEAAAAAFdQS1kAAAAo\
        cYda2jyYzzSKggRPw/qgh6QPESlkZedgDUKpTr4ZZ8FDgd7YoALY1g==
        """

    /// Write `Status.plist` / `Manifest.plist` / `Info.plist` if any is
    /// missing.
    ///
    /// The version split is the reference's: iOS 26 speaks the legacy
    /// MBDB format and declares Status 2.4 / Manifest 9.1+20.0; iOS 27+
    /// uses the sqlite Manifest.db and 3.3 / 10.0+24.0.
    ///
    /// WorkTweaks adaptation: Info.plist also carries `GUID` = the
    /// UDID. The reference's Info.plist has no GUID, but WorkTweaks'
    /// restore FFI (`al_pre_restore`) reads the SourceIdentifier out
    /// of Info.plist's GUID — without it the restore refuses before
    /// dialing. The device dir is named `<udid>` and the source is
    /// the UDID, the same convention the reference's restore uses.
    static func ensure(deviceDir: URL,
                       udid: String,
                       ios27: Bool = true,
                       isFullBackup: Bool = false,
                       applications: [String: [String: Any]]? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: deviceDir, withIntermediateDirectories: true)

        let statusURL = deviceDir.appendingPathComponent("Status.plist")
        if !fm.fileExists(atPath: statusURL.path) || isFullBackup {
            let status: [String: Any] = [
                "BackupState": "new",
                "Date": Date(),
                "IsFullBackup": isFullBackup,
                "Version": ios27 ? "3.3" : "2.4",
                "SnapshotState": "finished",
                "UUID": UUID().uuidString.uppercased(),
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: status,
                                                              format: .binary, options: 0) {
                try? data.write(to: statusURL)
            }
        }

        // Manifest.plist — the keybag below is not optional. AppDomain
        // payloads also have to be registered here: without a matching
        // Applications entry, mobilebackup2 rejects the file row with
        // MBErrorDomain/205 "Unknown domain name in file record".
        // (The six features carry no AppDomain payloads; the parameter
        // is kept for faithfulness.)
        let manifestURL = deviceDir.appendingPathComponent("Manifest.plist")
        if !fm.fileExists(atPath: manifestURL.path) || applications != nil {
            var manifest: [String: Any]
            if fm.fileExists(atPath: manifestURL.path),
               let data = try? Data(contentsOf: manifestURL),
               let existing = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil) as? [String: Any] {
                manifest = existing
            } else {
                manifest = [
                    "DataProtection": true,
                    "BackupKeyBag": Self.backupKeyBag,
                    "Lockdown": [:],
                    "SystemDomainsVersion": ios27 ? "24.0" : "20.0",
                    "Version": ios27 ? "10.0" : "9.1",
                    "Applications": [:],
                ]
            }

            if let applications {
                var registered: [String: Any] = [:]
                for (bundleID, entry) in applications {
                    var app: [String: Any] = [
                        "CFBundleIdentifier": entry["CFBundleIdentifier"] as? String ?? bundleID,
                    ]
                    for key in ["CFBundleVersion", "Path", "ContainerContentClass"] {
                        if let value = entry[key] { app[key] = value }
                    }
                    registered[bundleID] = app
                }
                manifest["Applications"] = registered
            }

            try PropertyListSerialization.data(fromPropertyList: manifest,
                                               format: .xml, options: 0)
                .write(to: manifestURL)
        }

        // Info.plist — device identity. Build / Product / Serial are
        // filled in by the Rust backup run from lockdown (it overwrites
        // this file with the real values); the GUID + Target Identifier
        // are what the restore FFI reads, so they are set here.
        let infoURL = deviceDir.appendingPathComponent("Info.plist")
        if !fm.fileExists(atPath: infoURL.path) || applications != nil {
            var info: [String: Any] = [
                "GUID": udid,
                "Unique Identifier": udid.uppercased(),
                "Target Type": "Device",
                "Target Identifier": udid,
                "Build Version": "",
                "Product Version": "",
                "Product Type": "",
                "Serial Number": "",
                "Applications": [:],
            ]
            if let applications, !applications.isEmpty {
                info["Applications"] = applications
                info["Installed Applications"] = applications.keys.sorted()
            }
            if let data = try? PropertyListSerialization.data(fromPropertyList: info,
                                                              format: .xml, options: 0) {
                try? data.write(to: infoURL)
            }
        }
    }

    /// The sqlite `Manifest.db`, which iOS 27 asks the *host* for.
    ///
    /// On iOS 27 the device's second DL message is a DownloadFiles
    /// request for `<udid>/Manifest.db`, and a host that cannot serve
    /// it fails the request and abandons the transfer before a single
    /// payload is offered. The schema here is libimobiledevice's
    /// placeholder, seeded with the Properties the device checks
    /// (Version 3.3, SystemDomainsVersion 24.0) plus an EMPTY `Files`
    /// table — so a synthesized backup can be injected straight into
    /// it with no device pull (partial restore only, user order
    /// 2026-12-11).
    static func writeSQLiteManifest(deviceDir: URL, ios27: Bool) throws {
        guard ios27 else { return }
        let url = deviceDir.appendingPathComponent("Manifest.db")
        try? FileManager.default.removeItem(at: url)

        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else {
            let why = db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"
            sqlite3_close(db)
            throw WSError("Manifest.db: \(why)")
        }
        defer { sqlite3_close(db) }

        guard sqlite3_exec(db, """
            PRAGMA journal_mode=DELETE;
            CREATE TABLE ManifestEntry (
                domain TEXT,
                relative_path TEXT,
                flags INTEGER,
                file BLOB
            );
            CREATE TABLE Files (
                fileID TEXT PRIMARY KEY,
                domain TEXT,
                relativePath TEXT,
                flags INTEGER,
                file BLOB
            );
            CREATE TABLE Properties (key TEXT PRIMARY KEY, value BLOB);
            """, nil, nil, nil) == SQLITE_OK else {
            throw WSError("Manifest.db schema: \(String(cString: sqlite3_errmsg(db)))")
        }

        let properties: [(String, String)] = [
            ("Version", "3.3"),
            ("Date", String(Int(Date().timeIntervalSince1970))),
            ("SystemDomainsVersion", "24.0"),
            ("WasPasscodeSet", "false"),
        ]
        var insert: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, "INSERT INTO Properties (key, value) VALUES (?, ?)",
                                          -1, &insert, nil)
        guard prepared == SQLITE_OK, let insert else {
            throw WSError("Manifest.db properties: \(String(cString: sqlite3_errmsg(db)))")
        }
        for (key, value) in properties {
            sqlite3_reset(insert)
            sqlite3_clear_bindings(insert)
            sqlite3_bind_text(insert, 1, key, -1, WS_SQLITE_TRANSIENT)
            sqlite3_bind_text(insert, 2, value, -1, WS_SQLITE_TRANSIENT)
            guard sqlite3_step(insert) == SQLITE_DONE else {
                throw WSError("Manifest.db property \(key): \(String(cString: sqlite3_errmsg(db)))")
            }
        }

        var err: UnsafeMutablePointer<CChar>?
        sqlite3_exec(db, "VACUUM;", nil, nil, &err)
        sqlite3_free(err)
    }

    /// Wipe `<backupRoot>/<udid>/` and re-seed the host-side manifests.
    static func reset(backupRoot: URL, udid: String) throws {
        let deviceDir = WSPaths.deviceDir(backupRoot: backupRoot, udid: udid)
        try? FileManager.default.removeItem(at: deviceDir)
        try ensure(deviceDir: deviceDir, udid: udid)
    }
}
