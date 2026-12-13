import Foundation
import Combine

// MARK: - App Data (container browser / editor)
//
// Browse and edit the files inside app data containers under
// /var/mobile/Containers/Data/Application, using ONLY the
// Gestalt-Tweak fork's machinery, as restored in
// ContainerSupport.swift:
//
//  - The container list comes from the fork's pathleak scan
//    (wtPathleakChildren). A grant on the container root itself
//    is refused by the kernel with -6, so — exactly like the
//    fork — this file never attempts one to enumerate.
//  - A container's app is identified by bundle ID from
//    the official app list first (wtApplicationContainerMap
//    + wtBundleID, fix 786be4b4 — the same identification
//    every Deploy method now shares via
//    wtResolveContainerByIdentifier), because the fork's
//    way (wtContainerIdentifier: grant the container
//    directory, read the
//    com.apple.containermanager.identifier xattr, then the
//    metadata plist) is dead on iOS 27.3 beta 1 and left
//    every row a bare UUID folder name. The fork read
//    stays as the per-container fallback for containers
//    the app list does not know.
//  - Browsing holds ONE grant on the opened container (the
//    fork's consumeExtension argument pattern, via
//    SandboxBridge) and works under it with FileManager; the
//    grant is released when the container is left.
//  - Edits are written in place (truncate + write through a
//    FileHandle) — never atomic replacement, the same lesson
//    the MobileGestalt writer learned.
//
// Every step logs with an [AppData] prefix so a device test
// explains itself in the Log tab.

struct AppContainer: Identifiable {
    /// Full path of the container directory (unique).
    let path: String
    /// Bundle id from the container xattr; falls back to the
    /// directory (UUID) name when the xattr can't be read.
    let bundleID: String
    /// The container directory's own name (a UUID).
    let directoryName: String
    /// Top-level item count, when it could be read.
    var itemCount: Int?

    var id: String { path }
}

struct AppDataEntry: Identifiable {
    let name: String
    /// Full path of the entry.
    let path: String
    let isDirectory: Bool
    /// File size in bytes (0 for directories).
    let size: Int64

    var id: String { path }
}

final class AppDataManager: ObservableObject {
    static let rootPath = "/var/mobile/Containers/Data/Application"

    /// How the container list is built (fix round 10, Task G).
    /// Normal = the fork's pathleak scan (iOS 26.0–27.3 beta 1,
    /// needs the escape). Airlift = one container per bundle ID
    /// over the pairing + VPN tunnel (iOS 17/18/26/27, 27 capped
    /// at 27.2 beta 2) — the FFI has no list-all-containers
    /// primitive, so Airlift can only resolve, never enumerate.
    enum ScanMethod: String, CaseIterable {
        case normal, airlift
    }

    /// The one session-wide instance. The scan takes about a
    /// minute, so its result is cached for the whole app
    /// session: this shared manager outlives any single App
    /// Data page, and navigating away and back never rescans.
    /// The cache lives in memory only — a relaunch starts
    /// fresh — and it is invalidated when a Deploy or a Deploy
    /// Restore changes container contents (see
    /// invalidateScanCache), besides the manual Rescan button.
    static let shared = AppDataManager()

    @Published var containers: [AppContainer] = []
    @Published var isScanning = false
    @Published var didScan = false
    @Published var scanPhase = ""
    @Published var scanSummary: String?

    /// The scan method the App Data page is showing. Defaults
    /// to Normal where the escape works, otherwise Airlift
    /// where the tunnel works (iOS 17/18). The container list
    /// itself populates on every version — pathleak where
    /// the escape works, the LS map where it does not; only
    /// opening a container is escape-bound.
    @Published var scanMethod: ScanMethod = SupportInfo.normalDeployAvailable ? .normal : .airlift
    /// A Via-Airlift resolve in flight.
    @Published var isResolvingAirlift = false
    /// The last Via-Airlift resolve result (success clears it;
    /// failures explain themselves). Shown under the Resolve
    /// button, never as a popup. The message is a WTLang key —
    /// `airliftResolveMessageArg` holds its %@ argument, if any,
    /// so the view can translate it (the manager has no lang
    /// store of its own).
    @Published var airliftResolveMessage: String?
    @Published var airliftResolveMessageArg: String?
    /// Bundle IDs resolved over Airlift this session — their
    /// containers survive a Normal rescan (see rescan()).
    @Published var airliftResolvedIDs: [String] = []

    // MARK: Scan

    func scanIfNeeded() {
        if !didScan && !isScanning {
            rescan()
        }
    }

    /// Marks the cached scan stale after container contents
    /// changed (a Deploy or Deploy Restore wrote files), so
    /// the next scanIfNeeded() — e.g. returning to the App
    /// Data page — rescans instead of trusting the old list.
    func invalidateScanCache() {
        guard didScan else { return }
        didScan = false
        print("[AppData] scan cache invalidated — container contents changed")
    }

    func rescan() {
        guard !isScanning else { return }
        // The Normal pathleak scan needs the escape, which only
        // works on iOS 26.0–27.3 beta 1 (the same gate Deploy
        // uses). Outside that range (iOS 17/18, 27.3 beta 2+)
        // pathleak still finds the container UUID directories
        // but every grant is refused, so the list filled with
        // bare UUIDs and no app names. Identification no
        // longer needs the escape, though: the
        // LSApplicationWorkspace map names every app's
        // container with no grant at all, so list from the map
        // there instead of leaving App Data empty. Opening a
        // listed container still needs the grant and will fail
        // honestly in the browser; Deploy via Airlift remains
        // the write path on those versions.
        guard SupportInfo.normalDeployAvailable else {
            isScanning = true
            didScan = false
            scanSummary = nil
            scanPhase = "Listing installed apps…"
            print("[AppData] escape unavailable on \(SupportInfo.deviceSummary) — listing containers from the LS map instead of pathleak")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                let appMap = wtApplicationContainerMap()
                var result = appMap.map { path, bundleID in
                    AppContainer(
                        path: path,
                        bundleID: bundleID,
                        directoryName: (path as NSString).lastPathComponent,
                        itemCount: nil
                    )
                }
                result.sort {
                    $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending
                }
                DispatchQueue.main.async {
                    // Same merge as the Normal scan:
                    // Airlift-resolved containers survive,
                    // same path wins over the Airlift entry.
                    var merged = result
                    for existing in self.containers where self.airliftResolvedIDs.contains(existing.bundleID) {
                        if !merged.contains(where: { $0.path == existing.path }) {
                            merged.append(existing)
                        }
                    }
                    merged.sort {
                        $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending
                    }
                    self.containers = merged
                    self.isScanning = false
                    self.didScan = true
                    self.scanSummary = merged.isEmpty
                        ? "No apps could be listed on \(SupportInfo.deviceSummary)."
                        : "\(merged.count) app(s) listed — opening containers needs Via Airlift on this iOS."
                    print("[AppData] LS-map listing finished: \(merged.count) container(s) on \(SupportInfo.deviceSummary)")
                }
            }
            return
        }
        isScanning = true
        didScan = false
        scanSummary = nil
        scanPhase = "Scanning containers (pathleak)…"
        print("[AppData] scan started for \(Self.rootPath)")

        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let found = wtPathleakChildren(Self.rootPath) ?? []
            let scanElapsed = Date().timeIntervalSince(started)
            print(String(format: "[AppData] pathleak returned %d path(s) in %.1fs", found.count, scanElapsed))

            var seen = Set<String>()
            var unique: [String] = []
            for path in found where seen.insert(path).inserted {
                unique.append(path)
            }

            DispatchQueue.main.async {
                self.scanPhase = "Identifying containers…"
            }

            // Exact identification first: LSApplicationWorkspace
            // maps container path -> bundle ID with no grant
            // needed. On iOS 27.3 beta 1 both fork paths are
            // dead (xattr absent, metadata plist unreadable —
            // device Log 2026-12-12), so this map is what
            // names the rows there; wtContainerIdentifier
            // stays as the per-container fallback (and is
            // still what resolves on versions where the map
            // comes back empty).
            let appMap = wtApplicationContainerMap()
            var resolvedViaMap = 0
            var resolvedViaFallback = 0
            var unresolved = 0

            var result: [AppContainer] = []
            for (index, path) in unique.enumerated() {
                let directoryName = (path as NSString).lastPathComponent
                let bundleID: String?
                // Join on bundle ID via the official list:
                // canonical path first, then the container
                // directory name against the list's paths
                // (wtBundleID) — never a name guessed from
                // the UUID folder itself.
                if let mapped = wtBundleID(forContainerPath: path, in: appMap) {
                    bundleID = mapped
                    resolvedViaMap += 1
                } else if let fallback = wtContainerIdentifier(atPath: path) {
                    bundleID = fallback
                    resolvedViaFallback += 1
                } else {
                    bundleID = nil
                    unresolved += 1
                }
                let count = Self.topLevelCount(atPath: path)
                print("[AppData] container \(directoryName): \(bundleID ?? "no identifier")\(count.map { ", \($0) item(s)" } ?? "")")
                result.append(AppContainer(
                    path: path,
                    bundleID: bundleID ?? directoryName,
                    directoryName: directoryName,
                    itemCount: count
                ))
                if index % 4 == 0 || index == unique.count - 1 {
                    let phase = "Identifying containers… \(index + 1) of \(unique.count)"
                    DispatchQueue.main.async {
                        self.scanPhase = phase
                    }
                }
            }
            result.sort {
                $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending
            }
            print("[AppData] identification: \(resolvedViaMap) via LS map, \(resolvedViaFallback) via fallback, \(unresolved) unresolved")

            let totalElapsed = Date().timeIntervalSince(started)
            DispatchQueue.main.async {
                // Airlift-resolved containers survive a Normal
                // rescan: the pathleak scan cannot identify them
                // on 17/18 (no identifier xattr without a grant),
                // so they would vanish from the list otherwise.
                // Same path wins over the Airlift entry.
                var merged = result
                for existing in self.containers where self.airliftResolvedIDs.contains(existing.bundleID) {
                    if !merged.contains(where: { $0.path == existing.path }) {
                        merged.append(existing)
                    }
                }
                merged.sort {
                    $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending
                }
                self.containers = merged
                self.isScanning = false
                self.didScan = true
                // Honest summary: rows the official list and
                // the fallback both missed still show their
                // UUID folder name — say so instead of
                // presenting them as identified apps.
                self.scanSummary = unresolved > 0
                    ? String(format: "%d container(s) found in %.1fs. %d could not be identified by bundle ID and are shown by folder name.", merged.count, totalElapsed, unresolved)
                    : String(format: "%d container(s) found in %.1fs.", merged.count, totalElapsed)
                print(String(format: "[AppData] scan finished: %d container(s) in %.1fs", merged.count, totalElapsed))
            }
        }
    }

    // MARK: - Scan via Airlift

    /// Resolve one container over the Airlift tunnel by bundle
    /// ID and merge it into the list (fix round 10, Task G).
    /// The FFI has no list-all-containers primitive, so the
    /// Airlift scan is one resolve per bundle ID — from the
    /// text field or from Deploy History. Works wherever
    /// airliftDeployGate is available (17/18/26/27, 27 capped
    /// at 27.2 beta 2) and needs the pairing file + VPN tunnel.
    /// Browsing a resolved container still needs the local
    /// grant, so on 17/18 it lists but cannot be opened — the
    /// browser shows that failure honestly instead of guessing.
    func resolveContainerViaAirlift(bundleID: String) {
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        guard !isResolvingAirlift else { return }
        guard SupportInfo.airliftDeployAvailable else {
            airliftResolveMessage = "Airlift is not available on this iOS version."
            print("[AppData] Airlift resolve refused — gate closed on \(SupportInfo.deviceSummary)")
            return
        }
        guard TransportGate.check().isReady else {
            airliftResolveMessage = "Pairing file and VPN tunnel are required to resolve containers over Airlift."
            print("[AppData] Airlift resolve refused — transport not ready")
            return
        }
        if containers.contains(where: { $0.bundleID == id }) {
            airliftResolveMessage = "%@ is already in the list."
            airliftResolveMessageArg = id
            print("[AppData] Airlift resolve skipped — \(id) already listed")
            return
        }
        isResolvingAirlift = true
        airliftResolveMessage = nil
        airliftResolveMessageArg = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let path = DeployManager.findContainerViaAirlift(bundleID: id)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isResolvingAirlift = false
                guard let path else {
                    self.airliftResolveMessage = "No container found for %@ over Airlift."
                    self.airliftResolveMessageArg = id
                    print("[AppData] Airlift resolve found nothing for \(id)")
                    return
                }
                if self.containers.contains(where: { $0.path == path }) {
                    self.airliftResolveMessage = "%@ is already in the list."
                    self.airliftResolveMessageArg = id
                    return
                }
                let directoryName = (path as NSString).lastPathComponent
                let count = Self.topLevelCount(atPath: path)
                self.containers.append(AppContainer(
                    path: path,
                    bundleID: id,
                    directoryName: directoryName,
                    itemCount: count
                ))
                self.containers.sort {
                    $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending
                }
                self.airliftResolvedIDs.append(id)
                self.airliftResolveMessage = nil
                self.airliftResolveMessageArg = nil
                print("[AppData] Airlift resolved \(id) -> \(path)")
            }
        }
    }

    /// Top-level entry count under one short grant, the fork's
    /// leakPaths pattern (grant → use → release). Nil when the
    /// grant is refused or the listing fails.
    private static func topLevelCount(atPath path: String) -> Int? {
        let handle = consumeExtension(path)
        guard handle > 0 else { return nil }
        defer { releaseExtension(handle) }
        return try? FileManager.default.contentsOfDirectory(atPath: path).count
    }

    // MARK: Container grant session

    private var activeHandle: Int64 = -1
    private(set) var activeContainerPath: String?

    /// Acquire (or keep) the browsing grant for a container.
    /// Idempotent for the container already being browsed.
    @discardableResult
    func enterContainer(_ container: AppContainer) -> Bool {
        if activeHandle > 0 && activeContainerPath == container.path {
            return true
        }
        leaveContainer()
        let handle = consumeExtension(container.path)
        print("[AppData] grant for \(container.path) -> \(handle)")
        guard handle > 0 else { return false }
        activeHandle = handle
        activeContainerPath = container.path
        return true
    }

    /// Release the browsing grant, if one is held.
    func leaveContainer() {
        if activeHandle > 0 {
            releaseExtension(activeHandle)
            print("[AppData] released grant for \(activeContainerPath ?? "?")")
        }
        activeHandle = -1
        activeContainerPath = nil
    }

    // MARK: File operations (all under the browsing grant)

    /// Directory listing: folders first, then files, each
    /// sorted by name. Hidden files are included — app data
    /// containers keep real content in dotfiles.
    func listDirectory(_ path: String) -> [AppDataEntry] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: path) else {
            print("[AppData] listing failed: \(path)")
            return []
        }
        var entries: [AppDataEntry] = []
        for name in names {
            let fullPath = (path as NSString).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard files.fileExists(atPath: fullPath, isDirectory: &isDirectory) else { continue }
            var size: Int64 = 0
            if !isDirectory.boolValue,
               let attributes = try? files.attributesOfItem(atPath: fullPath),
               let fileSize = attributes[.size] as? NSNumber {
                size = fileSize.int64Value
            }
            entries.append(AppDataEntry(
                name: name,
                path: fullPath,
                isDirectory: isDirectory.boolValue,
                size: size
            ))
        }
        entries.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        print("[AppData] listed \(path): \(entries.count) item(s)")
        return entries
    }

    func readFileData(_ path: String) -> Data? {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            let nsError = error as NSError
            print("[AppData] read failed: \(path) — \(nsError.domain) \(nsError.code)")
            return nil
        }
        print("[AppData] read \(path) (\(data.count) bytes)")
        return data
    }

    /// Save text to a file, writing in place (truncate + write
    /// through a FileHandle, no atomic replacement). With
    /// `isNew` the file is created first — creation happens
    /// under the same browsing grant.
    func saveText(path: String, text: String, isNew: Bool) -> Bool {
        let data = Data(text.utf8)
        if isNew {
            guard FileManager.default.createFile(atPath: path, contents: nil) else {
                print("[AppData] create failed: \(path)")
                return false
            }
            print("[AppData] created file: \(path)")
        }
        guard let handle = FileHandle(forWritingAtPath: path) else {
            print("[AppData] open for writing failed: \(path)")
            return false
        }
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            print("[AppData] saved \(path) (\(data.count) bytes)")
            return true
        } catch {
            print("[AppData] write failed for \(path): \(error)")
            try? handle.close()
            return false
        }
    }

    // MARK: Hex editor support

    /// The hex editor's backup store: AppDataBackups/ inside
    /// our own App Group container. Nil when the group container
    /// does not resolve — byte edits then refuse to save,
    /// because editing another app's binary data without a
    /// backup is not offered.
    private func hexBackupStoreURL() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroupResolver.resolvedGroup) else {
            print("[AppData] App Group container unavailable — no hex backup store.")
            return nil
        }
        return groupURL.appendingPathComponent("AppDataBackups", isDirectory: true)
    }

    /// Index of hex backups (index.json in the store):
    /// source file path -> backup file name. One pristine
    /// backup per file, taken before its first byte edit.
    private func loadHexBackupIndex() -> [String: String] {
        guard let store = hexBackupStoreURL(),
              let data = try? Data(contentsOf: store.appendingPathComponent("index.json")),
              let index = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return index
    }

    private func saveHexBackupIndex(_ index: [String: String]) {
        guard let store = hexBackupStoreURL(),
              let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: store.appendingPathComponent("index.json"))
    }

    /// The backup file for a source file, when a pristine
    /// backup of it exists in AppDataBackups/.
    func hexBackupURL(forSourcePath path: String) -> URL? {
        guard let store = hexBackupStoreURL(),
              let name = loadHexBackupIndex()[path] else { return nil }
        let url = store.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Ensure a pristine backup of the file exists in
    /// AppDataBackups/ before its first byte edit. Returns
    /// false — and the caller must refuse to save — when the
    /// backup cannot be written.
    func makeHexBackupIfNeeded(path: String) -> Bool {
        if hexBackupURL(forSourcePath: path) != nil {
            return true
        }
        guard let store = hexBackupStoreURL() else { return false }
        do {
            try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        } catch {
            print("[AppData] hex backup store create failed: \(error)")
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backupName = "\(formatter.string(from: Date()))-\((path as NSString).lastPathComponent)"
        let backupURL = store.appendingPathComponent(backupName)
        do {
            try FileManager.default.copyItem(atPath: path, toPath: backupURL.path)
        } catch {
            print("[AppData] hex backup failed for \(path): \(error)")
            return false
        }
        var index = loadHexBackupIndex()
        index[path] = backupName
        saveHexBackupIndex(index)
        print("[AppData] hex backup: \(path) -> \(backupURL.path)")
        return true
    }

    /// Write edited bytes in place (truncate + write through a
    /// FileHandle, no atomic replacement), then verify by
    /// re-reading and comparing against the edited bytes.
    /// The hex editor is length-preserving, so the data passed
    /// here always has the file's original length.
    func saveHexData(path: String, data: Data) -> Bool {
        guard let handle = FileHandle(forWritingAtPath: path) else {
            print("[AppData] hex save failed, open for writing: \(path)")
            return false
        }
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            print("[AppData] hex write failed for \(path): \(error)")
            try? handle.close()
            return false
        }
        guard let reread = try? Data(contentsOf: URL(fileURLWithPath: path)), reread == data else {
            print("[AppData] hex verify failed for \(path)")
            return false
        }
        print("[AppData] hex saved \(path) (\(data.count) bytes, verified)")
        return true
    }

    /// Copy the pristine hex backup back over the file, in
    /// place — the recovery path for a bad byte edit.
    func restoreHexBackup(path: String) -> Bool {
        guard let backupURL = hexBackupURL(forSourcePath: path),
              let data = try? Data(contentsOf: backupURL) else {
            print("[AppData] hex restore failed, no readable backup for \(path)")
            return false
        }
        guard let handle = FileHandle(forWritingAtPath: path) else {
            print("[AppData] hex restore failed, open for writing: \(path)")
            return false
        }
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            print("[AppData] hex backup restored to \(path) (\(data.count) bytes)")
            return true
        } catch {
            print("[AppData] hex restore write failed for \(path): \(error)")
            try? handle.close()
            return false
        }
    }

    /// Create a subdirectory in the browsed directory.
    func createFolder(path: String) -> Bool {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
            print("[AppData] created folder: \(path)")
            return true
        } catch {
            print("[AppData] create folder failed for \(path): \(error)")
            return false
        }
    }
}
